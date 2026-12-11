# Third-party notices

Holy Wood is distributed under the MIT License (`LICENSE`). It contains or builds on the
following works, each under its own license.

## Mugen Shell (MIT)

<https://github.com/tmy7533018/mugen-shell>, © 2026 tmy7533018. Holy Wood is built on it:

- `shell/` is upstream's `shell/` directory at the commit pinned in `upstream.env`, with the
  changes listed in `docs/UPSTREAM.md` (its icons, branding images and shaders included).
- `system/` started from upstream's `system/` directory: the Hyprland Lua configuration,
  `hypridle.conf`, the PAM service, GTK files, the zsh snippet, the matugen templates and the
  systemd units. `system/bin/holy-wood` and `system/bin/holy-wood-sync` are derived from
  upstream's `mugen-shell-session` and `mugen-shell-sync`.
- `packaging/arch/PKGBUILD` follows upstream's PKGBUILD.
- `defaults/starship.toml` is upstream's prompt configuration.
- The installer builds upstream's `mugen-ai` and `mugen-audio` packages from upstream's source at
  the pinned commit; they are not redistributed here.

Upstream's license text: `LICENSES/mugen-shell-MIT.txt`.

## Metropolis font (SIL Open Font License 1.1)

`shell/assets/fonts/metropolis/Metropolis-Bold.otf`, by Chris Simpson. The license text is next
to the font (`SIL Open Font License.txt`) and is installed to
`/usr/share/licenses/holy-wood/OFL-Metropolis.txt`.

## CAVA "Orion" shaders (MIT)

`defaults/cava/shaders/orion_*.frag`, © 2026 rezky_nightky. Each file keeps its SPDX header.

## Colour-profile preview photo (public domain)

`shell/assets/textures/profile-preview.jpg` is cropped, graded and resized from "Sunset at Fort
Ord National Monument" by the Bureau of Land Management California (Flickr 52978516212), a work
of the U.S. federal government in the public domain:
<https://commons.wikimedia.org/wiki/File:Sunset_at_Fort_Ord_National_Monument_(52978516212).jpg>

## Inspiration only: HyDE (GPL-3.0)

The installer's overall shape (phases, hardware detection before driver choice, backups before
replacing configurations) was informed by reading [HyDE](https://github.com/HyDE-Project/HyDE).
No HyDE code, configuration or asset is included; everything here was written independently.

## Packages installed, not redistributed

Hyprland, Quickshell, Qt, GTK, PipeWire, the fonts (M PLUS 2, JetBrains Mono Nerd, Google Sans
Code Nerd, Noto), the applications (Zen Browser, Legcord, Heroic Games Launcher, kitty, Thunar,
SDDM) and the drivers come from the Arch Linux repositories or the AUR under their own licenses.
`paru` and Oh My Zsh are fetched from their own repositories.

## Not included

- **Wallpapers**: none are shipped (no redistribution license). Put your own in
  `~/.local/share/mugen-shell/wallpapers/`; the shell builds its palette from them.
- **Cursor theme**: none is shipped or chosen. Set one with `HolyWood.cursor()` in
  `~/.config/holy-wood/hypr/configs/user-overrides.lua`.

## Showcase video

`docs/media/holy-wood-showcase.mp4` and its poster `docs/media/holy-wood-showcase.jpg` are a
recording of the author's desktop. The wallpapers and the music heard in it ("AU79" by ilyhiryu)
belong to their respective authors, appear for demonstration only, and are **not** covered by this
project's MIT licence.
