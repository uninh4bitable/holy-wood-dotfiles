-- Window and layer rules, dofile'd by hyprland.lua.
-- Derived from Mugen Shell's system/hypr/configs/windowrules.lua (MIT, (c) 2026 tmy7533018).

-- Blur behind the bar, but not the low-coverage pixels along its animated edge (blur halos).
hl.layer_rule({ name = "quickshell-blur", match = { namespace = "^quickshell$" }, blur = true, ignore_alpha = 0.12 })

hl.window_rule({ name = "suppress-maximize", match = { class = ".*" }, suppress_event = "maximize" })
hl.window_rule({ name = "fix-xwayland-drag", match = { xwayland = true, class = "^$", title = "^$" }, no_focus = true })

hl.window_rule({ name = "pavucontrol",     match = { class = "^(org\\.pulseaudio\\.pavucontrol)$" }, float = true, size = "(monitor_w*0.5) (monitor_h*0.6)", center = true })
hl.window_rule({ name = "save-dialog",     match = { title = "^(Save As|Save a File|Pick Files)$" },  float = true, size = "(monitor_w*0.5) (monitor_h*0.6)", center = true })
hl.window_rule({ name = "open-files",      match = { initial_title = "^(Open Files)$" },               float = true, size = "(monitor_w*0.5) (monitor_h*0.5)", center = true })
hl.window_rule({ name = "jp-file-dialog",  match = { title = "^(.*ファイル.*(開く|保存|選択|エクスポート|インポート|アップロード))$" }, float = true, size = "(monitor_w*0.5) (monitor_h*0.5)", center = true })

hl.window_rule({ name = "thunar-float",    match = { class = "^(thunar)$" }, float = true, size = "1050 600", center = true })
hl.window_rule({ name = "imv-float",       match = { class = "^(imv)$" },    float = true, size = "1050 600", center = true })
hl.window_rule({ name = "mpv-float",       match = { class = "^(mpv)$" },    float = true, size = "1050 600", center = true })

hl.window_rule({ name = "mugen-calendar",  match = { title = "^(Mugen Calendar)$" },  float = true, size = "900 560", center = true })
-- Sized by the window itself; a rule here would override its implicit size.
hl.window_rule({ name = "mugen-settings",  match = { title = "^(Mugen Settings)$" }, float = true, center = true })
hl.window_rule({ name = "mugen-yura-settings", match = { title = "^(Yura Settings)$" }, float = true, center = true })
hl.window_rule({ name = "steam-settings",  match = { class = "^(steam)$", title = "^(Steam ?(設定|Settings))$" }, float = true, size = "1050 600", center = true })

-- App scratchpads (SUPER+D Legcord, SUPER+Z SONE): they open hidden in their special workspace.
hl.window_rule({ name = "legcord-scratchpad", match = { class = "legcord" }, workspace = "special:legcord silent", float = true, size = { 1140, 750 }, center = true })
hl.window_rule({ name = "sone-scratchpad",    match = { class = "sone" },    workspace = "special:sone silent",    float = true, size = { 924, 693 },  center = true })

-- Thunar, the screen-share picker and file dialogs paint the shell's glass themselves
-- (shell/scripts/apply-app-theme.py): their background already carries the bar's alpha, so the
-- global window opacity would only fade their text.
hl.window_rule({ name = "mugen-glass-thunar",       match = { class = "^(thunar)$" },                 opacity = "1.0 override 1.0 override" })
hl.window_rule({ name = "mugen-glass-share-picker", match = { class = "^(hyprland-share-picker)$" },   opacity = "1.0 override 1.0 override" })
hl.window_rule({ name = "mugen-glass-file-dialogs", match = { class = "^(xdg-desktop-portal-gtk)$" },  opacity = "1.0 override 1.0 override" })
hl.window_rule({ name = "mugen-glass-file-dialog-titles", match = { title = "^(Open Files?|Save As|Save a File|Pick Files|Select Files?|Upload Files?|Open Folder|Select Folder)$" }, opacity = "1.0 override 1.0 override" })
