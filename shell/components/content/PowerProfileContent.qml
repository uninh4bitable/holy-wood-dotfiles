pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Services.UPower
import "../../lib" as Theme

Item {
    id: root

    required property var modeManager
    required property var theme
    readonly property var requiredBarSize: ({
        height: modeManager.scale(60),
        leftMargin: modeManager.sideMargin(730),
        rightMargin: modeManager.sideMargin(730),
        topMargin: modeManager.normalBarSize.topMargin,
        bottomMargin: modeManager.normalBarSize.bottomMargin
    })

    Component.onCompleted: modeManager.registerMode("power-profile", root)

    FontLoader {
        id: metropolisBold
        source: Qt.resolvedUrl("../../assets/fonts/metropolis/Metropolis-Bold.otf")
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.modeManager.closeAllModes()
    }

    Item {
        id: choices
        anchors.centerIn: parent
        readonly property int segmentWidth: root.modeManager.scale(118)
        width: 3 * segmentWidth
        height: root.modeManager.scale(34)

        readonly property int selectedIndex: PowerProfiles.profile === PowerProfile.Performance ? 0
            : PowerProfiles.profile === PowerProfile.PowerSaver ? 2 : 1
        readonly property int hoveredIndex: pointer.hovered
            ? Math.min(2, Math.max(0, Math.floor(pointer.point.position.x / segmentWidth))) : -1

        HoverHandler { id: pointer }

        // The liquid, the labels and the underline are drawn together, so the text can turn to ink
        // where the liquid covers it. The buttons below only take input and focus.
        SymbioteSelector {
            id: symbiote
            readonly property real margin: root.modeManager.scale(12)
            x: -margin
            y: -margin
            width: choices.width + 2 * margin
            height: choices.height + 2 * margin
            pad: margin
            segmentWidth: choices.segmentWidth
            rowHeight: choices.height
            selectedIndex: choices.selectedIndex
            hoverIndex: choices.hoveredIndex < 0 || (choices.hoveredIndex === 0 && !PowerProfiles.hasPerformanceProfile)
                ? -1 : choices.hoveredIndex
            cursorX: pointer.hovered ? pointer.point.position.x + margin : 0
            open: root.modeManager.isMode("power-profile")
            labels: ["Performance", "Balanced", "Power Saver"]
            labelEnabled: [PowerProfiles.hasPerformanceProfile, true, true]
            textColor: root.theme.textPrimary
            baseColor: root.theme.glowPrimary
            fontFamily: metropolisBold.name
            fontSize: root.modeManager.scale(14)
            underlineWidth: root.modeManager.scale(14)
            underlineHeight: root.modeManager.scale(2.5)
        }

        Repeater {
            model: [
                { label: "Performance", profile: PowerProfile.Performance },
                { label: "Balanced", profile: PowerProfile.Balanced },
                { label: "Power Saver", profile: PowerProfile.PowerSaver }
            ]
            delegate: AbstractButton {
                id: option
                required property int index
                required property var modelData
                text: modelData.label
                readonly property bool current: PowerProfiles.profile === modelData.profile
                enabled: modelData.profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
                Accessible.checkable: true
                Accessible.checked: current
                hoverEnabled: true
                x: index * choices.segmentWidth
                width: choices.segmentWidth
                height: choices.height
                contentItem: Item {}
                background: Rectangle {
                    radius: height / 2
                    color: "transparent"
                    border.width: option.visualFocus ? 1 : 0
                    border.color: root.theme.accent
                }
                HoverHandler { cursorShape: option.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                onClicked: {
                    symbiote.press(option.index)
                    PowerProfiles.profile = modelData.profile
                    root.modeManager.bump()
                }
            }
        }
    }
}
