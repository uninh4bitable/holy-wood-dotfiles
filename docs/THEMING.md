# Configuration and theming

## Where settings live

| What | Where | Who writes it |
| --- | --- | --- |
| Shell settings (look, bar layout, idle, recorder, keybindings...) | `~/.config/mugen-shell/settings.json` | the Settings app (`SUPER+,`) |
| Night Light and colour profiles | `~/.config/mugen-shell/display.json` | the Night Light panel, `mugen-display` |
| Your Hyprland settings | `~/.config/holy-wood/hypr/configs/user-overrides.lua` | you |
| Your keybindings and default apps | `~/.config/holy-wood/hypr/configs/keybind-overrides.lua` | you (Settings → Keyboard shortcuts lists every binding and opens this folder) |
| This machine (monitors, keyboard, GPU variables) | `~/.config/holy-wood/hypr/configs/local.lua` | generated once from your hardware, then yours |
| Blur, idle and lock timings | `~/.config/holy-wood/hypr/configs/blur.lua`, `hypridle.conf` | the Settings app |
| Wallpaper colours | `~/.config/holy-wood/hypr/colors.lua`, `~/.cache/mugen-shell/colors.json`, `~/.config/gtk-*/colors.css` | matugen, on every wallpaper change |
| The base configuration | `/usr/share/holy-wood/` | the `holy-wood` package (read-only, replaced on update) |

Everything is per user and needs no root. Holy Wood's Hyprland reads only
`/usr/share/holy-wood/hypr/hyprland.lua` and the files above, never `~/.config/hypr/hyprland.*`,
so another Hyprland setup on the same account keeps its own configuration.

Load order: base settings → window rules → keybindings (with your `keybind-overrides.lua`) →
`local.lua` → `user-overrides.lua` → Game Mode. A file with an error is skipped with a
notification instead of breaking the session; `./doctor.sh` shows the line.

## User overrides

```lua
-- ~/.config/holy-wood/hypr/configs/user-overrides.lua
HolyWood.cursor("Adwaita", 24)                -- a cursor theme, if installed
HolyWood.qtTheme()                            -- Qt apps follow the wallpaper (see below)
HOLY_WOOD_AUTOSTART.legcord = false           -- do not start Legcord with the session
hl.config({ general = { gaps_out = 12 } })    -- any Hyprland setting
hl.monitor({ output = "DP-1", mode = "2560x1440@144", position = "0x0", scale = 1 })
```

```lua
-- ~/.config/holy-wood/hypr/configs/keybind-overrides.lua
return {
    apps = { browser = "firefox", terminal = "kitty", fileManager = "thunar" },
    keys = { ["panel.launcher"] = "SUPER + K" },
}
```

`SUPER+/` lists every shortcut with its id. Reload Hyprland with `SUPER+SHIFT+R`.

## Dynamic theming

Choosing a wallpaper (`SUPER+W`) runs `matugen` once with your rendered configuration
(`~/.config/holy-wood/matugen/config.toml`) and publishes every target together. Predominantly red
wallpapers switch the shell to the **Crimson** token set; Settings → Appearance options (glass
opacity, light mode, bar surface) apply on top of any palette.

| Target | Follows the wallpaper | When it changes |
| --- | --- | --- |
| Bar, panels, launcher, lock screen, OSDs, symbiote | yes | immediately |
| Hyprland borders and shadows | yes (`colors.lua`) | immediately (`hyprctl reload`) |
| Thunar and folder icons | yes (scoped GTK theme, recoloured icons) | immediately |
| GTK 3 / GTK 4 apps (menus, tooltips, accent) | yes (`gtk-*/colors.css`) | when the app starts |
| Screen-share picker | yes (`~/.config/hypr/hyprtoolkit.conf`) | each time it opens |
| Legcord | yes (Quick CSS block) | immediately |
| Qt 5 / Qt 6 apps | opt-in: `HolyWood.qtTheme()` plus the `qt5ct` and `qt6ct` packages | when the app starts (log in again after enabling) |
| kitty | static Crimson by default; uncomment `globinclude colors.conf` in `kitty.conf` to follow | immediately (SIGUSR1) |
| cava, fastfetch, Starship | static Crimson (part of the look) | — |
| SDDM | SDDM's default theme | — |
| Night Light and colour profiles | independent of the palette; survive wallpaper changes | — |

Qt theming is opt-in because `QT_QPA_PLATFORMTHEME` applies to every Qt program started from the
session, including the shell's Settings window and apps with their own style.

Holy Wood only takes over the GTK and icon theme settings while they still hold Adwaita or the
shell's own names: a theme you picked yourself is left alone, and so is a `hyprtoolkit.conf` you
wrote.

Your own matugen templates go in `~/.config/matugen/user.toml`; the wallpaper scripts run it after
Holy Wood's.

## Wallpapers, cursor, fonts

- No wallpapers ship with Holy Wood. Put images or videos in
  `~/.local/share/mugen-shell/wallpapers/` and pick them with `SUPER+W`.
- No cursor theme is set: call `HolyWood.cursor()` with any installed theme.
- Fonts: M PLUS 2 (UI), JetBrains Mono Nerd and Google Sans Code Nerd (terminal, icons), Noto.

## Game Mode

`SUPER+G` toggles it: Hyprland drops animations, blur and shadows, the shell drops its motion, and
the colour shader can pause (Night Light panel → *Pause shader effects in Game Mode*). GameMode
itself (`gamemoderun %command%` in Steam/Heroic) switches the CPU governor; its settings are in
`~/.config/gamemode.ini`.
