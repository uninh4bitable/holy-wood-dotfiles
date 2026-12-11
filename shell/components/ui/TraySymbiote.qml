import QtQuick
import "../../lib" as Theme

// The power-profile symbiote (content/SymbioteSelector.qml) for the tray: a liquid that rests on
// one slot and flows to the next along either axis, drawn by assets/shaders/tray-symbiote-haze.frag.
// Positions are in track coordinates (along the axis of travel, offset by trackOrigin), so a
// scrolling list only moves the origin. Every moving part is a TraySpring: a new target only
// changes the force, so the liquid redirects mid-flight. The clock stops once every spring is
// at rest, and then no uniform changes and nothing is redrawn.
//
// With content set, place this item beneath it (lower z): the content keeps drawing natively over
// the liquid, and a second pass placed just above the content turns its pixels to ink where the
// liquid covers them.
Item {
    id: root

    property bool vertical: false
    // Something to rest on. Off, the liquid withdraws where it is.
    property bool active: false
    property real targetU: 0
    // Pointer along the axis (track coordinates) and across it (item pixels).
    property real cursorU: targetU
    property real cursorCross: crossMid
    property real trackOrigin: 0
    property real crossMid: vertical ? width / 2 : height / 2
    property real halfAlong: 12
    property real halfCross: 12
    property real spacing: 30
    property color baseColor: "transparent"
    property color accentColor: "transparent"
    // Inked where the liquid covers it; it must sit contentMargin inside this item on every side.
    property Item content: null
    property real contentMargin: 0

    readonly property bool springy: !Theme.Motion.reduced && Theme.Motion.speed > 0
    readonly property real fan: 0.07 * spacing

    // The material is thick slime: every spring is near or past critical damping and slow, so the
    // liquid drags and settles instead of bouncing.
    // Each strand lands with its own spread and speed, so they never move in step: the first
    // reaches ahead of the drop, the others follow it.
    readonly property var tipFan: [-1.6, 1.2, -0.3]
    readonly property var tipMs: [430, 560, 690]
    readonly property var tipDamping: [0.9, 0.95, 1]
    // Bends of the neck (0) and of the strands; they lag well behind, so the threads sag.
    readonly property var ctrlMs: [760, 880, 820, 960]
    readonly property var ctrlDamping: [1, 0.95, 1, 0.95]

    property real restU: 0
    property real goalU: 0
    property real poolGoal: 0
    property real seedCross: crossMid

    readonly property TraySpring growChannel: TraySpring { id: growSpring }
    readonly property TraySpring bodyChannel: TraySpring { id: bodySpring; tolerance: 0.04 }
    readonly property TraySpring leadChannel: TraySpring { id: leadSpring; tolerance: 0.04 }
    readonly property TraySpring poolChannel: TraySpring { id: poolSpring; tolerance: 0.04 }
    // How much volume has moved into the leading mass: it lags the gap between the two.
    readonly property TraySpring drainChannel: TraySpring { id: drainSpring }
    // How spread out the mass still is from the last pull: it lags the drain further, so the
    // liquid pools wide where it lands and gathers in slowly.
    readonly property TraySpring settleChannel: TraySpring { id: settleSpring }
    readonly property var tips: [tip0, tip1, tip2]
    readonly property var ctrls: [ctrl0, ctrl1, ctrl2, ctrl3]
    readonly property TraySpring tip0Channel: TraySpring { id: tip0; tolerance: 0.04 }
    readonly property TraySpring tip1Channel: TraySpring { id: tip1; tolerance: 0.04 }
    readonly property TraySpring tip2Channel: TraySpring { id: tip2; tolerance: 0.04 }
    readonly property TraySpring ctrl0Channel: TraySpring { id: ctrl0; tolerance: 0.04 }
    readonly property TraySpring ctrl1Channel: TraySpring { id: ctrl1; tolerance: 0.04 }
    readonly property TraySpring ctrl2Channel: TraySpring { id: ctrl2; tolerance: 0.04 }
    readonly property TraySpring ctrl3Channel: TraySpring { id: ctrl3; tolerance: 0.04 }

    function place(): void {
        bodySpring.snap(restU)
        leadSpring.snap(restU)
        poolSpring.snap(poolGoal)
        drainSpring.snap(0)
        settleSpring.snap(0)
        for (let i = 0; i < 3; ++i) tips[i].snap(goalU + tipFan[i] * fan)
        for (let i = 0; i < 4; ++i) ctrls[i].snap(restU)
    }

    function follow(): void {
        if (active) {
            // Nothing on screen yet: appear on the slot instead of flowing in from a stale one.
            const fresh = growSpring.position < 0.02
            restU = targetU
            // Strands reach a little toward the real pointer; the mass settles on the slot itself.
            goalU = targetU + Math.max(-halfAlong, Math.min(halfAlong, cursorU - targetU)) * 0.4
            // The thickest part pools a little toward the pointer.
            const room = Math.max(0, halfCross - halfAlong) * 0.5
            poolGoal = Math.max(-room, Math.min(room, (cursorCross - crossMid) * 0.35))
            seedCross = cursorCross
            if (fresh) place()
        }
        if (!springy) {
            growSpring.snap(active ? 1 : 0)
            place()
            clock.stop()
        } else if (!clock.running) {
            clock.start()
        }
    }

    function advance(dt: real): void {
        if (dt <= 0 || !springy) return
        const t = dt / Theme.Motion.speed
        // Keep advance() first in each expression: every channel must be stepped.
        let moving = growSpring.advance(active ? 1 : 0, active ? 720 : 460, t, active ? 0.92 : 1)
        // The drop leads; the body clings where it was and is dragged after the drop rather than
        // toward the slot, so it starts late and its volume is drawn out through the neck before
        // being taken back at the new slot.
        moving = leadSpring.advance(restU, 800, t, 0.95) || moving
        moving = bodySpring.advance(leadSpring.position, 1150, t, 1) || moving
        moving = poolSpring.advance(poolGoal, 760, t, 1) || moving
        const apart = Math.min(1, Math.abs(leadSpring.position - bodySpring.position) / (0.8 * Math.max(1, spacing)))
        moving = drainSpring.advance(apart * apart * (3 - 2 * apart), 820, t, 1) || moving
        moving = settleSpring.advance(drainSpring.position, 1200, t, 1) || moving
        for (let i = 0; i < 3; ++i)
            moving = tips[i].advance(goalU + tipFan[i] * fan, tipMs[i], t, tipDamping[i]) || moving
        for (let i = 0; i < 4; ++i)
            moving = ctrls[i].advance(restU, ctrlMs[i], t, ctrlDamping[i]) || moving
        if (!moving) clock.stop()
    }

    FrameAnimation {
        id: clock
        onTriggered: root.advance(frameTime)
    }

    onActiveChanged: follow()
    onTargetUChanged: follow()
    onCursorUChanged: if (active) follow()
    onCursorCrossChanged: if (active) follow()
    onSpringyChanged: follow()

    readonly property bool shown: growSpring.position > 0.001
    visible: shown

    // Only the content's coverage is read, and only while there is liquid to ink it.
    readonly property alias contentTexture: contentTexture
    ShaderEffectSource {
        id: contentTexture
        sourceItem: root.content
        sourceRect: Qt.rect(-root.contentMargin, -root.contentMargin, root.width, root.height)
        live: ink.visible
        visible: false
    }

    TraySymbiotePass { symbiote: root; anchors.fill: parent }

    TraySymbiotePass {
        id: ink
        symbiote: root
        parent: root.content ? root.parent : root
        x: root.x
        y: root.y
        z: root.content ? root.content.z + 1 : 0
        width: root.width
        height: root.height
        visible: root.content !== null && root.shown
        inkPass: 1
    }
}
