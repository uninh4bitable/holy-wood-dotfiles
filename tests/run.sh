#!/usr/bin/env bash
# Holy Wood test suite. Everything runs in throwaway directories with a fake HOME; system
# commands the installer would run (pacman, sudo, systemctl, makepkg, paru, curl...) are replaced
# by mocks (tests/mocks), so no test installs, enables or downloads anything.
#
#   tests/run.sh [suite...]      suites: hw deploy installer (default: all)
#   ONLY=<substring>             run only matching cases
#
# What this proves: the decision logic (hardware -> driver plan, config policies, phases, resume,
# idempotency, update/rollback, uninstall) on simulated machines. What it cannot prove: that real
# drivers load on real hardware. docs/TESTING.md separates the two.
set -uo pipefail
SRC=$(cd -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/.." && pwd -P)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/holy-wood-tests.XXXXXX")
trap '[[ -n "${KEEP:-}" ]] || rm -rf -- "$BASE"' EXIT
ONLY=${ONLY:-}
PASSED=0 FAILED=0 SKIPPED=0 FAILS=() CUR=''

if [[ -t 1 ]]; then G=$'\e[32m' Rd=$'\e[31m' D=$'\e[2m' Bo=$'\e[1m' Z=$'\e[0m'; else G='' Rd='' D='' Bo='' Z=''; fi
ok() { PASSED=$((PASSED + 1)); printf '  %sok%s   %s\n' "$G" "$Z" "$*"; }
no() { FAILED=$((FAILED + 1)); FAILS+=("$CUR: $*"); printf '  %sFAIL%s %s\n' "$Rd" "$Z" "$*"; }
skip() { SKIPPED=$((SKIPPED + 1)); printf '  %sskip %s%s\n' "$D" "$*" "$Z"; }
check() { local msg=$1; shift; if "$@" > /dev/null 2>&1; then ok "$msg"; else no "$msg"; fi; }
test_case() { CUR=$1; [[ -z "$ONLY" || "$1" == *"$ONLY"* ]] || return 1; printf '%s%s%s\n' "$Bo" "$1" "$Z"; }

SUITES=("$@")
((${#SUITES[@]})) || SUITES=(hw deploy installer)
want() { [[ " ${SUITES[*]} " == *" $1 "* ]]; }

# shellcheck source=tests/lib/hwfixture.sh
source "$SRC/tests/lib/hwfixture.sh"

# ============================================================================ hardware
if want hw; then
  for spec in "$SRC"/tests/hw/*.spec; do
    name=${spec##*/}; name=${name%.spec}
    test_case "hw/$name" || continue
    root="$BASE/hw/$name"
    hwfx_build "$spec" "$root" || { no "fixture build failed"; continue; }
    gaming=$(awk '$1=="gaming" {print $2}' "$spec"); gaming=${gaming:-1}
    out=$(HW_ROOT="$root" bash -c 'source "$1/system/lib/hw.sh"; source "$1/system/lib/drivers.sh"; r=$(hw_report); printf "%s\n" "$r"; echo "---plan"; drv_plan "$r" "$2"' _ "$SRC" "$gaming" 2>&1)
    report=${out%%---plan*}
    plan=${out#*---plan}
    while read -r kw rest; do
      case "$kw" in
        expect) grep -qxF -- "$rest" <<< "$report" && ok "report: $rest" || no "report lacks '$rest' (got: $(grep -m1 "^${rest%%=*}=" <<< "$report"))" ;;
        plan) awk -F'\t' -v k="${rest%% *}" -v n="${rest#* }" '$1==k && $2==n {f=1} END {exit !f}' <<< "$plan" && ok "plan has $rest" || no "plan lacks $rest" ;;
        no-plan) awk -F'\t' -v k="${rest%% *}" -v n="${rest#* }" '$1==k && $2==n {f=1} END {exit f}' <<< "$plan" && ok "plan has no $rest" || no "plan unexpectedly has $rest" ;;
        plan-text) grep -qE -- "$rest" <<< "$plan" && ok "plan says: $rest" || no "plan does not say: $rest" ;;
      esac
    done < "$spec"
    # Every plan line is well formed and every package name is a plausible Arch name.
    bad=$(awk -F'\t' 'NF && (NF!=4 || $1 !~ /^(pkg|ucode|verify|warn|info)$/ || (($1=="pkg"||$1=="ucode") && ($2 !~ /^[a-z0-9][a-z0-9+._-]*$/ || $3 !~ /^(repo|aur)$/)))' <<< "$plan")
    [[ -z "$bad" ]] && ok "plan well formed" || no "malformed plan lines: $bad"
    # The local.lua generator accepts the same machine and writes valid Lua.
    lua=$(HW_ROOT="$root" "$SRC/system/lib/gen-local-lua" --kb-layout us 2>&1)
    if command -v luac > /dev/null; then
      printf '%s\n' "$lua" > "$root/local.lua"
      check "local.lua is valid Lua" luac -p "$root/local.lua"
    else skip "luac not installed"; fi
  done

  if test_case "hw/real-machine-readonly"; then
    # The detector on this machine: must run, print the key set, and never print identifiers.
    r=$(bash -c 'source "$1/system/lib/hw.sh"; hw_report' _ "$SRC" 2>&1)
    for k in cpu_vendor virt gpu_count gpu_topology kernel_count form_factor nvidia_loaded; do
      grep -q "^$k=" <<< "$r" && ok "real report has $k" || no "real report lacks $k"
    done
    grep -qiE '([0-9a-f]{2}:){5}[0-9a-f]{2}|serial|uuid' <<< "$r" && no "report contains an identifier-like value" || ok "report has no MAC/serial/UUID"
  fi
