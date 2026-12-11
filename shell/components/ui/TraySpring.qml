import QtQuick

QtObject {
    property real position: 0
    property real velocity: 0
    property real tolerance: 0.00018

    function snap(value: real): void {
        velocity = 0
        position = value
    }

    // Exact step of x'' + 2ζωx' + ω²(x − target) = 0 with a constant target.
    // Retargeting only changes the force. Position and velocity survive reversals,
    // and integrating two half frames gives the same result as one full frame.
    function advance(target: real, milliseconds: real, dt: real, damping: real): bool {
        const offset = position - target
        if (offset === 0 && velocity === 0) return false
        const omega = 6638.35 / Math.max(1, milliseconds)
        // Below 1 the step overshoots; the symbiote's tendrils use that for their whip.
        const zeta = Math.min(1, Math.max(0.3, damping))
        const decay = zeta * omega
        const envelope = Math.exp(-decay * dt)
        let c = 1
        let s = dt
        if (zeta < 1) {
            const frequency = omega * Math.sqrt(1 - zeta * zeta)
            c = Math.cos(frequency * dt)
            s = Math.sin(frequency * dt) / frequency
        }
        const offsetNext = envelope * (offset * c + (velocity + decay * offset) * s)
        const velocityNext = envelope * (velocity * c - (decay * velocity + omega * omega * offset) * s)
        if (Math.abs(offsetNext) <= tolerance && Math.abs(velocityNext) <= omega * tolerance) {
            snap(target)
            return false
        }
        velocity = velocityNext
        position = target + offsetNext
        return true
    }
}
