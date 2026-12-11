#!/usr/bin/env bash
# Static validation of this repository. Changes nothing outside a temporary directory.
#   tools/validate.sh [--fast] [--online]
#   --fast    skip qmllint, shader recompilation, Hyprland verification and Rust checks
#   --online  also check every package name against the sync databases and the AUR
# Private deny-list (optional, never committed): HOLY_WOOD_DENYLIST=<file> with one literal
# string per line (your user name, host name, e-mail...) that must not appear in any file.
set -uo pipefail
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck source=installer/lib/dotfiles.sh
source "$REPO/installer/lib/dotfiles.sh"
FAST=0 ONLINE=0
for a in "$@"; do case "$a" in --fast) FAST=1 ;; --online) ONLINE=1 ;; *) echo "unknown option $a" >&2; exit 2 ;; esac; done
cd "$REPO" || exit 1

FAILS=0 WARNS=0
pass() { printf '%sPASS%s %-14s %s\n' "$DF_C_G" "$DF_C_0" "$1" "$2"; }
warn() { printf '%sWARN%s %-14s %s\n' "$DF_C_Y" "$DF_C_0" "$1" "$2"; WARNS=$((WARNS + 1)); }
fail() { printf '%sFAIL%s %-14s %s\n' "$DF_C_R" "$DF_C_0" "$1" "$2"; FAILS=$((FAILS + 1)); }
skip() { printf '%sSKIP%s %-14s %s\n' "$DF_C_D" "$DF_C_0" "$1" "$2"; }
TMP=$(mktemp -d); trap 'rm -rf -- "$TMP"' EXIT

# The files that would be published: tracked + untracked-but-not-ignored.
if git rev-parse --git-dir > /dev/null 2>&1; then
  mapfile -d '' FILES < <(git ls-files -z -co --exclude-standard)
else
  mapfile -d '' FILES < <(find . -type f -not -path './.git/*' -not -path './native/target/*' -printf '%P\0')
fi
of_ext() { local f e; for f in "${FILES[@]}"; do for e in "$@"; do [[ "$f" == *"$e" ]] && { printf '%s\0' "$f"; break; }; done; done; }