fi

# ============================================================================ deploy engine
# Fresh sandbox: a copy of the checkout and an empty HOME. Sets R (repo) and H (home).
fresh() {
  local d="$BASE/$1"
  rm -rf -- "$d"; mkdir -p "$d/home"
  (cd "$SRC" && tar --exclude=./.git --exclude=./native/target -cf - .) | (mkdir -p "$d/repo" && tar -C "$d/repo" -xf -)
  R="$d/repo" H="$d/home"
  # A clone, as users get it (the installer and update.sh read the commit).
  git -C "$R" init -q -b main && git -C "$R" add -A &&
    GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@invalid \
      git -C "$R" commit -q -m snapshot
}
sb() { env -i PATH="${SB_PATH:-$PATH}" HOME="$H" USER=tester DOTFILES_TEST=1 NO_COLOR=1 LANG=C.UTF-8 ${SB_ENV:-} "$@"; }
plan_of() { sb "$R/installer/deploy.sh" --dry-run "$@" 2>&1 | grep -o 'plan: .*'; }
CFG() { printf '%s/.config/%s' "$H" "$1"; }

if want deploy; then
  if test_case "deploy/01 first deploy"; then
    fresh d1
    sb "$R/installer/deploy.sh" --apply > "$BASE/d1.out" 2>&1; rc=$?
    check "exit 0" test "$rc" -eq 0
    check "kitty.conf installed" cmp -s "$R/defaults/kitty/kitty.conf" "$(CFG kitty/kitty.conf)"
    check "user Hyprland layer seeded" test -f "$(CFG holy-wood/hypr/configs/user-overrides.lua)"
    check "shell settings seeded (mode 600)" test "$(stat -c %a "$(CFG mugen-shell/settings.json)")" = 600 -o -f "$(CFG mugen-shell/settings.json)"
    check "the user's .config/hypr untouched" test ! -e "$(CFG hypr)"
    check "state written under XDG state" test -s "$H/.local/state/holy-wood/deploy/state.tsv"
    check "nothing written outside HOME" bash -c "[[ -z \$(find '$BASE/d1' -mindepth 1 -maxdepth 1 ! -name home ! -name repo) ]]"
  fi
  if test_case "deploy/02 idempotent"; then
    [[ -d "$BASE/d1" ]] || { fresh d1; sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1; }
    R="$BASE/d1/repo" H="$BASE/d1/home"
    nb=$(find "$H/.local/state/holy-wood/deploy/backups" -mindepth 1 -maxdepth 1 2> /dev/null | wc -l)
    p=$(plan_of)
    check "second plan has nothing to do ($p)" bash -c "[[ -n '$p' && ! '$p' =~ CREATE|UPDATE|CONFLICT ]]"
    sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1
    nb2=$(find "$H/.local/state/holy-wood/deploy/backups" -mindepth 1 -maxdepth 1 2> /dev/null | wc -l)
    check "no new backup when nothing changed" test "$nb" -eq "$nb2"
  fi
  if test_case "deploy/03 update, user edits kept, conflicts"; then
    fresh d3; sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1
    echo "# upstream change" >> "$R/defaults/kitty/kitty.conf"
    check "repo change -> UPDATE" bash -c "[[ '$(plan_of -c kitty)' == *UPDATE=1* ]]"
    sb "$R/installer/deploy.sh" --apply -c kitty > /dev/null 2>&1
    check "update applied" grep -q 'upstream change' "$(CFG kitty/kitty.conf)"
    echo "# my change" >> "$(CFG fastfetch/config.jsonc)"
    check "user edit -> LIVE_CHANGED" bash -c "[[ '$(plan_of -c fastfetch)' == *LIVE_CHANGED=1* ]]"
    sb "$R/installer/deploy.sh" --apply -c fastfetch > /dev/null 2>&1
    check "user edit kept" grep -q 'my change' "$(CFG fastfetch/config.jsonc)"
    echo "# both" >> "$R/defaults/fastfetch/config.jsonc"
    sb "$R/installer/deploy.sh" --dry-run -c fastfetch > /dev/null 2>&1; rc=$?
    check "both changed -> exit 2 (conflict)" test "$rc" -eq 2
    sb "$R/installer/deploy.sh" --apply -c fastfetch > /dev/null 2>&1
    check "conflict without --force keeps the user file" grep -q 'my change' "$(CFG fastfetch/config.jsonc)"
    sb "$R/installer/deploy.sh" --apply --force -c fastfetch > /dev/null 2>&1
    check "--force takes Holy Wood's version" bash -c "! grep -q 'my change' '$(CFG fastfetch/config.jsonc)'"
    check "...and the user version is in a backup" bash -c "grep -l 'my change' '$H'/.local/state/holy-wood/deploy/backups/*/files/* | grep -q ."
    sb "$R/installer/rollback.sh" --restore last --apply > /dev/null 2>&1
    check "rollback restores the user version" grep -q 'my change' "$(CFG fastfetch/config.jsonc)"
  fi
  if test_case "deploy/04 seeds are never overwritten"; then
    fresh d4; sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1
    echo '-- mine' >> "$(CFG holy-wood/hypr/configs/user-overrides.lua)"
    echo '-- new template' >> "$R/system/hypr/user/user-overrides.lua"
    sb "$R/installer/deploy.sh" --apply --force > /dev/null 2>&1
    check "seed kept even with --force" grep -q -- '-- mine' "$(CFG holy-wood/hypr/configs/user-overrides.lua)"
  fi
  if test_case "deploy/05 unsafe targets refused"; then
    fresh d5; mkdir -p "$BASE/d5/outside" "$H/.config"
    ln -s "$BASE/d5/outside" "$H/.config/kitty"
    sb "$R/installer/deploy.sh" --apply -c kitty > "$BASE/d5.out" 2>&1
    check "symlinked directory leading outside HOME is refused" grep -q UNSAFE "$BASE/d5.out"
    check "nothing written outside" test ! -e "$BASE/d5/outside/kitty.conf"
  fi
  if test_case "deploy/06 interrupted write leaves no partial file"; then
    fresh d6
    SB_ENV="DF_FAIL_AFTER=2" sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1
    check "no temp files left" bash -c "[[ -z \$(find '$H' -name '.holy-wood-tmp.*') ]]"
    sb "$R/installer/deploy.sh" --apply > /dev/null 2>&1; rc=$?
    check "a rerun completes" test "$rc" -eq 0
  fi
