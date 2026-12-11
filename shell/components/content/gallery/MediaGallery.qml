import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import "../../common" as Common
import "../../ui" as UI
import "../../../lib" as Theme

// The screenshot inventory's panel, shared by every file gallery the bar opens:
// a titled grid of thumbnails with delete/copy over each card and a count below.
FocusScope {
    id: root

    required property var modeManager
    required property var theme

    property string modeName: ""
    property string title: ""
    property string itemNoun: "items"
    property string itemNounSingular: itemNoun
    property string emptyText: ""
    property var model: null

    // (path) -> image url; `revision` is read alongside so bindings follow sources that fill in later.
    property var thumbnailFor: path => path ? Theme.Paths.fileUrl(path) : ""
    property int revision: 0
    // (path) -> short caption for a corner badge, "" for none.
    property var captionFor: path => ""
    property bool videoBadges: false

    property bool canCopy: true
    property bool canDelete: true
    // A second press within a few seconds deletes; the first only arms the button.
    property bool confirmDelete: false

    signal opened()
    signal itemShown(string path, string sig)
    signal openRequested(string path)
    signal deleteRequested(string path)
    signal copyRequested(string path)

    readonly property var requiredBarSize: ({
        "height": modeManager.scale(450),
        "leftMargin": modeManager.sideMargin(550),
        "rightMargin": modeManager.sideMargin(550),
        "topMargin": modeManager.normalBarSize.topMargin,
        "bottomMargin": modeManager.normalBarSize.bottomMargin
    })

    readonly property int count: root.model ? root.model.count : 0

    function pathAt(index) {
        if (!root.model || index < 0 || index >= root.model.count) return ""
        return root.model.get(index, "filePath")
    }

    Item {
        id: galleryLayer
        anchors.fill: parent
        anchors.leftMargin: modeManager.sideMargin(560)
        anchors.rightMargin: modeManager.sideMargin(560)
        anchors.topMargin: modeManager.scale(20)
        anchors.bottomMargin: modeManager.scale(20)
        z: 10

        focus: modeManager.isMode(root.modeName)

        opacity: 0
        visible: opacity > 0.01

        states: [
            State {
                name: "visible"
                when: modeManager.isMode(root.modeName)
                PropertyChanges { target: galleryLayer; opacity: 1.0 }
            }
        ]

        transitions: [
            Transition {
                from: "visible"
                to: ""
                NumberAnimation {
                    property: "opacity"
                    duration: Theme.Motion.standard
                    easing.type: Easing.InOutQuad
                }
            },
            Transition {
                from: ""
                to: "visible"
                SequentialAnimation {
                    PauseAnimation { duration: Theme.Motion.standard }
                    NumberAnimation {
                        property: "opacity"
                        duration: Theme.Motion.gentle
                        easing.type: Easing.InOutCubic
                    }
                }
            }
        ]
        Keys.forwardTo: [mediaGrid]
        Keys.onPressed: (event) => {
            if (modeManager.isMode(root.modeName)) {
                modeManager.bump()
            }
            if (event.key === Qt.Key_Escape) {
                modeManager.closeAllModes()
                event.accepted = true
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Common.GlowText {
                Layout.alignment: Qt.AlignHCenter
                text: root.title
                color: (theme ? theme.textPrimary : Qt.rgba(0.95, 0.93, 0.98, 0.95))
                font.pixelSize: 20
                font.family: "M PLUS 2"
                font.weight: Font.Light
                font.letterSpacing: 1.5
                enableGlow: true
                glowColor: root.theme && root.theme.glowPrimary
                    ? Qt.rgba(root.theme.glowPrimary.r, root.theme.glowPrimary.g, root.theme.glowPrimary.b, 0.6)
                    : Qt.rgba(0.65, 0.55, 0.85, 0.6)
                glowSamples: 20
                glowRadius: 12
                glowSpread: 0.5
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignHCenter

                Text {
                    anchors.centerIn: parent
                    visible: root.emptyText !== "" && root.count === 0
                    text: root.emptyText
                    color: root.theme ? root.theme.textFaint : Qt.rgba(0.62, 0.62, 0.72, 0.60)
                    font.pixelSize: 12
                    font.family: "M PLUS 2"
                    font.letterSpacing: 0.5
                    opacity: 0.7
                }

                GridView {
                    id: mediaGrid
                    anchors.centerIn: parent
                    width: {
                        let colsPerRow = Math.floor(parent.width / 150)
                        if (colsPerRow <= 0) return parent.width
                        return Math.min(colsPerRow * 150, parent.width)
                    }
                    height: parent.height
                    cellWidth: 150
                    cellHeight: 120
                    model: root.model
                    boundsBehavior: Flickable.StopAtBounds
                    focus: true
                    clip: true
                    highlightFollowsCurrentItem: true
                    highlight: Rectangle {
                        width: mediaGrid.cellWidth
                        height: mediaGrid.cellHeight
                        color: "transparent"
                        border.width: 0
                    }

                    Keys.onPressed: (event) => {
                        if (modeManager.isMode(root.modeName)) {
                            modeManager.bump()
                        }
                        if (event.key === Qt.Key_Escape) {
                            modeManager.closeAllModes()
                            event.accepted = true
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (currentIndex >= 0) {
                                let path = root.pathAt(currentIndex)
                                if (path) root.openRequested(path)
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                            if (currentIndex > 0) {
                                currentIndex--
                                positionViewAtIndex(currentIndex, GridView.Visible)
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                            if (currentIndex < count - 1) {
                                currentIndex++
                                positionViewAtIndex(currentIndex, GridView.Visible)
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                            let colsPerRow = Math.floor(width / cellWidth)
                            if (colsPerRow > 0 && currentIndex >= colsPerRow) {
                                currentIndex -= colsPerRow
                                positionViewAtIndex(currentIndex, GridView.Visible)
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                            let colsPerRow = Math.floor(width / cellWidth)
                            if (colsPerRow > 0 && currentIndex < count - colsPerRow) {
                                currentIndex += colsPerRow
                                positionViewAtIndex(currentIndex, GridView.Visible)
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                            if (event.modifiers & Qt.ShiftModifier || event.key === Qt.Key_Backtab) {
                                if (currentIndex > 0) {
                                    currentIndex--
                                    positionViewAtIndex(currentIndex, GridView.Visible)
                                } else {
                                    currentIndex = count - 1
                                    positionViewAtIndex(currentIndex, GridView.Visible)
                                }
                            } else {
                                if (currentIndex < count - 1) {
                                    currentIndex++
                                    positionViewAtIndex(currentIndex, GridView.Visible)
                                } else {
                                    currentIndex = 0
                                    positionViewAtIndex(currentIndex, GridView.Visible)
                                }
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Home) {
                            currentIndex = 0
                            positionViewAtIndex(currentIndex, GridView.Visible)
                            event.accepted = true
                        } else if (event.key === Qt.Key_End) {
                            currentIndex = count - 1
                            positionViewAtIndex(currentIndex, GridView.Visible)
                            event.accepted = true
                        } else {
                            event.accepted = false
                        }
                    }

                delegate: Item {
                    id: card
                    width: mediaGrid.cellWidth
                    height: mediaGrid.cellHeight

                    property bool isCurrent: GridView.isCurrentItem
                    property string filePathValue: filePath && filePath.length > 0
                        ? filePath
                        : root.pathAt(index)
                    property string fileNameValue: fileName && fileName.length > 0 ? fileName : ""
                    // Size and mtime: when either moves, whatever was derived from the old file is stale.
                    readonly property string sigValue: fileSize + "|" + (fileModified ? fileModified.getTime() : 0)
                    property string imageSource: {
                        root.revision
                        return filePathValue ? root.thumbnailFor(filePathValue) : ""
                    }
                    readonly property string caption: {
                        root.revision
                        return filePathValue ? root.captionFor(filePathValue) : ""
                    }
                    property bool deleteArmed: false

                    Component.onCompleted: if (filePathValue) root.itemShown(filePathValue, sigValue)
                    onSigValueChanged: if (filePathValue) root.itemShown(filePathValue, sigValue)

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 8
                        radius: 16
                        color: root.theme ? root.theme.surfaceInsetSubtle : Qt.rgba(0, 0, 0, 0.35)
                        border.width: isCurrent ? 2 : 0
                        border.color: isCurrent
                            ? (root.theme ? root.theme.accent : Qt.rgba(0.65, 0.55, 0.85, 0.9))
                            : Qt.rgba(1, 1, 1, 0.15)

                        scale: isCurrent ? 1.0 : 0.9
                        opacity: isCurrent ? 1.0 : 0.7

                        Behavior on scale {
                            NumberAnimation { duration: Theme.Motion.fast; easing.type: Easing.OutCubic }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: Theme.Motion.fast }
                        }

                        Image {
                            id: thumbImage
                            anchors.fill: parent
                            anchors.margins: 6
                            source: imageSource
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                            sourceSize.width: 300
                            opacity: status === Image.Ready ? 1.0 : 0.0

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Theme.Motion.standard
                                    easing.type: Easing.InOutCubic
                                }
                            }

                            onStatusChanged: {
                                if (status === Image.Ready) {
                                    opacity = 1.0
                                } else if (status === Image.Loading) {
                                    opacity = 0.0
                                }
                            }
                        }

                        Item {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 6
                            width: 28
                            height: 28
                            visible: root.canDelete && filePathValue.length > 0
                            z: 2

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: card.deleteArmed
                                    ? Qt.rgba(root.theme ? root.theme.dangerOnDark.r : 0.95, root.theme ? root.theme.dangerOnDark.g : 0.55,
                                              root.theme ? root.theme.dangerOnDark.b : 0.65, 0.9)
                                    : Qt.rgba(0, 0, 0, 0.6)
                                scale: card.deleteArmed ? 1.12 : 1.0

                                Behavior on color { ColorAnimation { duration: Theme.Motion.micro } }
                                Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Easing.OutCubic } }
                            }

                            UI.SvgIcon {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: Quickshell.shellDir + "/assets/icons/trash.svg"
                                color: card.deleteArmed ? Qt.rgba(0.12, 0.04, 0.06, 0.95) : Qt.rgba(1, 0.8, 0.85, 0.95)
                            }

                            Timer {
                                id: disarm
                                interval: 2600
                                onTriggered: card.deleteArmed = false
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton
                                onClicked: {
                                    if (filePathValue.length > 0) {
                                        if (root.confirmDelete && !card.deleteArmed) {
                                            card.deleteArmed = true
                                            disarm.restart()
                                        } else {
                                            card.deleteArmed = false
                                            root.deleteRequested(filePathValue)
                                        }
                                        root.resetAutoCloseTimer()
                                    }
                                    mouse.accepted = true
                                }
                            }
                        }

                        Item {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 6
                            width: 28
                            height: 28
                            visible: root.canCopy && filePathValue.length > 0
                            z: 2
                            property real clickScale: 1.0

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Qt.rgba(0, 0, 0, 0.6)
                            }

                            UI.SvgIcon {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: Quickshell.shellDir + "/assets/icons/copy.svg"
                                color: Qt.rgba(0.92, 0.95, 1, 0.95)
                                scale: parent.clickScale
                                Behavior on scale {
                                    NumberAnimation {
                                        duration: Theme.Motion.micro
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton
                                onClicked: {
                                    if (filePathValue.length > 0) {
                                        parent.clickScale = 1.25
                                        copyClickReset.restart()
                                        root.copyRequested(filePathValue)
                                        root.resetAutoCloseTimer()
                                    }
                                    mouse.accepted = true
                                }
                            }
                            Timer {
                                id: copyClickReset
                                interval: Theme.Motion.dur(160)
                                repeat: false
                                onTriggered: parent.clickScale = 1.0
                            }
                        }

                        // A video's play mark and length, over the frame and under the buttons.
                        Rectangle {
                            anchors.centerIn: thumbImage
                            width: 26
                            height: 26
                            radius: width / 2
                            visible: root.videoBadges
                            color: Qt.rgba(0, 0, 0, 0.5)
                            opacity: isCurrent ? 0.95 : 0.6
                            scale: isCurrent ? 1.0 : 0.9
                            z: 1

                            Behavior on opacity { NumberAnimation { duration: Theme.Motion.fast } }
                            Behavior on scale { NumberAnimation { duration: Theme.Motion.fast; easing.type: Easing.OutCubic } }

                            Shape {
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: 1
                                width: 9
                                height: 10
                                preferredRendererType: Shape.CurveRenderer

                                ShapePath {
                                    fillColor: Qt.rgba(1, 1, 1, 0.92)
                                    strokeColor: Qt.rgba(1, 1, 1, 0.92)
                                    strokeWidth: 1.5
                                    joinStyle: ShapePath.RoundJoin
                                    startX: 0.75; startY: 0.75
                                    PathLine { x: 8.25; y: 5 }
                                    PathLine { x: 0.75; y: 9.25 }
                                    PathLine { x: 0.75; y: 0.75 }
                                }
                            }
                        }

                        Rectangle {
                            anchors.right: thumbImage.right
                            anchors.bottom: thumbImage.bottom
                            anchors.margins: 5
                            width: captionText.implicitWidth + 10
                            height: 16
                            radius: height / 2
                            visible: root.videoBadges && card.caption !== ""
                            color: Qt.rgba(0, 0, 0, 0.6)
                            z: 1

                            Text {
                                id: captionText
                                anchors.centerIn: parent
                                text: card.caption
                                color: Qt.rgba(0.95, 0.95, 0.98, 0.92)
                                font.pixelSize: 9
                                font.family: "M PLUS 2"
                                font.letterSpacing: 0.3
                            }
                        }

                        Rectangle {
                            anchors.fill: thumbImage
                            color: root.theme ? root.theme.surfaceGlass : Qt.rgba(0.15, 0.15, 0.20, 0.5)
                            radius: 10
                            visible: thumbImage.status === Image.Loading || thumbImage.status === Image.Null
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onEntered: {
                                mediaGrid.currentIndex = index
                                mediaGrid.forceActiveFocus()
                            }

                            onClicked: {
                                mediaGrid.currentIndex = index
                                if (filePathValue) root.openRequested(filePathValue)
                        }
                    }
                }
                }
                }
            }

            Common.GlowText {
                Layout.alignment: Qt.AlignHCenter
                text: root.count + " " + (root.count === 1 ? root.itemNounSingular : root.itemNoun)
                color: root.theme ? root.theme.textFaint : Qt.rgba(0.62, 0.62, 0.72, 0.60)
                font.pixelSize: 10
                font.family: "M PLUS 2"
                opacity: 0.6
                glowColor: root.theme && root.theme.glowPrimary
                    ? Qt.rgba(root.theme.glowPrimary.r, root.theme.glowPrimary.g, root.theme.glowPrimary.b, 0.18)
                    : Qt.rgba(0.65, 0.55, 0.85, 0.18)
                glowRadius: 5
                glowSpread: 0.2
                glowSamples: 12
            }
        }
    }

    function resetAutoCloseTimer() {
        if (modeManager.isMode(root.modeName)) modeManager.bump()
    }

    MouseArea {
        anchors.fill: parent
        z: 1
        enabled: modeManager.isMode(root.modeName)
        visible: enabled
        hoverEnabled: true
        onClicked: modeManager.closeAllModes()

        onPositionChanged: {
            if (modeManager.isMode(root.modeName)) {
                root.resetAutoCloseTimer()
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: root.requiredBarSize.topMargin
        anchors.bottomMargin: root.requiredBarSize.bottomMargin
        anchors.leftMargin: root.requiredBarSize.leftMargin
        anchors.rightMargin: root.requiredBarSize.rightMargin
        z: 1.8
        enabled: modeManager.isMode(root.modeName)
        visible: enabled
        hoverEnabled: true
        onClicked: modeManager.bump()
        onPositionChanged: modeManager.bump()
    }

    Component.onCompleted: {
        if (modeManager) {
            modeManager.registerMode(root.modeName, root)
            if (modeManager.isMode(root.modeName)) {
                root.opened()
                focusTimer.restart()
                modeManager.bump()
            }
        }
    }

    Connections {
        target: modeManager
        function onCurrentModeChanged() {
            if (modeManager.isMode(root.modeName)) {
                root.opened()
                focusTimer.restart()
            }
        }
    }

    Timer {
        id: focusTimer
        interval: 500
        running: false
        repeat: false
        onTriggered: {
            if (galleryLayer) {
                galleryLayer.forceActiveFocus()
            }
            Qt.callLater(() => {
                if (mediaGrid) {
                    mediaGrid.forceActiveFocus()
                    if (mediaGrid.count > 0 && mediaGrid.currentIndex < 0) {
                        mediaGrid.currentIndex = 0
                    }
                }
            })
        }
    }
}
