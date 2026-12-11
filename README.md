# Holy Wood's Dotfiles: Mugen Shell

A complete Hyprland desktop for Arch Linux, built on
[Mugen Shell](https://github.com/tmy7533018/mugen-shell) by tmy7533018: a Quickshell (QML) bar
and panels, a Lua Hyprland configuration, a native Night Light and colour engine written in
Rust, and colours taken from your wallpaper. One installer sets it up on a fresh Arch system,
picks the right graphics driver for your hardware, and adds a **Holy Wood** session to your
login screen. Your existing Hyprland setup, if you have one, keeps working beside it.

> **Status:** 1.0.0, first public release. So far Holy Wood has only been tested on two machines
> (see [Tested hardware](#tested-hardware)); the installer's decisions are also tested on 24
> simulated machines, and a complete
> install on a clean machine has not been verified yet. [Testing](docs/TESTING.md) lists what is
> verified and what is not.

## Showcase

[![Holy Wood: the Night Light panel over Thunar, both coloured by the wallpaper](docs/media/holy-wood-showcase.jpg)](docs/media/holy-wood-showcase.mp4)

A 1:50 tour recorded with the shell's own screen recorder (1920×1080, 60 fps, system audio).
Click the image to open the video ([MP4, 33 MB](docs/media/holy-wood-showcase.mp4)).

| Time | What you see |
| --- | --- |
| 0:00 | The built-in screen recorder starts; `SUPER+M` opens the music player |
| 0:06 | Tray menus that open on hover |
| 0:12 | Legcord and Thunar wearing the wallpaper's colours |
| 0:20 | Night Light and colour profiles |
| 0:30 | Power profiles in the bar |
| 0:48 | Timer, screenshot menu and volume display |
| 1:12 | A new wallpaper recolours the whole desktop, Thunar's folder icons included |
| 1:20 | App launcher |
| 1:26 | A red wallpaper switches to the **Crimson** palette |
| 1:30 | Heroic Games Launcher, then the launcher and a tray menu in Crimson |

Music: "AU79" by ilyhiryu. The music and wallpapers in the video belong to their authors and are
not part of this project or its licence.

## Features

- **Mugen Shell, extended**: a translucent bar with workspaces, media, tray, clock and quick
  panels for Wi-Fi, Bluetooth, volume, brightness, notifications, clipboard history, calendar,
  weather, timer, screenshots and a power menu. An app launcher (`SUPER+R`) and a settings app
  (`SUPER+,`) for the look, bar layout, idle, wallpaper and more, without editing files.
- **Colours from your wallpaper**: pick a wallpaper (`SUPER+W`, images or videos) and the shell,
  Hyprland's borders, GTK 3/4 apps, Thunar, its folder icons, the screen-share picker and Legcord
  follow it at once. Red wallpapers switch to the **Crimson** palette, the desktop's signature.
- **Night Light and colour profiles** (`mugen-display`, Rust): scheduled warmth with smooth
  fades, and Natural, Adaptive, Vivid, Cinema, Gaming and Custom profiles, applied in the display
  hardware where possible. It survives shell restarts, suspend, timezone changes and hotplug.
- **Power profiles** panel (performance, balanced, power saver) with an animated "symbiote"
  selector, and battery status on laptops.
- **Screen recorder**: hardware-encoded recording with system audio and microphone, pause and
  resume, crash recovery, and a gallery of your recordings.
- **Game Mode** (`SUPER+G`): turns off animations, blur and shadows in one keystroke; GameMode
  (`gamemoderun`) is set up for games.
- **Lock screen and idle**: hypridle locks, dims and suspends on your schedule (Settings → Idle).
- **Applications**: Zen Browser, Legcord (Discord, as a `SUPER+D` scratchpad), Heroic Games
  Launcher, kitty, Thunar, zsh with Oh My Zsh and the Mugen prompt.

## Requirements

- Arch Linux, x86_64, installed and booting, with a user that can use `sudo`.
- A GPU with a Wayland-capable driver: Intel (Sandy Bridge or newer), AMD, NVIDIA (Maxwell or
  newer; older NVIDIA cards run on nouveau), or a virtual machine with 3D acceleration.
- About 6 GiB free on `/` and 4 GiB in your home for builds; an internet connection.

## Install

```bash
sudo pacman -S --needed git base-devel
git clone --depth 1 https://github.com/uninh4bitable/holy-wood-dotfiles.git ~/HolyWood
cd ~/HolyWood
./install.sh
```

Run it as your normal user. It explains each step that needs root before asking for your
password, and asks only a few questions:

1. **Full or custom installation.** Full installs the complete desktop; custom lets you leave out
   the apps, the terminal setup, the file manager or the gaming pieces.
2. **Graphics drivers.** It shows what it detected and what it will install; you confirm.
3. **SDDM** as the login screen (if you already use another display manager, it stays).
4. **Keyboard layout** for Hyprland (taken from your system when set).
5. **Existing configuration files**, only if you have some: keep them, integrate (your kitty and
   zsh files load Holy Wood's settings), or replace them (yours are backed up).

To see everything it would do without changing anything: `./install.sh --dry-run`.
Unattended: `./install.sh --yes` takes the recommended choices but never answers "yes" to
anything that could replace or remove something of yours (see `./install.sh --help`).
Other options: `--no-drivers`, `--no-sddm`, `--custom`, `--with`/`--without <groups>`,
`--configs keep|integrate|replace`, `--resume`. Details: [Installation](docs/INSTALLATION.md).

## Hardware support

The installer reads your hardware from the kernel (no extra tools) and plans drivers for it:

| Hardware | What Holy Wood installs |
| --- | --- |
| Intel graphics | Mesa, Vulkan, the right VA-API driver for its generation, firmware |
| AMD graphics | Mesa, RADV Vulkan, firmware (cards on the legacy `radeon` driver get a warning) |
| NVIDIA Turing (RTX 20 / GTX 16) and newer | `nvidia-open` for `linux`/`linux-lts`, or `nvidia-open-dkms` plus headers for every other kernel |
| NVIDIA Maxwell, Pascal, Volta | the 580xx legacy branch from the AUR (DKMS), with a warning |
| NVIDIA Kepler and older | nouveau (no proprietary driver for these cards supports Hyprland), with a warning |
| Hybrid laptops | drivers for both GPUs, `prime-run` for offloading apps to the discrete GPU |
| Virtual machines | guest tools for QEMU/KVM, VirtualBox or VMware |
| CPU | `intel-ucode` or `amd-ucode` |

Every installed kernel is checked, not only the running one: kernels without headers or built
outside pacman are reported. A working NVIDIA driver (from any package) is never replaced.
Nothing touches your bootloader, kernel parameters or Secure Boot; rebuilding the initramfs
for microcode is offered, never forced. See [Hardware](docs/HARDWARE.md).

### Tested hardware

For now the dotfiles have only been tested on these two machines:

| Machine | CPU | GPU | RAM | Display |
| --- | --- | --- | --- | --- |
| Laptop | Intel Core i5, 12th generation | NVIDIA GeForce GTX 1650 Mobile | 24 GB DDR4 | 1920×1080 @ 144 Hz |
| Desktop | Intel Core i7-12700K | NVIDIA GeForce RTX 4080 | 32 GB DDR5 | 2560×1440 @ 240 Hz |

Both are NVIDIA machines. Holy Wood may well run better on an all-AMD PC (AMD CPU and Radeon
GPU), since Hyprland and Wayland usually work more smoothly with the open-source Mesa drivers,
but that has not been tested yet.

Everything else in the table above is covered only by the installer's simulated tests. If you run
Holy Wood on other hardware, a report (working or not) helps: see [Contributing](CONTRIBUTING.md).

## Starting Holy Wood

- **From SDDM** (or any display manager that lists Wayland sessions): pick **Holy Wood**.
- **From a text console**: log in and type `holy-wood`.

`holy-wood --check` tells you whether the session can start and why not. Holy Wood runs Hyprland
with its own configuration (`/usr/share/holy-wood/hypr`), so `~/.config/hypr` and other sessions
are not used or changed.

## Software

Installed by the full profile (official repositories first, then the AUR after checking each
package's maintainer and status):

- **Desktop**: Hyprland, Quickshell, hypridle, hyprpolkitagent, xdg-desktop-portal-hyprland/-gtk,
  PipeWire and WirePlumber, NetworkManager, BlueZ, power-profiles-daemon, UPower, matugen, awww
  and mpvpaper (wallpapers), gpu-screen-recorder, cliphist, grim/slurp, cava.
- **Shell components**: `holy-wood` (session, shell, configuration, `mugen-display`), and
  `mugen-ai` and `mugen-audio` built from Mugen Shell's source.
- **Apps**: Zen Browser, Legcord, Heroic Games Launcher, kitty, Thunar (with archive and
  thumbnail plugins), SDDM, zsh with Oh My Zsh, Starship, fastfetch, eza, bat, fzf.
- **Gaming**: GameMode and 32-bit graphics drivers (needs the `[multilib]` repository; the
  installer asks before enabling it).
- **Fonts**: M PLUS 2, JetBrains Mono Nerd, Google Sans Code Nerd, Noto (with CJK and emoji).
- **AUR helper**: paru, built from the AUR if you have no helper.

## Configuration

Most things are in **Settings** (`SUPER+,`): appearance, bar layout, wallpaper, Night Light,
idle times, recorder; it also lists every keyboard shortcut. Settings are stored in `~/.config/mugen-shell/` and need no
root. For what Settings does not cover, Holy Wood reads your own files from
`~/.config/holy-wood/hypr/`:

| File | For |
| --- | --- |
| `configs/user-overrides.lua` | any Hyprland setting, window rules, autostart, cursor theme |
| `configs/keybind-overrides.lua` | change or add keybindings, change the default apps |
| `configs/local.lua` | this machine: monitors, keyboard layout, GPU variables (generated once) |

These files are yours: updates never overwrite them. Main keys:

| Keys | Action | Keys | Action |
| --- | --- | --- | --- |
| `SUPER+RETURN` | terminal | `SUPER+R` | app launcher |
| `SUPER+B` | browser | `SUPER+W` | wallpaper |
| `SUPER+N` | files | `SUPER+V` | clipboard history |
| `SUPER+D` | Legcord | `SUPER+S` | screenshots |
| `SUPER+G` | Game Mode | `SUPER+P` | power menu |
| `SUPER+BACKSPACE` | close window | `SUPER+,` | settings |
| `SUPER+F` | fullscreen | `SUPER+/` | all shortcuts |

More: [Configuration and theming](docs/THEMING.md).

## Updating

```bash
cd ~/HolyWood
./update.sh
```

It pulls the new version, runs any migrations, rebuilds what changed and keeps your settings
and every file you edited. `./update.sh --rollback` returns to the previous build. System
packages are updated as usual with `sudo pacman -Syu` and `paru -Sua`.
See [Updating, recovery and uninstalling](docs/MAINTENANCE.md).

## Troubleshooting

Run `./doctor.sh`: a read-only check of packages, session, configuration, services and drivers
that says what to do for each problem. The session log is
`~/.local/state/holy-wood/session.log`; the shell's is `journalctl --user -u mugen-shell`.
Common problems and fixes: [Troubleshooting](docs/TROUBLESHOOTING.md).

## Recovery and uninstalling

- Every file the installer replaces is backed up first: `installer/rollback.sh --list`, then
  `installer/rollback.sh --restore <id> --apply`.
- A stuck colour cast: `mugen-display reset`. A broken session: pick another session at the
  login screen, or log in on a console; Holy Wood never changes the other sessions.
- `./uninstall.sh` removes Holy Wood's packages and user units and keeps your files;
  `./uninstall.sh --purge` also removes the files it created that you did not edit (your
  `~/.config/holy-wood` is archived first). Packages other software may need, and system
  services, are only removed or disabled when you confirm each list.

## Limitations

- Arch Linux on x86_64 only; other distributions, including Arch-based ones with their own
  repositories, are not supported.
- NVIDIA cards older than Turing depend on community-maintained AUR packages (Maxwell–Volta) or
  run on nouveau with limited performance (Kepler and older).
- Hybrid graphics are set up for offloading (`prime-run`); switching the whole session to the
  discrete GPU is left to you.
- No wallpapers or cursor theme are included (licensing); add your own.
- More in [Known limitations](docs/KNOWN_LIMITATIONS.md).

## Documentation

[Installation](docs/INSTALLATION.md) · [Hardware](docs/HARDWARE.md) ·
[Configuration and theming](docs/THEMING.md) · [Maintenance](docs/MAINTENANCE.md) ·
[Troubleshooting](docs/TROUBLESHOOTING.md) · [Architecture](docs/ARCHITECTURE.md) ·
[Features](docs/FEATURES.md) · [Testing](docs/TESTING.md) · [Changes to Mugen Shell](docs/UPSTREAM.md) ·
[Design system](docs/DESIGN_SYSTEM.md) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) ·
[Leer en español](README.es.md)

## Credits and license

- [Mugen Shell](https://github.com/tmy7533018/mugen-shell) by **tmy7533018** (MIT): the shell,
  its design and its packaging are the foundation of this project.
- [Hyprland](https://hyprland.org) and [Quickshell](https://quickshell.org), which make it run.
- [HyDE](https://github.com/HyDE-Project/HyDE), whose installer inspired the shape of this one
  (no HyDE code is included).
- Metropolis font by Chris Simpson (OFL-1.1); CAVA Orion shaders by rezky_nightky (MIT).

Holy Wood is released under the [MIT License](LICENSE). Third-party components keep their own
licenses: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