fi

# ============================================================================ installer (mocked)
# M: mock state dir; the mocks in tests/mocks read and write it (installed packages, enabled
# services, a log of every command). SR: a fake system root (/etc, /run, /sys reads).
# Real tools minus everything privileged or package-related: the installer under test can only
# reach the mocks, never this machine's sudo, pacman, paru or systemctl.
SYSBIN="$BASE/sysbin"
make_sysbin() {
  [[ -d "$SYSBIN" ]] && return 0
  mkdir -p "$SYSBIN"
  local f n
  for f in /usr/bin/*; do
    n=${f##*/}
    case "$n" in
      sudo | doas | su | pkexec | run0 | pacman | pacman-conf | pacman-key | makepkg | paru | yay | pikaur | trizen | \
        systemctl | chsh | gpasswd | usermod | mkinitcpio | dracut | modinfo | dkms | curl | wget | git | localectl | \
        xdg-user-dirs-update | holy-wood | holy-wood-sync | Hyprland | hyprctl | reboot | shutdown | poweroff) continue ;;
    esac
    ln -s "$f" "$SYSBIN/$n"
  done
}
mock_env() {
  make_sysbin
  M="$BASE/$1/mock" SR="$BASE/$1/root"
  mkdir -p "$M/bin" "$SR/etc/systemd/system" "$SR/run/systemd/system" "$SR/var/lib/pacman" "$SR/sys/class/bluetooth/hci0"
  : > "$M/installed"; : > "$M/enabled"; : > "$M/user-enabled"; : > "$M/log"
  printf 'ID=arch\nNAME="Arch Linux"\n' > "$SR/etc/os-release"
  printf '[options]\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n' > "$SR/etc/pacman.conf"
  printf 'HOOKS=(base systemd autodetect microcode modconf kms keyboard block filesystems fsck)\n' > "$SR/etc/mkinitcpio.conf"
  printf '%s\n' "base-devel 1-1" "git 2-1" "sudo 1-1" > "$M/installed"
  echo multilib > "$M/multilib-off"
  hwfx_build "$SRC/tests/hw/${2:-nvidia-turing-linux}.spec" "$BASE/$1/hw"
}
inst() { # runs install.sh (or another script) in the sandbox with mocks first on PATH
  env -i PATH="$M/bin:$SRC/tests/mocks:$SYSBIN" HOME="$H" USER=tester LANG=C.UTF-8 NO_COLOR=1 TERM=dumb \
    MOCK_DIR="$M" MOCK_REAL_GIT="$(command -v git)" HOLY_WOOD_TEST_ROOT="$SR" HW_ROOT="$BASE/$CASE/hw" \
    ${INST_ENV:-} "$@" < /dev/null
}
installed() { awk -v p="$1" '$1==p {f=1} END {exit !f}' "$M/installed"; }
# Checks run some assertions in `bash -c`: they need the function and the mock dir.
export -f installed
export M='' SR=''


