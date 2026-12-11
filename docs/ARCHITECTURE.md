# Architecture

## Repository

| Path | What it is | Installed to |
| --- | --- | --- |
| `shell/` | Mugen Shell's QML tree with Holy Wood's changes (`docs/UPSTREAM.md`) | `/usr/share/holy-wood/shell` (package) |
| `system/hypr/` | read-only Hyprland Lua base: `hyprland.lua`, `configs/{mugen-shell,windowrules,keybinds}.lua`, `hypridle.conf`; `user/` holds the templates of the user layer | `/usr/share/holy-wood/hypr` |
| `system/bin/` | `holy-wood` (session launcher), `holy-wood-sync` (prepares the user layer) | `/usr/bin` |
| `system/lib/` | `hw.sh` (detection), `drivers.sh` (driver plan), `gen-local-lua`, `hypridle-launch` | `/usr/lib/holy-wood` |
| `system/matugen/` | matugen configuration template, templates, pre-rendered Crimson Qt palette | `/usr/share/holy-wood/matugen` |
| `system/systemd/user/` | `mugen-shell.service`, `mugen-shell-session.target`, `mugen-display.service`, hypridle drop-in | `/usr/lib/systemd/user` |
| `system/wayland-sessions/` | `holy-wood.desktop` | `/usr/share/wayland-sessions` |
| `system/{gtk,pam,zsh}/` | GTK colour import, the lock screen's PAM service, the Mugen zsh snippet | `/usr/share/holy-wood`, `/etc/pam.d/mugen-lock` |
| `native/` | Rust workspace: `mugen-display` (Night Light and colour engine) | `/usr/bin/mugen-display` |
| `defaults/` | user-file defaults (kitty, cava, fastfetch, Starship, GTK settings, GameMode, zshrc, shell settings) | the package's `defaults/`, and your home via the installer |
| `packaging/arch/PKGBUILD` | the `holy-wood` package, built from the checkout | — |
| `install.sh`, `update.sh`, `uninstall.sh`, `doctor.sh` | entry points | — |
| `installer/` | phases' libraries, the user-file deploy engine, rollback, migrations | — |
| `manifest.tsv`, `packages/packages.tsv` | user files the installer manages; packages per group and source | — |
| `tests/`, `tools/` | test suite (fixtures, mocks), validation | — |

## Runtime layers

1. **System, read-only** (`holy-wood` package): shell, Hyprland base, session, units, binaries.
   Replaced as a whole on update; pacman tracks every file.
2. **Defaults** (`/usr/share/holy-wood/defaults`, `system/hypr/user`): copied to your home only
   when missing.
3. **User layer**, yours: `~/.config/holy-wood/hypr/` (Hyprland overrides, keybindings,
   `local.lua`, Settings-managed `blur.lua` and `hypridle.conf`), `~/.config/mugen-shell/` (shell
   settings, Night Light). Never overwritten.
4. **Generated**: `~/.config/holy-wood/matugen/config.toml` (rendered at every login), wallpaper
   colours (`colors.lua`, `gtk-*/colors.css`, `~/.cache/mugen-shell/colors.json`), the
   `~/.config/quickshell/mugen-shell` link to the shell.
5. **Private and local**: `~/.local/state/holy-wood/` (installer state, logs, backups, hardware
   report), `~/.local/state/mugen-shell/`.

## Session start

```
SDDM / TTY ──> /usr/bin/holy-wood
                 ├─ checks: not root, not nested, XDG_RUNTIME_DIR, start-hyprland, quickshell, user manager
                 ├─ flock $XDG_RUNTIME_DIR/holy-wood.lock (one Holy Wood per user)
                 ├─ holy-wood-sync (user layer, matugen config, quickshell link)
                 ├─ exports XDG_CURRENT_DESKTOP=Hyprland, HOLY_WOOD_SESSION=1, MUGEN_HYPR_DIR, MUGEN_MATUGEN_CONFIG
                 ├─ systemctl --user import-environment; enables mugen-shell/-display/-ai once
                 └─ start-hyprland -- --config /usr/share/holy-wood/hypr/hyprland.lua
                       └─ hyprland.lua: base, rules, keybinds, local.lua, user-overrides.lua, Game Mode
                             └─ on start: imports env, starts mugen-shell-session.target
                                   │    (pulls graphical-session.target)
                                   ├─ mugen-shell.service   (quickshell -c mugen-shell)
                                   ├─ mugen-display.service (Night Light engine)
                                   ├─ hypridle.service      (drop-in: Holy Wood's hypridle.conf, this session only)
                                   └─ wallpaper restore, blur, clipboard watchers, hyprpolkitagent
```

`start-hyprland` is Hyprland's own launcher (crash watchdog). UWSM was not used: Hyprland's
documentation describes it for advanced users, and the shell already manages its user units
through `mugen-shell-session.target` (`HYPRLAND_NO_SD_TARGET=1` pattern of upstream Mugen Shell).
On exit the launcher stops `graphical-session.target` and removes the session variables from the
user manager, so the next session starts clean.

## Isolation from other setups

- Hyprland is started with `--config` on Holy Wood's file, so `~/.config/hypr/hyprland.*` is not
  read and another Hyprland session keeps working.
- hypridle's drop-in runs `/usr/lib/holy-wood/hypridle-launch`, which uses Holy Wood's
  `hypridle.conf` only when `HOLY_WOOD_SESSION=1` and plain `hypridle` otherwise.
- The shell's scripts write Hyprland-related files to `$MUGEN_HYPR_DIR` when it is set.
- `holy-wood-sync` never replaces a `~/.config/quickshell/mugen-shell` that is not a dangling link
  or one of its own: a developer checkout there is used as is.

The `holy-wood` package conflicts with upstream's `mugen-shell` package: both own the same unit
names, PAM file and QML config name, which Holy Wood keeps so the shell's code stays unchanged.

## Installer

`install.sh` runs phases (`installer/lib/common.sh` for output, prompts, dry-run and state;
`packages.sh`, `userconf.sh`, `services.sh`) with markers keyed by version, commit and local edits
for `--resume`. User files go through `installer/deploy.sh`, a three-way engine: for each managed
file it compares the checkout (R), the installed file (L) and the hash recorded when it was last
written (B):

| Status | Meaning | Action |
| --- | --- | --- |
| `IN_SYNC` | L = R | nothing |
| `CREATE` | L absent, never installed | write |
| `UPDATE` | R changed, L untouched since (L = B) | write (backed up) |
| `LIVE_CHANGED` | you edited L, R unchanged | keep yours |
| `CONFLICT` | both changed, or a pre-existing file | keep yours; `--force` replaces it (backed up) |
| `SEED_KEPT` | seed file exists | keep yours, always |
| `UNSAFE` | a symlink on the path leads outside your home | refuse |

Writes are atomic (temp file + rename), backups land in
`~/.local/state/holy-wood/deploy/backups/<date>-<pid>-<op>/` with before/after hashes, and
`installer/rollback.sh` restores them.

## Native code

New backends, clients and daemons are written in Rust (`native/`): `mugen-display` owns the colour
schedule, the maths and `display.json`, talks to Hyprland through `hyprland-ctm-control-v1` and to
the shell over a socket. The installer and session glue stay in Bash (they must run before any Rust
toolchain exists), and the UI stays in QML.