# ---------------------------------------------------------------- shell
# Ours: every warning counts. Upstream's shell scripts (shell/scripts): errors only.
OURS=(install.sh update.sh uninstall.sh doctor.sh installer/deploy.sh installer/rollback.sh installer/lib/*.sh
  system/bin/holy-wood system/bin/holy-wood-sync system/lib/hw.sh system/lib/drivers.sh system/lib/gen-local-lua
  system/lib/hypridle-launch tools/*.sh tests/run.sh tests/lib/*.sh)
mapfile -d '' UPSTREAM_SH < <(of_ext .sh | grep -z '^shell/')
bad=0
for f in "${OURS[@]}" "${UPSTREAM_SH[@]}"; do
  [[ -f "$f" ]] || continue
  [[ "$(head -c 20 "$f")" == *'/sh'* && "$(head -1 "$f")" != *bash* ]] && { sh -n "$f" 2> "$TMP/e" || { bad=$((bad + 1)); sed 's/^/  /' "$TMP/e"; }; continue; }
  bash -n "$f" 2> "$TMP/e" || { bad=$((bad + 1)); sed 's/^/  /' "$TMP/e"; }
done
((bad)) && fail syntax "$bad script(s) do not parse" || pass syntax "$((${#OURS[@]} + ${#UPSTREAM_SH[@]})) scripts parse"
if command -v shellcheck > /dev/null; then
  rc=0
  shellcheck -x -S warning "${OURS[@]}" > "$TMP/sc" 2>&1 || rc=1
  # Upstream ships a few sourced fragments without a shebang: check those as bash.
  SH_BANG=() SH_FRAG=()
  for f in "${UPSTREAM_SH[@]}"; do if [[ $(head -c2 "$f") == '#!' ]]; then SH_BANG+=("$f"); else SH_FRAG+=("$f"); fi; done
  shellcheck -S error "${SH_BANG[@]}" >> "$TMP/sc" 2>&1 || rc=1
  ((${#SH_FRAG[@]} == 0)) || shellcheck -S error -s bash "${SH_FRAG[@]}" >> "$TMP/sc" 2>&1 || rc=1
  ((rc == 0)) && pass shellcheck "installer, session, tools: no warnings; shell scripts: no errors" || { fail shellcheck "findings"; head -40 "$TMP/sc"; }
else skip shellcheck "not installed"; fi

# ---------------------------------------------------------------- data files
if command -v luac > /dev/null; then
  bad=0; n=0
  # matugen templates hold {{ placeholders }}: they become Lua only once rendered.
  while IFS= read -r -d '' f; do n=$((n + 1)); luac -p -- "$f" 2> "$TMP/e" || { bad=$((bad + 1)); sed 's/^/  /' "$TMP/e"; }; done < <(of_ext .lua | grep -zv '^system/matugen/templates/')
  ((bad)) && fail lua "$bad file(s)" || pass lua "$n files parse"
else skip lua "luac missing"; fi
bad=0; n=0
while IFS= read -r -d '' f; do n=$((n + 1)); python3 -I -c 'import json,re,sys
t=open(sys.argv[1]).read()
if sys.argv[1].endswith(".jsonc"): t=re.sub(r"^\s*//.*$","",t,flags=re.M)
json.loads(t)' "$f" 2> "$TMP/e" || { bad=$((bad + 1)); echo "  $f: $(tail -1 "$TMP/e")"; }; done < <(of_ext .json .jsonc)
((bad)) && fail json "$bad invalid" || pass json "$n files"
bad=0; n=0
while IFS= read -r -d '' f; do n=$((n + 1)); python3 -I -c 'import tomllib,sys; tomllib.load(open(sys.argv[1],"rb"))' "$f" 2> "$TMP/e" || { bad=$((bad + 1)); echo "  $f: $(tail -1 "$TMP/e")"; }; done < <(of_ext .toml)
((bad)) && fail toml "$bad invalid" || pass toml "$n files"
bad=0; n=0
while IFS= read -r -d '' f; do n=$((n + 1)); python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" 2> "$TMP/e" || { bad=$((bad + 1)); echo "  $f: $(tail -1 "$TMP/e")"; }; done < <(of_ext .py)
((bad)) && fail python "$bad invalid" || pass python "$n files parse"

if out=$( (df_manifest_load) 2>&1); then pass manifest "$(grep -cvE '^(#|$)' manifest.tsv) entries valid"; else fail manifest "$out"; fi
bad=$(awk -F'\t' '!/^#/ && NF && (NF != 4 || $2 !~ /^(repo|aur|upstream|local|git)$/ || $3 !~ /^(core|apps|terminal|files|gaming|input-method|sddm)$/)' packages/packages.tsv)
[[ -z "$bad" ]] && pass packages "packages.tsv well formed" || { fail packages "malformed rows"; sed 's/^/  /' <<< "$bad"; }
if command -v desktop-file-validate > /dev/null; then
  # DesktopNames is the session key display managers read (Hyprland's own session file uses it).
  out=$(desktop-file-validate system/wayland-sessions/holy-wood.desktop 2>&1 | grep -v '"DesktopNames"')
  [[ -z "$out" ]] && pass desktop "session file valid" || { fail desktop "session file"; sed 's/^/  /' <<< "$out"; }
fi

# ---------------------------------------------------------------- tree hygiene
bad=0
for f in install.sh update.sh uninstall.sh doctor.sh installer/deploy.sh installer/rollback.sh system/bin/* system/lib/gen-local-lua system/lib/hypridle-launch tools/*.sh tests/run.sh; do
  [[ -x "$f" ]] || { echo "  not executable: $f"; bad=$((bad + 1)); }
done
((bad)) && fail perms "$bad entry point(s) not executable" || pass perms "entry points executable"
links=$(for f in "${FILES[@]}"; do [[ -L "$f" ]] && echo "$f"; done | head -5)
[[ -z "$links" ]] && pass symlinks "no symlinks in the tree" || fail symlinks "unexpected: $links"
# docs/media holds the README's showcase video: allowed up to GitHub's 50 MB warning threshold.
big=$(for f in "${FILES[@]}"; do
  [[ -f "$f" ]] || continue
  limit=3000000
  [[ "$f" == docs/media/* ]] && limit=50000000
  (($(stat -c %s "$f") > limit)) && echo "$f"
done)
[[ -z "$big" ]] && pass size "no file over 3 MB (docs/media: 50 MB)" || warn size "large: $big"

# ---------------------------------------------------------------- privacy
flag=0
for f in "${FILES[@]}"; do df_private_name "$f" && { echo "  private file name: $f"; flag=$((flag + 1)); }; done
df_privacy_scan "${FILES[@]}" > "$TMP/priv" || true
# The scanner's own pattern table matches itself; tests carry fake values on purpose.
grep -vE '^(installer/lib/dotfiles\.sh|tests/)' "$TMP/priv" | sed 's/^/  /' > "$TMP/priv2"
flag=$((flag + $(wc -l < "$TMP/priv2")))
# E-mail addresses: only the third-party author credits that licenses require.
grep -rnoE --exclude-dir=.git '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "${FILES[@]}" 2> /dev/null |
  grep -vE ':(with\.rezky@gmail\.com|noreply@anthropic\.com|test@invalid|[0-9]+\+?[A-Za-z0-9-]*@users\.noreply\.github\.com)$' |
  grep -vE '^(shell/|tests/)' | cut -d: -f1,2 | sed 's/^/  e-mail: /' >> "$TMP/priv3"
if [[ -n "${HOLY_WOOD_DENYLIST:-}" && -r "$HOLY_WOOD_DENYLIST" ]]; then
  while IFS= read -r term; do
    [[ -n "$term" && "$term" != \#* ]] || continue
    grep -rlF -i -- "$term" "${FILES[@]}" 2> /dev/null | sed 's/^/  deny-listed term in: /' >> "$TMP/priv3"
    for f in "${FILES[@]}"; do [[ "${f,,}" == *"${term,,}"* ]] && echo "  deny-listed term in a file name: $f" >> "$TMP/priv3"; done
  done < "$HOLY_WOOD_DENYLIST"
fi
[[ -f "$TMP/priv3" ]] && { sort -u "$TMP/priv3" >> "$TMP/priv2"; flag=$((flag + $(sort -u "$TMP/priv3" | wc -l))); }
((flag)) && { fail privacy "$flag hit(s) (values not shown)"; cat "$TMP/priv2"; } || pass privacy "no keys, tokens, MACs, home paths, e-mails$([[ -n "${HOLY_WOOD_DENYLIST:-}" ]] && echo ', deny-listed terms') in ${#FILES[@]} files"
# Images: no camera/GPS metadata, SVGs without absolute paths or editor metadata.
bad=0
while IFS= read -r -d '' f; do
  python3 -I - "$f" << 'PY' || bad=$((bad + 1))
import sys
b = open(sys.argv[1], "rb").read()
bad = [k for k in (b"Exif\x00\x00", b"GPS", b"<x:xmpmeta", b"photoshop:", b"tiff:Make") if k in b]
if bad: print("  metadata in", sys.argv[1], [k.decode("latin1") for k in bad]); sys.exit(1)
PY
done < <(of_ext .jpg .jpeg .png .webp)
while IFS= read -r -d '' f; do
  grep -qE 'sodipodi:docname|inkscape:export-filename|/home/|C:\\\\' "$f" && { echo "  editor metadata or path in $f"; bad=$((bad + 1)); }
done < <(of_ext .svg)
((bad)) && fail metadata "$bad image(s)" || pass metadata "images carry no EXIF/GPS/XMP, SVGs no paths"
if command -v gitleaks > /dev/null; then
  { gitleaks dir --no-banner --redact -c .gitleaks.toml . > "$TMP/gl" 2>&1 &&
    { ! git rev-parse -q --verify HEAD > /dev/null 2>&1 || gitleaks git --no-banner --redact -c .gitleaks.toml . >> "$TMP/gl" 2>&1; }; } &&
    pass gitleaks "clean (tree$(git rev-parse -q --verify HEAD > /dev/null 2>&1 && echo ' + history'))" || { fail gitleaks "findings (redacted)"; tail -20 "$TMP/gl"; }
else skip gitleaks "not installed; built-in scanner used"; fi

# ---------------------------------------------------------------- QML references
SHELL_DIR=shell
bad=0
while IFS= read -r ref; do
  [[ -e "$SHELL_DIR/scripts/$ref" ]] || { echo "  missing script: scripts/$ref"; bad=$((bad + 1)); }
done < <(grep -rhoE 'scripts/[A-Za-z0-9_.-]+\.(sh|py|css)' --include='*.qml' "$SHELL_DIR" | sed 's|scripts/||' | sort -u)
while IFS= read -r ref; do
  [[ -n "$(find "$SHELL_DIR" -name "$ref" -print -quit)" ]] || { echo "  missing shader: $ref"; bad=$((bad + 1)); }
done < <(grep -rhoE '[A-Za-z0-9_-]+\.frag\.qsb' --include='*.qml' "$SHELL_DIR" | sort -u)
while IFS= read -r ref; do
  [[ -e "$SHELL_DIR/$ref" ]] || { echo "  missing asset: $ref"; bad=$((bad + 1)); }
done < <(grep -rhoE '"[^"$]*assets/[A-Za-z0-9_./-]+\.(svg|png|otf|ttf|wav|ogg)"' --include='*.qml' "$SHELL_DIR" | tr -d '"' | sed -E 's|^.*(assets/)|\1|' | sort -u)
while IFS= read -r line; do
  f=${line%%:*}; dir=${line#*:}
  [[ -d "$(dirname "$f")/$dir" ]] || { echo "  unresolved import \"$dir\" in ${f#"$SHELL_DIR"/}"; bad=$((bad + 1)); }
done < <(grep -rHoE '^\s*import\s+"[^"]+"' --include='*.qml' "$SHELL_DIR" | sed -E 's/:\s*import\s+"/:/; s/"$//')
((bad)) && fail qml-refs "$bad broken reference(s)" || pass qml-refs "imports, scripts, shaders, literal assets resolve"

# ---------------------------------------------------------------- slow checks
if ((!FAST)); then
  QMLLINT=/usr/lib/qt6/bin/qmllint
  if [[ -x "$QMLLINT" ]]; then
    (cd "$SHELL_DIR" && find . -name '*.qml' -print0 | xargs -0 "$QMLLINT" -I . --json "$TMP/ql.json" > /dev/null 2>&1)
    if [[ -s "$TMP/ql.json" ]]; then
      crit=$(jq '[.files[].warnings[] | select(.type=="critical" or .id=="syntax")] | length' "$TMP/ql.json")
      nw=$(jq '[.files[].warnings[] | select(.type=="warning")] | length' "$TMP/ql.json")
      nf=$(jq '.files | length' "$TMP/ql.json")
      if ((crit)); then fail qmllint "$crit critical/syntax error(s)"; jq -r '.files[] | .filename as $f | .warnings[] | select(.type=="critical" or .id=="syntax") | "  \($f):\(.line) \(.message)"' "$TMP/ql.json" | head -20
      else pass qmllint "$nf files, 0 critical ($nw type warnings: Quickshell's type information is incomplete)"; fi
    else warn qmllint "produced no report"; fi
  else skip qmllint "qmllint (qt6-declarative) not found"; fi

  QSB=/usr/lib/qt6/bin/qsb
  if [[ -x "$QSB" ]]; then
    bad=0; n=0
    while IFS= read -r -d '' f; do
      n=$((n + 1))
      "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$TMP/s.qsb" "$f" > "$TMP/e" 2>&1 || { echo "  compile error: $f"; bad=$((bad + 1)); continue; }
      cmp -s "$TMP/s.qsb" "$f.qsb" || { echo "  stale or missing: $f.qsb (tools/shaders.sh)"; bad=$((bad + 1)); }
    done < <(find "$SHELL_DIR" -name '*.frag' -print0)
    ((bad)) && fail shaders "$bad shader(s)" || pass shaders "$n .frag compile and match their .qsb"
  else skip shaders "qsb (qt6-shadertools) not found"; fi

  if command -v Hyprland > /dev/null; then
    # The repo's system/ tree is laid out like /usr/share/holy-wood/{hypr,...}.
    for spec in none tests/hw/nvidia-turing-linux.spec tests/hw/hybrid-intel-nvidia.spec tests/hw/laptop-intel-lts.spec; do
      u="$TMP/user-${spec##*/}"; mkdir -p "$u/hypr/configs" "$TMP/run"
      if [[ "$spec" != none ]]; then
        bash tests/lib/hwfixture.sh "$spec" "$TMP/hw"
        HW_ROOT="$TMP/hw" system/lib/gen-local-lua --kb-layout us > "$u/hypr/configs/local.lua"
        cp system/hypr/user/*.lua "$u/hypr/configs/"
        printf 'HolyWood.cursor("Adwaita", 24)\nHolyWood.qtTheme()\n' >> "$u/hypr/configs/user-overrides.lua"
      fi
      if out=$(env -i PATH="$PATH" HOME="$TMP" XDG_RUNTIME_DIR="$TMP/run" HOLY_WOOD_SHARE="$REPO/system" MUGEN_HYPR_DIR="$u/hypr" \
        timeout 60 Hyprland --verify-config -c system/hypr/hyprland.lua 2>&1) && grep -q 'config ok' <<< "$out"; then
        pass hyprland "verify-config ok (user layer: ${spec##*/})"
      else fail hyprland "verify-config failed (user layer: ${spec##*/})"; grep -iE 'error|fail' <<< "$out" | head -10 | sed 's/^/  /'; fi
    done
  else skip hyprland "Hyprland not installed"; fi

  if command -v cargo > /dev/null; then
    export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$REPO/native/target}"
    if out=$({ cargo fmt --manifest-path native/Cargo.toml --all --check &&
      cargo clippy --manifest-path native/Cargo.toml --locked --all-targets --quiet -- -D warnings &&
      cargo test --manifest-path native/Cargo.toml --locked --quiet; } 2>&1); then
      pass rust "fmt, clippy -D warnings, tests ($(grep -o '[0-9]* passed' <<< "$out" | awk '{n+=$1} END{print n+0}') passed)"
    else fail rust "cargo checks"; grep -E '^(error|warning)|FAILED|panicked|Diff in' <<< "$out" | head -10 | sed 's/^/  /'; fi
  else skip rust "cargo not installed"; fi

  if ! command -v systemd-analyze > /dev/null; then skip systemd "systemd-analyze not installed"
  elif [[ ! -S "${XDG_RUNTIME_DIR:-/nonexistent}/bus" ]]; then skip systemd "no user manager here (container): units not verified"
  else
    if out=$(systemd-analyze --user verify system/systemd/user/*.service 2>&1 | grep -vE 'is not executable|No such file|Failed to prepare filename'); [[ -z "$out" ]]; then pass systemd "units verify"
    else warn systemd "$(head -3 <<< "$out" | tr '\n' ' ')"; fi
  fi

  if command -v makepkg > /dev/null; then
    if out=$(cd packaging/arch && makepkg --printsrcinfo 2>&1) && grep -q "pkgver = $(cat VERSION)" <<< "$out"; then pass pkgbuild "parses; pkgver matches VERSION"
    else fail pkgbuild "makepkg --printsrcinfo failed or pkgver != VERSION"; fi
    command -v namcap > /dev/null && { namcap packaging/arch/PKGBUILD | sed 's/^/  namcap: /'; }
  fi
fi

if ((ONLINE)); then
  bad=0
  # Every name the installer can ask for: packages.tsv plus the driver plans (system/lib/drivers.sh).
  drv() { grep -oE "_drv_emit (pkg|ucode) [a-z0-9][a-z0-9.+_-]* $1" system/lib/drivers.sh | awk '{print $3}'; }
  repo_names=$( { awk -F'\t' '!/^#/ && $2=="repo" {print $1}' packages/packages.tsv; drv repo; printf '%s\n' linux-headers linux-lts-headers linux-zen-headers; } | sort -u)
  aur_names=$( { awk -F'\t' '!/^#/ && $2=="aur" {print $1}' packages/packages.tsv; drv aur; echo paru; } | sort -u)
  for p in $repo_names; do
    pacman -Si -- "$p" > /dev/null 2>&1 && continue
    # A repository this machine does not enable (e.g. [multilib] in CI): ask archlinux.org.
    if curl -fsS --max-time 20 "https://archlinux.org/packages/search/json/?name=$p" | jq -e '.results | length > 0' > /dev/null 2>&1; then
      echo "  $p: not in the local sync databases, found on archlinux.org"
    else echo "  not in the official repositories: $p"; bad=$((bad + 1)); fi
  done
  for p in $aur_names; do
    json=$(curl -fsS --max-time 20 "https://aur.archlinux.org/rpc/v5/info?arg[]=$p") || { echo "  AUR unreachable"; bad=$((bad + 1)); break; }
    jq -e --arg n "$p" '.results[] | select(.Name==$n and .Maintainer != null)' <<< "$json" > /dev/null 2>&1 ||
      { echo "  AUR: $p missing or orphaned"; bad=$((bad + 1)); }
  done
  ((bad)) && fail online "$bad package name(s)" || pass online "$(wc -w <<< "$repo_names") official and $(wc -w <<< "$aur_names") AUR names exist (AUR: maintained)"
fi

echo "---"
printf 'validate: %d fail, %d warn\n' "$FAILS" "$WARNS"
((FAILS == 0))
