# Upstream provenance

`shell/` is the `shell/` directory of
[Mugen Shell](https://github.com/tmy7533018/mugen-shell) (MIT, © 2026 tmy7533018) at commit
`ae5ca0b84ee0be704e93c9ba3ca991a2527ad77f` (2026-11-13), plus the changes listed below.
The pin lives in `upstream.env`. The installer builds upstream's `mugen-ai` and `mugen-audio`
packages from that commit; upstream's `mugen-shell` package is replaced by `holy-wood`, which
installs this tree to `/usr/share/holy-wood/shell`.

To see a local change against upstream:

```bash
git clone https://github.com/tmy7533018/mugen-shell.git /tmp/mugen-upstream
git -C /tmp/mugen-upstream checkout "$(. ./upstream.env; echo $MUGEN_UPSTREAM_COMMIT)"
diff -ru /tmp/mugen-upstream/shell shell
```

## Why upstream files changed

Every modification belongs to one of the features in `FEATURES.md`. Grouped by cause, so a future
upstream merge knows what each hunk is for (paths relative to the shell tree):

- **Game Mode** (`Motion.gameMode`, read from `$XDG_RUNTIME_DIR/mugen-game-mode`). Goal: no shell
  frames, layers or processes while a game runs.
  `lib/Motion.qml` adds the flag and forces `speed: 0` and `reduced`. Infinite animations stop in
  `BlobEffect`, `RippleRings`, `SongInfoDisplay` (title scroll), `MusicPlayerContent` (indeterminate
  glow), `WiFiContent` (refresh spinner), `LockGlowOrb`, `LockMoonPhase`. Glow layers turn off in
  `GlowText` and `GlowSvgIcon`. `CavaManager` stops the cava process, `WallpaperPlayback` pauses a
  video wallpaper. `reduceMotion` also follows Game Mode in `BarPanels` (weather),
  `CalendarFloatingContent` and `lock-shell.qml`.
- **Crimson palette** (`Colors.crimsonWallpaper`, from `wallp/shell-palette` in the cache, written by
  `scripts/wallpaper-palette.py`). Goal: upstream hard-codes blue/purple accents that clash with
  red wallpapers.
  `lib/Colors.qml` keeps the wallpaper seeds as `wallpaper*` and overrides the hex/surface/text
  tokens, and adds `configuredFace` (one source for the window tint, also used by `windows/Bar.qml`,
  `settings-shell.qml`, `yura-settings-shell.qml`). Crimson supplies theme *defaults* only: the glass
  opacity, light mode, a custom bar surface and the module-background palette still
  apply (`Colors.crimsonFaceAlpha`, `_crimsonDark`; `ModuleBackdrop.paletteMesh`, set by
  `windows/Bar.qml` and the preview in `content/settings/ModuleBackgroundSection.qml`). `windows/Bar.qml`
  keeps module backdrops under crimson, and never draws the bar outline (upstream drew it unless a
  custom surface turned it off): the tray menu grows out of the bar's shape without one, so the outline
  vanished whenever the tray opened. `content/settings/BarSurfaceSection.qml` drops the "Border" switch
  that would have done nothing. `ui/MugenSurface.qml` `matte` means "no border by default, no glass
  fade" and no longer paints a fixed-colour face; `content/settings/SettingsFrame.qml` uses
  `surfaceInsetCard`. `CalendarFloatingContent` keeps its matte face (and `calendar/NightSky.qml`
  hides its gradient). Fixed accent where upstream had literal colours:
  `MusicButton`, `MusicPlayerContent` (`controlAccent` instead of album-art colour),
  `ModuleBackdrop` (mesh colours), `BluetoothContent`, `WiFiContent`, `PowerMenuContent`,
  `ScreenshotMenuContent`, `WeatherContent`. `scripts/change-wallpaper.sh` and
  `scripts/wallp-restore.sh` run the palette detection (video wallpapers use their thumbnail).
- **Screen recorder**. `BarPanels` (recorder and recordings panels), `BarSection` (bar button),
  `lib/ModeManager.qml` (`screen-recorder`, `recordings`), `lib/SettingsManager.qml` +
  `settings.default.json` (`screenRecorder.systemAudio/microphone`). `NotificationManager` gains a
  quiet hint (`x-mugen-quiet`: listed, but no popup or chime, so the "started" notice is not filmed)
  and an `actionInvoked` signal emitted before the action frees the notification; `shell.qml`
  whitelists both hints (`extraHints`). `ScreenshotGalleryContent` became a thin wrapper over the
  shared `content/gallery/MediaGallery.qml`, which the recordings gallery also uses.
  `common/IconButton.qml` exposes `pressed` for the record button's press scale.
- **Power profiles**. The bar's `battery` slot now shows `PowerProfileButton` (same id and the same
  "only with a battery" rule, so saved layouts keep working; `BarLayoutRules` relabels it).
  `BarPanels` adds the panel, `ModeManager` the `power-profile` mode. The battery-percent setting
  went with the old indicator (`SettingsFloatingContent`, `settings-shell.qml`).
