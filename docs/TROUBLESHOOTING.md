# Troubleshooting

Start with `./doctor.sh` in your checkout: a read-only check that prints `ok`, `info`, `warn` or
`FAIL` for packages, the session, your files, Hyprland, services and drivers, with what to do.
Logs: `~/.local/state/holy-wood/session.log` (session start), `journalctl --user -u mugen-shell`
(the bar), `journalctl --user -u mugen-display` (Night Light), `~/.local/state/holy-wood/logs/`
(installer).

## Installing

| Symptom | Fix |
| --- | --- |
| `pacman is locked` | another package manager is running; wait for it. Remove `/var/lib/pacman/db.lck` only if none is. |
| `[multilib]` packages skipped | enable `[multilib]` in `/etc/pacman.conf` (or answer yes when asked), then `./install.sh --resume` |
| An AUR package fails to build | the log names the package; retry with `./install.sh --resume`. If the AUR package is broken upstream, `--without apps` (or `gaming`) skips its group. |
| "orphaned" AUR package | nobody maintains it; the installer stops instead of building it unattended. Run interactively to decide. |
| `mugen-shell is installed` | upstream's package; run `./install.sh` interactively and allow the replacement (your settings stay). |
| No NVIDIA module for a kernel | that kernel lacks headers (custom kernels) or DKMS failed: `dkms status`, install `<kernel>-headers`, `sudo dkms autoinstall` |

## Session

| Symptom | Fix |
| --- | --- |
| "Holy Wood" is not in the login screen | `ls /usr/share/wayland-sessions/holy-wood.desktop`; reinstall with `./update.sh --no-pull` |
| Back at the login screen right after logging in | `holy-wood --check` on a console, then `session.log`. Common causes: no GPU driver loaded (reboot after installing drivers), an NVIDIA card older than Turing without its legacy driver. |
| `already inside a Wayland session` | `holy-wood` must be started from a text console, not from inside another desktop |
| Black screen in a virtual machine | enable 3D acceleration (virtio-gpu with virgl, VMware SVGA 3D) |
| Keyboard layout is wrong | `kb_layout` in `~/.config/holy-wood/hypr/configs/local.lua`, then `SUPER+SHIFT+R` |
| A monitor has the wrong mode or position | add `hl.monitor({...})` to `local.lua` (see the example in the file); `hyprctl monitors all` lists outputs |
| My change in a Hyprland file has no effect | Holy Wood reads `~/.config/holy-wood/hypr/`, not `~/.config/hypr/`. `./doctor.sh` reports files that fail to load. |
| No bar | `systemctl --user status mugen-shell`; `journalctl --user -u mugen-shell -e` |
| Text looks colour-fringed | every shell entry file pins greyscale antialiasing; if a new one lacks `//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray`, add it |

## Shell features

| Symptom | Fix |
| --- | --- |
| Wi-Fi panel empty | `systemctl status NetworkManager` (another network manager may be active) |
| Power Profiles panel inert | `systemctl status power-profiles-daemon`; TLP or auto-cpufreq conflict with it |
| No video wallpapers or spectrum | `mpvpaper` / `libcava` and `mugen-audio` missing: `./doctor.sh` lists packages |
| Recorder says a dependency is missing | `gpu-screen-recorder` and `ffmpeg`. Recordings go to your Videos folder (`xdg-user-dirs`). |
| Night Light button dim / "offline" | `systemctl --user status mugen-display` |
| "another app holds the colour transform" | only one program can own it (hyprsunset, wlsunset...): quit it, then *Retry* in the panel or `mugen-display retry` |
| Screen stuck with a colour cast | `mugen-display reset` |
| Brightness OSD does not follow the keys | the shell listens to backlight uevents through `udevadm monitor`; without it, it polls every 2 s |
| Legcord keeps old colours | the theme file is read when its window loads: reload Legcord (`Ctrl+R`) |
| Legcord draws glitches | turn off its *Hardware acceleration* and restart it |
| Qt apps ignore the wallpaper colours | opt in: `HolyWood.qtTheme()` in `user-overrides.lua`, install `qt5ct` and `qt6ct`, log in again |
| GTK apps keep old colours | GTK reads colours at start: reopen the app (Thunar updates live) |

## After a shell file change (developers)

| Symptom | Fix |
| --- | --- |
| A shader change has no effect | Qt keeps the first shader loaded from a URL: rebuild with `tools/shaders.sh`, then `systemctl --user restart mugen-shell` |
| `<Name> is not a type` after a hot reload | Qt keeps a file's inline components across reloads: restart the shell |
| A new singleton is "not a function" | Quickshell does not watch `qmldir`: restart the shell |
| `qmllint` warnings | thousands of type warnings are expected (Quickshell's type information is incomplete); only critical/syntax errors fail validation |
