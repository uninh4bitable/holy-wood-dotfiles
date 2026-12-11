# Contributing

Bug reports, fixes and hardware reports are welcome.

## Reporting a problem

Include the output of `./doctor.sh`, the summary at the end of the installer, and the relevant log
lines (`~/.local/state/holy-wood/logs/`, `~/.local/state/holy-wood/session.log`,
`journalctl --user -u mugen-shell`). **Read them before posting**: logs can contain your user name,
host name, monitor names or file paths. `./install.sh --hw-report` prints the hardware summary
the installer used; it contains no serial numbers or addresses.

## Changing code

- Keep the visual language: `docs/DESIGN_SYSTEM.md` (tokens in `shell/lib/Colors.qml`, motion in
  `shell/lib/Motion.qml`), and honour `Motion.reduced` and Game Mode.
- The UI is QML. New backends, clients or daemons are Rust (`native/`). The installer and session
  glue are Bash: `set -euo pipefail`, quote everything, 2-space indent, comments that say *why*.
- A change to a file in `shell/` that upstream Mugen Shell also has belongs in `docs/UPSTREAM.md`;
  a fix that is not specific to Holy Wood is better sent upstream too.
- A new package goes in `packages/packages.tsv` (and the PKGBUILD's `depends` if the shell needs
  it); a new user file in `manifest.tsv`; a new hardware case in `tests/hw/<name>.spec`.
- A `.frag` change needs `tools/shaders.sh`.

## Before opening a pull request

```bash
tools/validate.sh       # lint, parse checks, privacy scan, qmllint, shaders, Hyprland, Rust
tests/run.sh            # hardware fixtures, deploy engine, simulated installer runs
```

CI runs both, builds the package and runs the installer in a clean Arch container.

Never commit personal data: no real names beyond your public handle, e-mail addresses, host names,
absolute home paths, hardware serials, tokens or logs. `tools/validate.sh` scans for these;
`HOLY_WOOD_DENYLIST=<file>` adds your own private terms to the scan without committing them.

By contributing you agree that your contribution is released under the MIT License.