- **Game Mode button**. `BarSection`, `BarLayoutRules`, `SettingsManager`, `settings.default.json`.
  `BarLayoutRules` also migrates layouts saved before the recorder or Game Mode buttons existed.
- **Night Light button and display panel**. Same four files as Game Mode (the `night-light` item,
  placed after Game Mode in saved layouts too), `BarPanels` (the `display` panel), `ModeManager`
  (the `display` mode) and `lib/qmldir` (the `DisplayBackend` singleton). The engine behind them is
  native (`native/mugen-display`, Rust).
- **Tray menus**. `ui/Tray.qml` is rewritten (hover to open, right-click pin, keyboard, accessible
  names); one shared `TrayMenu` per bar replaces upstream's per-tray anchor menus, so `BarSection`
  drops its owner tracking. `windows/Bar.qml` grows the surface for the menu, adds input-mask
  regions that follow the curve, takes keyboard focus while the menu is open, and sets the layer
  namespace `quickshell` (matched by the blur rule in `system/hypr/configs/windowrules.lua`).
- **App theme export**. `windows/Bar.qml` hosts `managers/AppThemeExport.qml`.
- **Text antialiasing**. Every entry file (`shell.qml`, `settings-shell.qml`, `yura-shell.qml`,
  `yura-settings-shell.qml`, `calendar-shell.qml`, `lock-shell.qml`) sets
  `//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray`: unset, Qt chose subpixel or greyscale text
  depending on whether the desktop portal answered at process start, so text changed look across restarts.
- **Idle cost of the managers**. `managers/BrightnessManager.qml` ran `brightnessctl` every 2 s; it
  now runs it once to find the device and reads the value only when the kernel reports a backlight
  change (`udevadm monitor --kernel --subsystem-match=backlight`), with the 2 s poll as the fallback.
  `managers/BatteryManager.qml` looked for the battery with bash on every 10 s poll and read it through
  bash; it now detects once (again after a failed read) and polls with one direct `cat`. Same values,
  thresholds and warnings; 42 → 6 process launches a minute.

## Modified upstream files (53)

- `calendar-shell.qml`
- `components/bar/BarPanels.qml`
- `components/bar/BarSection.qml`
- `components/bar/left/MusicButton.qml`
- `components/common/BlobEffect.qml`
- `components/common/GlowSvgIcon.qml`
- `components/common/GlowText.qml`
- `components/common/IconButton.qml`
- `components/common/ModuleBackdrop.qml`
- `components/common/RippleRings.qml`
- `components/content/BluetoothContent.qml`
- `components/content/CalendarFloatingContent.qml`
- `components/content/MusicPlayerContent.qml`
- `components/content/PowerMenuContent.qml`
- `components/content/ScreenshotGalleryContent.qml`
- `components/content/ScreenshotMenuContent.qml`
- `components/content/SettingsFloatingContent.qml`
- `components/content/SongInfoDisplay.qml`
- `components/content/WeatherContent.qml`
- `components/content/WiFiContent.qml`
- `components/content/calendar/NightSky.qml`
- `components/content/settings/BarSurfaceSection.qml`
- `components/content/settings/KeybindsSection.qml`
- `components/content/settings/ModuleBackgroundSection.qml`
- `components/content/settings/SettingsFrame.qml`
- `components/lock/LockGlowOrb.qml`
- `components/lock/LockMoonPhase.qml`
- `components/managers/BatteryManager.qml`
- `components/managers/BrightnessManager.qml`
- `components/managers/CavaManager.qml`
- `components/managers/NotificationManager.qml`
- `components/managers/WallpaperPlayback.qml`
- `components/ui/MugenSurface.qml`
- `components/ui/Tray.qml`
- `lib/BarLayoutRules.qml`
- `lib/Colors.qml`
- `lib/ModeManager.qml`
- `lib/Motion.qml`
- `lib/SettingsManager.qml`
- `lib/qmldir`
- `lock-shell.qml`
- `scripts/apply-theme-mode.sh`
- `scripts/blur.sh`
- `scripts/change-wallpaper.sh`
- `scripts/idle-timer.sh`
- `scripts/lock-timer.sh`
- `scripts/wallp-restore.sh`
- `settings-shell.qml`
- `settings.default.json`
- `shell.qml`
- `windows/Bar.qml`
- `yura-settings-shell.qml`
- `yura-shell.qml`

