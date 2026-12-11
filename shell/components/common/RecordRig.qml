import QtQuick
import "../../lib" as Theme

RiggedIcon {
    id: rig

    // The bar button hides a part while its live indicator takes that part's place.
    property real dotAlpha: 1
    property real ringAlpha: 1

    // A shutter press: the dot ducks, springs back past rest, and the ring answers with one ripple.
    readonly property real press: -0.34 * Theme.Rig.bump(rig.progress, 0.16, 0.08) + 0.16 * Theme.Rig.bump(rig.progress, 0.36, 0.1)
    readonly property real ripple: 0.09 * Theme.Rig.bump(rig.progress, 0.3, 0.11)

    RigPart {
        source: rig.rigDir + "/record/ring.svg"
        sx: 1 + rig.ripple
        sy: 1 + rig.ripple
        alpha: rig.ringAlpha
    }
    RigPart {
        source: rig.rigDir + "/record/dot.svg"
        sx: 1 + rig.press
        sy: 1 + rig.press
        alpha: rig.dotAlpha
    }
}
