import QtQuick
import Quickshell.Io

QtObject {
    id: batteryManager

    property bool present: false
    property int percentage: 0
    // "Charging", "Discharging", "Full", "Not charging", "Unknown"
    property string state: "Unknown"
    readonly property bool isCharging: state === "Charging" || state === "Full"

    readonly property var warnThresholds: [20, 10, 5]
    // The threshold already warned at, so a 10s poll does not repeat it. 0 re-arms.
    property int warnedAt: 0

    function _applyWarnings() {
        if (!present || isCharging) {
            warnedAt = 0
            return
        }
        if (warnedAt > 0 && percentage > warnedAt) warnedAt = 0
        let hit = 0
        for (const t of warnThresholds) if (percentage <= t) hit = t
        if (hit === 0 || (warnedAt !== 0 && hit >= warnedAt)) return
        warnedAt = hit
        if (warnProcess.running) return
        warnProcess.command = [
            "notify-send", "-a", "mugen-shell",
            "-u", hit <= 5 ? "critical" : "normal",
            hit <= 5 ? "Battery critically low" : "Battery low",
            percentage + "% remaining"
        ]
        warnProcess.running = true
    }

    // The battery's sysfs directory. bash finds it at start and again only after a read fails
    // (battery removed); each 10 s poll is then one `cat`, where it used to be a bash glob plus a
    // bash-wrapped cat. The files are read by a process, not FileView: an ACPI battery read takes
    // 6-9 ms (measured), and FileView would keep a reader thread alive for a 10 s poll.
    property string path: ""
    // Set after a failed read: detection then runs at once (so a removed battery shows as absent at
    // that poll, as before) but the next read waits for the next poll, so a battery without a
    // capacity file cannot loop detect/read.
    property bool redetectOnly: false

    function refresh() {
        if (detectProcess.running || readProcess.running) return
        if (path === "") detectProcess.running = true
        else readProcess.running = true
    }

    property Timer pollTimer: Timer {
        interval: 10000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: batteryManager.refresh()
    }

    property Process detectProcess: Process {
        command: ["bash", "-c", "for d in /sys/class/power_supply/BAT*; do [ -d \"$d\" ] && echo \"$d\" && exit 0; done; echo ''"]
        running: false
        property string output: ""

        stdout: SplitParser {
            onRead: data => { detectProcess.output += data }
        }

        onExited: () => {
            const path = detectProcess.output.trim()
            detectProcess.output = ""
            const skipRead = batteryManager.redetectOnly
            batteryManager.redetectOnly = false
            if (path.length === 0) {
                batteryManager.present = false
                batteryManager.warnedAt = 0
                return
            }
            batteryManager.present = true
            batteryManager.path = path
            if (!skipRead) readProcess.running = true
        }
    }

    property Process readProcess: Process {
        command: ["cat", batteryManager.path + "/capacity", batteryManager.path + "/status"]
        running: false
        property string output: ""

        stdout: SplitParser {
            onRead: data => { readProcess.output += data + "\n" }
        }

        onExited: (exitCode) => {
            const lines = readProcess.output.trim().split("\n")
            readProcess.output = ""
            if (exitCode !== 0) {
                // Gone or unreadable: look for the battery again now, as every poll once did.
                batteryManager.path = ""
                batteryManager.redetectOnly = true
                detectProcess.running = true
                return
            }
            if (lines.length >= 2) {
                const pct = parseInt(lines[0])
                if (!isNaN(pct)) batteryManager.percentage = pct
                batteryManager.state = lines[1].trim()
            }
            batteryManager._applyWarnings()
        }
    }

    property Process warnProcess: Process {
        command: []
        running: false
    }
}
