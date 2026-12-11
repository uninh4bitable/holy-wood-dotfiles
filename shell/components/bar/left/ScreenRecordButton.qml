import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "../../common" as Common
import "../../../lib" as Theme

Common.IconButton {
    id: root

    property var theme
    property var recorder

    readonly property string recState: recorder ? recorder.state : "idle"
    readonly property bool isRecording: recState === "recording"
    readonly property bool isPaused: recState === "paused"
    readonly property bool isBusy: recState === "starting" || recState === "finalizing"
    readonly property bool isLive: isRecording || isPaused || isBusy

    // One red for "on air" in every theme; the crimson palette's accent is too close to it to share.
    readonly property color recordRed: Qt.rgba(0.97, 0.27, 0.33, 1)
    readonly property color pausedTint: Qt.rgba(0.98, 0.74, 0.38, 1)
    readonly property real u: root.iconSize / 24

    Layout.alignment: Qt.AlignVCenter
    Accessible.name: "Screen recorder"

    rig: Common.RecordRig {
        dotAlpha: root.isLive ? 0 : 1
        ringAlpha: root.isBusy ? 0 : 1
        Behavior on dotAlpha { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }
        Behavior on ringAlpha { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }
    }
    iconColor: theme ? theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.90)
    // A live recording keeps its ring legible instead of dimming like an idle control.
    normalOpacity: isLive ? 0.85 : 0.6

    scale: root.pressed && !Theme.Motion.reduced ? 0.88 : 1
    Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

    onClicked: if (root.modeManager) root.modeManager.switchMode("screen-recorder")

    // Recording: the dot turns red and breathes.
    Rectangle {
        id: liveDot
        anchors.centerIn: parent
        width: Math.round(7 * root.u)
        height: width
        radius: width / 2
        color: root.recordRed
        opacity: root.isRecording ? 1 : (root.recState === "finalizing" ? 0.55 : root.recState === "starting" ? 0.8 : 0)
        scale: entry * breath
        visible: opacity > 0.01

        property real breath: 1
        // Grows in from the rig's own dot size rather than popping.
        property real entry: root.isRecording || root.isBusy ? 1 : 0.5

        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }
        Behavior on entry { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

        SequentialAnimation on breath {
            id: breathing
            loops: Animation.Infinite
            running: root.isRecording && !Theme.Motion.reduced
            paused: breathing.running && !Theme.Motion.ambient
            onRunningChanged: if (!running) liveDot.breath = 1
            NumberAnimation { from: 1; to: 1.2; duration: 800; easing.type: Theme.Motion.easeOrganic }
            NumberAnimation { from: 1.2; to: 1; duration: 800; easing.type: Theme.Motion.easeOrganic }
        }
    }

    // A soft halo under the dot, so "on air" reads from across the bar without a bigger icon.
    Rectangle {
        anchors.centerIn: parent
        width: Math.round(13 * root.u)
        height: width
        radius: width / 2
        color: Qt.rgba(root.recordRed.r, root.recordRed.g, root.recordRed.b, 0.22)
        opacity: root.isRecording ? 0.35 + 0.65 * (liveDot.breath - 1) / 0.2 : 0
        visible: opacity > 0.01
        z: -1
        Behavior on opacity { enabled: !root.isRecording; NumberAnimation { duration: Theme.Motion.fast } }
    }

    // Paused: still pause bars in place of the dot.
    Row {
        anchors.centerIn: parent
        spacing: Math.max(1, Math.round(2 * root.u))
        opacity: root.isPaused ? 1 : 0
        scale: root.isPaused ? 1 : 0.6
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }
        Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

        Repeater {
            model: 2
            Rectangle {
                width: Math.max(2, Math.round(2.4 * root.u))
                height: Math.round(8 * root.u)
                radius: width / 2
                color: root.pausedTint
            }
        }
    }

    // Starting and saving: the ring becomes a turning arc.
    Shape {
        id: arc
        anchors.centerIn: parent
        width: root.iconSize
        height: root.iconSize
        preferredRendererType: Shape.CurveRenderer
        opacity: root.isBusy ? 0.9 : 0
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast; easing.type: Theme.Motion.easeOut } }

        ShapePath {
            strokeColor: root.iconColor
            strokeWidth: Math.max(1.5, 2 * root.u)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap

            PathAngleArc {
                centerX: arc.width / 2
                centerY: arc.height / 2
                radiusX: 9 * root.u
                radiusY: 9 * root.u
                startAngle: -90
                sweepAngle: 250
            }
        }

        RotationAnimation on rotation {
            running: arc.visible
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 900
        }
    }
}
