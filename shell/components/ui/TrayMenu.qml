pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import "../../lib" as Theme

Item {
    id: menu

    required property var theme
    required property var modeManager
    required property Item barSurface
    required property real maxMenuHeight
    required property bool available

    property Item owner: null
    property bool opened: false
    property bool engaged: false
    property real anchorX: 0
    property var displayedApp: null
    readonly property var requestedApp: owner ? owner.modelData : null
    readonly property bool ownerHasMenu: !!(requestedApp && requestedApp.hasMenu)
    readonly property alias reveal: motion.depth
    readonly property alias contour: face
    readonly property real shoulder: scaled(motion.tuning.shoulderWidth)
    readonly property real preferredWidth: scaled(242)
    readonly property real availableWidth: Math.max(0, width - 2 * (face.corner + shoulder))
    readonly property real targetWidth: Math.min(availableWidth, Math.max(preferredWidth, width / 3),
        Math.max(preferredWidth, pages.currentItem ? pages.currentItem.implicitWidth : 0))
    readonly property real menuWidth: Math.min(availableWidth, motion.menuWidth)
    readonly property real topPad: scaled(6)
    readonly property real bottomPad: scaled(8)
    readonly property real menuHeight: motion.menuHeight
    readonly property real targetHeight: Math.min(maxMenuHeight,
        (pages.currentItem ? pages.currentItem.implicitHeight : scaled(32)) + topPad + bottomPad)

    width: barSurface.width
    height: face.height
    visible: available && owner !== null && (opened || !motion.closed)

    function scaled(v) { return modeManager.barScale(v) }
    function smooth(x) {
        const u = Math.max(0, Math.min(1, x))
        return u * u * (3 - 2 * u)
    }
    function entryLabel(entry) {
        return entry && entry.text ? entry.text.replace(/&&|&/g, m => m === "&&" ? "&" : "") : ""
    }
    function canSelect(entry) {
        // D-Bus menus default to enabled when an app omits the flag. A row being
        // removed can also briefly lose its action before its delegate is released.
        return !!entry && !entry.isSeparator && entry.enabled !== false
            && (!!entry.hasChildren || typeof entry.triggered === "function")
    }
    function rowInk(top, rowHeight) {
        if (motion.closed) return 0
        if (motion.content === 1 && motion.depth === 1 && motion.spread === 1) return 1
        const rank = Math.max(0, Math.min(1, top / Math.max(1, menuHeight)))
        const ink = smooth((motion.content - motion.tuning.inkStart - rank * motion.tuning.rowStagger) / motion.tuning.inkRamp)
        // Delay lettering until its line fits vertically and its horizontal padding is covered.
        // The viewport clips the few edge pixels at the moving lower corners.
        const clearance = face.safeBottom - (topPad + top + rowHeight)
        const widthCoverage = (face.safeRight - face.safeLeft) / Math.max(menuWidth, 1)
        return ink * smooth((clearance + rowHeight * 0.4) / Math.max(1, rowHeight * 0.4))
            * smooth((widthCoverage - 0.85) / 0.10)
    }
    function locate() {
        if (owner) anchorX = owner.mapToItem(menu, owner.width / 2, 0).x
    }
    function present(item) {
        if (!available || !item || !item.modelData || !item.modelData.hasMenu) return
        leaveTimer.stop()
        if (owner !== item) engaged = false
        owner = item
        locate()
        if (!displayedApp || motion.closed || motion.instant || switchInk === 0) commitApp()
        opened = true
    }
    function toggle(item) {
        if (opened && owner === item && engaged) dismiss()
        else {
            present(item)
            engaged = opened && owner === item
        }
    }
    function dismiss() {
        leaveTimer.stop()
        engaged = false
        opened = false
        if (motion.closed) releaseMenu()
    }
    function releaseMenu() {
        owner = null
        displayedApp = null
        if (pages.depth) pages.clear(StackView.Immediate)
    }
    function commitApp() {
        if (!requestedApp || displayedApp === requestedApp) return
        const priorHeight = pages.currentItem ? pages.currentItem.implicitHeight : scaled(32)
        if (pages.depth > 1) pages.pop(null, StackView.Immediate)
        displayedApp = requestedApp
        if (!pages.depth) pages.push(page, { openingHeight: priorHeight }, StackView.Immediate)
        else {
            pages.currentItem.openingHeight = priorHeight
            pages.currentItem.resetSelection()
        }
    }

    // A D-Bus update can remove an open submenu, including an ancestor of the
    // visible page. Keep the nearest page still present in the application's model.
    function restoreValidPage() {
        if (!opened || !pages.currentItem) return
        let page = pages.currentItem
        while (page && !page.reachable) page = page.parentPage
        if (page && page !== pages.currentItem) pages.pop(page, StackView.Immediate)
    }
    // Exchange the model at zero ink. Only one page paints at a time while its shape travels.
    property real switchInk: !displayedApp || displayedApp === requestedApp ? 1 : 0
    Behavior on switchInk {
        enabled: menu.visible && !motion.instant
        SmoothedAnimation { duration: Theme.Motion.dur(motion.tuning.exchangeMs); velocity: -1 }
    }
    function finishSwitch() {
        if (opened && switchInk === 0) commitApp()
    }
    onSwitchInkChanged: if (switchInk === 0 && opened) Qt.callLater(menu.finishSwitch)

    function leave(item) {
        if (opened && !engaged && owner === item) leaveTimer.restart()
    }
    function updateHover() {
        if (!opened || engaged) return
        if (bridgeHover.hovered || bodyPointer.containsMouse) leaveTimer.stop()
        else leaveTimer.restart()
    }
    function containsScenePoint(x, y) {
        if (!opened || !owner) return false
        if (owner.contains(owner.mapFromItem(null, x, y))) return true
        const p = menu.mapFromItem(null, x, y)
        return bridge.contains(bridge.mapFromItem(menu, p)) ||
            (p.y >= face.barHeight && face.contains(face.mapFromItem(menu, p)))
    }
    function handleKey(event) {
        if (!opened) return false
        if (event.key === Qt.Key_Escape) { dismiss(); return true }
        if (!pages.currentItem) return false
        if (displayedApp !== requestedApp) commitApp()
        const used = pages.currentItem.navigate(event.key, event.modifiers)
        if (used && opened) { engaged = true; leaveTimer.stop() }
        return used
    }

    onOwnerHasMenuChanged: if (!ownerHasMenu && opened) dismiss()
    onAvailableChanged: if (!available && (owner || opened)) dismiss()
    TransformWatcher { a: menu.owner; b: menu; onTransformChanged: menu.locate() }
    Timer {
        id: leaveTimer
        interval: 160
        onTriggered: if (!menu.engaged && !bridgeHover.hovered && !bodyPointer.containsMouse && !(menu.owner && menu.owner.pointerInside))
            menu.dismiss()
    }

    TrayMotion {
        id: motion
        expanded: menu.opened
        destinationX: menu.anchorX
        destinationHeight: menu.targetHeight
        destinationWidth: menu.targetWidth
        instant: !menu.available || !menu.owner || Theme.Motion.reduced || Theme.Motion.speed <= 0
        onClosedChanged: if (closed && !menu.opened && pages && pages.depth) menu.releaseMenu()
    }
    TrayMenuSurface {
        id: face
        tuning: motion.tuning
        width: menu.width
        barHeight: menu.barSurface.height
        barRadius: menu.barSurface.radius
        faceColor: menu.barSurface.baseColor
        opacity: menu.barSurface.opacity
        menuWidth: menu.menuWidth
        menuHeight: motion.menuHeight
        shoulder: menu.shoulder
        depthProgress: motion.depth
        neckProgress: motion.neck
        spreadProgress: motion.spread
        neckX: motion.anchorX
        tipX: motion.bodyX
    }
    Item {
        id: bridge
        width: menu.scaled(30)
        x: menu.anchorX - width / 2
        y: face.barHeight / 2
        height: face.barHeight - y + Math.min(face.depth, menu.shoulder)
        HoverHandler { id: bridgeHover; blocking: false; onHoveredChanged: menu.updateHover() }
    }
    Item {
        id: body
        z: 1
        x: face.hitLeft
        y: face.barHeight
        width: Math.max(0, face.hitRight - face.hitLeft)
        height: face.hitBottom
        containmentMask: QtObject {
            function contains(point: point): bool {
                return face.contains(face.mapFromItem(body, point))
            }
        }
        MouseArea {
            id: bodyPointer
            anchors.fill: parent
            containmentMask: body.containmentMask
            acceptedButtons: Qt.NoButton
            hoverEnabled: true
            onContainsMouseChanged: menu.updateHover()
            onPositionChanged: if (pages.currentItem) pages.currentItem.keyboardSelection = false
            onWheel: event => event.accepted = false
        }
    }

    Item {
        id: viewport
        x: face.safeLeft
        y: face.barHeight + Math.max(menu.topPad, face.safeTop)
        width: Math.max(0, face.safeRight - face.safeLeft)
        height: Math.max(0, Math.min(face.safeBottom, menu.menuHeight - menu.bottomPad) - (y - face.barHeight))
        clip: true
        opacity: menu.switchInk
        enabled: menu.opened && menu.displayedApp === menu.requestedApp

        StackView {
            id: pages
            x: face.layoutLeft - viewport.x
            y: face.barHeight + menu.topPad - viewport.y
            width: menu.menuWidth
            height: Math.max(0, menu.menuHeight - menu.topPad - menu.bottomPad)
        }
    }

    FontLoader {
        id: metropolisBold
        source: Qt.resolvedUrl("../../assets/fonts/metropolis/Metropolis-Bold.otf")
    }

    FontMetrics { id: labelMetrics; font.family: metropolisBold.name; font.bold: true; font.pixelSize: menu.scaled(13) }
    FontMetrics {
        id: titleMetrics
        font.family: metropolisBold.name
        font.bold: true
        font.pixelSize: menu.scaled(12)
    }

    Component {
        id: page
        Item {
            id: level
            readonly property var app: menu.displayedApp
            property bool keyboardSelection: false
            property Item parentPage: null
            property var parentEntry: null
            readonly property var handle: nested ? parentEntry : (app ? app.menu : null)
            property real openingHeight: menu.scaled(32)
            readonly property bool nested: parentPage !== null
            readonly property var entries: opener.children ? opener.children.values : []
            readonly property bool reachable: !nested || !!(menu.canSelect(parentEntry)
                && parentEntry.hasChildren && parentPage.reachable && parentPage.entries.indexOf(parentEntry) >= 0)
            onReachableChanged: if (!reachable) Qt.callLater(menu.restoreValidPage)
            readonly property real rowHeight: menu.scaled(30)
            readonly property real separatorHeight: menu.scaled(7)
            readonly property string caption: nested && handle ? "‹  " + menu.entryLabel(handle)
                : app ? app.title || app.id : ""
            implicitWidth: {
                let widest = titleMetrics.advanceWidth(caption) + menu.scaled(nested ? 28 : 52)
                for (const entry of entries) {
                    const padding = menu.scaled(30 + (entry.icon ? 21 : 0) + (entry.hasChildren || entry.checkState ? 12 : 0))
                    widest = Math.max(widest, labelMetrics.advanceWidth(menu.entryLabel(entry)) + padding)
                }
                return Math.ceil(widest)
            }
            // Some apps publish the new page over D-Bus after the pointer has moved.
            implicitHeight: opener.children ? titleRow.height + entries.reduce((h, entry) =>
                h + (entry.isSeparator ? level.separatorHeight : level.rowHeight), 0) : openingHeight

            function resetSelection() {
                level.keyboardSelection = false
                list.currentIndex = -1
                list.positionViewAtBeginning()
            }
            function activate(entry) {
                if (!menu.canSelect(entry)) return
                if (entry.hasChildren) {
                    pages.push(page, { parentPage: level, parentEntry: entry, openingHeight: level.implicitHeight }, StackView.Immediate)
                } else {
                    entry.triggered()
                    menu.dismiss()
                }
            }
            function selectStep(start, step) {
                level.keyboardSelection = true
                let i = start
                for (let n = 0; n < entries.length; ++n) {
                    i = (i + step + entries.length) % entries.length
                    if (menu.canSelect(entries[i])) {
                        list.currentIndex = i
                        list.positionViewAtIndex(i, ListView.Contain)
                        return
                    }
                }
                list.currentIndex = -1
            }
            function navigate(key, modifiers) {
                if (key === Qt.Key_Left || key === Qt.Key_Backspace) {
                    if (nested) pages.pop(StackView.Immediate)
                } else if (key === Qt.Key_Down || key === Qt.Key_Tab || key === Qt.Key_Up || key === Qt.Key_Backtab) {
                    const step = key === Qt.Key_Up || key === Qt.Key_Backtab || (key === Qt.Key_Tab && (modifiers & Qt.ShiftModifier)) ? -1 : 1
                    selectStep(list.currentIndex < 0 && step < 0 ? 0 : list.currentIndex, step)
                } else if (key === Qt.Key_Home) {
                    selectStep(-1, 1)
                } else if (key === Qt.Key_End) {
                    selectStep(0, -1)
                } else if (key === Qt.Key_Right || key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
                    if (list.currentIndex < 0) selectStep(-1, 1)
                    const entry = entries[list.currentIndex]
                    if (entry && (key !== Qt.Key_Right || entry.hasChildren)) {
                        const child = entry.hasChildren
                        activate(entry)
                        if (child && pages.currentItem && pages.currentItem !== level) pages.currentItem.selectStep(-1, 1)
                    }
                } else return false
                return true
            }

            QsMenuOpener { id: opener; menu: level.handle }
            ItemDelegate {
                id: titleRow
                width: parent.width
                height: menu.scaled(32)
                opacity: menu.rowInk(0, height)
                enabled: level.nested && opacity > 0.55
                focusPolicy: Qt.NoFocus
                transform: Translate { y: (1 - titleRow.opacity) * menu.scaled(3) }
                leftPadding: menu.scaled(14)
                rightPadding: leftPadding
                background: Item {}
                contentItem: Row {
                    spacing: menu.scaled(8)
                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !level.nested
                        width: visible ? menu.scaled(16) : 0
                        height: width
                        source: level.app ? level.app.icon : ""
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: titleRow.availableWidth - (level.nested ? 0 : menu.scaled(24))
                        elide: Text.ElideRight
                        text: level.caption
                        textFormat: Text.PlainText
                        font.family: metropolisBold.name
                        font.bold: true
                        font.pixelSize: menu.scaled(12)
                        color: menu.theme.textSecondary
                    }
                }
                onClicked: pages.pop(StackView.Immediate)
            }
            ListView {
                id: list
                anchors { top: titleRow.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: menu.scaled(6); rightMargin: menu.scaled(6) }
                clip: true
                model: opener.children
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationEnabled: false
                currentIndex: -1
                TransformWatcher { id: pointerTransform; a: body; b: list }
                readonly property point pointerInList: {
                    // TransformWatcher invalidates this mapping when the animated surface moves.
                    pointerTransform.transform
                    return list.mapFromItem(body, bodyPointer.mouseX, bodyPointer.mouseY)
                }
                readonly property int hoveredRow: bodyPointer.containsMouse && contains(pointerInList)
                    ? indexAt(pointerInList.x + contentX, pointerInList.y + contentY) : -1
                highlightFollowsCurrentItem: false
                readonly property Item hoveredItem: hoveredRow >= 0 ? itemAtIndex(hoveredRow) : null
                // Crossing a separator keeps the liquid on the last row instead of withdrawing it.
                property Item heldRow: null
                onHoveredItemChanged: if (hoveredItem && !hoveredItem.separator) heldRow = hoveredItem
                readonly property Item inkRow: level.keyboardSelection ? currentItem
                    : hoveredItem && hoveredItem.separator ? heldRow : hoveredItem
                delegate: ItemDelegate {
                    id: row
                    required property int index
                    // The native model keeps scrolling stable across incremental
                    // updates. Use the same live entry as keyboard navigation.
                    readonly property var entry: level.entries[index] || null
                    readonly property bool separator: !!(entry && entry.isSeparator)
                    readonly property bool selectable: menu.canSelect(entry)
                    readonly property string label: menu.entryLabel(entry)
                    opacity: menu.rowInk(titleRow.height + y - list.contentY, height)
                    transform: Translate { y: (1 - row.opacity) * menu.scaled(3) }
                    focusPolicy: Qt.NoFocus
                    Accessible.name: label
                    width: ListView.view.width
                    height: separator ? level.separatorHeight : level.rowHeight
                    enabled: selectable && opacity > 0.55
                    hoverEnabled: true
                    leftPadding: menu.scaled(9)
                    rightPadding: leftPadding
                    background: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width - menu.scaled(16)
                            height: 1
                            visible: row.separator
                            color: menu.theme.surfaceBorder
                        }
                    }
                    contentItem: Item {
                        visible: !row.separator
                        opacity: row.selectable ? 1 : 0.45
                        Image {
                            id: icon
                            anchors.verticalCenter: parent.verticalCenter
                            source: row.entry ? row.entry.icon || "" : ""
                            width: source.toString() ? menu.scaled(15) : 0
                            height: width
                        }
                        Text {
                            anchors { left: icon.right; leftMargin: icon.width ? menu.scaled(6) : 0; right: marker.left; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            font.family: metropolisBold.name
                            font.bold: true
                            text: row.label
                            textFormat: Text.PlainText
                            color: menu.theme.textPrimary
                            font.pixelSize: menu.scaled(13)
                        }
                        Text {
                            id: marker
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: !row.entry ? "" : row.entry.hasChildren ? "›" : row.entry.checkState === Qt.Checked ? "✓"
                                : row.entry.checkState === Qt.PartiallyChecked ? "−" : ""
                            color: menu.theme.textPrimary
                        }
                    }
                    onClicked: level.activate(entry)
                }
            }
            // Beneath the list; its ink pass sits above it and darkens the glyphs the liquid covers.
            TraySymbiote {
                id: symbiote
                readonly property Item row: list.inkRow
                z: -1
                anchors.fill: list
                anchors.margins: -contentMargin
                contentMargin: menu.scaled(8)
                content: list
                vertical: true
                active: !!row && row.enabled && !row.separator
                trackOrigin: contentMargin + list.contentItem.y
                halfAlong: level.rowHeight / 2 - menu.scaled(1)
                halfCross: list.width / 2 - menu.scaled(1)
                spacing: level.rowHeight
                baseColor: menu.theme.glowPrimary
                accentColor: menu.theme.glowSecondary
                // Keep the last place while withdrawing over a gap or a disabled row.
                Binding on targetU {
                    when: symbiote.active
                    value: symbiote.row ? symbiote.row.y + symbiote.row.height / 2 : 0
                    restoreMode: Binding.RestoreNone
                }
                Binding on cursorU {
                    when: symbiote.active
                    value: level.keyboardSelection ? symbiote.targetU : list.pointerInList.y - list.contentItem.y
                    restoreMode: Binding.RestoreNone
                }
                Binding on cursorCross {
                    when: symbiote.active
                    value: level.keyboardSelection ? symbiote.crossMid : list.pointerInList.x + symbiote.contentMargin
                    restoreMode: Binding.RestoreNone
                }
            }
        }
    }
}
