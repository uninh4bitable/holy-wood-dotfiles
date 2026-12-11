import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import "../common" as Common
import "../ui" as UI
import "../../lib" as Theme

Item {
    id: root

    required property var modeManager
    required property var recorder
    property var theme

    readonly property var requiredBarSize: ({
        "height": modeManager.scale(172),
        "leftMargin": modeManager.sideMargin(735),
        "rightMargin": modeManager.sideMargin(735),
        "topMargin": modeManager.normalBarSize.topMargin,
        "bottomMargin": modeManager.normalBarSize.bottomMargin
    })

    readonly property bool isOpen: modeManager.isMode("screen-recorder")
    readonly property string recState: recorder ? recorder.state : "idle"
    readonly property bool showActive: recorder ? recorder.live : false
    readonly property bool locked: !recorder || recorder.pendingAction !== ""

    // Shared with the bar button: one red for "on air" in every theme.
    readonly property color recordRed: Qt.rgba(0.97, 0.27, 0.33, 1)
    readonly property color pausedTint: Qt.rgba(0.98, 0.74, 0.38, 1)
    readonly property color textPrimary: theme ? theme.textPrimary : Qt.rgba(0.95, 0.95, 1.0, 0.95)
    readonly property color textSecondary: theme ? theme.textSecondary : Qt.rgba(0.72, 0.72, 0.82, 0.90)
    readonly property color textFaint: theme ? theme.textFaint : Qt.rgba(0.62, 0.62, 0.72, 0.90)
    readonly property color glow: theme ? theme.glowPrimary : Qt.rgba(0.65, 0.55, 0.85, 1)

    readonly property string geometryText: {
        const w = recorder ? recorder.monitorWidth : 0
        const h = recorder ? recorder.monitorHeight : 0
        return (w > 0 ? w + " × " + h + "  ·  " : "") + (recorder ? recorder.fps : 60) + " fps"
    }

    readonly property string encoderText: {
        if (!recorder || !recorder.encoder) return ""
        const codec = recorder.encoder.indexOf("h264") >= 0 ? "H.264" : recorder.encoder
        return codec + (recorder.gpu ? " · " + recorder.gpu : "")
    }

    readonly property string idleStatus: {
        if (!recorder) return ""
        if (recState === "error") return recorder.errorText
        if (recorder.probed && !recorder.available) return "missing " + recorder.missing.join(", ")
        return root.geometryText
    }
    readonly property bool idleStatusIsError: recState === "error" || (recorder && recorder.probed && !recorder.available)

    function primaryAction() {
        if (!recorder) return
        modeManager.bump()
        if (recorder.active) recorder.stop()
        else if (!recorder.live) recorder.start()
    }

    Timer {
        id: focusTimer
        interval: 100
        onTriggered: if (root.isOpen) focusScope.forceActiveFocus()
    }

    Component.onCompleted: {
        modeManager.registerMode("screen-recorder", root)
        if (root.isOpen) focusTimer.restart()
    }

    Connections {
        target: root.modeManager
        function onCurrentModeChanged() {
            if (root.isOpen) {
                focusTimer.restart()
            } else if (root.recorder) {
                // An error has been seen once the panel closes on it.
                root.recorder.dismissError()
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        z: 1
        enabled: root.isOpen
        hoverEnabled: true
        onClicked: modeManager.closeAllModes()
        onPositionChanged: if (root.isOpen) modeManager.bump()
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
        onClicked: modeManager.bump()
        onPositionChanged: modeManager.bump()
    }

    // A pill in the timer panel's voice, with a glyph slot ahead of its label.
    component Pill: Rectangle {
        id: pill

        property string label: ""
        property color tint: root.glow
        property bool outlined: false
        property bool busy: false
        default property alias glyph: glyphSlot.data
        signal activated()

        implicitWidth: pillRow.implicitWidth + root.modeManager.scale(30)
        implicitHeight: root.modeManager.scale(30)
        radius: height / 2
        color: outlined
            ? (pillMouse.containsMouse && enabled ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
            : Qt.rgba(tint.r, tint.g, tint.b, pillMouse.containsMouse && enabled ? 0.34 : 0.22)
        border.width: outlined ? 1 : 0
        border.color: Qt.rgba(root.textFaint.r, root.textFaint.g, root.textFaint.b, 0.35)
        opacity: enabled ? 1 : 0.45
        scale: pillMouse.pressed && !Theme.Motion.reduced ? 0.96 : 1

        Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: root.modeManager.scale(7)

            Item {
                id: glyphSlot
                Layout.preferredWidth: root.modeManager.scale(12)
                Layout.preferredHeight: root.modeManager.scale(12)
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: pill.label
                color: pill.outlined ? root.textSecondary : root.textPrimary
                font.pixelSize: root.modeManager.scale(13)
                font.weight: Font.Medium
                font.family: "M PLUS 2"
                font.letterSpacing: 0.5
            }
        }

        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pill.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                root.modeManager.bump()
                pill.activated()
            }
        }
    }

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
            y: focusScope.opacity > 0.5 ? 0 : modeManager.scale(8)
            Behavior on y { NumberAnimation { duration: Theme.Motion.gentle; easing.type: Easing.OutCubic } }
        }

        states: [
            State {
                name: "visible"
                when: root.isOpen
                PropertyChanges { target: focusScope; opacity: 1.0 }
            }
        ]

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

        Keys.onPressed: (event) => {
            if (root.isOpen) modeManager.bump()
            if (event.key === Qt.Key_Escape) {
                modeManager.closeAllModes()
                event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.primaryAction()
                event.accepted = true
            } else if (event.key === Qt.Key_Space && root.recorder && root.recorder.active) {
                root.recorder.togglePause()
                event.accepted = true
            } else if (event.key === Qt.Key_G && root.recorder && !root.recorder.live) {
                modeManager.switchMode("recordings")
                event.accepted = true
            }
        }

        // ---------------------------------------------------------------- ready to record

        ColumnLayout {
            id: idleLayout
            anchors.centerIn: parent
            spacing: modeManager.scale(10)
            opacity: root.showActive ? 0.0 : 1.0
            visible: opacity > 0.01
            enabled: !root.showActive

            transform: Translate {
                y: idleLayout.opacity > 0.5 ? 0 : -modeManager.scale(6)
                Behavior on y { NumberAnimation { duration: Theme.Motion.standard; easing.type: Easing.OutCubic } }
            }

            Behavior on opacity {
                NumberAnimation { duration: Theme.Motion.standard; easing.type: Easing.OutCubic }
            }

            Common.GlowText {
                Layout.alignment: Qt.AlignHCenter
                text: "screen recorder"
                color: root.textPrimary
                font.pixelSize: modeManager.scale(17)
                font.family: "M PLUS 2"
                font.weight: Font.Light
                font.letterSpacing: 1.5
                glowColor: Qt.rgba(root.glow.r, root.glow.g, root.glow.b, 0.55)
                glowSamples: 17
                glowRadius: 10
                glowSpread: 0.45
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: focusScope.width - modeManager.scale(40)
                spacing: modeManager.scale(7)

                // Only a problem earns a marker; the plain line is just what will be captured.
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: modeManager.scale(6)
                    Layout.preferredHeight: modeManager.scale(6)
                    radius: width / 2
                    visible: root.idleStatusIsError
                    color: root.theme ? root.theme.danger : root.recordRed
                }

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.maximumWidth: focusScope.width - modeManager.scale(60)
                    text: root.idleStatus
                    color: root.idleStatusIsError ? (root.theme ? root.theme.danger : root.recordRed) : root.textSecondary
                    font.pixelSize: modeManager.scale(11)
                    font.family: "M PLUS 2"
                    font.letterSpacing: 0.4
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: Theme.Motion.fast } }
                }
            }

            Pill {
                id: recordPill
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: modeManager.scale(136)
                Layout.preferredHeight: modeManager.scale(32)
                label: root.recState === "error" ? "Try again" : "Record"
                tint: root.recordRed
                enabled: !!root.recorder && !root.locked && (root.recorder.available || !root.recorder.probed)
                onActivated: root.primaryAction()

                Rectangle {
                    anchors.centerIn: parent
                    width: modeManager.scale(10)
                    height: width
                    radius: width / 2
                    color: root.recordRed
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: modeManager.scale(2)
                spacing: modeManager.scale(8)

                Common.Chip {
                    theme: root.theme
                    label: "system audio"
                    selected: root.recorder ? root.recorder.systemAudio : false
                    chipHeight: modeManager.scale(22)
                    hPadding: modeManager.scale(18)
                    fontSize: modeManager.scale(10)
                    iconSource: Quickshell.shellDir + "/assets/icons/volume-up.svg"
                    onClicked: {
                        modeManager.bump()
                        if (root.recorder) root.recorder.setSystemAudio(!root.recorder.systemAudio)
                    }
                }

                Common.Chip {
                    theme: root.theme
                    label: "microphone"
                    selected: root.recorder ? root.recorder.microphone : false
                    chipHeight: modeManager.scale(22)
                    hPadding: modeManager.scale(18)
                    fontSize: modeManager.scale(10)
                    iconSource: Quickshell.shellDir + "/assets/icons/mic.svg"
                    onClicked: {
                        modeManager.bump()
                        if (root.recorder) root.recorder.setMicrophone(!root.recorder.microphone)
                    }
                }

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: modeManager.scale(12)
                    color: Qt.rgba(root.textFaint.r, root.textFaint.g, root.textFaint.b, 0.25)
                }

                Common.Chip {
                    theme: root.theme
                    label: "recordings"
                    chipHeight: modeManager.scale(22)
                    hPadding: modeManager.scale(18)
                    fontSize: modeManager.scale(10)
                    iconSource: Quickshell.shellDir + "/assets/icons/chevron-right.svg"
                    onClicked: modeManager.switchMode("recordings")
                }
            }
        }

        // ---------------------------------------------------------------- recording

        ColumnLayout {
            id: activeLayout
            anchors.centerIn: parent
            spacing: modeManager.scale(6)
            opacity: root.showActive ? 1.0 : 0.0
            visible: opacity > 0.01
            enabled: root.showActive

            transform: Translate {
                y: activeLayout.opacity > 0.5 ? 0 : modeManager.scale(6)
                Behavior on y { NumberAnimation { duration: Theme.Motion.standard; easing.type: Easing.OutCubic } }
            }

            Behavior on opacity {
                NumberAnimation { duration: Theme.Motion.standard; easing.type: Easing.OutCubic }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: modeManager.scale(8)

                Item {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: modeManager.scale(12)
                    Layout.preferredHeight: modeManager.scale(12)

                    Rectangle {
                        id: stateDot
                        anchors.centerIn: parent
                        width: modeManager.scale(8)
                        height: width
                        radius: width / 2
                        color: root.recState === "paused" ? root.pausedTint : root.recordRed
                        opacity: root.recState === "recording" || root.recState === "paused" ? 1 : 0
                        scale: breath
                        property real breath: 1
                        Behavior on color { ColorAnimation { duration: Theme.Motion.fast } }
                        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }

                        SequentialAnimation on breath {
                            id: dotBreathing
                            loops: Animation.Infinite
                            running: root.recState === "recording" && root.isOpen && !Theme.Motion.reduced
                            paused: dotBreathing.running && !Theme.Motion.ambient
                            onRunningChanged: if (!running) stateDot.breath = 1
                            NumberAnimation { from: 1; to: 1.3; duration: 800; easing.type: Theme.Motion.easeOrganic }
                            NumberAnimation { from: 1.3; to: 1; duration: 800; easing.type: Theme.Motion.easeOrganic }
                        }
                    }

                    Shape {
                        id: busyArc
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        opacity: root.recState === "starting" || root.recState === "finalizing" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }

                        ShapePath {
                            strokeColor: root.textSecondary
                            strokeWidth: Math.max(1.5, modeManager.scale(1.6))
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: busyArc.width / 2
                                centerY: busyArc.height / 2
                                radiusX: busyArc.width / 2 - 1
                                radiusY: busyArc.height / 2 - 1
                                startAngle: -90
                                sweepAngle: 250
                            }
                        }

                        RotationAnimation on rotation {
                            running: busyArc.visible
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 900
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.recState === "paused" ? "paused"
                        : root.recState === "starting" ? "starting…"
                        : root.recState === "finalizing" ? "saving…" : "recording"
                    color: root.recState === "paused" ? root.pausedTint
                        : root.recState === "recording" ? root.recordRed : root.textSecondary
                    font.pixelSize: modeManager.scale(11)
                    font.family: "M PLUS 2"
                    font.weight: Font.Medium
                    font.letterSpacing: 1.5
                    Behavior on color { ColorAnimation { duration: Theme.Motion.fast } }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.recorder ? root.recorder.elapsedText : "00:00:00"
                color: root.textPrimary
                opacity: root.recState === "recording" ? 1 : 0.55
                font.pixelSize: modeManager.scale(28)
                font.weight: Font.Light
                font.family: "M PLUS 2"
                font.letterSpacing: 1
                // Tabular figures, so the clock does not shuffle sideways every second.
                font.features: { "tnum": 1 }
                Behavior on opacity { NumberAnimation { duration: Theme.Motion.standard; easing.type: Easing.OutCubic } }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: modeManager.scale(6)
                text: root.geometryText + (root.encoderText ? "  ·  " + root.encoderText : "")
                color: root.textFaint
                opacity: 0.85
                font.pixelSize: modeManager.scale(10)
                font.family: "M PLUS 2"
                font.letterSpacing: 0.4
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: modeManager.scale(8)

                Pill {
                    Layout.preferredWidth: modeManager.scale(104)
                    label: root.recState === "paused" ? "Resume" : "Pause"
                    enabled: !root.locked && (root.recState === "recording" || root.recState === "paused")
                    onActivated: if (root.recorder) root.recorder.togglePause()

                    // Pause bars, or a play mark once paused.
                    Row {
                        anchors.centerIn: parent
                        spacing: modeManager.scale(3)
                        opacity: root.recState === "paused" ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }
                        Repeater {
                            model: 2
                            Rectangle {
                                width: Math.max(2, modeManager.scale(3))
                                height: modeManager.scale(11)
                                radius: width / 2
                                color: root.textPrimary
                            }
                        }
                    }

                    Shape {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 1
                        width: modeManager.scale(10)
                        height: modeManager.scale(11)
                        preferredRendererType: Shape.CurveRenderer
                        opacity: root.recState === "paused" ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }
                        ShapePath {
                            fillColor: root.textPrimary
                            strokeColor: root.textPrimary
                            strokeWidth: 1.5
                            joinStyle: ShapePath.RoundJoin
                            startX: 0.75; startY: 0.75
                            PathLine { x: modeManager.scale(10) - 0.75; y: modeManager.scale(11) / 2 }
                            PathLine { x: 0.75; y: modeManager.scale(11) - 0.75 }
                            PathLine { x: 0.75; y: 0.75 }
                        }
                    }
                }

                Pill {
                    Layout.preferredWidth: modeManager.scale(92)
                    label: "Stop"
                    outlined: true
                    enabled: !root.locked && (root.recState === "recording" || root.recState === "paused")
                    onActivated: root.primaryAction()

                    Rectangle {
                        anchors.centerIn: parent
                        width: modeManager.scale(10)
                        height: width
                        radius: modeManager.scale(2.5)
                        color: root.recordRed
                    }
                }
            }
        }
    }
}
