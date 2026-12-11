import QtQuick
import Quickshell
import Quickshell.Io

// Hands the colours the shell paints with to apps outside it: Thunar (a GTK theme scoped to its
// window), GTK menus and tooltips, folder icons, and hyprtoolkit apps such as the screen-share
// picker. scripts/apply-app-theme.py turns this palette into their files.
//
// Everything here is the resolved target, not the animated value, so a wallpaper change writes
// once when the shell's colours settle instead of following the 3 s cross-fade.
Item {
    id: root

    required property var theme
    property var settings: null
    property string fontFamily: "M PLUS 2"

    function hex(c, alpha) {
        const a = alpha === undefined ? c.a : alpha
        const h = v => ("0" + Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16)).slice(-2)
        return "#" + h(c.r) + h(c.g) + h(c.b) + h(a)
    }

    readonly property bool crimson: theme.crimsonWallpaper
    readonly property bool light: theme.themeMode === "light"
    // The animated accent's destination; the light variant is the same rule the shell applies.
    readonly property color accentTarget: theme.onLightSurface ? theme.onLightVariant(theme._accent) : theme._accent
    // MugenSurface's own border for the face.
    readonly property color faceBorder: crimson ? theme.surfaceBorder
        : light ? Qt.rgba(0.50, 0.45, 0.65, 0.40) : Qt.rgba(0.35, 0.35, 0.40, 0.40)
    // Popups stay dark in either mode, so their text is always the light one.
    readonly property color popupFace: crimson ? Qt.color("#ae160b10") : light
        ? Qt.hsla(Math.max(0, accentTarget.hslHue), accentTarget.hslSaturation * 0.3, 0.14, 0.72)
        : Qt.hsla(Math.max(0, accentTarget.hslHue), accentTarget.hslSaturation * 0.55, 0.12, 0.92)
    readonly property color popupText: crimson ? Qt.color("#fff5f5") : theme.darkTextPrimary

    readonly property string payload: JSON.stringify({
        mode: light ? "light" : "dark",
        crimson: crimson,
        font: fontFamily,
        face: hex(theme.configuredFace),
        border: hex(faceBorder),
        text: hex(theme.textPrimary),
        textSecondary: hex(theme.textSecondary),
        textFaint: hex(theme.textFaint),
        accent: hex(accentTarget, 1),
        chipBg: hex(theme.chipInactiveBg),
        chipBorder: hex(theme.chipInactiveBorder),
        chipActiveBg: hex(theme._chipActiveBg),
        chipActiveBorder: hex(theme._chipActiveBorder),
        popupFace: hex(popupFace),
        popupText: hex(popupText)
    })

    property string written: ""
    property bool pending: false

    // Text colours ease over 400 ms; wait for the palette to hold still before writing.
    onPayloadChanged: settle.restart()
    Component.onCompleted: settle.restart()

    Timer {
        id: settle
        interval: 700
        onTriggered: root.apply()
    }

    function apply() {
        if (root.payload === root.written)
            return
        if (writer.running) {
            root.pending = true
            return
        }
        root.written = root.payload
        writer.command = ["python3", Quickshell.shellDir + "/scripts/apply-app-theme.py", root.payload]
        writer.running = true
    }

    Process {
        id: writer
        stderr: StdioCollector { id: errors }
        onExited: code => {
            if (code !== 0)
                console.warn("AppThemeExport: apply-app-theme.py exited", code, errors.text)
            if (root.pending) {
                root.pending = false
                root.apply()
            }
        }
    }
}
