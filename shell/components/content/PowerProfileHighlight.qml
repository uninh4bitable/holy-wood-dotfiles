import QtQuick
import QtQuick.Shapes
import "../../lib" as Theme

Shape {
    id: drop

    required property real segmentWidth
    required property int targetIndex
    property bool vivid: false
    required property color accent

    // Both ends chase the same option. The slower end forms the neck as the leading end arrives.
    property real leadingCenter: (targetIndex + 0.5) * segmentWidth
    property real trailingCenter: (targetIndex + 0.5) * segmentWidth
    Behavior on leadingCenter {
        NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.fast; easing.type: Theme.Motion.easeOut }
    }
    Behavior on trailingCenter {
        NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.gentle; easing.type: Theme.Motion.easeMove }
    }

    readonly property real radius: (height - 4) / 2
    readonly property real inset: segmentWidth / 2 - radius - 2
    readonly property real leftLobe: Math.min(leadingCenter, trailingCenter) - inset
    readonly property real rightLobe: Math.max(leadingCenter, trailingCenter) + inset
    readonly property real span: rightLobe - leftLobe
    readonly property real pinch: Math.min(1, Math.abs(leadingCenter - trailingCenter) / segmentWidth) * radius * 0.83
    readonly property real topEdge: 2
    readonly property real bottomEdge: height - 2
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: drop.vivid ? -1 : 1
        strokeColor: Qt.rgba(drop.accent.r, drop.accent.g, drop.accent.b, 0.7)
        fillGradient: LinearGradient {
            x1: 0; y1: 0; x2: 0; y2: drop.height
            GradientStop { position: 0; color: drop.vivid ? "#c7dc143c" : Qt.rgba(drop.accent.r, drop.accent.g, drop.accent.b, 0.47) }
            GradientStop { position: 1; color: Qt.rgba(drop.accent.r, drop.accent.g, drop.accent.b, drop.vivid ? 0.68 : 0.18) }
        }

        startX: drop.leftLobe; startY: drop.topEdge
        PathCubic {
            control1X: drop.leftLobe + drop.span * 0.22; control1Y: drop.topEdge
            control2X: drop.leftLobe + drop.span * 0.32; control2Y: drop.topEdge + drop.pinch
            x: drop.leftLobe + drop.span / 2; y: drop.topEdge + drop.pinch
        }
        PathCubic {
            control1X: drop.rightLobe - drop.span * 0.32; control1Y: drop.topEdge + drop.pinch
            control2X: drop.rightLobe - drop.span * 0.22; control2Y: drop.topEdge
            x: drop.rightLobe; y: drop.topEdge
        }
        PathArc {
            x: drop.rightLobe; y: drop.bottomEdge
            radiusX: drop.radius; radiusY: drop.radius
        }
        PathCubic {
            control1X: drop.rightLobe - drop.span * 0.22; control1Y: drop.bottomEdge
            control2X: drop.rightLobe - drop.span * 0.32; control2Y: drop.bottomEdge - drop.pinch
            x: drop.leftLobe + drop.span / 2; y: drop.bottomEdge - drop.pinch
        }
        PathCubic {
            control1X: drop.leftLobe + drop.span * 0.32; control1Y: drop.bottomEdge - drop.pinch
            control2X: drop.leftLobe + drop.span * 0.22; control2Y: drop.bottomEdge
            x: drop.leftLobe; y: drop.bottomEdge
        }
        PathArc {
            x: drop.leftLobe; y: drop.topEdge
            radiusX: drop.radius; radiusY: drop.radius
        }
    }
}
