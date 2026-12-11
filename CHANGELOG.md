# Changelog

All notable changes to this project. Versions follow [Semantic Versioning](https://semver.org/).

## Unreleased

- Showcase video in the README (`docs/media/`), recorded with the shell's screen recorder.
- README: the two machines Holy Wood has been tested on so far, and a note that an all-AMD PC may
  run it better (untested).
- CI: the clean-container install job can open user sessions after the installer adds the
  gamemode group.

## 1.0.0 — 2026-12-11

First public release.

- The Holy Wood desktop: Mugen Shell (upstream commit `ae5ca0b`) with Night Light and colour
  profiles (`mugen-display`, Rust), power profiles, screen recorder, Game Mode, app theme export,
  the Crimson palette and the reworked tray menus.
- `holy-wood` package: the shell, a read-only Hyprland Lua base with a separate user layer in
  `~/.config/holy-wood`, the `Holy Wood` session for display managers and the `holy-wood` command
  for consoles (`start-hyprland`), user units and `mugen-display`.
- Installer: hardware detection (CPU, GPUs, NVIDIA architecture, hybrids, VMs, every installed
  kernel and its headers), driver plans, official packages then AUR packages with a provenance
  check, upstream `mugen-ai`/`mugen-audio` built from source, existing configurations kept,
  integrated or replaced with backups, `--dry-run`, `--yes`, `--resume`.
- `update.sh` with migrations and `--rollback`, `uninstall.sh` (keeps shared packages and your
  files), `doctor.sh`.
- Wallpaper-driven colours for the shell, Hyprland, GTK 3/4, Thunar, the screen-share picker and
  Legcord; opt-in for Qt 5/6.
- Tests: 24 simulated machines, the deploy engine, simulated installer runs (dry run, full,
  idempotency, resume, config policies, refusals, update, rollback, uninstall).
