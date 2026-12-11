pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../common" as Common
import "../../lib" as Theme

// Night Light and colour profiles. Everything shown comes from the display engine
// (Theme.DisplayBackend, backed by native/mugen-display): each control sends a request and moves
// when the engine reports back. While a slider is dragged it follows the pointer and the engine
// previews the change in hardware without saving; releasing commits it.
//
// The panel grows when the Custom profile opens its controls, so the bar's own morph carries the
// expansion. Profile previews are shaders (display-preview.frag) that put one shared landscape photo
// through the engine's own parameters for each profile; they redraw only when those change.
//
// Layout is one grid: a label column, the controls, and a value column snug to the slider tracks.
// Preferences sit in the grid; the engine status and the recovery actions sit apart in a footer well.
Item {
    id: root

    required property var modeManager
    required property var theme

    readonly property var engine: Theme.DisplayBackend
    readonly property bool isOpen: modeManager.isMode("display")
    readonly property bool customOpen: engine.online && engine.profile === "custom"
    readonly property bool springy: !Theme.Motion.reduced
    readonly property bool use24h: Theme.Motion.settings ? !!Theme.Motion.settings.clockShow24Hour : true

    readonly property var requiredBarSize: ({
        height: modeManager.scale(customOpen ? 676 : 496),
        leftMargin: modeManager.sideMargin(650),
        rightMargin: modeManager.sideMargin(650),
        topMargin: modeManager.normalBarSize.topMargin,
        bottomMargin: modeManager.normalBarSize.bottomMargin
    })

    // Text has one colour source, the shell clock's. The clock draws theme.textPrimaryBright, which
    // is theme.textPrimary × 1.05 so bar text sits level with bar icons; on the crimson palette that
    // boost clamps to #FFFFFF. The panel takes the unboosted source token and builds its hierarchy
    // by opacity alone, so every level keeps the clock's hue and follows the dark, light, crimson
    // and on-light themes. Opacities are chosen for contrast: on the dark panel primary ≈ 15:1,
    // secondary ≈ 9.6:1, tertiary ≈ 7:1 (WCAG AA for small text with room for bright wallpapers).
    readonly property color ink: theme ? theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.90)
    function inkAt(a) {
        return Qt.rgba(ink.r, ink.g, ink.b, ink.a * a)
    }
    readonly property color textPrimary: inkAt(0.94)
    readonly property color textSecondary: inkAt(0.74)
    readonly property color textTertiary: inkAt(0.62)
    readonly property color textDisabled: inkAt(0.40)
    readonly property color hairline: inkAt(0.09)
    // Marks drawn on the preview photo keep on-dark colours in either theme: the photo does not change.
    readonly property color photoInk: theme ? theme.darkTextPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.90)
    readonly property color photoInkSoft: theme ? theme.darkTextSecondary : Qt.rgba(0.72, 0.72, 0.82, 0.90)
    readonly property color photoGlass: theme ? theme.darkSurfaceInsetSubtle : Qt.rgba(0, 0, 0, 0.25)
    readonly property color photoEdge: theme ? theme.darkSurfaceBorder : Qt.rgba(0.70, 0.65, 0.90, 0.3)

    readonly property color glowColor: theme ? theme.glowPrimary : Qt.rgba(0.65, 0.55, 0.85, 1)
    readonly property color accentColor: theme ? theme.accent : Qt.rgba(0.86, 0.08, 0.24, 1)
    readonly property color dangerColor: theme ? theme.danger : Qt.rgba(0.95, 0.55, 0.65, 1)
    // The selection ring: the accent, lifted a little toward the text so it reads as a fine line
    // rather than a neon edge.
    readonly property color selectionColor: {
        const c = mixColor(accentColor, ink, 0.22)
        return Qt.rgba(c.r, c.g, c.b, 0.92)
    }
    readonly property color coolColor: Qt.rgba(0.74, 0.84, 1.0, 1)
    readonly property color warmColor: engine.kelvinColor(Math.min(engine.fullKelvin, 4200))

    // The grid.
    readonly property real labelColumn: s(84)
    readonly property real columnGap: s(14)
    readonly property real valueColumn: Math.ceil(valueMetrics.advanceWidth) + s(2)

    function s(v) {
        return root.modeManager.scale(v)
    }
    function mixColor(a, b, t) {
        t = Math.max(0, Math.min(1, t))
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
    }

    function customStops(key) {
        switch (key) {
        case "temperature": return [coolColor, Qt.rgba(1, 1, 1, 1), engine.kelvinColor(3000)]
        // The middle stop is the accent washed out, so it follows the theme; crimson gives the old pink.
        case "saturation": return [Qt.rgba(0.55, 0.55, 0.58, 1),
            Qt.hsla(Math.max(0, accentColor.hslHue), accentColor.hslSaturation * 0.52, 0.735, 1), accentColor]
        case "contrast": return [Qt.rgba(0.45, 0.45, 0.48, 1), Qt.rgba(0.7, 0.7, 0.74, 1), Qt.rgba(1, 1, 1, 1)]
        case "gamma": return [Qt.rgba(0.92, 0.92, 0.95, 1), Qt.rgba(0.62, 0.62, 0.66, 1), Qt.rgba(0.32, 0.32, 0.36, 1)]
        }
        return [Qt.rgba(0.3, 0.3, 0.32, 1), Qt.rgba(0.65, 0.65, 0.68, 1), Qt.rgba(1, 1, 1, 1)]
    }
    function customFormat(key, v) {
        if (key === "temperature")
            return Math.round(v) + " K"
        if (key === "gamma")
            return v.toFixed(2)
        return Math.round(v * 100) + " %"
    }

    readonly property var profileNames: ({
        natural: "Natural", adaptive: "Adaptive", vivid: "Vivid", cinema: "Cinema", gaming: "Gaming", custom: "Custom"
    })
    readonly property var profileNotes: ({
        natural: "Colours as the panel shows them",
        adaptive: "A slightly warmer white through the evening",
        vivid: "Richer muted colours; skin tones and vivid colours held back",
        cinema: "A softer white and deeper tones for films",
        gaming: "A crisper white and lifted shadows",
        custom: "Your own white point, saturation, contrast, gamma and brightness"
    })

    readonly property string phaseLine: engine.online ? engine.phaseText() : "Display engine offline"
    readonly property string nextLine: engine.online ? engine.nextChangeText(use24h) : ""

    readonly property bool backendHealthy: engine.online && engine.ctmStatus === "active" && engine.shaderStatus !== "error"
    readonly property string backendText: {
        const b = engine.backend
        if (!engine.online || !b)
            return "mugen-display is not running (systemctl --user start mugen-display)"
        const outs = (b.outputs || []).map(o => o.name).join(", ")
        let t
        switch (engine.ctmStatus) {
        case "active": t = "Hardware transform" + (outs ? " on " + outs : ""); break
        case "blocked": t = "Another app holds the colour transform (hyprsunset?)"; break
        case "connecting": t = "Connecting to the compositor"; break
        default: t = "No hardware colour transform: using a screen shader"
        }
        switch (engine.shaderStatus) {
        case "active": t += "  ·  shader on"; break
        case "paused": t += "  ·  shader paused for Game Mode"; break
        case "foreign": t += "  ·  another screen shader is set"; break
        case "error": t += "  ·  shader failed: " + engine.shaderError; break
        }
        return t
    }

    Component.onCompleted: modeManager.registerMode("display", root)

    Connections {
        target: root.modeManager
        function onCurrentModeChanged() {
            if (root.isOpen)
                root.engine.reconnectNow()
        }
    }

    FontLoader {
        id: metropolisBold
        source: Qt.resolvedUrl("../../assets/fonts/metropolis/Metropolis-Bold.otf")
    }

    // The widest value any slider shows, so every track ends at the same x.
    TextMetrics {
        id: valueMetrics
        font.family: metropolisBold.name
        font.pixelSize: root.s(13)
        text: "9000 K"
    }

    MouseArea {
        anchors.fill: parent
        z: 1
        enabled: root.isOpen
        hoverEnabled: true
        onClicked: root.modeManager.closeAllModes()
        onPositionChanged: if (root.isOpen) root.modeManager.bump()
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: root.requiredBarSize.topMargin
        anchors.bottomMargin: root.requiredBarSize.bottomMargin
        anchors.leftMargin: root.requiredBarSize.leftMargin
        anchors.rightMargin: root.requiredBarSize.rightMargin
        z: 1.8
        enabled: root.isOpen
        visible: enabled
        hoverEnabled: true
        onClicked: root.modeManager.bump()
        onPositionChanged: root.modeManager.bump()
    }

    // ---------------------------------------------------------------- building blocks

    // A track drawn as a gradient between two or three colours. The handle follows the pointer while
    // dragged (moved), the engine's value otherwise; release, a click or the wheel commits. The value
    // sits in a fixed column right after the track, so it reads as the slider's own readout.
    component GradientSlider: Item {
        id: slider

        property real from: 0
        property real to: 1
        property real stepSize: 0.01
        property real value: 0
        property bool reversed: false
        property color c0: root.coolColor
        property color c1: root.mixColor(root.coolColor, root.warmColor, 0.5)
        property color c2: root.warmColor
        property var formatter: v => Math.round(v * 100) + " %"
        signal moved(real v)
        signal committed(real v)

        readonly property bool dragging: area.pressed
        property real dragValue: value
        readonly property real shown: dragging ? dragValue : value
        readonly property real ratio: {
            const r = to > from ? Math.max(0, Math.min(1, (shown - from) / (to - from))) : 0
            return reversed ? 1 - r : r
        }

        implicitHeight: root.s(26)

        function quantize(r) {
            r = Math.max(0, Math.min(1, r))
            if (reversed)
                r = 1 - r
            const steps = Math.round(r * (to - from) / stepSize)
            const dp = Math.max(0, Math.ceil(-Math.log(stepSize) / Math.LN10))
            return Math.max(from, Math.min(to, parseFloat((from + steps * stepSize).toFixed(dp))))
        }

        // The groove keeps the track legible where the gradient runs pale.
        Rectangle {
            id: track
            anchors.left: parent.left
            anchors.right: valueText.left
            anchors.rightMargin: root.s(12)
            anchors.verticalCenter: parent.verticalCenter
            height: root.s(6)
            radius: height / 2
            color: root.inkAt(0.08)

            // The whole gradient, faint, shows where the value can go.
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                opacity: 0.24
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: slider.c0 }
                    GradientStop { position: 0.5; color: slider.c1 }
                    GradientStop { position: 1; color: slider.c2 }
                }
            }
        }

        // The filled part is the same gradient at full strength, clipped at the handle.
        Item {
            anchors.left: track.left
            anchors.verticalCenter: track.verticalCenter
            width: track.width * slider.ratio
            height: track.height
            clip: true
            Rectangle {
                width: track.width
                height: track.height
                radius: track.radius
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: slider.c0 }
                    GradientStop { position: 0.5; color: slider.c1 }
                    GradientStop { position: 1; color: slider.c2 }
                }
            }
        }

        Rectangle {
            id: handle
            readonly property real grow: area.pressed ? 1 : area.containsMouse ? 0.5 : 0
            property real growT: grow
            Behavior on growT { enabled: root.springy; SpringAnimation { spring: 5; damping: 0.4; epsilon: 0.005 } }
            width: root.s(16)
            height: width
            radius: width / 2
            anchors.verticalCenter: track.verticalCenter
            x: track.x + (track.width - width) * slider.ratio
            scale: 1 + 0.16 * growT
            color: slider.ratio < 0.5 ? root.mixColor(slider.c0, slider.c1, slider.ratio * 2)
                : root.mixColor(slider.c1, slider.c2, slider.ratio * 2 - 1)
            border.width: Math.max(1, root.s(1.5))
            border.color: root.textPrimary

            // A dark rim under the light edge keeps the handle defined over the pale end of the track.
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 2
                height: width
                radius: width / 2
                color: Qt.rgba(0, 0, 0, 0.28)
                z: -1
            }
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + root.s(10)
                height: width
                radius: width / 2
                color: Qt.rgba(handle.color.r, handle.color.g, handle.color.b, 0.2 * handle.growT)
                z: -2
            }
        }

        Text {
            id: valueText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: root.valueColumn
            horizontalAlignment: Text.AlignLeft
            text: slider.formatter(slider.shown)
            color: slider.enabled ? root.textPrimary : root.textDisabled
            font.pixelSize: root.s(13)
            font.family: metropolisBold.name
            font.features: ({ "tnum": 1 })
        }

        MouseArea {
            id: area
            anchors.fill: track
            anchors.margins: -root.s(9)
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            function at(mx) {
                return slider.quantize((mx - root.s(9)) / track.width)
            }
            onPressed: mouse => {
                root.modeManager.bump()
                slider.dragValue = at(mouse.x)
                slider.moved(slider.dragValue)
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const v = at(mouse.x)
                if (v !== slider.dragValue) {
                    slider.dragValue = v
                    slider.moved(v)
                }
            }
            onReleased: slider.committed(slider.dragValue)
            onWheel: wheel => {
                root.modeManager.bump()
                const dir = (wheel.angleDelta.y > 0 ? 1 : wheel.angleDelta.y < 0 ? -1 : 0) * (slider.reversed ? -1 : 1)
                if (dir === 0)
                    return
                const v = Math.max(slider.from, Math.min(slider.to, slider.value + dir * slider.stepSize * 5))
                slider.committed(parseFloat(v.toFixed(4)))
            }
        }
    }

    // A time of day: click to type it (24-hour, "19:00" or "1900"), wheel for 15-minute steps.
    component TimeChip: Rectangle {
        id: chip

        property string value: "19:00"
        property string other: ""
        property bool editing: false
        signal edited(string v)

        implicitWidth: Math.max(label.implicitWidth, input.implicitWidth) + root.s(26)
        implicitHeight: root.s(28)
        radius: height / 2
        color: root.inkAt(chipArea.containsMouse || editing ? 0.13 : 0.07)
        border.width: 1
        border.color: editing ? root.selectionColor : root.inkAt(chipArea.containsMouse ? 0.22 : 0.13)
        Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
        Behavior on border.color { ColorAnimation { duration: Theme.Motion.micro } }

        function propose(v) {
            if (v !== value && v !== other)
                edited(v)
        }
        function begin() {
            editing = true
            input.text = value
            input.forceActiveFocus()
            input.selectAll()
        }
        function finish(apply) {
            if (!editing)
                return
            editing = false
            if (!apply || !input.acceptableInput)
                return
            const t = input.text.indexOf(":") >= 0 ? input.text : input.text.slice(0, -2) + ":" + input.text.slice(-2)
            propose(root.engine.hhmm(root.engine.minutesOf(t)))
        }

        Text {
            id: label
            anchors.centerIn: parent
            visible: !chip.editing
            text: root.engine.clockText(chip.value, root.use24h)
            color: root.textPrimary
            font.pixelSize: root.s(13)
            font.family: metropolisBold.name
            font.features: ({ "tnum": 1 })
        }

        TextInput {
            id: input
            anchors.centerIn: parent
            visible: chip.editing
            color: root.textPrimary
            selectionColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.5)
            selectedTextColor: root.textPrimary
            font.pixelSize: root.s(13)
            font.family: metropolisBold.name
            font.features: ({ "tnum": 1 })
            maximumLength: 5
            inputMethodHints: Qt.ImhTime
            validator: RegularExpressionValidator { regularExpression: /^([01]?[0-9]|2[0-3]):?[0-5][0-9]$/ }
            onAccepted: chip.finish(true)
            onActiveFocusChanged: if (!activeFocus) chip.finish(true)
            Keys.onEscapePressed: event => {
                chip.finish(false)
                event.accepted = true
            }
        }

        MouseArea {
            id: chipArea
            anchors.fill: parent
            enabled: !chip.editing
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.modeManager.bump()
                chip.begin()
            }
            onWheel: wheel => {
                root.modeManager.bump()
                const step = wheel.angleDelta.y > 0 ? 15 : wheel.angleDelta.y < 0 ? -15 : 0
                if (step !== 0)
                    chip.propose(root.engine.hhmm(root.engine.minutesOf(chip.value) + step))
            }
        }
    }

    // A quiet action in the footer: a hairline pill that only fills on hover. `danger` tints it with
    // the theme's destructive colour.
    component ActionPill: AbstractButton {
        id: pill
        property bool danger: false
        readonly property color tint: danger ? root.dangerColor : root.ink

        hoverEnabled: true
        implicitWidth: pillText.implicitWidth + root.s(28)
        implicitHeight: root.s(28)
        opacity: enabled ? 1 : 0.5
        scale: pill.down && root.springy ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

        background: Rectangle {
            radius: height / 2
            color: Qt.rgba(pill.tint.r, pill.tint.g, pill.tint.b, pill.down ? 0.2 : pill.hovered ? 0.13 : 0.05)
            border.width: 1
            border.color: Qt.rgba(pill.tint.r, pill.tint.g, pill.tint.b, pill.visualFocus ? 0.7 : pill.hovered ? 0.34 : 0.17)
            Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
            Behavior on border.color { ColorAnimation { duration: Theme.Motion.micro } }
        }

        contentItem: Text {
            id: pillText
            text: pill.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: pill.danger ? root.mixColor(root.textSecondary, root.dangerColor, pill.hovered ? 0.9 : 0.6)
                : pill.hovered ? root.textPrimary : root.textSecondary
            font.pixelSize: root.s(12)
            font.family: "M PLUS 2"
            font.weight: Font.Medium
            font.letterSpacing: 0.3
            Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
        }

        signal activated()
        HoverHandler { cursorShape: pill.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        onClicked: {
            root.modeManager.bump()
            pill.activated()
        }
    }

    // A switch with its label; the whole row is the target. Sized from the shell scale, unlike
    // Common.Switch, whose fixed 52×30 footprint would not line up with the grid.
    component PanelSwitch: AbstractButton {
        id: sw
        // `checked` mirrors the engine; the button is not checkable, so a click only asks.
        signal flipped(bool value)

        hoverEnabled: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: text
        Accessible.checkable: true
        Accessible.checked: checked
        implicitWidth: swTrack.width + root.s(10) + swLabel.implicitWidth
        implicitHeight: Math.max(swTrack.height, swLabel.implicitHeight)
        opacity: enabled ? 1 : 0.5

        property real t: checked ? 1 : 0
        Behavior on t { enabled: root.springy; SpringAnimation { spring: 5; damping: 0.45; epsilon: 0.004 } }

        background: Item {}
        contentItem: Item {
            Rectangle {
                id: swTrack
                anchors.verticalCenter: parent.verticalCenter
                width: root.s(34)
                height: root.s(20)
                radius: height / 2
                color: sw.checked ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, sw.hovered ? 0.62 : 0.5)
                    : root.inkAt(sw.hovered ? 0.15 : 0.09)
                border.width: 1
                border.color: sw.visualFocus ? root.selectionColor
                    : sw.checked ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.75) : root.inkAt(0.18)
                Behavior on color { ColorAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }
                Behavior on border.color { ColorAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

                Rectangle {
                    width: root.s(14)
                    height: width
                    radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.s(3) + (swTrack.width - width - root.s(6)) * Math.max(0, Math.min(1, sw.t))
                    color: sw.checked ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 1) : root.textSecondary
                    Behavior on color { ColorAnimation { duration: Theme.Motion.fast } }
                }
            }

            Text {
                id: swLabel
                anchors.verticalCenter: parent.verticalCenter
                x: swTrack.width + root.s(10)
                text: sw.text
                color: sw.hovered ? root.textPrimary : root.textSecondary
                font.pixelSize: root.s(12)
                font.family: "M PLUS 2"
                font.letterSpacing: 0.3
                Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
            }
        }

        HoverHandler { cursorShape: sw.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        onClicked: {
            root.modeManager.bump()
            sw.flipped(!sw.checked)
        }
    }

    // Row label in the grid's first column.
    component RowLabel: Text {
        Layout.preferredWidth: root.labelColumn
        color: root.textSecondary
        font.pixelSize: root.s(12)
        font.family: "M PLUS 2"
        font.letterSpacing: 0.3
    }

    component Hint: Text {
        color: root.textTertiary
        font.pixelSize: root.s(11)
        font.family: "M PLUS 2"
        font.letterSpacing: 0.3
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: root.hairline
    }

    // A profile card: the preview takes the engine's parameters for that profile; each uniform
    // eases on its own, so a change of parameters slides rather than jumps.
    component PreviewCard: Item {
        id: card
        required property int index
        required property string modelData
        required property Item scene
        property real cardWidth: 80
        property real cardHeight: 48
        property real labelGap: 8
        property real labelHeight: 16
        readonly property var preset: root.engine.presets ? root.engine.presets[modelData] : null
        readonly property var matrix: preset && preset.matrix ? preset.matrix : [1, 0, 0, 0, 1, 0, 0, 0, 1]
        readonly property bool selected: root.engine.profile === modelData
        readonly property bool hovered: cardArea.containsMouse

        property real sat: preset ? preset.saturation : 1
        property real con: preset ? preset.contrast : 1
        property real gam: preset ? preset.gamma : 1
        property real m0: matrix[0]
        property real m1: matrix[1]
        property real m2: matrix[2]
        property real m3: matrix[3]
        property real m4: matrix[4]
        property real m5: matrix[5]
        property real m6: matrix[6]
        property real m7: matrix[7]
        property real m8: matrix[8]
        Behavior on sat { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on con { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on gam { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m0 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m1 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m2 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m3 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m4 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m5 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m6 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m7 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }
        Behavior on m8 { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }

        property real lift: hovered ? 1 : 0
        Behavior on lift { enabled: root.springy; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.002 } }

        width: cardWidth
        height: cardHeight + labelGap + labelHeight

        ShaderEffect {
            id: preview
            width: card.cardWidth
            height: card.cardHeight
            // Small enough that a hovered card stays inside the selection ring's gap.
            scale: 1 + 0.03 * card.lift
            property size areaSize: Qt.size(width, height)
            property real radius: root.s(Theme.Motion.radiusSmall)
            property real saturation: card.sat
            property real contrast: card.con
            property real gamma: card.gam
            property vector4d row0: Qt.vector4d(card.m0, card.m1, card.m2, 0)
            property vector4d row1: Qt.vector4d(card.m3, card.m4, card.m5, 0)
            property vector4d row2: Qt.vector4d(card.m6, card.m7, card.m8, 0)
            // Twice each profile's real change: at thumbnail size the exact one is too faint to tell
            // the cards apart. Same direction, same order; 1.0 would show the engine's transform.
            property real strength: 2.0
            property Item source: card.scene
            fragmentShader: Qt.resolvedUrl("../../assets/shaders/display-preview.frag.qsb")

            // A hairline frame, so each preview reads as a tile on the glass, not a loose picture.
            Rectangle {
                anchors.fill: parent
                radius: preview.radius
                color: "transparent"
                border.width: 1
                border.color: root.inkAt(card.selected ? 0.22 : card.hovered ? 0.24 : 0.1)
                Behavior on border.color { ColorAnimation { duration: Theme.Motion.micro } }
            }

            // Custom is the user's own: a small slider mark says so even while its values are
            // neutral.
            Rectangle {
                visible: card.modelData === "custom"
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: root.s(4)
                width: root.s(16)
                height: width
                radius: width / 2
                color: root.photoGlass
                border.width: 1
                border.color: root.photoEdge

                Repeater {
                    model: [0.32, 0.68]
                    delegate: Item {
                        id: slider
                        required property int index
                        required property real modelData
                        x: root.s(4)
                        width: parent.width - root.s(8)
                        height: 1
                        y: Math.round(parent.height * (index === 0 ? 0.36 : 0.64))
                        Rectangle {
                            anchors.fill: parent
                            color: root.photoInkSoft
                        }
                        Rectangle {
                            width: root.s(4)
                            height: width
                            radius: width / 2
                            x: slider.width * slider.modelData - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.photoInk
                        }
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: preview.horizontalCenter
            anchors.top: preview.bottom
            anchors.topMargin: card.labelGap
            height: card.labelHeight
            verticalAlignment: Text.AlignVCenter
            text: root.profileNames[card.modelData] || card.modelData
            color: card.selected || card.hovered ? root.textPrimary : root.textSecondary
            font.pixelSize: root.s(12)
            font.family: "M PLUS 2"
            font.weight: card.selected ? Font.DemiBold : Font.Normal
            font.letterSpacing: 0.3
            Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
        }

        MouseArea {
            id: cardArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.modeManager.bump()
                root.engine.setProfile(card.modelData)
            }
        }
    }

    // ---------------------------------------------------------------- content

    FocusScope {
        id: focusScope
        anchors.fill: parent
        anchors.topMargin: root.requiredBarSize.topMargin
        anchors.bottomMargin: root.requiredBarSize.bottomMargin
        anchors.leftMargin: root.requiredBarSize.leftMargin
        anchors.rightMargin: root.requiredBarSize.rightMargin
        z: 2
        focus: root.isOpen

        opacity: 0
        visible: opacity > 0.01

        transform: Translate {
            y: focusScope.opacity > 0.5 ? 0 : root.s(8)
            Behavior on y { NumberAnimation { duration: Theme.Motion.gentle; easing.type: Easing.OutCubic } }
        }

        states: State {
            name: "visible"
            when: root.isOpen
            PropertyChanges { focusScope.opacity: 1.0 }
        }

        transitions: [
            Transition {
                from: ""
                to: "visible"
                SequentialAnimation {
                    // The bar is still growing; the content would otherwise appear mid-morph.
                    PauseAnimation { duration: Theme.Motion.standard }
                    NumberAnimation { property: "opacity"; duration: Theme.Motion.gentle; easing.type: Easing.InOutCubic }
                }
            },
            Transition {
                from: "visible"
                to: ""
                NumberAnimation { property: "opacity"; duration: Theme.Motion.fast; easing.type: Easing.OutCubic }
            }
        ]

        Keys.onEscapePressed: event => {
            root.modeManager.closeAllModes()
            event.accepted = true
        }

        ColumnLayout {
            id: column
            anchors.fill: parent
            anchors.leftMargin: root.s(26)
            anchors.rightMargin: root.s(26)
            anchors.topMargin: root.s(22)
            // The visible surface ends 5 above this item and the footer well reaches 10 below its
            // row: 29 keeps the well 14 from the surface edge, as at the sides (measured live).
            anchors.bottomMargin: root.s(29)
            spacing: 0

            // ---- header: title and live status; the effective white point
            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(12)

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: root.s(5)

                    Common.GlowText {
                        text: "night light"
                        color: root.textPrimary
                        font.pixelSize: root.s(17)
                        font.family: "M PLUS 2"
                        font.weight: Font.Light
                        font.letterSpacing: 1.5
                        glowColor: Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, 0.4)
                        glowSamples: 17
                        glowRadius: 9
                    }

                    // State dot (lit in the current white point while the screen is warmed), the
                    // phase, then the next switch in a quieter voice.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Item {
                            implicitWidth: root.s(8)
                            implicitHeight: root.s(8)
                            readonly property color dot: !root.engine.online ? root.dangerColor
                                : root.engine.nightActive ? root.engine.kelvinColor(Math.min(root.engine.effectiveKelvin, 5000))
                                : root.textTertiary
                            Rectangle {
                                anchors.centerIn: parent
                                width: root.s(14)
                                height: width
                                radius: width / 2
                                color: Qt.rgba(parent.dot.r, parent.dot.g, parent.dot.b, 0.2)
                                opacity: root.engine.nightActive ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.Motion.standard } }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: root.s(6)
                                height: width
                                radius: width / 2
                                color: parent.dot
                                Behavior on color { ColorAnimation { duration: Theme.Motion.standard } }
                            }
                        }

                        Text {
                            text: root.phaseLine
                            color: root.textPrimary
                            font.pixelSize: root.s(12)
                            font.family: "M PLUS 2"
                            font.weight: Font.Medium
                            font.letterSpacing: 0.3
                        }

                        Rectangle {
                            visible: root.nextLine !== ""
                            implicitWidth: Math.max(2, root.s(3))
                            implicitHeight: implicitWidth
                            radius: implicitWidth / 2
                            color: root.textDisabled
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: root.nextLine !== ""
                            text: root.nextLine
                            color: root.textTertiary
                            font.pixelSize: root.s(12)
                            font.family: "M PLUS 2"
                            font.letterSpacing: 0.3
                            elide: Text.ElideRight
                        }
                    }
                }

                // The white point now: the number in the text colour, warmed only slightly; the
                // swatch carries the colour itself.
                ColumnLayout {
                    Layout.alignment: Qt.AlignTop | Qt.AlignRight
                    spacing: root.s(2)

                    RowLayout {
                        id: kelvinRow
                        Layout.alignment: Qt.AlignRight
                        spacing: root.s(4)

                        property real shownKelvin: root.engine.effectiveKelvin
                        Behavior on shownKelvin {
                            enabled: root.springy
                            NumberAnimation { duration: Theme.Motion.slow; easing.type: Theme.Motion.easeOut }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.rightMargin: root.s(5)
                            visible: root.engine.online
                            implicitWidth: root.s(10)
                            implicitHeight: implicitWidth
                            radius: implicitWidth / 2
                            color: root.engine.kelvinColor(kelvinRow.shownKelvin)
                            border.width: 1
                            border.color: root.inkAt(0.3)
                        }

                        Text {
                            id: kelvinNumber
                            Layout.alignment: Qt.AlignBaseline
                            text: root.engine.online ? String(Math.round(kelvinRow.shownKelvin / 10) * 10) : "—"
                            color: root.mixColor(root.textPrimary, root.warmColor,
                                root.engine.nightActive ? 0.24 * root.engine.nightLevel : 0)
                            font.pixelSize: root.s(22)
                            font.family: metropolisBold.name
                            font.features: ({ "tnum": 1 })
                            Behavior on color { ColorAnimation { duration: Theme.Motion.standard } }
                        }

                        Text {
                            Layout.alignment: Qt.AlignBaseline
                            visible: root.engine.online
                            text: "K"
                            color: root.textSecondary
                            font.pixelSize: root.s(13)
                            font.family: metropolisBold.name
                        }
                    }

                    Hint {
                        Layout.alignment: Qt.AlignRight
                        text: "white point now"
                        font.pixelSize: root.s(10)
                        font.letterSpacing: 0.6
                    }
                }
            }

            // ---- Off / Automatic / On
            Item {
                id: choices
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: root.s(16)
                readonly property int segmentWidth: root.s(112)
                implicitWidth: 3 * segmentWidth
                implicitHeight: root.s(34)

                readonly property var modes: ["off", "auto", "on"]
                readonly property int selectedIndex: Math.max(0, modes.indexOf(root.engine.mode))
                readonly property int hoveredIndex: pointer.hovered
                    ? Math.min(2, Math.max(0, Math.floor(pointer.point.position.x / segmentWidth))) : -1

                HoverHandler { id: pointer }

                SymbioteSelector {
                    id: symbiote
                    readonly property real margin: root.s(12)
                    x: -margin
                    y: -margin
                    width: choices.width + 2 * margin
                    height: choices.height + 2 * margin
                    pad: margin
                    segmentWidth: choices.segmentWidth
                    rowHeight: choices.height
                    selectedIndex: choices.selectedIndex
                    hoverIndex: choices.hoveredIndex
                    cursorX: pointer.hovered ? pointer.point.position.x + margin : 0
                    open: root.isOpen
                    labels: ["Off", "Automatic", "On"]
                    labelEnabled: [true, true, true]
                    textColor: root.textPrimary
                    baseColor: root.glowColor
                    fontFamily: metropolisBold.name
                    fontSize: root.s(14)
                    underlineWidth: root.s(14)
                    underlineHeight: root.s(2.5)
                    // This panel holds many controls; a softer halo keeps the selector from
                    // outshining them. The Battery Profile panel keeps the full glow.
                    glow: 0.35
                }

                Repeater {
                    model: ["Off", "Automatic", "On"]
                    delegate: AbstractButton {
                        id: option
                        required property int index
                        required property string modelData
                        text: modelData
                        enabled: root.engine.online
                        Accessible.checkable: true
                        Accessible.checked: choices.selectedIndex === index
                        hoverEnabled: true
                        x: index * choices.segmentWidth
                        width: choices.segmentWidth
                        height: choices.height
                        contentItem: Item {}
                        background: Rectangle {
                            radius: height / 2
                            color: "transparent"
                            border.width: option.visualFocus ? 1 : 0
                            border.color: root.selectionColor
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        onClicked: {
                            symbiote.press(option.index)
                            root.engine.setMode(choices.modes[option.index])
                            root.modeManager.bump()
                        }
                    }
                }
            }

            // ---- intensity
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: root.s(18)
                spacing: root.columnGap

                RowLabel { text: "Intensity" }

                GradientSlider {
                    Layout.fillWidth: true
                    enabled: root.engine.online
                    value: root.engine.intensity
                    c0: root.coolColor
                    c1: root.engine.kelvinColor(3600)
                    c2: root.engine.kelvinColor(2000)
                    onMoved: v => root.engine.preview({ nightLight: { intensity: v } })
                    onCommitted: v => root.engine.commit({ nightLight: { intensity: v } })
                }
            }

            // ---- schedule
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: root.s(10)
                spacing: root.columnGap
                opacity: root.engine.mode === "auto" ? 1 : 0.55
                Behavior on opacity { NumberAnimation { duration: Theme.Motion.standard } }

                RowLabel { text: "Schedule" }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.s(8)

                    TimeChip {
                        value: root.engine.startTime
                        other: root.engine.endTime
                        enabled: root.engine.online
                        onEdited: v => root.engine.setSchedule(v, root.engine.endTime)
                    }

                    Text {
                        text: "→"
                        color: root.textTertiary
                        font.pixelSize: root.s(13)
                    }

                    TimeChip {
                        value: root.engine.endTime
                        other: root.engine.startTime
                        enabled: root.engine.online
                        onEdited: v => root.engine.setSchedule(root.engine.startTime, v)
                    }

                    Hint {
                        Layout.leftMargin: root.s(8)
                        Layout.fillWidth: true
                        text: root.engine.nightLight ? root.engine.nightLight.transitionMinutes + " min fade in and out" : ""
                        elide: Text.ElideRight
                    }
                }
            }

            Divider { Layout.topMargin: root.s(16) }

            // ---- colour profiles
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: root.s(14)

                Text {
                    text: "Colour profile"
                    color: root.textPrimary
                    font.pixelSize: root.s(12)
                    font.family: "M PLUS 2"
                    font.weight: Font.Medium
                    font.letterSpacing: 0.4
                }
                Item { Layout.fillWidth: true }
                Hint {
                    // Game Mode can show its own profile without changing the saved choice.
                    visible: root.engine.online && root.engine.shownProfile !== root.engine.profile
                    text: "Game Mode is showing " + (root.profileNames[root.engine.shownProfile] || "")
                }
            }

            Item {
                id: cards
                Layout.fillWidth: true
                Layout.topMargin: root.s(12)
                readonly property real gap: root.s(10)
                readonly property real cardWidth: (width - 5 * gap) / 6
                readonly property real cardHeight: Math.round(cardWidth * 0.6)
                readonly property real labelGap: root.s(9)
                readonly property real labelHeight: root.s(16)
                readonly property int selectedIndex: root.engine.profileIds.indexOf(root.engine.profile)
                implicitHeight: mark.y + mark.height
                enabled: root.engine.online
                opacity: enabled ? 1 : 0.5

                // The preview photo, decoded once at a card's size in device pixels and drawn by all
                // six cards as their shared texture.
                Image {
                    id: previewScene
                    visible: false
                    source: Qt.resolvedUrl("../../assets/textures/profile-preview.jpg")
                    sourceSize: Qt.size(Math.ceil(cards.cardWidth * Screen.devicePixelRatio),
                        Math.ceil(cards.cardHeight * Screen.devicePixelRatio))
                }

                // The selection springs between cards: a soft wash of the accent through a narrow
                // gap, a fine ring around it, and the selector's underline under the name.
                Item {
                    id: ring
                    readonly property real pad: root.s(4)
                    property real targetX: Math.max(0, cards.selectedIndex) * (cards.cardWidth + cards.gap)
                    property real slideX: targetX
                    Behavior on slideX { enabled: root.springy; SpringAnimation { spring: 3.4; damping: 0.36; epsilon: 0.25 } }
                    visible: cards.selectedIndex >= 0
                    x: slideX - pad
                    y: -pad
                    width: cards.cardWidth + 2 * pad
                    height: cards.cardHeight + 2 * pad

                    Rectangle {
                        anchors.fill: parent
                        radius: root.s(Theme.Motion.radiusSmall) + ring.pad
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: root.s(Theme.Motion.radiusSmall) + ring.pad
                        color: "transparent"
                        border.width: Math.max(1, root.s(1.5))
                        border.color: root.selectionColor
                    }
                }

                Repeater {
                    model: root.engine.profileIds
                    delegate: PreviewCard {
                        scene: previewScene
                        x: index * (cards.cardWidth + cards.gap)
                        cardWidth: cards.cardWidth
                        cardHeight: cards.cardHeight
                        labelGap: cards.labelGap
                        labelHeight: cards.labelHeight
                    }
                }

                Rectangle {
                    id: mark
                    visible: ring.visible
                    width: root.s(14)
                    height: Math.max(2, root.s(2.5))
                    radius: height / 2
                    x: ring.slideX + (cards.cardWidth - width) / 2
                    y: cards.cardHeight + cards.labelGap + cards.labelHeight + root.s(3)
                    color: root.accentColor
                }
            }

            // The note sits under the chosen card and travels with the selection, clamped to the row.
            Item {
                Layout.fillWidth: true
                Layout.topMargin: root.s(6)
                implicitHeight: note.implicitHeight

                Hint {
                    id: note
                    readonly property real center: ring.visible ? ring.slideX + cards.cardWidth / 2 : parent.width / 2
                    width: Math.min(implicitWidth, parent.width)
                    x: Math.max(0, Math.min(parent.width - width, center - width / 2))
                    text: root.profileNotes[root.engine.profile] || ""
                    color: root.textSecondary
                    elide: Text.ElideRight
                }
            }

            // ---- Custom: grows the panel; hidden rows take no space
            ColumnLayout {
                id: customBox
                Layout.fillWidth: true
                Layout.topMargin: root.s(12)
                spacing: root.s(4)
                visible: root.customOpen || opacity > 0.01
                opacity: root.customOpen ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.Motion.standard; easing.type: Theme.Motion.easeOut } }

                readonly property var c: root.engine.custom || ({ temperature: 6500, saturation: 1, contrast: 1, gamma: 1, brightness: 1 })

                // A constant model: colours come from customStops(), so a theme change restyles the
                // rows instead of rebuilding them.
                Repeater {
                    model: [
                        { key: "temperature", label: "Warmth", from: 3000, to: 9000, step: 50, reversed: true },
                        { key: "saturation", label: "Saturation", from: 0, to: 1.5, step: 0.01, reversed: false },
                        { key: "contrast", label: "Contrast", from: 0.8, to: 1.2, step: 0.01, reversed: false },
                        { key: "gamma", label: "Gamma", from: 0.8, to: 1.2, step: 0.01, reversed: false },
                        { key: "brightness", label: "Brightness", from: 0.5, to: 1, step: 0.01, reversed: false }
                    ]
                    delegate: RowLayout {
                        id: customRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: root.columnGap

                        RowLabel { text: customRow.modelData.label }

                        GradientSlider {
                            Layout.fillWidth: true
                            from: customRow.modelData.from
                            to: customRow.modelData.to
                            stepSize: customRow.modelData.step
                            reversed: customRow.modelData.reversed
                            value: customBox.c[customRow.modelData.key]
                            readonly property var stops: root.customStops(customRow.modelData.key)
                            c0: stops[0]
                            c1: stops[1]
                            c2: stops[2]
                            formatter: v => root.customFormat(customRow.modelData.key, v)
                            function patch(v) {
                                const p = {}
                                p[customRow.modelData.key] = v
                                return { custom: p }
                            }
                            onMoved: v => root.engine.preview(patch(v))
                            onCommitted: v => root.engine.commit(patch(v))
                        }
                    }
                }

                Hint {
                    Layout.fillWidth: true
                    Layout.topMargin: root.s(2)
                    text: "Warmth, brightness and reduced saturation run in the display hardware; contrast, gamma and extra saturation use a light screen shader."
                    wrapMode: Text.WordWrap
                }
            }

            Divider { Layout.topMargin: root.s(14) }

            // ---- Game Mode policy: preferences, so they stay in the grid
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: root.s(12)
                spacing: root.columnGap

                RowLabel { text: "Game Mode" }

                PanelSwitch {
                    text: "Pause shader effects"
                    checked: root.engine.pauseShaderInGameMode
                    enabled: root.engine.online
                    onFlipped: value => root.engine.setGameModePolicy("pauseShader", value)
                }

                PanelSwitch {
                    Layout.leftMargin: root.s(12)
                    text: "Use the Gaming profile"
                    checked: root.engine.gamingProfileInGameMode
                    enabled: root.engine.online
                    onFlipped: value => root.engine.setGameModePolicy("gamingProfile", value)
                }

                Item { Layout.fillWidth: true }
            }

            Item { Layout.fillHeight: true }

            // ---- engine status and recovery, set apart in a darker well
            Item {
                Layout.fillWidth: true
                Layout.topMargin: root.s(22)
                implicitHeight: footerRow.implicitHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -root.s(12)
                    anchors.rightMargin: -root.s(12)
                    anchors.topMargin: -root.s(10)
                    anchors.bottomMargin: -root.s(10)
                    radius: root.s(Theme.Motion.radiusCard)
                    color: root.theme ? root.theme.surfaceInsetSubtle : Qt.rgba(0, 0, 0, 0.25)
                    border.width: 1
                    border.color: root.inkAt(0.06)
                }

                RowLayout {
                    id: footerRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: root.s(8)

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: root.s(6)
                        implicitHeight: implicitWidth
                        radius: implicitWidth / 2
                        color: root.backendHealthy ? root.textTertiary : root.dangerColor
                    }

                    Hint {
                        Layout.fillWidth: true
                        Layout.rightMargin: root.s(6)
                        text: root.backendText
                        color: root.backendHealthy ? root.textTertiary : root.mixColor(root.textSecondary, root.dangerColor, 0.6)
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    ActionPill {
                        text: "Retry"
                        visible: root.engine.online && root.engine.ctmStatus === "blocked"
                        onActivated: root.engine.retryBackend()
                    }
                    ActionPill {
                        text: root.engine.online ? "Restore defaults" : "Reconnect"
                        onActivated: root.engine.online ? root.engine.restoreDefaults() : root.engine.reconnectNow()
                    }
                    ActionPill {
                        text: "Reset to neutral"
                        danger: true
                        enabled: root.engine.online
                        onActivated: root.engine.resetNeutral()
                    }
                }
            }
        }
    }
}
