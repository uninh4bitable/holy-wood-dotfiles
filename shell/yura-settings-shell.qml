//@ pragma UseQApplication
//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray
// Greyscale text AA, as the desktop asks (font-antialiasing 'grayscale'). Unset, Qt picks subpixel
// whenever the portal is up when the process starts, so the same text changed look across restarts.

// Yura's own settings window. Split out of settings-shell because its sections
// outnumbered every other category put together.

import QtQuick
import Quickshell
import Quickshell.Io
import "./lib" as Theme
import "./components/content" as Content

ShellRoot {
    id: root

    Theme.Colors {
        id: themeColors
        settings: settingsManager

        // This is a window over other apps, not glass over the wallpaper, so it takes the bar's colour.
        windowTint: themeColors.configuredFace
    }

    Theme.SettingsManager {
        id: settingsManager
    }

    QtObject {
        id: modeStub

        function scale(v) {
            return v
        }

        function isMode(name) {
            return false
        }

        function bump() {
        }
    }

    // The folder always has a registered handler (the file manager); the file itself may not.
    function openAiConfig() {
        let cfgHome = Quickshell.env("XDG_CONFIG_HOME")
        if (!cfgHome || cfgHome === "") cfgHome = Quickshell.env("HOME") + "/.config"
        openAiConfigProcess.command = ["xdg-open", cfgHome + "/mugen-ai"]
        openAiConfigProcess.running = true
    }

    Process {
        id: openAiConfigProcess
        command: []
        running: false
    }

    FloatingWindow {
        id: yuraSettingsWindow

        visible: true
        // A compositor close only hides the window, and the toggle script reads a live process as open.
        onVisibleChanged: if (!visible) Qt.quit()
        title: "Yura Settings"
        color: "transparent"
        implicitWidth: 1100
        implicitHeight: 740
        minimumSize: Qt.size(800, 540)

        Content.YuraSettingsContent {
            anchors.fill: parent
            modeManager: modeStub
            theme: themeColors
            settingsManager: settingsManager

            onEditAiConfig: root.openAiConfig()
        }
    }
}
