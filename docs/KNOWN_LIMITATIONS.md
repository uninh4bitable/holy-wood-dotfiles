# Known limitations

- **Platform**: Arch Linux on x86_64. Arch-based distributions with their own repositories
  (Manjaro, EndeavourOS's extras, CachyOS's optimised repos...) are not supported; the installer
  warns on derivatives and refuses anything else.
- **Tested on two machines only**: a laptop with a GTX 1650 Mobile and a desktop with an RTX 4080,
  both NVIDIA with Intel CPUs (README, *Tested hardware*). AMD and Intel graphics, other NVIDIA
  generations and virtual machines are covered by simulated tests only.
- **Not verified end to end on a clean machine yet**: the installer's decisions are tested on 24
  simulated machines and the shell is used daily, but a full `./install.sh` run on a fresh Arch
  install (real or virtual) has not been recorded for 1.0.0. See [Testing](TESTING.md).
- **NVIDIA before Turing** depends on the AUR's community `nvidia-580xx` packages (Maxwell, Pascal,
  Volta); Kepler and older run on nouveau, which is slow and lacks reclocking on most cards.
- **Hybrid graphics**: offloading with `prime-run` only. Running the whole session on the discrete
  GPU (`AQ_DRM_DEVICES`) is left to `local.lua`.
- **Microcode** with dracut, unified kernel images or a bootloader `initrd` line is not set up
  automatically (mkinitcpio's `microcode` hook is).
- **Display managers**: SDDM is set up with its default theme. GDM, LightDM and others show the
  session too, but are not tested.
- **Qt theming** is opt-in (`HolyWood.qtTheme()`), and Qt apps read the palette only when they
  start. GTK apps other than Thunar also pick up a new palette at their next start.
- **kitty, cava, fastfetch** keep the Crimson palette by design; kitty can follow the wallpaper
  (`docs/THEMING.md`).
- **No wallpapers or cursor theme ship** (licensing). The showcase video in `docs/media/` shows
  the author's wallpapers, which are not part of the project.
- **Upstream names stay**: the shell keeps Mugen Shell's internal names (`mugen-shell.service`,
  `~/.config/mugen-shell`, `quickshell -c mugen-shell`, PAM `mugen-lock`). Holy Wood therefore
  replaces upstream's `mugen-shell` package instead of installing beside it.
- **Builds from source** take a while on the first install (Rust for `mugen-display` and paru, Go
  for `mugen-ai`, C++ for `mugen-audio`, plus the AUR packages).
- **The AI panel (Yura)** comes from upstream `mugen-ai` and needs a provider you configure in its
  settings; Holy Wood ships no account or key.
- **Other Hyprland setups**: `~/.config/hypr/hyprtoolkit.conf` is shared by every hyprtoolkit app;
  Holy Wood writes it only while it is absent or was written by the shell.
