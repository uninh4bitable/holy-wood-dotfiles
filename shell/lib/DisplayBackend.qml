pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Client of the native display engine (native/mugen-display). The engine owns the schedule, the
// colour maths, the hardware transform and the saved settings; this object only mirrors its state
// and forwards requests over one persistent socket (newline-delimited JSON both ways). Restarting
// the shell therefore never changes what the screen shows. While the engine is unreachable a
// backoff timer retries; it is the only timer here and it runs only while disconnected.
Item {
    id: root
    visible: false

    readonly property string socketPath: Paths.runtimeDir + "/mugen-display/ipc.sock"

    // Last state the engine broadcast, null while disconnected.
    property var snapshot: null
    property string lastError: ""
    readonly property bool online: sock.connected && snapshot !== null

    // ---- settings (what the user chose)
    readonly property var settings: snapshot ? snapshot.settings : null
    readonly property var nightLight: settings ? settings.nightLight : null
    readonly property string mode: nightLight ? nightLight.mode : "auto"
    readonly property real intensity: nightLight ? nightLight.intensity : 0.5
    readonly property string startTime: nightLight ? nightLight.start : "19:00"
    readonly property string endTime: nightLight ? nightLight.end : "06:00"
    readonly property string overrideKind: nightLight ? nightLight.override : "none"
    readonly property string profile: settings ? settings.profile : "natural"
    readonly property var custom: settings ? settings.custom : null
    readonly property bool pauseShaderInGameMode: !!(settings && settings.gameMode.pauseShader)
    readonly property bool gamingProfileInGameMode: !!(settings && settings.gameMode.gamingProfile)

    // ---- what the engine is doing now
    readonly property var night: snapshot ? snapshot.night : null
    readonly property string phase: night ? night.phase : "off"
    readonly property bool nightActive: !!(night && night.active)
    readonly property real nightLevel: night ? night.level : 0
    readonly property real nightKelvin: night ? night.kelvin : 6500
    readonly property real fullKelvin: night ? night.fullKelvin : 6500
    readonly property real nextChange: night ? night.nextChange : 0
    readonly property bool nextChangeOn: !!(night && night.nextChangeOn)
    readonly property string shownProfile: snapshot ? snapshot.profile.shown : profile
    readonly property bool profileShaderPaused: !!(snapshot && snapshot.profile.shaderPaused)
    readonly property real effectiveKelvin: snapshot ? snapshot.effective.kelvin : 6500
    readonly property var backend: snapshot ? snapshot.backend : null
    readonly property string ctmStatus: backend ? backend.ctm : "offline"
    readonly property string shaderStatus: backend ? backend.shader : "none"
    readonly property string shaderError: backend ? backend.shaderError : ""
    readonly property string foreignShader: backend ? backend.foreignShader : ""
    readonly property bool gameMode: !!(snapshot && snapshot.gameMode)
    readonly property var presets: snapshot ? snapshot.presets : ({})

    readonly property var profileIds: ["natural", "adaptive", "vivid", "cinema", "gaming", "custom"]

    // ---- requests

    function send(req) {
        if (!sock.connected)
            return false
        sock.write(JSON.stringify(req) + "\n")
        sock.flush()
        return true
    }

    function toggle() { send({ cmd: "toggle" }) }
    function hold(what) { send({ cmd: "hold", state: what }) }
    function restoreDefaults() { _drop(); send({ cmd: "defaults" }) }
    function resetNeutral() { _drop(); send({ cmd: "reset" }) }
    function retryBackend() { send({ cmd: "retry" }) }

    // Choosing a mode in the UI also ends any temporary hold, so the schedule is followed again.
    function setMode(m) { commit({ nightLight: { mode: m, override: "none", overrideUntil: 0 } }) }
    function setProfile(id) { commit({ profile: id }) }
    function setSchedule(start, end) { commit({ nightLight: { start: start, end: end } }) }
    function setGameModePolicy(key, value) {
        const p = {}
        p[key] = value
        commit({ gameMode: p })
    }

    // While a control is dragged, patches are merged and sent at most every 33 ms as previews:
    // the engine applies the hardware transform at once and holds back the saved file and any
    // shader rebuild until the drag ends. commit() sends the final value and ends the preview.
    property var _pending: null

    function preview(patch) {
        _pending = _merge(_pending, patch)
        if (!flushTimer.running)
            flushTimer.start()
    }

    function commit(patch) {
        flushTimer.stop()
        const p = _merge(_pending, patch)
        _pending = null
        send({ cmd: "set", patch: p })
    }

    function reconnectNow() {
        if (sock.connected)
            return
        retry.interval = 1000
        retry.stop()
        _connect()
    }

    // ---- presentation helpers shared by the bar button and the panel

    function minutesOf(hhmm) {
        const parts = String(hhmm).split(":")
        return (parseInt(parts[0], 10) || 0) * 60 + (parseInt(parts[1], 10) || 0)
    }

    function hhmm(minutes) {
        const m = ((Math.round(minutes) % 1440) + 1440) % 1440
        return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0")
    }

    function clockText(hhmmText, use24Hour) {
        const m = minutesOf(hhmmText)
        const d = new Date(2000, 0, 1, Math.floor(m / 60), m % 60)
        return Format.clockTime(d, use24Hour, false)
    }

    // Tanner Helland's fit of the blackbody colour: a tint for icons and tracks, not colorimetry.
    function kelvinColor(k) {
        const t = Math.max(10, Math.min(400, k / 100))
        const r = t <= 66 ? 255 : 329.698727446 * Math.pow(t - 60, -0.1332047592)
        const g = t <= 66 ? 99.4708025861 * Math.log(t) - 161.1195681661 : 288.1221695283 * Math.pow(t - 60, -0.0755148492)
        const b = t >= 66 ? 255 : t <= 19 ? 0 : 138.5177312231 * Math.log(t - 10) - 305.0447927307
        const c = x => Math.max(0, Math.min(1, x / 255))
        return Qt.rgba(c(r), c(g), c(b), 1)
    }

    function phaseText() {
        switch (phase) {
        case "off": return "Off"
        case "on": return "On"
        case "day": return "Off for the day"
        case "warming": return "Warming up"
        case "night": return "On for the night"
        case "cooling": return "Fading out"
        case "held-on": return "On until the next switch"
        case "held-off": return "Paused until the next switch"
        }
        return ""
    }

    function nextChangeText(use24Hour) {
        if (nextChange <= 0)
            return ""
        const at = new Date(nextChange * 1000)
        const now = new Date()
        const sameDay = at.toDateString() === now.toDateString()
        const when = Format.clockTime(at, use24Hour, false)
        return (nextChangeOn ? "Turns on " : "Turns off ") + (sameDay ? "at " : "tomorrow at ") + when
    }

    // ---- plumbing

    function _merge(a, b) {
        if (!a)
            return JSON.parse(JSON.stringify(b))
        const out = a
        for (const k in b) {
            const v = b[k]
            if (v !== null && typeof v === "object" && !Array.isArray(v) && out[k] !== null && typeof out[k] === "object")
                out[k] = _merge(out[k], v)
            else
                out[k] = v
        }
        return out
    }

    function _drop() {
        flushTimer.stop()
        _pending = null
    }

    function _receive(line) {
        if (line.length === 0)
            return
        let msg
        try {
            msg = JSON.parse(line)
        } catch (e) {
            console.warn("DisplayBackend: unreadable message from the engine")
            return
        }
        if (msg.type === "state") {
            snapshot = msg
        } else if (msg.type === "error") {
            lastError = msg.message || ""
            console.warn("DisplayBackend:", lastError)
        }
    }

    function _connect() {
        sock.connected = false
        sock.connected = true
    }

    Timer {
        id: flushTimer
        interval: 33
        onTriggered: {
            if (root._pending) {
                root.send({ cmd: "set", patch: root._pending, preview: true })
                root._pending = null
            }
        }
    }

    Timer {
        id: retry
        interval: 1000
        onTriggered: {
            interval = Math.min(30000, interval * 2)
            root._connect()
        }
    }

    Socket {
        id: sock
        path: root.socketPath
        connected: true
        parser: SplitParser {
            onRead: line => root._receive(line)
        }
        onConnectionStateChanged: {
            if (connected) {
                retry.stop()
                retry.interval = 1000
                root.lastError = ""
            } else {
                root.snapshot = null
                root._drop()
                if (!retry.running)
                    retry.start()
            }
        }
        onError: {
            if (!connected && !retry.running)
                retry.start()
        }
    }
}
