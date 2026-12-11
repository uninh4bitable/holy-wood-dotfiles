import QtQuick

QtObject {
    // Milliseconds to cover 99% of a resting, critically damped step at normal speed.
    readonly property real openMs: 705
    readonly property real closeMs: 505
    readonly property real spreadOpenMs: 430
    readonly property real spreadCloseMs: 395
    readonly property real neckOpenMs: 355
    readonly property real neckCloseMs: 305
    readonly property real contentInMs: 700
    readonly property real contentOutMs: 215
    readonly property real anchorMs: 340
    readonly property real transferMs: 505
    readonly property real resizeMs: 460
    readonly property int exchangeMs: 155

    // Only lateral travel has a little elastic relief. A damping ratio of 1 is critical.
    readonly property real lateralDamping: 0.96
    readonly property real shoulderWidth: 17     // design pixels before bar scaling
    readonly property real contactFraction: 0.15 // initial fraction of the menu width
    readonly property real neckPinch: 0.19
    readonly property real wingAmplitude: 1.55   // multiples of shoulder width
    readonly property real frontAmplitude: 1.90
    readonly property real crestTravel: 0.22     // lateral travel relative to half-width
    readonly property real maxRelief: 0.22       // maximum relief relative to current depth

    // Fractions of the ink response, staggered by the row's visible position.
    readonly property real inkStart: 0.42
    readonly property real rowStagger: 0.17
    readonly property real inkRamp: 0.36
}
