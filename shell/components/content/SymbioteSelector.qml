import QtQuick
import "../../lib" as Theme

// Liquid behind a three-way choice (power profiles, Night Light); the field itself is drawn by
// assets/shaders/symbiote.frag. Every moving part is a spring on a plain property: a cursor
// move or a change of option only retargets the springs, which keep their velocity, so the
// liquid redirects mid-flight instead of restarting. Once every spring has settled no uniform
// changes and the effect is not redrawn.
Item {
    id: root

    // Inset of the option row inside this item; the margin holds the bowed tendrils and the glow.
    property real pad: 12
    property real segmentWidth: 118
    property real rowHeight: 34
    property int selectedIndex: 1
    // The option the liquid should flow to, or -1 to rest on the selected one.
    property int hoverIndex: -1
    // Cursor x in this item's coordinates, used only while hoverIndex >= 0.
    property real cursorX: 0
    property bool open: true
    property var labels: []
    property var labelEnabled: [true, true, true]
    property color textColor: "white"
    property string fontFamily: ""
    property real fontSize: 14
    property real underlineWidth: 14
    property real underlineHeight: 2.5
    // Strength of the halo outside the liquid and of its lit rim; 1 is the full look. A panel with
    // many other controls can soften it so the selector does not outshine them.
    property real glow: 1.0
    // The theme colour the liquid takes its hue from (callers pass theme.glowPrimary, which
    // cross-fades on a wallpaper change). Crimson #DC143C gives the original design tones.
    property color baseColor: root.refBody

    // ---- tones: the crimson design ramp turned to the hue of baseColor

    readonly property color refBody: "#dc143c"
    // core, deep, body, intense, highlight, shadow, ink, specular tint
    readonly property var refTones: ["#45000d", "#800018", "#dc143c", "#ef2345", "#ff667a", "#210006", "#050001", "#ffdbe0"]

    function luma(c) {
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
    }
    // Keeps each reference tone's luminance, so the liquid, its rim and the inked labels hold the
    // contrast they were tuned for whatever the hue: a green or a blue at crimson's HSL lightness
    // would glare or sink into the panel. HSL is linear in lightness on either side of 0.5, so the
    // lightness with a given luminance has a closed form.
    function tone(ref, hueShift, satScale, grey) {
        const h = grey ? 0 : (hueShift + ref.hslHue + 1) % 1
        const s = grey ? 0 : Math.min(1, ref.hslSaturation * satScale)
        const target = luma(ref)
        const mid = luma(Qt.hsla(h, s, 0.5, 1))
        const l = target <= mid ? 0.5 * target / mid : 0.5 + 0.5 * (target - mid) / (1 - mid)
        return Qt.hsla(h, s, Math.max(0, Math.min(1, l)), 1)
    }
    readonly property var tones: {
        const c = root.baseColor
        const grey = c.hslHue < 0 || c.hslSaturation <= 0
        const hueShift = grey ? 0 : c.hslHue - refBody.hslHue
        const satScale = grey ? 0 : c.hslSaturation / refBody.hslSaturation
        return refTones.map(hex => root.tone(Qt.color(hex), hueShift, satScale, grey))
    }

    readonly property bool springy: !Theme.Motion.reduced
    function centerOf(i) { return pad + segmentWidth * (i + 0.5) }

    readonly property int restIndex: hoverIndex >= 0 ? hoverIndex : selectedIndex
    readonly property real restX: centerOf(restIndex)
    // Tips reach toward the real cursor; the body settles on the option itself.
    readonly property real reachX: hoverIndex >= 0
        ? restX + Math.max(-0.5 * segmentWidth, Math.min(0.5 * segmentWidth, cursorX - restX)) * 0.4
        : restX
    // Matter enters from, and retracts to, the end of the row nearest the bar button.
    readonly property real seedX: width - pad * 0.5

    property bool emerged: false
    Component.onCompleted: Qt.callLater(() => root.emerged = true)
    readonly property bool shown: emerged && open
    readonly property real goal: shown ? reachX : seedX
    readonly property real bodyGoal: shown ? restX : seedX

    property real grow: shown ? 1 : 0
    Behavior on grow {
        enabled: root.springy
        SpringAnimation { spring: root.shown ? 3.4 : 9; damping: root.shown ? 0.36 : 0.8; epsilon: 0.003 }
    }

    // The body trails the tips, so the mass is drawn out into the tendrils and absorbed at the far end.
    property real bodyX: bodyGoal
    Behavior on bodyX { enabled: root.springy; SpringAnimation { spring: 1.8; damping: 0.48; epsilon: 0.2 } }

    // Tendril tips spread a little around the goal, each with its own speed.
    readonly property real fan: 0.07 * segmentWidth
    property real tip0: goal - 1.6 * fan
    property real tip1: goal + 1.2 * fan
    property real tip2: goal - 0.3 * fan
    property real tip3: goal + 0.6 * fan
    Behavior on tip0 { enabled: root.springy; SpringAnimation { spring: 5.6; damping: 0.30; epsilon: 0.2 } }
    Behavior on tip1 { enabled: root.springy; SpringAnimation { spring: 4.4; damping: 0.34; epsilon: 0.2 } }
    Behavior on tip2 { enabled: root.springy; SpringAnimation { spring: 6.6; damping: 0.38; epsilon: 0.2 } }
    Behavior on tip3 { enabled: root.springy; SpringAnimation { spring: 3.8; damping: 0.28; epsilon: 0.2 } }

    // Control points lag between body and tip: the curve whips as the tip changes direction.
    property real ctrl0: goal
    property real ctrl1: goal
    property real ctrl2: goal
    property real ctrl3: goal
    Behavior on ctrl0 { enabled: root.springy; SpringAnimation { spring: 2.9; damping: 0.40; epsilon: 0.2 } }
    Behavior on ctrl1 { enabled: root.springy; SpringAnimation { spring: 2.5; damping: 0.36; epsilon: 0.2 } }
    Behavior on ctrl2 { enabled: root.springy; SpringAnimation { spring: 3.4; damping: 0.44; epsilon: 0.2 } }
    Behavior on ctrl3 { enabled: root.springy; SpringAnimation { spring: 2.2; damping: 0.34; epsilon: 0.2 } }

    // The underline follows the profile the system has confirmed, never the hover.
    property real selX: centerOf(selectedIndex)
    Behavior on selX { enabled: root.springy; SpringAnimation { spring: 4.0; damping: 0.4; epsilon: 0.2 } }

    // ---- click: contraction, controlled expansion and a light ring

    property real squeeze: 0
    property real pulse: 0
    property real pulsePhase: 0
    property real pulseX: centerOf(selectedIndex)

    function press(index) {
        if (!springy)
            return
        pulseX = centerOf(index)
        clickAnim.restart()
    }

    ParallelAnimation {
        id: clickAnim
        SequentialAnimation {
            NumberAnimation { target: root; property: "squeeze"; to: -1; duration: 70; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "squeeze"; to: 0.45; duration: 200; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "squeeze"; to: 0; duration: 140; easing.type: Easing.InOutSine }
        }
        SequentialAnimation {
            PauseAnimation { duration: 60 }
            ParallelAnimation {
                NumberAnimation { target: root; property: "pulsePhase"; from: 0; to: 1; duration: 380; easing.type: Easing.OutCubic }
                SequentialAnimation {
                    NumberAnimation { target: root; property: "pulse"; to: 1; duration: 90; easing.type: Easing.OutQuad }
                    NumberAnimation { target: root; property: "pulse"; to: 0; duration: 290; easing.type: Easing.InCubic }
                }
            }
        }
    }

    // ---- labels, drawn into a texture so the shader can ink them where the liquid lies

    Item {
        id: labelLayer
        anchors.fill: parent
        visible: false
        Repeater {
            model: root.labels
            Text {
                required property int index
                required property string modelData
                x: root.pad + index * root.segmentWidth
                y: root.pad
                width: root.segmentWidth
                height: root.rowHeight
                text: modelData
                color: root.textColor
                opacity: !root.labelEnabled[index] ? 0.4 : index === root.selectedIndex ? 1 : 0.72
                Behavior on opacity { NumberAnimation { duration: Theme.Motion.micro } }
                font.family: root.fontFamily
                font.weight: Font.Bold
                font.pixelSize: root.fontSize
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    ShaderEffectSource {
        id: labelTexture
        sourceItem: labelLayer
        hideSource: true
        live: true
        visible: false
    }

    ShaderEffect {
        anchors.fill: parent
        blending: true

        property size areaSize: Qt.size(width, height)
        property real midY: root.pad + root.rowHeight / 2
        property real radius: root.rowHeight * 0.47
        property real halfLength: Math.max(0, root.segmentWidth * 0.43 - root.rowHeight * 0.47)
        property real grow: Math.max(0, root.grow)
        property real bodyX: root.bodyX
        property vector4d tipX: Qt.vector4d(root.tip0, root.tip1, root.tip2, root.tip3)
        property vector4d ctrlX: Qt.vector4d(root.ctrl0, root.ctrl1, root.ctrl2, root.ctrl3)
        property vector4d centers: Qt.vector4d(root.centerOf(0), root.centerOf(1), root.centerOf(2), 0)
        property real spacing: root.segmentWidth
        property real selX: root.selX
        property size underline: Qt.size(root.underlineWidth / 2, root.underlineHeight / 2)
        property real underlineY: root.pad + root.rowHeight - root.underlineHeight / 2 - root.rowHeight * 0.12
        property real squeeze: root.squeeze
        property real pulse: root.pulse
        property real pulsePhase: root.pulsePhase
        property real pulseX: root.pulseX
        property real aa: 1.2
        property real glowGain: root.glow
        property color toneCore: root.tones[0]
        property color toneDeep: root.tones[1]
        property color toneBody: root.tones[2]
        property color toneIntense: root.tones[3]
        property color toneHighlight: root.tones[4]
        property color toneShadow: root.tones[5]
        property color toneInk: root.tones[6]
        property color toneSpec: root.tones[7]
        property variant labels: labelTexture

        fragmentShader: Qt.resolvedUrl("../../assets/shaders/symbiote.frag.qsb")
    }
}
