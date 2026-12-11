# Updating, recovery and uninstalling

## Updating

```bash
cd ~/HolyWood
./update.sh             # fetch, fast-forward, migrate, rebuild what changed
./update.sh --dry-run   # show the incoming commits and the plan
./update.sh --no-pull   # reinstall from the checkout as it is (after your own git checkout)
```

`update.sh` refuses to run over local edits in the checkout or a diverged branch, so it never
merges anything by itself. It then runs the new migrations (`installer/migrations/NNN-*.sh`, once
each) and the installer with the choices of your first install (`--reuse-choices`).

What an update keeps:

- `~/.config/holy-wood/` (your Hyprland layer) and `~/.config/mugen-shell/` (shell settings).
- Every configuration file you edited: the deploy engine remembers the version it installed, so
  it updates a file only while you have not changed it. A file both you and the update changed is
  reported and kept as yours (`installer/deploy.sh --diff` shows the difference).

System packages are not upgraded by `update.sh` beyond what a new dependency needs; keep using
`sudo pacman -Syu` and `paru -Sua`. After a kernel or NVIDIA update, `./doctor.sh` confirms that the
module exists for each kernel.

## Rolling back

```bash
./update.sh --rollback                     # previous holy-wood build + files the last update replaced
installer/rollback.sh --list               # every backup, newest last
installer/rollback.sh --show last
installer/rollback.sh --restore <id> --apply
```

A restore checks every file first: if you changed one after the backup, it restores nothing
until you add `--force` (or limit it with `--only <path>`). A restore is itself backed up, so it can be undone the same way.

To return to an older release completely: `git -C ~/HolyWood checkout v1.0.0`, then
`./update.sh --no-pull`.

## Recovery

| Situation | Way out |
| --- | --- |
| The Holy Wood session does not start | pick another session in the login screen, or log in on a console (`Ctrl+Alt+F3`) and run `holy-wood --check`, then read `~/.local/state/holy-wood/session.log` |
| The bar is gone | `systemctl --user restart mugen-shell`; `journalctl --user -u mugen-shell -e` |
| A colour cast stays on the screen | `mugen-display reset` (works without the shell); stopping `mugen-display.service` also clears it |
| A broken user file | `./doctor.sh` names the file and line; the session skips it until it is fixed |
| A file the installer replaced | `installer/rollback.sh --list`, then `--restore <id> --apply` |
| The installer stopped half-way | fix the reported problem, then `./install.sh --resume` |
| NVIDIA module missing after a kernel update | `dkms status`; install the kernel's headers (`sudo pacman -S <kernel>-headers`), then `sudo dkms autoinstall` |

Your other desktop sessions are never modified, so they remain a way back in.

## Uninstalling

```bash
./uninstall.sh              # remove holy-wood, mugen-ai, mugen-audio and the shell's user units
./uninstall.sh --purge      # also remove the unedited files Holy Wood created, and its caches
./uninstall.sh --dry-run
```

- Kept always: `~/.config/hypr`, `~/.config/mugen-shell`, every file you edited, and your other
  sessions. `--purge` archives `~/.config/holy-wood` to `~/.local/state/holy-wood/` before removing it.
- Packages the installer added (`~/.local/state/holy-wood/packages.added`) are listed and removed
  only if you confirm; pacman's `--unneeded` keeps any that another package needs. With `--yes`
  they are kept.
- Services the installer enabled (`services.added`: NetworkManager, Bluetooth, SDDM) are disabled
  only if you confirm each one.
- Lines added by the *integrate* option (kitty include, zsh source) are removed.

## For maintainers

### Following upstream Mugen Shell

`upstream.env` pins the upstream commit. To move it: diff the new upstream `shell/` against the
pinned one, apply it to `shell/` keeping the changes listed in `docs/UPSTREAM.md`, update the pin,
run `tools/validate.sh` and `tests/run.sh`, and test a session.

### Releasing

1. Bump `VERSION` and `pkgver` in `packaging/arch/PKGBUILD` (they must match; validate checks it).
2. Add the release to `CHANGELOG.md`; add a migration if user files move.
3. `tools/validate.sh && tests/run.sh`, then a local `makepkg` in `packaging/arch`.
4. Tag `vX.Y.Z` and push the tag.

### Migrations

`installer/migrations/NNN-short-name.sh`, run by `update.sh` once each, in order, as the user,
before the reinstall. They must be idempotent, touch only Holy Wood's own files, and back up
anything they rewrite.
