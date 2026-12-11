import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import "../common" as Common
import "../../lib" as Theme

RowLayout {
    id: root

    property var modeManager
    property var theme
    required property TrayMenu trayMenu

    // Hidden because mugen-shell already exposes these as dedicated bar widgets.
    property var blockedKeywords: ["nm-applet", "networkmanager", "blueman", "bluetooth", "fcitx"]

    property bool expanded: false
    property bool opensTowardRight: false
    property bool pinned: false
    readonly property bool menuOpen: !!trayMenu && trayMenu.visible && !!trayMenu.owner && trayMenu.owner.tray === root
    property Item hoveredIcon: null
    onExpandedChanged: if (!expanded && menuOpen) trayMenu.dismiss()
    onEnabledChanged: if (!enabled && menuOpen) trayMenu.dismiss()

    function isBlocked(item) {
        if (!item) return false
        const id = (item.id || "").toLowerCase()
        const title = (item.title || "").toLowerCase()
        for (const kw of blockedKeywords) {
            const k = kw.toLowerCase()
            if (id.includes(k) || title.includes(k)) return true
        }
        return false
    }

    function scaled(v) { return modeManager ? modeManager.barScale(v) : v }

    function containsIconAt(sceneX, sceneY) {
        for (let i = 0; i < trayIcons.count; ++i) {
            const icon = trayIcons.itemAt(i)
            if (icon && icon.shouldShow && icon.contains(icon.mapFromItem(null, sceneX, sceneY)))
                return true
        }
        return false
    }

    // Skips blocked entries so the reveal stagger has no dead beat.
    function visiblePosition(modelIndex) {
        let items = SystemTray.items.values
        let n = 0
        for (let i = 0; i < modelIndex && i < items.length; i++) {
            if (!isBlocked(items[i])) n++
        }
        return n
    }

    layoutDirection: root.opensTowardRight ? Qt.RightToLeft : Qt.LeftToRight
    spacing: scaled(8)
    Layout.alignment: Qt.AlignVCenter

    HoverHandler { id: trayHover; blocking: false }
    Timer {
        id: hoverOpen
        interval: 90
        onTriggered: if (root.enabled && chevronMouse.containsMouse) root.expanded = true
    }
    Timer {
        interval: 220
        running: root.expanded && !root.pinned && !trayHover.hovered && !root.menuOpen
        onTriggered: root.expanded = false
    }

    Repeater {
        id: trayIcons
        model: SystemTray.items

        delegate: Item {
            id: trayDelegate
            required property var modelData
            required property int index

            readonly property Item tray: root
            readonly property alias pointerInside: trayMouse.containsMouse
            readonly property bool blocked: root.isBlocked(modelData)
            readonly property bool isMenuOwner: root.menuOpen && root.trayMenu.owner === trayDelegate
            readonly property bool shouldShow: root.expanded && !blocked

            activeFocusOnTab: shouldShow
            Accessible.role: Accessible.Button
            Accessible.name: modelData.title || modelData.id
            Accessible.onPressAction: activatePrimary()

            function activatePrimary() {
                if (modelData.onlyMenu && modelData.hasMenu) root.trayMenu.toggle(trayDelegate)
                else {
                    root.trayMenu.dismiss()
                    modelData.activate()
                }
            }
            Keys.onPressed: event => {
                if (!shouldShow) return
                const context = event.key === Qt.Key_Down || event.key === Qt.Key_Menu
                    || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))
                if (context && modelData.hasMenu) root.trayMenu.toggle(trayDelegate)
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                    activatePrimary()
                else return
                event.accepted = true
            }

            // Only the bloom cascades; widths open together, or each one shoves the row's icons around.
            readonly property int revealDelay: shouldShow && !Theme.Motion.reduced ? Theme.Motion.dur(root.visiblePosition(index) * 40) : 0

            Layout.preferredWidth: shouldShow ? root.scaled(20) : 0
            Layout.preferredHeight: root.scaled(20)
            Layout.alignment: Qt.AlignVCenter
            opacity: shouldShow ? 1.0 : 0.0
            // shouldShow, not opacity, so a still-fading-in icon already holds its slot.
            visible: shouldShow || opacity > 0.01

            property real revealScale: shouldShow ? 1.0 : 0.3
            scale: revealScale
            transformOrigin: Item.Center

            Behavior on Layout.preferredWidth {
                NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.gentle; easing.type: Theme.Motion.easeArrive }
            }
            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: trayDelegate.revealDelay }
                    NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.standard; easing.type: Theme.Motion.easeArrive }
                }
            }
            Behavior on revealScale {
                SequentialAnimation {
                    PauseAnimation { duration: trayDelegate.revealDelay }
                    NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.gentle; easing.type: Theme.Motion.easeSpring }
                }
            }

            Image {
                id: trayIcon
                anchors.fill: parent
                source: trayDelegate.modelData.icon
                fillMode: Image.PreserveAspectFit
                // Both from height: width animates on reveal, and Quickshell's icon provider decodes 2x2 when either dimension is 0.
                sourceSize.width: height * 2
                sourceSize.height: height * 2
                smooth: true
                opacity: trayMouse.containsMouse || trayDelegate.activeFocus || trayDelegate.isMenuOwner ? 1 : 0.75
                readonly property real hoverScale: Theme.Motion.reduced ? 1 : trayMouse.containsMouse ? 1.25 : trayDelegate.isMenuOwner ? 1.1 : 1
                transform: Scale {
                    origin.x: trayIcon.width / 2
                    origin.y: trayIcon.height / 2
                    xScale: stretchX.position
                    yScale: stretchY.position
                }

                // Width answers first and height follows, so the icon swells and settles like a
                // drop instead of zooming. The clock runs only while the springs move.
                TraySpring { id: stretchX; position: 1; tolerance: 0.0005 }
                TraySpring { id: stretchY; position: 1; tolerance: 0.0005 }
                FrameAnimation {
                    id: jelly
                    onTriggered: {
                        const t = frameTime / Theme.Motion.speed
                        let moving = stretchX.advance(trayIcon.hoverScale, 260, t, 0.5)
                        moving = stretchY.advance(trayIcon.hoverScale, 360, t, 0.45) || moving
                        if (!moving) stop()
                    }
                }
                onHoverScaleChanged: {
                    if (Theme.Motion.reduced || Theme.Motion.speed <= 0) {
                        jelly.stop()
                        stretchX.snap(hoverScale)
                        stretchY.snap(hoverScale)
                    } else jelly.start()
                }

                Behavior on opacity { NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.gentle; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                id: trayMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                enabled: trayDelegate.shouldShow

                onEntered: {
                    root.hoveredIcon = trayDelegate
                    if (trayDelegate.modelData.hasMenu) root.trayMenu.present(trayDelegate)
                    else root.trayMenu.dismiss()
                }
                onExited: {
                    if (root.hoveredIcon === trayDelegate) root.hoveredIcon = null
                    root.trayMenu.leave(trayDelegate)
                }

                onClicked: mouse => {
                    if (mouse.button === Qt.LeftButton) trayDelegate.activatePrimary()
                    else if (mouse.button === Qt.MiddleButton) trayDelegate.modelData.secondaryActivate()
                    else if (mouse.button === Qt.RightButton && trayDelegate.modelData.hasMenu)
                        root.trayMenu.toggle(trayDelegate)
                }

                onWheel: (event) => {
                    trayDelegate.modelData.scroll(event.angleDelta.y, false)
                }
            }
        }
    }

    Item {
        id: chevronButton
        // Hosts the pool below, which a layout child cannot hold; z keeps it beneath the icons.
        z: -1
        Layout.preferredWidth: root.scaled(24)
        Layout.preferredHeight: root.scaled(24)
        Layout.alignment: Qt.AlignVCenter

        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: "System tray"
        Accessible.checkable: true
        Accessible.checked: root.pinned
        Accessible.onPressAction: togglePinned()
        function togglePinned() {
            hoverOpen.stop()
            root.pinned = !root.pinned
            root.expanded = root.pinned
            if (!Theme.Motion.reduced) chevronIcon.play()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                togglePinned()
            } else if (event.key === Qt.Key_Down) {
                if (!root.pinned) togglePinned()
                for (let i = trayIcons.count - 1; i >= 0; --i) {
                    const icon = trayIcons.itemAt(i)
                    if (icon && icon.shouldShow) {
                        icon.forceActiveFocus(Qt.TabFocusReason)
                        break
                    }
                }
            } else return
            event.accepted = true
        }

        // Liquid under the hovered icon, or under the one whose menu is open; it flows from icon
        // to icon with tendrils and withdraws when neither remains.
        TraySymbiote {
            id: pool
            readonly property real margin: root.scaled(12)
            readonly property Item rest: root.hoveredIcon && root.hoveredIcon.shouldShow ? root.hoveredIcon
                : root.menuOpen ? root.trayMenu.owner : null
            z: -1
            x: -chevronButton.x - margin
            y: -chevronButton.y - margin
            width: root.width + 2 * margin
            height: root.height + 2 * margin
            active: !!rest
            trackOrigin: margin
            halfAlong: root.scaled(13)
            halfCross: root.scaled(13)
            spacing: root.scaled(20) + root.spacing
            baseColor: root.theme ? root.theme.glowPrimary : "transparent"
            accentColor: root.theme ? root.theme.glowSecondary : "transparent"
            Binding on targetU {
                when: pool.active
                value: pool.rest ? pool.rest.x + pool.rest.width / 2 : 0
                restoreMode: Binding.RestoreNone
            }
        }

        Common.ChevronRig {
            id: chevronIcon
            anchors.centerIn: parent
            width: root.scaled(20)
            height: root.scaled(20)
            color: root.theme ? root.theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.90)
            opacity: chevronMouse.containsMouse || chevronButton.activeFocus ? 1.0 : 0.6
            rotation: (root.expanded ? 180 : 0) + (root.opensTowardRight ? 180 : 0)

            Behavior on rotation {
                NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.standard; easing.type: Theme.Motion.easeMove }
            }
            Behavior on opacity {
                NumberAnimation { duration: Theme.Motion.reduced ? 0 : Theme.Motion.gentle; easing.type: Easing.OutCubic }
            }
        }

        MouseArea {
            id: chevronMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: {
                if (!Theme.Motion.reduced) chevronIcon.play()
                if (!root.expanded) hoverOpen.restart()
            }
            onExited: hoverOpen.stop()
            onClicked: chevronButton.togglePinned()
        }
    }
}
