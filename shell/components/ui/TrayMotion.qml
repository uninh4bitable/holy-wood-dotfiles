import QtQuick
import "../../lib" as Theme

QtObject {
    id: motion

    required property bool expanded
    required property real destinationX
    property real destinationWidth: 0
    required property real destinationHeight
    required property bool instant

    readonly property TrayTuning tuning: TrayTuning {}
    readonly property real durationScale: Theme.Motion.speed

    readonly property alias depth: front.position
    readonly property alias spread: sides.position
    readonly property alias neck: attachment.position
    readonly property alias content: ink.position
    readonly property alias anchorX: neckPosition.position
    readonly property alias bodyX: massPosition.position
    readonly property alias menuWidth: breadth.position
    readonly property alias menuHeight: extent.position
    readonly property alias depthVelocity: front.velocity
    readonly property alias spreadVelocity: sides.velocity
    readonly property alias moving: clock.running
    readonly property bool folded: depth === 0 && spread === 0 && neck === 0 && content === 0
    readonly property bool closed: !expanded && folded

    readonly property TraySpring frontChannel: TraySpring { id: front }
    readonly property TraySpring spreadChannel: TraySpring { id: sides }
    readonly property TraySpring neckChannel: TraySpring { id: attachment }
    readonly property TraySpring contentChannel: TraySpring { id: ink }
    readonly property TraySpring anchorChannel: TraySpring { id: neckPosition; tolerance: 0.04 }
    readonly property TraySpring bodyChannel: TraySpring { id: massPosition; tolerance: 0.04 }
    readonly property TraySpring widthChannel: TraySpring { id: breadth; tolerance: 0.04 }
    readonly property TraySpring heightChannel: TraySpring { id: extent; tolerance: 0.04 }

    property bool initialized: false
    function placeAtDestination(): void {
        neckPosition.snap(destinationX)
        massPosition.snap(destinationX)
        breadth.snap(destinationWidth)
        extent.snap(destinationHeight)
    }

    function retarget(): void {
        if (!initialized) return
        const immediate = instant || durationScale <= 0
        if (immediate || folded) placeAtDestination()
        if (immediate) {
            const target = expanded ? 1 : 0
            front.snap(target)
            sides.snap(target)
            attachment.snap(target)
            ink.snap(target)
        }
        if (immediate || (!expanded && folded)) clock.stop()
        else if (!clock.running) clock.start()
    }

    function advance(dt: real): void {
        if (dt <= 0 || durationScale <= 0) return
        const t = dt / durationScale
        const target = expanded ? 1 : 0
        // Keep advance() first in each expression: every active channel must be stepped.
        let active = front.advance(target, expanded ? tuning.openMs : tuning.closeMs, t, 1)
        active = sides.advance(target, expanded ? tuning.spreadOpenMs : tuning.spreadCloseMs, t, 1) || active
        active = attachment.advance(target, expanded ? tuning.neckOpenMs : tuning.neckCloseMs, t, 1) || active
        active = ink.advance(target, expanded ? tuning.contentInMs : tuning.contentOutMs, t, 1) || active
        active = neckPosition.advance(destinationX, tuning.anchorMs, t, 1) || active
        active = massPosition.advance(destinationX, tuning.transferMs, t, tuning.lateralDamping) || active
        active = breadth.advance(destinationWidth, tuning.resizeMs, t, 1) || active
        active = extent.advance(destinationHeight, tuning.resizeMs, t, 1) || active
        if (closed) placeAtDestination()
        if (!active || closed) clock.stop()
    }

    readonly property FrameAnimation animationClock: FrameAnimation {
        id: clock
        onTriggered: motion.advance(frameTime)
    }

    onExpandedChanged: retarget()
    onDestinationXChanged: retarget()
    onDestinationWidthChanged: retarget()
    onDestinationHeightChanged: retarget()
    onDurationScaleChanged: retarget()
    onInstantChanged: retarget()
    Component.onCompleted: {
        initialized = true
        retarget()
    }
}