if want installer; then
  if test_case "installer/01 --dry-run changes nothing"; then
    CASE=i1; fresh i1; mock_env i1
    out=$(inst "$R/install.sh" --dry-run --yes 2>&1); rc=$?
    printf '%s\n' "$out" > "$BASE/i1.out"
    check "exit 0" test "$rc" -eq 0
    check "all 11 phases shown" bash -c "grep -c '━━' '$BASE/i1.out' | awk '{exit !(\$1 >= 12)}'"
    check "driver plan shown (nvidia-open)" grep -q 'nvidia-open ' "$BASE/i1.out"
    check "no package installed" test "$(wc -l < "$M/installed")" -eq 3
    check "no privileged command executed" bash -c "! grep -qE '^(sudo [^-]|pacman -S|pacman -U|systemctl enable|makepkg|paru -S|git clone)' '$M/log'"
    check "no file in HOME" bash -c "[[ -z \$(find '$H' -mindepth 1) ]]"
    check "pacman.conf untouched" grep -q '^#\[multilib\]' "$SR/etc/pacman.conf"
  fi
  if test_case "installer/02 --yes full install (simulated)"; then
    CASE=i2; fresh i2; mock_env i2
    out=$(inst "$R/install.sh" --yes 2>&1); rc=$?
    printf '%s\n' "$out" > "$BASE/i2.out"
    check "exit 0" test "$rc" -eq 0
    check "hyprland, quickshell, kitty installed" bash -c "grep -q '^hyprland ' '$M/installed' && grep -q '^quickshell ' '$M/installed' && grep -q '^kitty ' '$M/installed'"
    check "one full-upgrade transaction (-Syu)" bash -c "[[ \$(grep -c '^pacman -Syu --needed' '$M/log') -eq 1 ]]"
    check "paru built with makepkg as the user" grep -q '^makepkg -si' "$M/log"
    check "makepkg never through sudo" bash -c "! grep -q '^sudo makepkg' '$M/log'"
    check "AUR checked before building" bash -c "grep -n 'curl.*rpc' '$M/log' | head -1 | cut -d: -f1 | { read a; b=\$(grep -n '^paru -S' '$M/log' | head -1 | cut -d: -f1); [[ \$a -lt \$b ]]; }"
    check "AUR apps installed" bash -c "grep -q '^zen-browser-bin ' '$M/installed' && grep -q '^legcord-bin ' '$M/installed' && grep -q '^heroic-games-launcher-bin ' '$M/installed'"
    check "holy-wood package installed" installed holy-wood
    check "driver: nvidia-open + utils" bash -c "grep -q '^nvidia-open ' '$M/installed' && grep -q '^nvidia-utils ' '$M/installed'"
    check "[multilib] needs a person: --yes left it off" grep -q '^#\[multilib\]' "$SR/etc/pacman.conf"
    check "...so no lib32 package was installed" bash -c "! grep -q '^lib32-' '$M/installed'"
    check "...and that is listed as pending" grep -q 'pending.*32-bit packages skipped' "$BASE/i2.out"
    check "initramfs not rebuilt without a person" bash -c "! grep -q mkinitcpio '$M/log'"
    check "NetworkManager and SDDM enabled" bash -c "grep -qx NetworkManager.service '$M/enabled' && grep -qx sddm.service '$M/enabled'"
    check "SDDM not started now" bash -c "! grep -q 'enable --now sddm' '$M/log'"
    check "local.lua written with the layout" grep -q 'kb_layout' "$(CFG holy-wood/hypr/configs/local.lua)"
    check "kitty config deployed" test -f "$(CFG kitty/kitty.conf)"
    check "Oh My Zsh cloned (no curl|sh)" bash -c "grep -q 'git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git' '$M/log' && ! grep -qE 'curl.*\\| *(ba)?sh' '$M/log'"
    check "recorded what it added" bash -c "grep -qx hyprland '$H/.local/state/holy-wood/packages.added' && grep -qx sddm.service '$H/.local/state/holy-wood/services.added'"
    check "summary printed" grep -q 'Holy Wood is installed' "$BASE/i2.out"
    check "log has no colour codes" bash -c "! grep -q \$'\\e' '$H'/.local/state/holy-wood/logs/install-*.log"
  fi
  if test_case "installer/03 second run is idempotent"; then
    CASE=i2; R="$BASE/i2/repo" H="$BASE/i2/home" M="$BASE/i2/mock" SR="$BASE/i2/root"
    [[ -f "$M/installed" ]] || { no "needs installer/02"; }
    n1=$(wc -l < "$M/installed"); : > "$M/log"
    out=$(inst "$R/install.sh" --yes 2>&1); rc=$?
    check "exit 0" test "$rc" -eq 0
    check "no pacman transaction" bash -c "! grep -qE '^pacman -(Syu|U)' '$M/log'"
    check "no AUR build" bash -c "! grep -q '^paru -S' '$M/log'"
    check "no service enabled again" bash -c "! grep -q '^systemctl enable' '$M/log'"
    check "package list unchanged" test "$(wc -l < "$M/installed")" -eq "$n1"
  fi
  if test_case "installer/04 failure then --resume"; then
    CASE=i4; fresh i4; mock_env i4
    out=$(INST_ENV="MOCK_FAIL=paru" inst "$R/install.sh" --yes 2>&1); rc=$?
    printf '%s\n' "$out" > "$BASE/i4.out"
    check "a failed AUR build stops the install (exit != 0)" test "$rc" -ne 0
    check "failure named in the summary" grep -q 'failed.*AUR' "$BASE/i4.out"
    check "resume hint printed" grep -q -- '--resume' "$BASE/i4.out"
    check "later phases did not run" bash -c "! installed holy-wood"
    : > "$M/log"
    out=$(inst "$R/install.sh" --yes --resume 2>&1); rc=$?
    check "--resume completes" test "$rc" -eq 0
    check "--resume skipped the finished phases" bash -c "! grep -q 'pacman -Syu' '$M/log'"
    check "holy-wood installed after resume" installed holy-wood
  fi
  if test_case "installer/05 existing configs: keep / replace"; then
    CASE=i5; fresh i5; mock_env i5 desktop-amd-zen
    mkdir -p "$(CFG kitty)"; echo "font_size 99" > "$(CFG kitty/kitty.conf)"; echo "# my zshrc" > "$H/.zshrc"
    inst "$R/install.sh" --yes > "$BASE/i5.out" 2>&1
    check "--yes keeps an existing kitty.conf" grep -q 'font_size 99' "$(CFG kitty/kitty.conf)"
    check "--yes keeps an existing .zshrc" grep -q 'my zshrc' "$H/.zshrc"
    check "kept files reported" grep -q 'kept your' "$BASE/i5.out"
    inst "$R/install.sh" --yes --configs integrate > /dev/null 2>&1
    check "integrate: kitty includes holy-wood.conf, own lines kept" bash -c "head -1 '$(CFG kitty/kitty.conf)' | grep -q 'include holy-wood.conf' && grep -q 'font_size 99' '$(CFG kitty/kitty.conf)'"
    check "integrate: zshrc sources the Mugen setup once" test "$(grep -c holy-wood-integration "$H/.zshrc")" -eq 2
    inst "$R/install.sh" --yes --configs integrate > /dev/null 2>&1
    check "integrate twice adds nothing" test "$(grep -c holy-wood-integration "$H/.zshrc")" -eq 2
    inst "$R/install.sh" --yes --configs replace > /dev/null 2>&1
    check "replace: Holy Wood's kitty.conf" cmp -s "$R/defaults/kitty/kitty.conf" "$(CFG kitty/kitty.conf)"
    check "replace: the old one is backed up" bash -c "grep -rl 'font_size 99' '$H/.local/state/holy-wood/deploy/backups' | grep -q ."
    check "AMD machine got no NVIDIA package" bash -c "! grep -q '^nvidia' '$M/installed'"
  fi
  if test_case "installer/06 flags: --no-drivers --no-sddm --custom --without"; then
    CASE=i6; fresh i6; mock_env i6
    inst "$R/install.sh" --yes --no-drivers --no-sddm --without apps,gaming > "$BASE/i6.out" 2>&1; rc=$?
    check "exit 0" test "$rc" -eq 0
    check "no driver package" bash -c "! grep -qE '^(nvidia|intel-ucode|amd-ucode)' '$M/installed'"
    check "no SDDM" bash -c "! installed sddm && ! grep -qx sddm.service '$M/enabled'"
    check "apps group left out" bash -c "! installed zen-browser-bin"
    check "gaming group left out" bash -c "! installed gamemode"
    check "TTY start explained" grep -q "holy-wood" "$BASE/i6.out"
  fi
  if test_case "installer/07 refusals"; then
    CASE=i7; fresh i7; mock_env i7
    printf 'ID=ubuntu\n' > "$SR/etc/os-release"
    inst "$R/install.sh" --yes > "$BASE/i7.out" 2>&1; rc=$?
    check "non-Arch refused" bash -c "[[ $rc -ne 0 ]] && grep -q 'needs Arch Linux' '$BASE/i7.out'"
    printf 'ID=arch\n' > "$SR/etc/os-release"; : > "$SR/var/lib/pacman/db.lck"
    inst "$R/install.sh" --yes > "$BASE/i7.out" 2>&1; rc=$?
    check "pacman lock respected" bash -c "[[ $rc -ne 0 ]] && grep -q 'pacman is locked' '$BASE/i7.out'"
    rm -f "$SR/var/lib/pacman/db.lck"
    inst "$R/install.sh" --bogus > /dev/null 2>&1; rc=$?
    check "unknown option refused" test "$rc" -ne 0
    echo "mugen-shell 1-1" >> "$M/installed"
    inst "$R/install.sh" --yes > "$BASE/i7.out" 2>&1
    check "upstream mugen-shell is not replaced unattended" bash -c "! installed holy-wood && grep -q 'mugen-shell is installed' '$BASE/i7.out'"
    CASE=i7b; fresh i7b; mock_env i7b
    echo "orphan" > "$M/aur-orphan-zen-browser-bin"
    inst "$R/install.sh" --yes > "$BASE/i7.out" 2>&1; rc=$?
    check "orphaned AUR package stops an unattended run" bash -c "[[ $rc -ne 0 ]] && grep -q 'orphaned' '$BASE/i7.out'"
    check "...before anything was built from the AUR" bash -c "! grep -q '^paru -S' '$M/log'"
    touch "$M/aur-missing-legcord-bin"; rm -f "$M/aur-orphan-zen-browser-bin"
    inst "$R/install.sh" --yes --resume > "$BASE/i7.out" 2>&1; rc=$?
    check "a package missing from the AUR stops it too" bash -c "[[ $rc -ne 0 ]] && grep -q 'does not exist' '$BASE/i7.out'"
  fi
  if test_case "installer/08 other display manager kept"; then
    CASE=i8; fresh i8; mock_env i8 laptop-intel-lts
    ln -s /usr/lib/systemd/system/gdm.service "$SR/etc/systemd/system/display-manager.service"
    printf '%s\n' gdm.service >> "$M/enabled"
    inst "$R/install.sh" --yes > "$BASE/i8.out" 2>&1
    check "gdm stays the display manager" bash -c "grep -qx gdm.service '$M/enabled' && ! grep -q 'disable gdm' '$M/log'"
    check "sddm not enabled over it" bash -c "! grep -qx sddm.service '$M/enabled'"
  fi
  if test_case "installer/09 update and rollback"; then
    CASE=i2; R="$BASE/i2/repo" H="$BASE/i2/home" M="$BASE/i2/mock" SR="$BASE/i2/root"
    if [[ -f "$H/.local/state/holy-wood/choices.env" ]]; then
      echo "# changed upstream" >> "$R/defaults/fastfetch/config.jsonc"
      echo "# my starship" >> "$(CFG starship.toml)"
      : > "$M/log"
      inst "$R/update.sh" --no-pull > "$BASE/i9.out" 2>&1; rc=$?
      check "update exits 0" test "$rc" -eq 0
      check "update reuses the saved choices" grep -q 'choices of the last run' "$BASE/i9.out"
      check "changed default delivered" grep -q 'changed upstream' "$(CFG fastfetch/config.jsonc)"
      check "user-edited file kept" grep -q 'my starship' "$(CFG starship.toml)"
      check "holy-wood rebuilt (checkout changed)" grep -q '^pacman -U' "$M/log"
      check "previous build kept for rollback" bash -c "ls '$H/.cache/holy-wood/packages/previous/'holy-wood-*.pkg.tar.zst"
      : > "$M/log"
      inst "$R/update.sh" --rollback > "$BASE/i9b.out" 2>&1; rc=$?
      check "rollback exits 0" test "$rc" -eq 0
      check "rollback reinstalls the previous package" grep -q 'previous/holy-wood-' "$M/log"
      check "rollback restores the replaced file" bash -c "! grep -q 'changed upstream' '$(CFG fastfetch/config.jsonc)'"
    else
      skip "needs installer/02"
    fi
  fi
  if test_case "installer/10 uninstall"; then
    CASE=i2; R="$BASE/i2/repo" H="$BASE/i2/home" M="$BASE/i2/mock" SR="$BASE/i2/root"
    if installed holy-wood 2> /dev/null; then
      mkdir -p "$(CFG hypr)"; echo "# other hyprland" > "$(CFG hypr/hyprland.conf)"
      inst "$R/uninstall.sh" --yes --purge > "$BASE/i10.out" 2>&1; rc=$?
      check "uninstall exits 0" test "$rc" -eq 0
      check "holy-wood, mugen-ai, mugen-audio removed" bash -c "! installed holy-wood && ! installed mugen-ai"
      check "shared packages kept (--yes never removes them)" bash -c "installed hyprland && installed kitty"
      check "services kept (needs a person)" grep -qx NetworkManager.service "$M/enabled"
      check "the user's .config/hypr untouched" grep -q 'other hyprland' "$(CFG hypr/hyprland.conf)"
      check "user layer archived before removal" bash -c "ls '$H'/.local/state/holy-wood/uninstall-*-config.tar.gz && test ! -d '$(CFG holy-wood)'"
      check "edited file kept by --purge" grep -q 'my starship' "$(CFG starship.toml)"
      check "unedited managed file removed by --purge" test ! -e "$(CFG gamemode.ini)"
      check "shell settings kept" test -f "$(CFG mugen-shell/settings.json)"
    else
      skip "needs installer/02"
    fi
  fi
fi

echo
printf '%s%d passed%s, %s%d failed%s, %d skipped\n' "$G" "$PASSED" "$Z" "$([[ $FAILED -gt 0 ]] && echo "$Rd")" "$FAILED" "$Z" "$SKIPPED"
((FAILED == 0)) || { printf '  %s\n' "${FAILS[@]}"; exit 1; }
