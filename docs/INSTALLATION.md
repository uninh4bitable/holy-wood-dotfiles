# Installation

## Before you start

- An installed, booting Arch Linux (x86_64) with network access, and a user in the `wheel`
  group (or otherwise allowed to use `sudo`). A minimal install from the ISO is enough.
- Run the installer from a text console or from any existing desktop; it never restarts or
  replaces the session you are in.

```bash
sudo pacman -S --needed git base-devel
git clone --depth 1 https://github.com/uninh4bitable/holy-wood-dotfiles.git ~/HolyWood
cd ~/HolyWood
./install.sh
```

Keep the `~/HolyWood` checkout: `update.sh`, `uninstall.sh`, `doctor.sh` and the backups' rollback
live there.

## What the installer does

It runs eleven phases and prints each command before running it. Commands that need root show
`root` and the reason first.

| Phase | What happens |
| --- | --- |
| 1 preflight | Arch Linux, x86_64, bash 5, not root, pacman not locked, disk space, network to archlinux.org and the AUR, sudo |
| 2 hardware | CPU and GPU vendors, GPU generation, hybrid/multi-GPU, virtual machine, laptop or desktop, every installed kernel and its headers, loaded NVIDIA driver |
| 3 choices | the questions below; nothing is changed before you confirm |
| 4 official packages | one `pacman -Syu --needed` transaction (a full upgrade: Arch does not support partial upgrades) |
| 5 AUR packages | each package is looked up on aur.archlinux.org first (exists, has a maintainer, flagged out of date or not); paru is built from the AUR if you have no AUR helper |
| 6 upstream | `mugen-ai` and `mugen-audio` are built from Mugen Shell's source at the pinned commit |
| 7 holy-wood | the `holy-wood` package is built from your checkout with `makepkg` and installed with `pacman -U` |
| 8 drivers | checks that the NVIDIA module exists for every kernel (DKMS builds), offers the initramfs rebuild for microcode |
| 9 user configuration | your files in `~/.config` (see below), `local.lua` from your hardware, Oh My Zsh, login shell |
| 10 services | NetworkManager, Bluetooth (if there is an adapter), SDDM for the next boot |
| 11 verification | `./doctor.sh` |

The summary at the end lists what was done, skipped, left pending (with the command to finish
it) or failed. The full log is in `~/.local/state/holy-wood/logs/`.

## The questions

1. **Full or custom.** The full profile installs every group below; custom asks per group.

   | Group | Contents |
   | --- | --- |
   | core (always) | Hyprland, Quickshell, the shell and its services, fonts, audio, network, portals |
   | terminal | kitty, zsh, Oh My Zsh, Starship, fastfetch, eza, bat, fzf, ugrep, zsh plugins |
   | files | Thunar with archive, thumbnail and trash support |
   | apps | Zen Browser, Legcord, Heroic Games Launcher |
   | gaming | GameMode, 32-bit graphics libraries |
   | input-method | fcitx5 (custom only) |

2. **Drivers**: the plan for your machine, see [Hardware](HARDWARE.md). Declining installs no
   driver (same as `--no-drivers`).
3. **SDDM**: installed and enabled for the next boot. If another display manager is enabled, the
   installer says so and keeps it unless you explicitly agree to switch; the Holy Wood session
   appears in GDM, LightDM and others too.
4. **Keyboard layout**: an xkb layout name (`us`, `es`, `de`, `latam`...), written to
   `~/.config/holy-wood/hypr/configs/local.lua`.
5. **Existing configuration** (only when files differ from Holy Wood's):
   - *keep*: your files stay untouched; Holy Wood's missing files are added.
   - *integrate*: like keep, and your `kitty.conf` gets `include holy-wood.conf` as its first
     line (your settings below it still win) and your `.zshrc` sources the Mugen zsh setup.
   - *replace*: Holy Wood's versions replace yours. Each replaced file is backed up first.

## Options

```
./install.sh --dry-run          show the plan and every command; change nothing
./install.sh --yes              unattended, recommended choices
./install.sh --no-drivers       leave graphics drivers and microcode alone
./install.sh --no-sddm          no display manager; start Holy Wood with `holy-wood` on a TTY
./install.sh --custom           choose the groups
./install.sh --with gaming --without apps
./install.sh --configs keep|integrate|replace
./install.sh --kb-layout es
./install.sh --resume           continue after a failure, skipping finished phases
./install.sh --hw-report        print what was detected and the driver plan
```

`--yes` never says yes to: enabling `[multilib]`, switching another display manager to SDDM,
enabling NetworkManager while another network manager is active, replacing upstream's
`mugen-shell` package, building an orphaned AUR package, or rebuilding the initramfs. Those are
listed as pending in the summary with the command to do them yourself.

## Safety rules the installer follows

- No `curl | sh`: paru and Oh My Zsh are cloned from their repositories; every package comes from
  pacman, the AUR (after the check above) or this checkout.
- `makepkg` and paru run as you, never as root. Package signature checking is never changed.
- Files are written atomically and backed up before being replaced; nothing is written outside
  your home except by pacman, `systemctl enable`, `chsh`, `gpasswd` and (with your consent)
  `/etc/pacman.conf` (backed up) and `mkinitcpio -P`.
- The bootloader, kernel parameters, Secure Boot and module options are never changed.
- Hardware details stay on your machine (`~/.local/state/holy-wood/hardware.env`).

## Recorded state

`~/.local/state/holy-wood/` holds the choices (`choices.env`, reused by `update.sh`), the packages
and services the installer added (`packages.added`, `services.added`, used by `uninstall.sh`),
phase markers for `--resume`, logs, and the backups under `deploy/backups/`.

## After installing

Reboot if drivers or microcode were installed, then pick **Holy Wood** in the login screen or type
`holy-wood` on a console. At the first start `holy-wood-sync` creates your layer in
`~/.config/holy-wood`, links the shell, and enables the shell's user services.

Next: [Configuration and theming](THEMING.md).
