import QtQuick
import QtQuick.Shapes

Shape {
    id: face

    required property real barHeight
    required property real barRadius
    required property real menuWidth
    required property real menuHeight
    required property real neckX
    required property real tipX
    required property real depthProgress
    required property real spreadProgress
    required property real neckProgress
    required property real shoulder
    required property color faceColor

    required property TrayTuning tuning

    function fitCenter(x, radius) {
        const inset = Math.min(width / 2, corner + radius)
        return Math.max(inset, Math.min(width - inset, x))
    }
    function clampX(x) { return Math.max(corner, Math.min(width - corner, x)) }

    readonly property real corner: Math.max(0, Math.min(barHeight / 2, width / 2, barRadius))
    readonly property real p: Math.max(0, Math.min(1, depthProgress))
    readonly property real s: Math.max(0, Math.min(1, spreadProgress))
    readonly property real n: Math.max(0, Math.min(1, neckProgress))
    readonly property real earlyDepth: Math.min(menuHeight, menuWidth)
    readonly property real depth: p * (earlyDepth + (menuHeight - earlyDepth) * p)
    readonly property real strain: 4 * p * (1 - p)
    readonly property real halfBody: menuWidth * 0.5 * (tuning.contactFraction + (1 - tuning.contactFraction) * s)
    readonly property real throat: Math.max(0, menuWidth * 0.5 *
        (tuning.contactFraction + (1 - tuning.contactFraction) * n - tuning.neckPinch * strain * n))
    readonly property real center: fitCenter(tipX, halfBody + shoulder * s)
    readonly property real layoutLeft: fitCenter(tipX, menuWidth / 2 + shoulder) - menuWidth / 2

    // Bound shear on long transfers. The mouth can lead the belly without folding
    // either side through its opposite flank when moving between screen edges.
    readonly property real shear: Math.min(halfBody, throat) * 0.72
    readonly property real attachment: fitCenter(Math.max(center - shear, Math.min(center + shear, neckX)),
                                                  throat + shoulder * n)
    readonly property real leftEdge: center - halfBody
    readonly property real rightEdge: center + halfBody
    readonly property real throatLeft: attachment - throat
    readonly property real throatRight: attachment + throat
    readonly property real mouthLeft: clampX(throatLeft - shoulder * (0.6 + 0.4 * n))
    readonly property real mouthRight: clampX(throatRight + shoulder * (0.6 + 0.4 * n))
    readonly property real collar: Math.min(depth * 0.28, shoulder * (1.4 + 0.8 * strain))

    // The moving strain changes the contour itself. Two shoulders transmit the
    // wave with different amplitudes; the lower front catches up as strain decays.
    readonly property real wing: strain * Math.min(halfBody * 0.33, depth * 0.32, shoulder * tuning.wingAmplitude)
    readonly property real relief: strain * Math.min(depth * tuning.maxRelief, halfBody * 0.37, shoulder * tuning.frontAmplitude)
    // The mouth leads on opening and recedes first on closing. Their displacement
    // carries the wave across the lower edge without a separate animation or clock.
    readonly property real crestShift: halfBody * tuning.crestTravel * (n - p)
    readonly property real floorL: depth - relief * 0.12
    readonly property real floorR: depth - relief * 0.40
    readonly property real toe: Math.min(halfBody * 0.30, (floorR - collar) * 0.28,
                                         shoulder * 0.85 + relief * 0.36)
    readonly property real toeRun: 1.76 * toe
    readonly property real sideRun: Math.max(0, floorR - toeRun - collar)
    readonly property real leadY: Math.min(menuHeight, depth + relief * 0.20)
    readonly property real valleyY: depth - relief * 1.18
    readonly property real wingLeft: clampX(leftEdge - wing * 1.25)
    readonly property real wingRight: clampX(rightEdge + wing * 0.94)
    readonly property real flankLeft: leftEdge + wing * 0.37
    readonly property real flankRight: rightEdge - wing * 0.32

    // B-spline spans stay in the convex hull of their four knots. These extents
    // leave the shoulders and the trough clear of text while its real layout holds still.
    readonly property real safeLeft: Math.max(flankLeft, throatLeft, leftEdge + toe * 0.24)
    readonly property real safeRight: Math.min(flankRight, throatRight, rightEdge - toe * 0.24)
    readonly property real safeTop: 0
    readonly property real safeBottom: Math.max(0, Math.min(valleyY, floorR, floorL) - toe * 0.55)
    readonly property real bodyHitLeft: Math.min(wingLeft, throatLeft)
    readonly property real bodyHitRight: Math.max(wingRight, throatRight)
    readonly property real hitLeft: Math.min(bodyHitLeft, (lipL.x + 4 * ledgeL.x + rootL.x) / 6)
    readonly property real hitRight: Math.max(bodyHitRight, (lipR.x + 4 * ledgeR.x + rootR.x) / 6)
    readonly property real hitBottom: leadY

    height: barHeight + hitBottom
    preferredRendererType: Shape.CurveRenderer
    containsMode: Shape.FillContains

    // A uniform cubic B-spline as native Bézier spans. Adjacent spans share
    // first and second derivatives; three collinear knots leave the straight
    // rail with zero curvature. No pixel mask, per-frame path strings or layers.
    readonly property point lipR: Qt.point(mouthRight, barHeight)
    readonly property point ledgeR: Qt.point(throatRight + (mouthRight - throatRight) * 0.55, barHeight)
    readonly property point rootR: Qt.point(throatRight, barHeight)
    readonly property point neckR: Qt.point(throatRight, barHeight + collar)
    readonly property point elbowR: Qt.point(wingRight, barHeight + collar + sideRun * 0.30)
    readonly property point waistR: Qt.point(flankRight, barHeight + collar + sideRun * 0.72)
    readonly property point ankleR: Qt.point(rightEdge, barHeight + floorR - toeRun)
    readonly property point turnR: Qt.point(rightEdge, barHeight + floorR)
    readonly property point soleR: Qt.point(rightEdge - toeRun, barHeight + floorR)
    readonly property point padR: Qt.point(center + halfBody * 0.46 + crestShift, barHeight + floorR)
    readonly property point trough: Qt.point(center + halfBody * 0.04 + crestShift, barHeight + valleyY)
    readonly property point padL: Qt.point(center - halfBody * 0.47 + crestShift, barHeight + leadY)
    readonly property point soleL: Qt.point(leftEdge + toeRun, barHeight + floorL)
    readonly property point turnL: Qt.point(leftEdge, barHeight + floorL)
    readonly property point ankleL: Qt.point(leftEdge, barHeight + floorL - toeRun)
    readonly property point waistL: Qt.point(flankLeft, barHeight + collar + sideRun * 0.66)
    readonly property point elbowL: Qt.point(wingLeft, barHeight + collar + sideRun * 0.32)
    readonly property point neckL: Qt.point(throatLeft, barHeight + collar)
    readonly property point rootL: Qt.point(throatLeft, barHeight)
    readonly property point ledgeL: Qt.point(throatLeft - (throatLeft - mouthLeft) * 0.55, barHeight)
    readonly property point lipL: Qt.point(mouthLeft, barHeight)

    ShapePath {
        strokeWidth: -1
        fillColor: face.faceColor
        startX: face.corner; startY: 0
        PathLine { x: face.width - face.corner; y: 0 }
        PathArc { x: face.width; y: face.corner; radiusX: face.corner; radiusY: face.corner }
        PathLine { x: face.width; y: face.barHeight - face.corner }
        PathArc { x: face.width - face.corner; y: face.barHeight; radiusX: face.corner; radiusY: face.corner }
        PathLine { x: (face.lipR.x + 4 * face.ledgeR.x + face.rootR.x) / 6; y: face.barHeight }
        TraySplineSpan { a: face.ledgeR; b: face.rootR; c: face.neckR }
        TraySplineSpan { a: face.rootR; b: face.neckR; c: face.elbowR }
        TraySplineSpan { a: face.neckR; b: face.elbowR; c: face.waistR }
        TraySplineSpan { a: face.elbowR; b: face.waistR; c: face.ankleR }
        TraySplineSpan { a: face.waistR; b: face.ankleR; c: face.turnR }
        TraySplineSpan { a: face.ankleR; b: face.turnR; c: face.soleR }
        TraySplineSpan { a: face.turnR; b: face.soleR; c: face.padR }
        TraySplineSpan { a: face.soleR; b: face.padR; c: face.trough }
        TraySplineSpan { a: face.padR; b: face.trough; c: face.padL }
        TraySplineSpan { a: face.trough; b: face.padL; c: face.soleL }
        TraySplineSpan { a: face.padL; b: face.soleL; c: face.turnL }
        TraySplineSpan { a: face.soleL; b: face.turnL; c: face.ankleL }
        TraySplineSpan { a: face.turnL; b: face.ankleL; c: face.waistL }
        TraySplineSpan { a: face.ankleL; b: face.waistL; c: face.elbowL }
        TraySplineSpan { a: face.waistL; b: face.elbowL; c: face.neckL }
        TraySplineSpan { a: face.elbowL; b: face.neckL; c: face.rootL }
        TraySplineSpan { a: face.neckL; b: face.rootL; c: face.ledgeL }
        TraySplineSpan { a: face.rootL; b: face.ledgeL; c: face.lipL }
        PathLine { x: face.corner; y: face.barHeight }
        PathArc { x: 0; y: face.barHeight - face.corner; radiusX: face.corner; radiusY: face.corner }
        PathLine { x: 0; y: face.corner }
        PathArc { x: face.corner; y: 0; radiusX: face.corner; radiusY: face.corner }
    }
}
