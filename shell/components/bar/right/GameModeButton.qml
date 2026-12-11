import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import "../../../lib" as Theme

// The controller is two articulated halves drawn in a 24-unit space. Hover springs them apart
// around an energy core; switching Game Mode on compresses, locks and runs a charge around the
// shell, switching it off drains that charge back out. Every motion is a spring or a one-shot
// that starts from the current value, so any interruption continues from where the icon is.
AbstractButton {
    id: root
    required property var theme
    required property var modeManager

    implicitWidth: modeManager.barScale(24)
    implicitHeight: implicitWidth
    Layout.alignment: Qt.AlignVCenter
    padding: modeManager.barScale(2)
    hoverEnabled: true
    Accessible.name: "Game Mode"
    Accessible.checkable: true
    Accessible.checked: Theme.Motion.gameMode

    // Plain bindings rather than readonly, so a preview can drive them; the bar keeps the live state.
    property bool engaged: Theme.Motion.gameMode
    // Game Mode itself zeroes the shell's motion; only the user's own setting silences these one-shots.
    readonly property bool userReduced: !!(Theme.Motion.settings && Theme.Motion.settings.reduceMotion)
    readonly property bool springy: !Theme.Motion.reduced

    readonly property color baseColor: theme ? theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.9)
    readonly property color accentColor: theme ? theme.accent : Qt.rgba(0.86, 0.08, 0.24, 1)

    function mixColor(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
    }
    function bump(t, c, w) {
        const u = (t - c) / w
        return Math.exp(-u * u)
    }

    // ---- hover: three springs with different stiffness, so the parts arrive one after another

    property real hoverTarget: hovered ? 1 : 0
    property real spreadT: hoverTarget
    property real innerT: hoverTarget
    property real coreT: hoverTarget
    Behavior on spreadT { enabled: root.springy; SpringAnimation { spring: 5.2; damping: 0.34; epsilon: 0.002 } }
    Behavior on innerT { enabled: root.springy; SpringAnimation { spring: 2.8; damping: 0.42; epsilon: 0.002 } }
    Behavior on coreT { enabled: root.springy; SpringAnimation { spring: 4.2; damping: 0.26; epsilon: 0.002 } }

    // A quick inward flinch before the halves part; additive and zero at both ends, so it never jumps.
    property real nudge: 0
    SequentialAnimation {
        id: flinch
        NumberAnimation { target: root; property: "nudge"; to: 1; duration: 55; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "nudge"; to: 0; duration: 150; easing.type: Easing.InOutCubic }
    }
    onHoverTargetChanged: if (hoverTarget > 0.5 && springy && !flinch.running) flinch.start()

    // ---- power: driven by the real state file, never by the click

    // Seeded once from the state at load; after that only the power animations write them.
    property real lit: 0                        // outline colour, 0 = text, 1 = accent
    property real litPad: 0
    property real litA: 0
    property real litB: 0
    Component.onCompleted: lit = litPad = litA = litB = engaged ? 1 : 0
    property real trace: 0                      // accent charge drawn along the shell, 0..1
    property real traceAlpha: 0
    property real head: 0                       // the bright front of the charge
    property real squash: 0                     // additive scale
    property real lock: 0                       // halves pressed together

    onEngagedChanged: {
        powerUp.stop()
        powerDown.stop()
        if (userReduced) {
            lit = litPad = litA = litB = engaged ? 1 : 0
            trace = traceAlpha = head = squash = lock = 0
            return
        }
        if (engaged) powerUp.start()
        else powerDown.start()
    }

    ParallelAnimation {
        id: powerUp
        // Compression, then the halves lock with a hard snap.
        SequentialAnimation {
            NumberAnimation { target: root; property: "squash"; to: -0.14; duration: 70; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "squash"; to: 0.07; duration: 110; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "squash"; to: 0; duration: 160; easing.type: Easing.InOutSine }
        }
        SequentialAnimation {
            NumberAnimation { target: root; property: "lock"; to: 1; duration: 70; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "lock"; to: 0; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
        }
        // The charge runs from the top seam around both halves and meets underneath.
        SequentialAnimation {
            PropertyAction { target: root; property: "traceAlpha"; value: 1 }
            PauseAnimation { duration: 60 }
            ParallelAnimation {
                NumberAnimation { target: root; property: "trace"; from: 0; to: 1; duration: 340; easing.type: Easing.InOutCubic }
                NumberAnimation { target: root; property: "head"; from: 0; to: 1; duration: 340; easing.type: Easing.InOutCubic }
            }
            NumberAnimation { target: root; property: "lit"; to: 1; duration: 90 }
            NumberAnimation { target: root; property: "traceAlpha"; to: 0; duration: 160; easing.type: Easing.OutCubic }
            PropertyAction { target: root; property: "trace"; value: 0 }
            PropertyAction { target: root; property: "head"; value: 0 }
        }
        // Controls light one after another as the charge passes them.
        SequentialAnimation {
            PauseAnimation { duration: 150 }
            NumberAnimation { target: root; property: "litPad"; to: 1; duration: 150; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: 230 }
            NumberAnimation { target: root; property: "litA"; to: 1; duration: 150; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: 300 }
            NumberAnimation { target: root; property: "litB"; to: 1; duration: 150; easing.type: Easing.OutCubic }
        }
    }

    ParallelAnimation {
        id: powerDown
        // The accent outline hands over to the charge, which then drains back to the top seam.
        SequentialAnimation {
            PropertyAction { target: root; property: "trace"; value: 1 }
            PropertyAction { target: root; property: "traceAlpha"; value: 1 }
            PropertyAction { target: root; property: "lit"; value: 0 }
            NumberAnimation { target: root; property: "trace"; to: 0; duration: 420; easing.type: Easing.InOutCubic }
            PropertyAction { target: root; property: "traceAlpha"; value: 0 }
        }
        SequentialAnimation {
            NumberAnimation { target: root; property: "litB"; to: 0; duration: 140; easing.type: Easing.InCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: 70 }
            NumberAnimation { target: root; property: "litA"; to: 0; duration: 140; easing.type: Easing.InCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: 140 }
            NumberAnimation { target: root; property: "litPad"; to: 0; duration: 160; easing.type: Easing.InCubic }
        }
        // A tired sag as the power leaves, then it settles back to rest.
        SequentialAnimation {
            NumberAnimation { target: root; property: "squash"; to: -0.07; duration: 240; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "squash"; to: 0; duration: 260; easing.type: Easing.InOutSine }
        }
    }

    // ---- geometry

    readonly property real spread: 2.0 * spreadT - 0.38 * nudge - 0.45 * lock
    readonly property real tilt: 5.5 * spreadT
    readonly property color outlineColor: mixColor(baseColor, accentColor, lit)
    readonly property string leftPath: "M 12 6.3 H 7.3 C 5 6.3 3.8 7.9 3.3 10.3 L 2.35 15.3 C 1.85 18.3 4.3 19.6 6.2 17.7 L 8.6 15.4 H 12"
    readonly property string rightPath: "M 12 6.3 H 16.7 C 19 6.3 20.2 7.9 20.7 10.3 L 21.65 15.3 C 22.15 18.3 19.7 19.6 17.8 17.7 L 15.4 15.4 H 12"
    // Length of one half's path in units of the 1.8 stroke, for the dash-trimmed charge.
    readonly property real halfLength: 30 / 1.8

    opacity: engaged || hoverTarget > 0.5 || visualFocus ? 1 : 0.65
    Behavior on opacity { NumberAnimation { duration: Theme.Motion.micro } }

    contentItem: Item {
        id: frame

        Item {
            id: canvas
            width: 24
            height: 24
            transformOrigin: Item.TopLeft
            scale: frame.width / 24

            Item {
                id: body
                anchors.fill: parent
                property real pressScale: root.down ? 0.9 : 1
                scale: pressScale * (1 + root.squash) * (1 - 0.05 * root.nudge)
                Behavior on pressScale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                // Energy core between the halves: it only exists while there is a gap to fill.
                Shape {
                    id: core
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property real gap: Math.max(0, root.spread)
                    opacity: Math.min(1, gap * 1.4) * Math.max(root.coreT, 0)
                    visible: opacity > 0.01
                    // A soft halo: the light the core throws on the gap, not a glow effect pass.
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: 12; centerY: 10.85; centerRadius: 3.2
                            focalX: 12; focalY: 10.85
                            GradientStop { position: 0; color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55) }
                            GradientStop { position: 1; color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0) }
                        }
                        startX: 12 + 3.2; startY: 10.85
                        PathArc { x: 12 - 3.2; y: 10.85; radiusX: 3.2; radiusY: 3.2 }
                        PathArc { x: 12 + 3.2; y: 10.85; radiusX: 3.2; radiusY: 3.2 }
                    }
                    ShapePath {
                        strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.85)
                        strokeWidth: 0.7
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        startX: 12 - core.gap * 0.95; startY: 10.85
                        PathLine { x: 12 + core.gap * 0.95; y: 10.85 }
                    }
                    ShapePath {
                        id: diamond
                        strokeColor: "transparent"
                        fillColor: root.mixColor(root.accentColor, Qt.rgba(1, 1, 1, 1), 0.25)
                        readonly property real r: 1.25 * Math.max(0, root.coreT)
                        startX: 12; startY: 10.85 - diamond.r
                        PathLine { x: 12 + diamond.r * 0.8; y: 10.85 }
                        PathLine { x: 12; y: 10.85 + diamond.r }
                        PathLine { x: 12 - diamond.r * 0.8; y: 10.85 }
                        PathLine { x: 12; y: 10.85 - diamond.r }
                    }
                }

                // Left half and its d-pad.
                Item {
                    anchors.fill: parent
                    transform: [
                        Rotation { origin.x: 5; origin.y: 17.6; angle: -root.tilt },
                        Translate { x: -root.spread }
                    ]

                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: root.outlineColor
                            strokeWidth: 1.8
                            fillColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14 * root.lit)
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg { path: root.leftPath }
                        }
                        ShapePath {
                            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, root.traceAlpha)
                            strokeWidth: 1.8
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [Math.max(0.001, root.halfLength * root.trace), root.halfLength * 2]
                            PathSvg { path: root.leftPath }
                        }
                        // The bright front of the charge.
                        ShapePath {
                            strokeColor: Qt.rgba(1, 1, 1, 0.9 * Math.sin(Math.PI * root.head))
                            strokeWidth: 1.1
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [0.9, root.halfLength * 3]
                            dashOffset: -(root.halfLength * root.head * 1.8 - 0.9) / 1.1
                            PathSvg { path: root.leftPath }
                        }
                    }

                    Shape {
                        id: dpad
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        readonly property real pop: 0.3 * root.bump(root.innerT, 0.55, 0.22) + 0.35 * root.bump(root.litPad, 0.5, 0.25)
                        transform: [
                            Scale { origin.x: 7.5; origin.y: 10.85; xScale: 1 + dpad.pop; yScale: 1 + dpad.pop },
                            Rotation { origin.x: 7.5; origin.y: 10.85; angle: 90 * root.innerT },
                            Translate { x: -0.35 * root.innerT }
                        ]
                        ShapePath {
                            strokeColor: root.mixColor(root.baseColor, root.accentColor, root.litPad)
                            strokeWidth: 1.7
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathSvg { path: "M 5.65 10.85 H 9.35 M 7.5 9 V 12.7" }
                        }
                    }
                }

                // Right half and its two face buttons.
                Item {
                    anchors.fill: parent
                    transform: [
                        Rotation { origin.x: 19; origin.y: 17.6; angle: root.tilt },
                        Translate { x: root.spread }
                    ]

                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: root.outlineColor
                            strokeWidth: 1.8
                            fillColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14 * root.lit)
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg { path: root.rightPath }
                        }
                        ShapePath {
                            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, root.traceAlpha)
                            strokeWidth: 1.8
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [Math.max(0.001, root.halfLength * root.trace), root.halfLength * 2]
                            PathSvg { path: root.rightPath }
                        }
                        ShapePath {
                            strokeColor: Qt.rgba(1, 1, 1, 0.9 * Math.sin(Math.PI * root.head))
                            strokeWidth: 1.1
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [0.9, root.halfLength * 3]
                            dashOffset: -(root.halfLength * root.head * 1.8 - 0.9) / 1.1
                            PathSvg { path: root.rightPath }
                        }
                    }

                    Repeater {
                        model: [
                            { x: 15.9, y: 12.05, dx: -0.45, dy: 0.45, at: 0.45, lit: "litA" },
                            { x: 18.15, y: 9.75, dx: 0.45, dy: -0.45, at: 0.62, lit: "litB" }
                        ]
                        Shape {
                            id: faceButton
                            required property var modelData
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            readonly property real litT: modelData.lit === "litA" ? root.litA : root.litB
                            readonly property real pop: 0.45 * root.bump(root.innerT, modelData.at, 0.2) + 0.5 * root.bump(litT, 0.5, 0.25)
                            transform: [
                                Scale {
                                    origin.x: faceButton.modelData.x; origin.y: faceButton.modelData.y
                                    xScale: 1 + faceButton.pop; yScale: 1 + faceButton.pop
                                },
                                Translate { x: faceButton.modelData.dx * root.innerT; y: faceButton.modelData.dy * root.innerT }
                            ]
                            ShapePath {
                                strokeColor: "transparent"
                                fillColor: root.mixColor(root.baseColor, root.accentColor, faceButton.litT)
                                startX: faceButton.modelData.x + 1.05; startY: faceButton.modelData.y
                                PathArc { x: faceButton.modelData.x - 1.05; y: faceButton.modelData.y; radiusX: 1.05; radiusY: 1.05 }
                                PathArc { x: faceButton.modelData.x + 1.05; y: faceButton.modelData.y; radiusX: 1.05; radiusY: 1.05 }
                            }
                        }
                    }
                }
            }
        }
    }

    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onClicked: if (!toggle.running) toggle.running = true

    Process {
        id: toggle
        command: ["bash", Quickshell.shellDir + "/scripts/game-mode.sh"]
        onExited: Theme.Motion.gameModeFile.reload()
    }
}
