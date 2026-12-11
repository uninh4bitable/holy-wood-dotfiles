import QtQuick
import Quickshell.Io

QtObject {
    id: brightnessManager

    property int brightness: 0
    property bool isAvailable: false
    property bool detected: false
    property bool hasSyncedOnce: false
    property int setCount: 0
    property int setCountAtRead: 0
    readonly property int minPercent: 1

    // The backlight brightnessctl drives, as it named it at detection ("intel_backlight").
    property string device: ""
    property int maxRaw: 0
    // The kernel sends a "change" uevent on every backlight write (brightnessctl, logind, hotkeys),
    // so the value is read only when it changes, within a few ms. This replaced a brightnessctl run
    // every 2 s; the 2 s poll stays only as the fallback when udevadm is missing or stops.
    property bool monitorFailed: false
    property bool readAgain: false

    // Never fires for the startup sync, so the panel's auto-close timer only arms on real changes.
    signal userChanged()

    // Reads wait for 100 ms without triggers, and for any running set: a burst of bumps runs several
    // brightnessctl in a row, and a read between two of them would show an intermediate value.
    function refresh() {
        if (maxRaw > 0) readDebounce.restart()
    }

    function _read() {
        if (setProcess.running) {
            readDebounce.restart()
            return
        }
        if (readProcess.running) {
            readAgain = true
            return
        }
        setCountAtRead = setCount
        readProcess.running = true
    }

    function setBrightness(percent) {
        let v = Math.max(minPercent, Math.min(100, Math.round(percent)))
        if (v === brightness) return
        brightness = v
        setCount++
        setProcess.payload = String(v) + "%"
        setProcess.running = true
        userChanged()
    }

    function bump(delta) {
        setBrightness(brightness + delta)
    }

    // brightnessctl -m prints roundf(cur / max * 100) in single precision; the same sum here keeps a
    // value just set with `set N%` reading back as N.
    function percentOf(raw) {
        return Math.round(Math.fround(Math.fround(raw / maxRaw) * 100))
    }

    function _applyRead(raw) {
        const oldValue = brightnessManager.brightness
        const overlappedSet = setCountAtRead !== setCount
        if (!overlappedSet && !isNaN(raw)) brightnessManager.brightness = percentOf(raw)
        const alreadySynced = hasSyncedOnce
        hasSyncedOnce = true
        if (alreadySynced && oldValue !== brightnessManager.brightness) userChanged()
    }

    // brightnessctl runs once, to pick the device the way it always has, and its output is the startup value.
    property Process detectProcess: Process {
        running: true
        command: ["bash", "-c", "command -v brightnessctl >/dev/null 2>&1 && [ -n \"$(ls /sys/class/backlight/ 2>/dev/null)\" ] && brightnessctl --class backlight -m"]
        property string buf: ""
        stdout: SplitParser { onRead: data => brightnessManager.detectProcess.buf += data }
        onExited: (exitCode) => {
            const fields = brightnessManager.detectProcess.buf.trim().split(",")
            brightnessManager.detectProcess.buf = ""
            const ok = exitCode === 0 && fields.length >= 5 && /^[\w.:-]+$/.test(fields[0])
            brightnessManager.detected = true
            if (!ok) {
                brightnessManager.isAvailable = false
                return
            }
            brightnessManager.maxRaw = parseInt(fields[fields.length - 1]) || 0
            brightnessManager.device = fields[0]
            brightnessManager.isAvailable = brightnessManager.maxRaw > 0
            if (brightnessManager.isAvailable) {
                brightnessManager.setCountAtRead = brightnessManager.setCount
                brightnessManager._applyRead(parseInt(fields[2]))
            }
        }
    }

    property Process monitorProcess: Process {
        running: brightnessManager.isAvailable && !brightnessManager.monitorFailed
        command: ["udevadm", "monitor", "--kernel", "--subsystem-match=backlight"]
        stdout: SplitParser {
            onRead: data => {
                // "KERNEL[…] change   /devices/…/intel_backlight (backlight)"
                if (data.indexOf(" change ") >= 0 && data.indexOf("/" + brightnessManager.device + " ") >= 0)
                    brightnessManager.refresh()
            }
        }
        // Started once and never expected to end; if it does, the poll takes over from the next tick.
        onExited: brightnessManager.monitorFailed = true
    }

    property Process readProcess: Process {
        running: false
        command: ["cat", "/sys/class/backlight/" + brightnessManager.device + "/brightness"]
        property string buf: ""
        stdout: SplitParser { onRead: data => brightnessManager.readProcess.buf += data }
        onExited: (exitCode) => {
            const raw = exitCode === 0 ? parseInt(brightnessManager.readProcess.buf) : NaN
            brightnessManager.readProcess.buf = ""
            brightnessManager._applyRead(raw)
            if (brightnessManager.readAgain) {
                brightnessManager.readAgain = false
                brightnessManager.refresh()
            }
        }
    }

    property Process setProcess: Process {
        running: false
        property string payload: ""
        // On a panel with a small max, even 1% rounds to raw 0; -n holds the raw value at 1.
        command: ["brightnessctl", "--class", "backlight", "-n", "set", payload]
        // Read once the writes settle, which also covers a uevent that arrived while this ran.
        onExited: brightnessManager.refresh()
    }

    property Timer readDebounce: Timer {
        interval: 100
        onTriggered: brightnessManager._read()
    }

    property Timer pollTimer: Timer {
        interval: 2000
        running: brightnessManager.isAvailable && brightnessManager.monitorFailed
        repeat: true
        onTriggered: brightnessManager.refresh()
    }
}
