import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import "../../../lib" as Theme

// Night Light in the bar, drawn like its neighbours: outlines in a 24-unit space, text colour at
// rest, the wallpaper's accent when lit.
//
// The body is one closed loop of five cubics that is a sun's disc by day and a crescent by night,
// and every shape between them is the same loop, so a change of state reshapes it continuously, in
// two movements: the disc swells into a full moon whose edge swallows the rays from the inside out,
// nearest the shadow first and turning as they go; then a shadow disc slides in from the upper
// right and bites the moon through its real phases (each frame an exact bite, its two tips born at
// one point and drawing apart) down to the crescent. The two rays the shadow reaches first are
// caught instead: each gathers to a point and travels on a curve into the bite, opening as a star. Lit, a charge runs round the crescent (as on the
// Game Mode controller) and stays partial while the schedule fades the screen, so a transition in
// progress shows. Automatic puts a satellite on a 24-hour orbit at the current time.
//
// Everything is a function of a few plain properties: the morph is one progress value animated
// from wherever it is, hover and the rest are springs, flourishes are one-shots that are zero at
// both ends. A reversal mid-flight continues from the current shape, and nothing moves at rest.
//
// The icon only shows the engine's state (Theme.DisplayBackend): clicks send requests and the icon
// moves when the engine reports back. Left click opens the panel, right click toggles Night Light,
// the wheel changes its intensity.
AbstractButton {
    id: root
    required property var theme
    required property var modeManager

    implicitWidth: modeManager.barScale(24)
    implicitHeight: implicitWidth
    Layout.alignment: Qt.AlignVCenter
    padding: modeManager.barScale(2)
    hoverEnabled: true
    Accessible.name: "Night Light"
    Accessible.description: !online ? "Display engine offline"
        : (engine.mode === "off" ? "Off" : night ? "On, " + Math.round(engine.nightKelvin) + " K" : "Waiting for the evening")
        + (scheduled ? ", automatic" : "")

    readonly property var engine: Theme.DisplayBackend
    readonly property bool springy: !Theme.Motion.reduced

    // ---- state, from the engine only. Plain bindings, so a preview can drive them.

    property bool online: engine.online
    property bool night: online && engine.nightActive
    property real level: night ? clamp01(engine.nightLevel) : 0
    property bool scheduled: online && engine.mode === "auto"
    property bool held: online && engine.overrideKind !== "none"
    property real intensity: online ? engine.intensity : 0
    property real nightFrom: engine.minutesOf(engine.startTime) / 1440
    property real nightTo: engine.minutesOf(engine.endTime) / 1440

    // ---- colours: the shell's tokens, so the icon follows the wallpaper like the rest of the bar

    readonly property color baseColor: theme ? theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.9)
    readonly property color accentColor: theme ? theme.accent : Qt.rgba(0.86, 0.08, 0.24, 1)
    // Night Light keeps a warm identity: the theme's accent turned at most 24° toward amber,
    // with the theme's own saturation and lightness, so it stays the wallpaper's colour.
    readonly property color litColor: warmed(accentColor)
    // The halo alone takes some of the real night white point.
    readonly property color glowColor: mixColor(litColor, engine.kelvinColor(Math.min(engine.fullKelvin, 4200)), 0.4)

    function warmed(c) {
        if (c.hslHue < 0)
            return c
        let d = 0.075 - c.hslHue
        if (d > 0.5) d -= 1
        if (d < -0.5) d += 1
        let h = c.hslHue + Math.max(-0.067, Math.min(0.067, d))
        if (h < 0) h += 1
        if (h >= 1) h -= 1
        return Qt.hsla(h, c.hslSaturation, c.hslLightness, c.a)
    }
    function mixColor(a, b, t) {
        t = clamp01(t)
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
    }
    function withAlpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, c.a * Math.max(0, Math.min(1, a)))
    }

    // ---- easing helpers

    function clamp01(x) {
        return Math.max(0, Math.min(1, x))
    }
    function win(t, a, b) {
        return clamp01((t - a) / (b - a))
    }
    function ease(t) {
        t = clamp01(t)
        return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
    }
    function easeOut(t) {
        t = clamp01(t)
        return 1 - Math.pow(1 - t, 3)
    }
    function backOut(t) {
        t = clamp01(t) - 1
        return t * t * (2.7 * t + 1.7) + 1
    }
    function bump(t, c, w) {
        const u = (t - c) / w
        return Math.exp(-u * u)
    }

    // ---- the morph: one progress value, 0 sun, 1 crescent, animated from wherever it is

    property real m: 0
    NumberAnimation { id: morphAnim; target: root; property: "m"; easing.type: Easing.Linear }
    function retarget() {
        const to = night ? 1 : 0
        morphAnim.stop()
        if (!springy || m === to) {
            m = to
            return
        }
        morphAnim.from = m
        morphAnim.to = to
        morphAnim.duration = Math.max(1, Math.round(1150 * Math.abs(to - m)))
        morphAnim.start()
    }
    onNightChanged: retarget()
    onSpringyChanged: if (!springy) retarget()

    // The charge follows the night light's own fade.
    property real charge: level
    Behavior on charge { enabled: root.springy; SpringAnimation { spring: 2.0; damping: 0.55; epsilon: 0.002 } }

    // ---- Automatic: the orbit appears on a spring; the satellite sweeps in once on arrival

    property real autoT: scheduled ? 1 : 0
    Behavior on autoT { enabled: root.springy; SpringAnimation { spring: 2.4; damping: 0.4; epsilon: 0.002 } }
    property real introT: 1
    NumberAnimation { id: intro; target: root; property: "introT"; from: 0; to: 1; duration: 1000; easing.type: Easing.Linear }
    onScheduledChanged: if (scheduled && springy) intro.restart()
    // A lap of the orbit on hover; it ends where it began, so resetting it never jumps.
    property real lapT: 0
    SequentialAnimation {
        id: lap
        NumberAnimation { target: root; property: "lapT"; from: 0; to: 1; duration: 1050; easing.type: Easing.Linear }
        PropertyAction { target: root; property: "lapT"; value: 0 }
    }

    // ---- hover: a held pose on a spring and a one-shot flourish for the form being shown

    property real hoverTarget: hovered ? 1 : 0
    property real hoverT: hoverTarget
    Behavior on hoverT { enabled: root.springy; SpringAnimation { spring: 4.2; damping: 0.32; epsilon: 0.002 } }
    property real fx: 0
    property int fxKind: 0
    NumberAnimation {
        id: flourish
        target: root; property: "fx"; from: 0; to: 1
        duration: root.fxKind === 0 ? 780 : 920
        easing.type: Easing.Linear
    }
    onHoverTargetChanged: {
        if (hoverTarget < 0.5)
            return
        engine.reconnectNow()
        if (!springy || !online)
            return
        if (!flourish.running && (m <= 0 || m >= 1)) {
            fxKind = m >= 1 ? 1 : 0
            flourish.start()
        }
        if (scheduled && !lap.running && !intro.running)
            lap.start()
    }

    Component.onCompleted: {
        m = night ? 1 : 0
        refreshNow()
    }

    // ---- the orbit's clock: the satellite moves 0.25° a minute, so a ten-minute step is below a
    // pixel. It ticks only while the orbit is shown.

    property real dayFraction: 0
    function refreshNow() {
        const d = new Date()
        dayFraction = (d.getHours() * 60 + d.getMinutes()) / 1440
    }
    Timer {
        interval: 600000
        repeat: true
        running: root.scheduled && root.visible
        onRunningChanged: if (running) root.refreshNow()
        onTriggered: root.refreshNow()
    }
    Connections {
        target: root.engine
        function onPhaseChanged() { root.refreshNow() }
    }

    // ---- geometry

    readonly property real sunX: 12
    readonly property real sunY: 12
    readonly property real moonX: 12.8
    readonly property real moonY: 11.2

    function arcSeg(cx, cy, R, a0, sw) {
        const r0 = a0 * Math.PI / 180, r1 = (a0 + sw) * Math.PI / 180
        const k = 4 / 3 * Math.tan((r1 - r0) / 4) * R
        const x1 = cx + R * Math.cos(r1), y1 = cy + R * Math.sin(r1)
        return [cx + R * Math.cos(r0) - k * Math.sin(r0), cy + R * Math.sin(r0) + k * Math.cos(r0),
                x1 + k * Math.sin(r1), y1 - k * Math.cos(r1), x1, y1]
    }
    function polar(cx, cy, R, a) {
        const r = a * Math.PI / 180
        return [cx + R * Math.cos(r), cy + R * Math.sin(r)]
    }

    // A moon of radius R bitten by a shadow disc of radius Rb whose centre lies d away along
    // `axis`: a start point and five cubics, three on the lit edge and two on the shadow's. At
    // d = R + Rb the shadow only touches it, the two tips meet and the loop is a full circle, which
    // is also how the sun's disc is drawn; so every frame of the morph is this one loop.
    function bitten(cx, cy, R, d, Rb, axis) {
        const a = (d * d + R * R - Rb * Rb) / (2 * d)
        const phi = Math.acos(Math.max(-1, Math.min(1, a / R))) * 180 / Math.PI
        const tipB = axis - phi, tipA = axis + phi
        const outer = -(360 - 2 * phi) / 3
        const bx = cx + d * Math.cos(axis * Math.PI / 180), by = cy + d * Math.sin(axis * Math.PI / 180)
        const ta = polar(cx, cy, R, tipA), tb = polar(cx, cy, R, tipB)
        const ba = Math.atan2(ta[1] - by, ta[0] - bx) * 180 / Math.PI
        let sweep = ((Math.atan2(tb[1] - by, tb[0] - bx) * 180 / Math.PI - ba) % 360 + 360) % 360
        if (sweep > 300)
            sweep = 0
        return tb.concat(arcSeg(cx, cy, R, tipB, outer), arcSeg(cx, cy, R, tipB + outer, outer),
            arcSeg(cx, cy, R, tipB + 2 * outer, outer), arcSeg(bx, by, Rb, ba, sweep / 2), arcSeg(bx, by, Rb, ba + sweep / 2, sweep / 2))
    }

    function fmt(v) {
        return v.toFixed(3)
    }
    function circlePath(x, y, r) {
        return "M " + fmt(x + r) + " " + fmt(y) + " A " + fmt(r) + " " + fmt(r) + " 0 1 0 " + fmt(x - r) + " " + fmt(y)
            + " A " + fmt(r) + " " + fmt(r) + " 0 1 0 " + fmt(x + r) + " " + fmt(y) + " Z"
    }
    // A four-pointed star with concave sides.
    function starPath(x, y, s, rot) {
        const r = rot * Math.PI / 180, c = Math.cos(r), sn = Math.sin(r), q = 0.17 * s
        const p = (u, v) => fmt(x + u * c - v * sn) + " " + fmt(y + u * sn + v * c)
        return "M " + p(0, -s) + " Q " + p(q, -q) + " " + p(s, 0) + " Q " + p(q, q) + " " + p(0, s)
            + " Q " + p(-q, q) + " " + p(-s, 0) + " Q " + p(-q, -q) + " " + p(0, -s) + " Z"
    }
    function arcPath(cx, cy, R, a0, sweep) {
        const n = Math.max(1, Math.ceil(Math.abs(sweep) / 80))
        const st = polar(cx, cy, R, a0)
        let s = "M " + fmt(st[0]) + " " + fmt(st[1])
        for (let i = 0; i < n; i++) {
            const g = arcSeg(cx, cy, R, a0 + i * sweep / n, sweep / n)
            s += " C " + g.map(fmt).join(" ")
        }
        return s
    }

    readonly property var geometry: {
        const m = root.m
        // Two movements: the swell (g1) and the shadow (g2), overlapping a little.
        const g1 = win(m, 0.08, 0.52), g2 = win(m, 0.40, 0.92)
        const e1 = ease(g1)
        const mb = win(m, 0.08, 0.92)
        const eb = ease(mb)
        const hs = hoverT * (1 - eb), hm = hoverT * eb
        const sunFx = fxKind === 0 ? fx : 0, moonFx = fxKind === 1 ? fx : 0

        // The whole glyph turns and draws in a little mid-morph, so the change reads as a rebuild;
        // in Automatic it makes room for the orbit.
        const scale = (1 - 0.08 * autoT) * (1 - 0.07 * Math.sin(Math.PI * mb))
            * (1 + 0.04 * hs + 0.05 * hm + 0.06 * bump(sunFx, 0.5, 0.12))
        const turn = -16 * Math.sin(Math.PI * mb) - 11 * hm + 7 * bump(moonFx, 0.34, 0.14)
        const tr = turn * Math.PI / 180, tc = Math.cos(tr), ts = Math.sin(tr)
        const T = (x, y) => [12 + scale * ((x - 12) * tc - (y - 12) * ts), 12 + scale * ((x - 12) * ts + (y - 12) * tc)]
        const P = (pt) => fmt(pt[0]) + " " + fmt(pt[1])

        // Body. The swell breathes past its size and settles; the shadow sweeps in on a slight
        // diagonal, from above the axis down onto it.
        const R = 4.6 + 3.6 * e1 + 0.35 * bump(g1, 0.78, 0.16)
        const bcx = sunX + (moonX - sunX) * e1, bcy = sunY + (moonY - sunY) * e1
        const e2 = ease(g2), Rb = R * 7.4 / 8.2
        const loop = bitten(bcx, bcy, R, R + Rb + (R * 4.6 / 8.2 - R - Rb) * e2, Rb, -45 - 14 * (1 - e2))
        const pts = []
        for (let j = 0; j < 16; j++)
            pts.push(T(loop[2 * j], loop[2 * j + 1]))
        let body = "M " + P(pts[0])
        let length = 0
        for (let sgm = 0; sgm < 5; sgm++) {
            const p0 = pts[3 * sgm], p1 = pts[3 * sgm + 1], p2 = pts[3 * sgm + 2], p3 = pts[3 * sgm + 3]
            body += " C " + P(p1) + " " + P(p2) + " " + P(p3)
            let px = p0[0], py = p0[1]
            for (let k = 1; k <= 8; k++) {
                const u = k / 8, v = 1 - u
                const x = v * v * v * p0[0] + 3 * v * v * u * p1[0] + 3 * v * u * u * p2[0] + u * u * u * p3[0]
                const y = v * v * v * p0[1] + 3 * v * v * u * p1[1] + 3 * v * u * u * p2[1] + u * u * u * p3[1]
                length += Math.hypot(x - px, y - py)
                px = x
                py = y
            }
        }
        body += " Z"

        // Rays: long on the axes, short between, turning as they go. The swelling edge swallows them
        // from the inside; those nearest the shadow give way a little earlier.
        const cx = bcx, cy = bcy
        const bodyR = R
        const spin = 9 * hs + 30 * ease(win(m, 0.0, 0.42))
        const rays = []
        const caught = []
        for (let i = 0; i < 8; i++) {
            const a0 = -90 + 45 * i
            const a = (a0 + spin) * Math.PI / 180
            const r1 = 7.4
            // Zero at both ends of the flourish, so it never leaves a ray lit.
            const wave = bump(sunFx, 0.2 + 0.075 * i, 0.07)
            const r2 = (i % 2 === 0 ? 9.9 : 9.1) + 0.55 * hs + 1.0 * wave
            let inner, alpha, width = 1.7
            if (i === 1 || i === 2) {
                // Caught: the ray gathers to its outer end and leaves as a star.
                const c1 = ease(win(m, i === 1 ? 0.02 : 0.06, i === 1 ? 0.22 : 0.26))
                inner = r1 + (r2 - r1) * c1
                alpha = 1 - win(c1, 0.3, 0.65)
                caught.push({ c1: c1, x: cx + r2 * Math.cos(a), y: cy + r2 * Math.sin(a) })
            } else {
                // Nearest the shadow (upper right) gives way first.
                const od = Math.abs(((a0 + 45) % 360 + 540) % 360 - 180) / 180
                inner = Math.max(r1, bodyR + 2.6) + 0.6 * ease(win(m, 0.03 + 0.06 * od, 0.24 + 0.06 * od))
                const left = clamp01((r2 - inner) / 2.6)
                alpha = Math.pow(win(left, 0.15, 0.6), 2)
                width = 1.7 * (0.55 + 0.45 * left)
            }
            inner = Math.min(inner, r2)
            const p1 = T(cx + inner * Math.cos(a), cy + inner * Math.sin(a))
            const p2 = T(cx + r2 * Math.cos(a), cy + r2 * Math.sin(a))
            rays.push({ path: "M " + P(p1) + " L " + P(p2), alpha: alpha, lit: wave, width: width })
        }

        // Stars: each caught ray travels on a curve into the bite and opens.
        const starDefs = [
            { dx: 3.4, dy: -3.6, size: 2.2, travel: [0.20, 0.66], bloom: 0.62, tw: 0.58 },
            { dx: 5.6, dy: -1.0, size: 1.35, travel: [0.26, 0.72], bloom: 0.70, tw: 0.74 }
        ]
        const stars = []
        for (let s = 0; s < 2; s++) {
            const sd = starDefs[s], c = caught[s]
            const bx = moonX + sd.dx, by = moonY + sd.dy
            const c2 = ease(win(m, sd.travel[0], sd.travel[1]))
            const vx = bx - c.x, vy = by - c.y
            const arc = 1.4 * Math.sin(Math.PI * c2)
            let x = c.x + vx * c2 - vy * arc / Math.max(0.001, Math.hypot(vx, vy))
            let y = c.y + vy * c2 + vx * arc / Math.max(0.001, Math.hypot(vx, vy))
            // On hover the stars drift a little away from the moon.
            const ox = x - moonX, oy = y - moonY, ol = Math.max(0.001, Math.hypot(ox, oy))
            x += ox / ol * 0.35 * hm
            y += oy / ol * 0.35 * hm
            const c3 = win(m, sd.bloom, 1.0)
            const tw = bump(moonFx, sd.tw, 0.07)
            const size = sd.size * (0.32 + 0.68 * backOut(c3)) * (1 + 0.5 * tw) * scale
            const rot = 45 * (1 - easeOut(c3)) + 45 * tw + turn
            const p = T(x, y)
            stars.push({ path: starPath(p[0], p[1], size, rot), alpha: win(c.c1, 0.25, 0.55) })
        }

        // Lit: the charge grows round the outline as the moon forms, then follows the fade.
        const shown = Math.min(charge, win(m, 0.72, 1.0))
        const glint = win(moonFx, 0.0, 0.62)
        const halo = T(moonX, moonY)

        // Orbit: midnight at the bottom, noon at the top, clockwise.
        const intro = easeOut(introT)
        const phiSat = 90 + 360 * dayFraction - 220 * (1 - intro) + 360 * ease(lapT)
        const gap = 13 + 34 * (1 - intro) + 26 * Math.sin(Math.PI * lapT)
        const orbitR = 11.2
        const sat = []
        const radii = [1.2, 0.8, 0.55]
        for (let k = 0; k < 3; k++) {
            const sp = polar(12, 12, orbitR, phiSat - k * gap)
            sat.push(circlePath(sp[0], sp[1], radii[k] * Math.max(0.001, autoT)))
        }
        const windowSweep = 360 * (((nightTo - nightFrom) % 1 + 1) % 1)

        return {
            body: body, length: length, rays: rays, stars: stars, shown: shown, glint: glint,
            haloX: halo[0], haloY: halo[1], haloR: 10.5 * scale,
            sat: sat, nightArc: arcPath(12, 12, orbitR, 90 + 360 * nightFrom, windowSweep),
            moon: eb
        }
    }

    readonly property bool satelliteInNight: {
        const f = dayFraction
        return nightFrom <= nightTo ? f >= nightFrom && f < nightTo : f >= nightFrom || f < nightTo
    }
    readonly property color satelliteColor: satelliteInNight && !held ? litColor : baseColor

    opacity: !online ? 0.35 : night || hoverTarget > 0.5 || visualFocus ? 1 : 0.65
    Behavior on opacity { NumberAnimation { duration: Theme.Motion.micro } }

    contentItem: Item {
        id: frame

        Item {
            width: 24
            height: 24
            transformOrigin: Item.TopLeft
            scale: frame.width / 24

            Item {
                anchors.fill: parent
                property real pressScale: root.down ? 0.9 : 1
                scale: pressScale
                Behavior on pressScale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                // The light the moon throws on the bar: a gradient fill, not a glow pass.
                Shape {
                    id: halo
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property real strength: root.geometry.shown * (0.45 + 0.55 * root.intensity) + 0.12 * root.hoverT * root.geometry.shown
                    visible: strength > 0.01
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: root.geometry.haloX; centerY: root.geometry.haloY; centerRadius: root.geometry.haloR
                            focalX: root.geometry.haloX; focalY: root.geometry.haloY
                            GradientStop { position: 0; color: root.withAlpha(root.glowColor, 0.34 * halo.strength) }
                            GradientStop { position: 1; color: root.withAlpha(root.glowColor, 0) }
                        }
                        PathSvg { path: root.circlePath(root.geometry.haloX, root.geometry.haloY, root.geometry.haloR) }
                    }
                }

                // Automatic: the night window on hover, the satellite and its trail.
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    visible: root.autoT > 0.01
                    ShapePath {
                        strokeColor: root.withAlpha(root.litColor, 0.55 * root.hoverT * root.autoT * (root.held ? 0.5 : 1))
                        strokeWidth: 0.9
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathSvg { path: root.geometry.nightArc }
                    }
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.withAlpha(root.satelliteColor, 0.28 * root.autoT * (root.held ? 0 : 1))
                        PathSvg { path: root.geometry.sat[2] }
                    }
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.withAlpha(root.satelliteColor, 0.55 * root.autoT * (root.held ? 0 : 1))
                        PathSvg { path: root.geometry.sat[1] }
                    }
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.withAlpha(root.satelliteColor, root.autoT * (root.held ? 0.45 : 1))
                        PathSvg { path: root.geometry.sat[0] }
                    }
                }

                Repeater {
                    model: 8
                    Shape {
                        id: ray
                        required property int index
                        readonly property var spec: root.geometry.rays[index]
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        visible: spec.alpha > 0.01
                        // The hover wave lights each ray in turn, as the charge lights the
                        // controller's buttons.
                        ShapePath {
                            strokeColor: root.withAlpha(root.mixColor(root.baseColor, root.litColor, 0.9 * ray.spec.lit), ray.spec.alpha)
                            strokeWidth: ray.spec.width
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathSvg { path: ray.spec.path }
                        }
                    }
                }

                Shape {
                    id: body
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property real w: 1.8
                    readonly property real len: Math.max(1, root.geometry.length)

                    ShapePath {
                        strokeColor: root.baseColor
                        strokeWidth: body.w
                        fillColor: root.withAlpha(root.litColor, 0.22 * root.geometry.shown)
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: root.geometry.body }
                    }
                    // The charge, drawn as a dash trimmed to its share of the outline.
                    ShapePath {
                        strokeColor: root.withAlpha(root.litColor, root.geometry.shown > 0.001 ? 1 : 0)
                        strokeWidth: body.w
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [Math.max(0.001, body.len * root.geometry.shown / body.w), body.len * 2 / body.w]
                        PathSvg { path: root.geometry.body }
                    }
                    // Its bright front, while the charge is partial.
                    ShapePath {
                        strokeColor: root.withAlpha(root.mixColor(root.litColor, Qt.rgba(1, 1, 1, 1), 0.55),
                            0.85 * Math.sin(Math.PI * root.geometry.shown))
                        strokeWidth: 1.1
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [1.0 / 1.1, body.len * 3 / 1.1]
                        dashOffset: -(body.len * root.geometry.shown - 1.0) / 1.1
                        PathSvg { path: root.geometry.body }
                    }
                    // Hovering the moon runs a glint along its edge.
                    ShapePath {
                        strokeColor: root.withAlpha(root.mixColor(root.geometry.shown > 0.5 ? root.litColor : root.baseColor, Qt.rgba(1, 1, 1, 1), 0.6),
                            0.9 * Math.sin(Math.PI * root.geometry.glint) * root.geometry.moon)
                        strokeWidth: 1.1
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [1.8 / 1.1, body.len * 3 / 1.1]
                        dashOffset: -(body.len * root.ease(root.geometry.glint) - 1.8) / 1.1
                        PathSvg { path: root.geometry.body }
                    }
                }

                Shape {
                    id: starLayer
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property color ink: root.mixColor(root.baseColor, root.mixColor(root.litColor, root.baseColor, 0.3), root.geometry.shown)
                    visible: root.geometry.stars[0].alpha > 0.01 || root.geometry.stars[1].alpha > 0.01
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.withAlpha(starLayer.ink, root.geometry.stars[0].alpha)
                        PathSvg { path: root.geometry.stars[0].path }
                    }
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.withAlpha(starLayer.ink, root.geometry.stars[1].alpha)
                        PathSvg { path: root.geometry.stars[1].path }
                    }
                }
            }
        }
    }

    HoverHandler { cursorShape: Qt.PointingHandCursor }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: root.engine.toggle()
    }

    // One notch (120) is 5 %; touchpads send small deltas, so they accumulate to whole notches.
    property real _wheel: 0
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            if (!root.online)
                return
            root._wheel += event.angleDelta.y
            const notches = root._wheel > 0 ? Math.floor(root._wheel / 120) : Math.ceil(root._wheel / 120)
            if (notches === 0)
                return
            root._wheel -= notches * 120
            const v = Math.round(Math.max(0, Math.min(1, root.engine.intensity + 0.05 * notches)) * 100) / 100
            if (v !== root.engine.intensity)
                root.engine.commit({ nightLight: { intensity: v } })
        }
    }

    onClicked: modeManager.switchMode("display")
}
