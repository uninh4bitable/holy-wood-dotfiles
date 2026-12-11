import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell.Services.UPower
import "../../../lib" as Theme

// One energy glyph in three forms: a bolt split by its cut, a circle split by its S, a leaf split
// by its rib. Every form is the same two closed loops of four cubics with the same winding, so a
// profile change morphs the geometry point by point instead of swapping pictures. Hover holds a
// pose on a spring and plays each profile's own flourish; both are additive and start and end at
// rest, so leaving, re-entering or switching mid-flight never jumps.
AbstractButton {
    id: root

    required property var modeManager
    required property var theme
    required property var batteryManager

    readonly property bool available: !!batteryManager && batteryManager.present

    // 0 performance, 1 balanced, 2 power saver. A plain binding so a preview can drive it.
    property int profile: PowerProfiles.profile === PowerProfile.Performance ? 0
        : PowerProfiles.profile === PowerProfile.PowerSaver ? 2 : 1

    visible: available
    implicitWidth: modeManager.barScale(24)
    implicitHeight: implicitWidth
    Layout.alignment: Qt.AlignVCenter
    Accessible.name: "Power profile"
    hoverEnabled: true
    padding: modeManager.barScale(2)

    readonly property bool springy: !Theme.Motion.reduced
    readonly property color baseColor: theme ? theme.textPrimary : Qt.rgba(0.92, 0.92, 0.96, 0.9)
    readonly property color accentColor: theme ? theme.accent : Qt.rgba(0.86, 0.08, 0.24, 1)

    // ---- shapes: per loop a start point and four cubics (c1, c2, end), the last end closing it

    function line(ax, ay, bx, by) {
        return [ax + (bx - ax) / 3, ay + (by - ay) / 3, ax + 2 * (bx - ax) / 3, ay + 2 * (by - ay) / 3, bx, by]
    }
    function polygon(pts) {
        let out = [pts[0], pts[1]]
        for (let i = 0; i < 4; i++) {
            const a = i * 2, b = ((i + 1) % 4) * 2
            out = out.concat(line(pts[a], pts[a + 1], pts[b], pts[b + 1]))
        }
        return out
    }

    readonly property var forms: {
        // Bolt: two shards sharing the diagonal cut C–F.
        const bolt = [
            polygon([14.8, 2.2, 4.6, 13.8, 11.2, 13.8, 12.8, 9.4]),
            polygon([9.0, 21.8, 19.4, 9.4, 12.8, 9.4, 11.2, 13.8])
        ]
        // Balance: a circle cut by an S into two interlocking halves.
        const R = 8.6, k = 0.5523 * R, s = 4 / 3 * 4.3
        const circle = [
            [12, 3.4,  12 - k, 3.4, 3.4, 12 - k, 3.4, 12,
                       3.4, 12 + k, 12 - k, 20.6, 12, 20.6,
                       12 + s, 20.6, 12 + s, 12, 12, 12,
                       12 - s, 12, 12 - s, 3.4, 12, 3.4],
            [12, 20.6, 12 + k, 20.6, 20.6, 12 + k, 20.6, 12,
                       20.6, 12 - k, 12 + k, 3.4, 12, 3.4,
                       12 - s, 3.4, 12 - s, 12, 12, 12,
                       12 + s, 12, 12 + s, 20.6, 12, 20.6]
        ]
        // Leaf: two halves sharing the rib from base B to tip T.
        const T = [19.6, 4.4], B = [5.2, 18.8], M = [12.4, 11.6]
        const u = [0.7071, -0.7071], n = [-0.7071, -0.7071]
        const W1 = [M[0] + n[0] * 5.0, M[1] + n[1] * 5.0], W2 = [M[0] - n[0] * 5.0, M[1] - n[1] * 5.0]
        const leaf = [
            [T[0], T[1],
             T[0] + n[0] * 1.5 - u[0] * 2.4, T[1] + n[1] * 1.5 - u[1] * 2.4, W1[0] + u[0] * 4.2, W1[1] + u[1] * 4.2, W1[0], W1[1],
             W1[0] - u[0] * 4.2, W1[1] - u[1] * 4.2, B[0] + n[0] * 2.4 + u[0] * 0.4, B[1] + n[1] * 2.4 + u[1] * 0.4, B[0], B[1]]
                .concat(line(B[0], B[1], M[0], M[1])).concat(line(M[0], M[1], T[0], T[1])),
            [B[0], B[1],
             B[0] - n[0] * 2.4 + u[0] * 0.4, B[1] - n[1] * 2.4 + u[1] * 0.4, W2[0] - u[0] * 4.2, W2[1] - u[1] * 4.2, W2[0], W2[1],
             W2[0] + u[0] * 4.2, W2[1] + u[1] * 4.2, T[0] - n[0] * 1.5 - u[0] * 2.4, T[1] - n[1] * 1.5 - u[1] * 2.4, T[0], T[1]]
                .concat(line(T[0], T[1], M[0], M[1])).concat(line(M[0], M[1], B[0], B[1]))
        ]
        return [bolt, circle, leaf]
    }

    // ---- morph between forms, from wherever the geometry currently is

    property var fromForm: forms[profile]
    property var toForm: forms[profile]
    property int fromProfile: profile
    property real morph: 1

    function ease(t) {
        t = Math.max(0, Math.min(1, t))
        return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
    }
    function bump(t, c, w) {
        const u = (t - c) / w
        return Math.exp(-u * u)
    }
    // Each point leaves a little after the previous one, so the outline flows into the next form.
    function morphed(m) {
        const out = []
        for (let sp = 0; sp < 2; sp++) {
            const a = fromForm[sp], b = toForm[sp], loop = []
            for (let i = 0; i < a.length; i += 2) {
                const t = ease((m - (i / 2) * 0.022 - sp * 0.06) / (1 - 0.32))
                loop.push(a[i] + (b[i] - a[i]) * t, a[i + 1] + (b[i + 1] - a[i + 1]) * t)
            }
            out.push(loop)
        }
        return out
    }

    onProfileChanged: {
        const current = morphed(morph)
        fromProfile = morph < 0.5 ? fromProfile : toProfileShown
        fromForm = current
        toForm = forms[profile]
        toProfileShown = profile
        morphAnim.stop()
        if (springy) {
            morph = 0
            morphAnim.start()
        } else {
            morph = 1
        }
    }
    property int toProfileShown: profile
    NumberAnimation { id: morphAnim; target: root; property: "morph"; from: 0; to: 1; duration: 440; easing.type: Easing.Linear }

    // ---- hover: a held pose on a spring plus a one-shot flourish per profile

    property real hoverTarget: hovered ? 1 : 0
    property real hoverT: hoverTarget
    Behavior on hoverT { enabled: root.springy; SpringAnimation { spring: 4.2; damping: 0.32; epsilon: 0.002 } }

    property real fx: 0
    property int fxProfile: profile
    NumberAnimation {
        id: flourish
        target: root; property: "fx"; from: 0; to: 1
        duration: root.fxProfile === 0 ? 620 : root.fxProfile === 1 ? 780 : 860
        easing.type: Easing.Linear
    }
    onHoverTargetChanged: {
        if (hoverTarget > 0.5 && springy && !flourish.running && morph >= 1) {
            fxProfile = profile
            flourish.start()
        }
    }

    // Per profile: [dx0, dy0, dx1, dy1, spin, perpScale, lit0, lit1, scale] for the two loops.
    function pose(p, h, f) {
        if (p === 0) {
            // Charge: the shards are torn apart along the cut, then slam back together as
            // the discharge lights the upper shard, then the lower one.
            const s = 0.45 * h + 1.5 * bump(f, 0.2, 0.09) - 0.25 * bump(f, 0.34, 0.05)
            return [-0.94 * s, -0.34 * s, 0.94 * s, 0.34 * s, 0, 1,
                    bump(f, 0.38, 0.1), bump(f, 0.5, 0.1), 1 + 0.07 * h + 0.05 * bump(f, 0.36, 0.06)]
        }
        if (p === 1) {
            // Orbit: the halves drift apart, circle each other half a turn and lock level again.
            const e = ease(Math.min(1, f / 0.85))
            const sep = 0.35 * h + 1.6 * Math.sin(Math.PI * e)
            const a = Math.PI * e
            return [-Math.cos(a) * sep, -Math.sin(a) * sep, Math.cos(a) * sep, Math.sin(a) * sep, 180 * e, 1,
                    0.6 * bump(f, 0.85, 0.1), 0.6 * bump(f, 0.85, 0.1), 1 + 0.06 * h]
        }
        // Leaf: it folds shut along its rib, as if holding its breath, then opens wider and settles.
        const fold = 1 - 0.55 * bump(f, 0.2, 0.11) + 0.14 * bump(f, 0.52, 0.13) + 0.06 * h
        return [0, 0, 0, 0, -6 * bump(f, 0.5, 0.2), fold, 0, 0, 1 + 0.05 * h]
    }

    readonly property var geometry: {
        const m = morph
        const loops = morphed(m)
        const wTo = ease(m)
        const pa = pose(fromProfile, hoverT, fxProfile === fromProfile ? fx : 0)
        const pb = pose(toProfileShown, hoverT, fxProfile === toProfileShown ? fx : 0)
        const P = []
        for (let i = 0; i < pa.length; i++) P.push(pa[i] + (pb[i] - pa[i]) * wTo)
        // Mid-morph the loops part and the glyph turns, so the change reads as a rebuild.
        const apart = 1.3 * Math.sin(Math.PI * m)
        const turn = -22 * Math.sin(Math.PI * m) + P[4]
        const scale = P[8] * (1 - 0.1 * Math.sin(Math.PI * m))
        const rad = turn * Math.PI / 180, cs = Math.cos(rad), sn = Math.sin(rad)
        // The leaf folds about its rib, which runs along (1, -1).
        const perp = P[5], ux = 0.7071, uy = -0.7071
        const shift = [[P[0] - 0.7071 * apart, P[1] - 0.7071 * apart], [P[2] + 0.7071 * apart, P[3] + 0.7071 * apart]]
        const out = []
        for (let sp = 0; sp < 2; sp++) {
            const src = loops[sp], pts = []
            for (let i = 0; i < src.length; i += 2) {
                let x = src[i] - 12, y = src[i + 1] - 12
                if (perp !== 1) {
                    const along = x * ux + y * uy
                    const acrossX = x - along * ux, acrossY = y - along * uy
                    x = along * ux + acrossX * perp
                    y = along * uy + acrossY * perp
                }
                x += shift[sp][0]; y += shift[sp][1]
                pts.push(12 + scale * (x * cs - y * sn), 12 + scale * (x * sn + y * cs))
            }
            out.push(pts)
        }
        return { loops: out, lit: [P[6], P[7]], leaf: (fromProfile === 2 ? 1 - wTo : 0) + (toProfileShown === 2 ? wTo : 0),
                 bolt: (fromProfile === 0 ? 1 - wTo : 0) + (toProfileShown === 0 ? wTo : 0),
                 turn: turn, scale: scale }
    }

    function mixColor(a, b, t) {
        t = Math.max(0, Math.min(1, t))
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
    }

    opacity: hoverTarget > 0.5 || visualFocus ? 1 : 0.65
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

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        strokeColor: root.mixColor(root.baseColor, root.accentColor, root.geometry.lit[0])
                        strokeWidth: 1.9
                        fillColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35 * root.geometry.lit[0])
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: root.geometry.loops[0][0]; startY: root.geometry.loops[0][1]
                        PathCubic { control1X: root.geometry.loops[0][2]; control1Y: root.geometry.loops[0][3]; control2X: root.geometry.loops[0][4]; control2Y: root.geometry.loops[0][5]; x: root.geometry.loops[0][6]; y: root.geometry.loops[0][7] }
                        PathCubic { control1X: root.geometry.loops[0][8]; control1Y: root.geometry.loops[0][9]; control2X: root.geometry.loops[0][10]; control2Y: root.geometry.loops[0][11]; x: root.geometry.loops[0][12]; y: root.geometry.loops[0][13] }
                        PathCubic { control1X: root.geometry.loops[0][14]; control1Y: root.geometry.loops[0][15]; control2X: root.geometry.loops[0][16]; control2Y: root.geometry.loops[0][17]; x: root.geometry.loops[0][18]; y: root.geometry.loops[0][19] }
                        PathCubic { control1X: root.geometry.loops[0][20]; control1Y: root.geometry.loops[0][21]; control2X: root.geometry.loops[0][22]; control2Y: root.geometry.loops[0][23]; x: root.geometry.loops[0][24]; y: root.geometry.loops[0][25] }
                    }
                    ShapePath {
                        strokeColor: root.mixColor(root.baseColor, root.accentColor, root.geometry.lit[1])
                        strokeWidth: 1.9
                        fillColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35 * root.geometry.lit[1])
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: root.geometry.loops[1][0]; startY: root.geometry.loops[1][1]
                        PathCubic { control1X: root.geometry.loops[1][2]; control1Y: root.geometry.loops[1][3]; control2X: root.geometry.loops[1][4]; control2Y: root.geometry.loops[1][5]; x: root.geometry.loops[1][6]; y: root.geometry.loops[1][7] }
                        PathCubic { control1X: root.geometry.loops[1][8]; control1Y: root.geometry.loops[1][9]; control2X: root.geometry.loops[1][10]; control2Y: root.geometry.loops[1][11]; x: root.geometry.loops[1][12]; y: root.geometry.loops[1][13] }
                        PathCubic { control1X: root.geometry.loops[1][14]; control1Y: root.geometry.loops[1][15]; control2X: root.geometry.loops[1][16]; control2Y: root.geometry.loops[1][17]; x: root.geometry.loops[1][18]; y: root.geometry.loops[1][19] }
                        PathCubic { control1X: root.geometry.loops[1][20]; control1Y: root.geometry.loops[1][21]; control2X: root.geometry.loops[1][22]; control2Y: root.geometry.loops[1][23]; x: root.geometry.loops[1][24]; y: root.geometry.loops[1][25] }
                    }
                }

                // Leaf stem and veins: the stem belongs to the leaf, the veins grow out of the rib on hover.
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    opacity: root.geometry.leaf
                    visible: opacity > 0.01
                    transform: [
                        Rotation { origin.x: 12; origin.y: 12; angle: root.geometry.turn },
                        Scale { origin.x: 12; origin.y: 12; xScale: root.geometry.scale; yScale: root.geometry.scale }
                    ]
                    ShapePath {
                        strokeColor: root.baseColor
                        strokeWidth: 1.9
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathSvg { path: "M 5.2 18.8 Q 4.1 19.6 3.2 21" }
                    }
                    ShapePath {
                        strokeColor: Qt.rgba(root.baseColor.r, root.baseColor.g, root.baseColor.b, 0.85)
                        strokeWidth: 1.2
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        strokeStyle: ShapePath.DashLine
                        // The dash is the vein: it grows out of the rib with the hover spring.
                        dashPattern: [Math.max(0.001, 2.2 * Math.max(0, root.hoverT)), 40]
                        PathSvg { path: "M 10.6 13.4 L 8.9 11.0 M 14.2 9.8 L 16.4 11.4" }
                    }
                }

                // Two thin branches flicker off the cut while the bolt discharges.
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property real spark: root.fxProfile === 0 ? root.bump(root.fx, 0.3, 0.07) : 0
                    opacity: spark * root.geometry.bolt
                    visible: opacity > 0.01
                    ShapePath {
                        strokeColor: root.mixColor(root.accentColor, Qt.rgba(1, 1, 1, 1), 0.3)
                        strokeWidth: 1.1
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M 12.9 11.2 L 15.6 12.9 L 17.4 12.4 M 11.0 11.8 L 8.6 10.1 L 6.9 10.7" }
                    }
                }
            }
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onClicked: modeManager.switchMode("power-profile")
}