## Files added by Holy Wood (46)

- `assets/fonts/metropolis/Metropolis-Bold.otf`
- `assets/fonts/metropolis/SIL Open Font License.txt`
- `assets/icons/gamepad.svg`
- `assets/icons/notify/recorder.svg`
- `assets/icons/profile-balanced.svg`
- `assets/icons/profile-performance.svg`
- `assets/icons/profile-power-saver.svg`
- `assets/icons/record.svg`
- `assets/icons/rig/record/dot.svg`
- `assets/icons/rig/record/ring.svg`
- `assets/shaders/display-preview.frag`
- `assets/shaders/display-preview.frag.qsb`
- `assets/shaders/symbiote.frag`
- `assets/shaders/symbiote.frag.qsb`
- `assets/shaders/tray-symbiote-haze.frag`
- `assets/shaders/tray-symbiote-haze.frag.qsb`
- `assets/textures/profile-preview.jpg`
- `components/bar/left/ScreenRecordButton.qml`
- `components/bar/right/GameModeButton.qml`
- `components/bar/right/NightLightButton.qml`
- `components/bar/right/PowerProfileButton.qml`
- `components/common/RecordRig.qml`
- `components/content/DisplayContent.qml`
- `components/content/PowerProfileContent.qml`
- `components/content/PowerProfileHighlight.qml`
- `components/content/RecordingGalleryContent.qml`
- `components/content/ScreenRecorderContent.qml`
- `components/content/SymbioteSelector.qml`
- `components/content/gallery/MediaGallery.qml`
- `components/managers/AppThemeExport.qml`
- `components/managers/ScreenRecorderManager.qml`
- `components/ui/MatteSurface.qml`
- `components/ui/TrayMenu.qml`
- `components/ui/TrayMenuSurface.qml`
- `components/ui/TrayMotion.qml`
- `components/ui/TraySplineSpan.qml`
- `components/ui/TraySpring.qml`
- `components/ui/TraySymbiote.qml`
- `components/ui/TraySymbiotePass.qml`
- `components/ui/TrayTuning.qml`
- `lib/DisplayBackend.qml`
- `scripts/apply-app-theme.py`
- `scripts/game-mode.sh`
- `scripts/legcord-theme.css`
- `scripts/screen-recorder.py`
- `scripts/wallpaper-palette.py`

## Holy Wood changes for packaging (shell scripts)

These keep the shell working from a read-only, package-installed tree with Holy Wood's own
Hyprland layer, and are no-ops when the shell runs under upstream's session:

- `scripts/blur.sh`, `scripts/idle-timer.sh`, `scripts/lock-timer.sh` and
  `components/content/settings/KeybindsSection.qml` write their Hyprland files to
  `$MUGEN_HYPR_DIR` (Holy Wood: `~/.config/holy-wood/hypr`) when it is set, else to
  `~/.config/hypr` as upstream does.
- `scripts/change-wallpaper.sh` and `scripts/apply-theme-mode.sh` run matugen with
  `$MUGEN_MATUGEN_CONFIG` (the per-user config rendered by `holy-wood-sync`) when it is set.
- `scripts/apply-app-theme.py` leaves `~/.config/hypr/hyprtoolkit.conf` alone when the user wrote
  it (no "Generated by mugen-shell" header).

## Outside `shell/`

`system/` started from upstream's `system/`: the Hyprland Lua files are reorganised into a
read-only base (`hypr/hyprland.lua`, `configs/*.lua`) plus a user layer
(`~/.config/holy-wood/hypr`), with the window rules, keybindings and look of this desktop merged
in. `bin/holy-wood` and `bin/holy-wood-sync` are derived from `mugen-shell-session` and
`mugen-shell-sync`; `lib/` (hardware detection, local.lua generator, hypridle wrapper),
`matugen/templates/qtct-colors.conf`, the session file and the hypridle drop-in are new.
