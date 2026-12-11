import QtQuick
import Qt.labs.folderlistmodel 2.15
import Quickshell
import Quickshell.Io
import "../../lib" as Theme

// The recording itself runs in a transient user unit (scripts/screen-recorder.py run), so it
// outlives reloads and is finalised with SIGINT when the session stops. This object only
// mirrors the state file that helper publishes and sends it signals; it never assumes a
// command worked until the helper says so.
QtObject {
    id: root

    property var settingsManager
    property var notificationManager
    // The monitor the bar lives on is the one recorded.
    property string monitorName: ""
    property int monitorWidth: 0
    property int monitorHeight: 0
    readonly property int fps: 60

    readonly property bool systemAudio: settingsManager ? settingsManager.recorderSystemAudio : true
    readonly property bool microphone: settingsManager ? settingsManager.recorderMicrophone : false

    function setSystemAudio(on) {
        if (!settingsManager || settingsManager.recorderSystemAudio === on) return
        settingsManager.recorderSystemAudio = on
        settingsManager.saveSettings()
    }

    function setMicrophone(on) {
        if (!settingsManager || settingsManager.recorderMicrophone === on) return
        settingsManager.recorderMicrophone = on
        settingsManager.saveSettings()
    }

    readonly property string unit: "mugen-screenrec.service"
    readonly property string helper: Quickshell.shellDir + "/scripts/screen-recorder.py"
    // Must match the helper: the gsr socket sits beside this file.
    readonly property string stateFile: Theme.Paths.runtimeDir + "/mugen-screenrec.json"

    // idle | starting | recording | paused | finalizing | error
    property string state: "idle"
    readonly property bool recording: state === "recording"
    readonly property bool paused: state === "paused"
    readonly property bool active: recording || paused
    readonly property bool busy: state === "starting" || state === "finalizing"
    readonly property bool live: active || busy
    // A request the helper has not answered yet; the UI holds the matching control until it does.
    property string pendingAction: ""

    property string errorText: ""
    property string errorKind: ""
    property string currentPath: ""
    property string lastSavedPath: ""
    property int backendPid: 0
    property string session: ""
    property string gpu: ""
    property string encoder: ""

    signal saved(string path)

    // ---- dependencies

    property bool probed: false
    property var missing: []
    readonly property bool available: probed && missing.length === 0
    property bool canTrash: true
    property bool canCopy: true
    property string videosDir: Quickshell.env("HOME") + "/Videos"
    property bool unitActive: false

    // ---- elapsed time: the helper reports active ms at each change, a monotonic clock fills in between

    property real _baseMs: 0
    property bool _synced: false
    property ElapsedTimer _clock: ElapsedTimer {}
    property real elapsedMs: 0
    // Only the open panel shows the clock, so it only ticks then.
    property bool clockWanted: false
    readonly property string elapsedText: formatElapsed(elapsedMs)

    function currentElapsed() {
        if (!root.live) return 0
        return root.recording ? root._baseMs + root._clock.elapsedMs() : root._baseMs
    }

    function formatElapsed(ms) {
        const total = Math.max(0, Math.floor(ms / 1000))
        const pad = n => n < 10 ? "0" + n : "" + n
        return pad(Math.floor(total / 3600)) + ":" + pad(Math.floor(total % 3600 / 60)) + ":" + pad(total % 60)
    }

    function _refreshElapsed() {
        root.elapsedMs = root.live ? root.currentElapsed() : 0
    }

    onStateChanged: _refreshElapsed()
    onClockWantedChanged: _refreshElapsed()

    // Re-armed for the next whole second each time, so the display never drifts off the clock.
    property Timer _tick: Timer {
        running: root.clockWanted && root.recording && root._synced
        repeat: true
        interval: 1000
        onTriggered: {
            root._refreshElapsed()
            interval = Math.max(40, 1000 - (root.elapsedMs % 1000) + 10)
        }
        onRunningChanged: if (running) { root._refreshElapsed(); interval = Math.max(40, 1000 - (root.elapsedMs % 1000) + 10) }
    }

    // ---- backend state

    property var _backend: null
    property var _liveSessions: ({})
    property real _startRequestedAt: 0

    property FileView _stateView: FileView {
        path: root.stateFile
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._applyBackend(text())
        onLoadFailed: root._applyBackend("")
    }

    function _applyBackend(raw) {
        let s = null
        try {
            s = raw ? JSON.parse(raw) : null
        } catch (e) {
            // A torn read cannot happen with the helper's atomic rename; anything else is not ours.
            console.warn("screen recorder: unreadable state file: " + e)
            return
        }
        root._backend = s && typeof s.state === "string" ? s : null
        // The clock restarts with every report, so each one re-bases the timer.
        root._clock.restart()
        root._baseMs = root._backend ? (Number(root._backend.activeMs) || 0) : 0
        root._synced = true
        root._reconcile()
    }

    readonly property var _liveStates: ["starting", "recording", "paused", "finalizing"]

    function _reconcile() {
        const s = root._backend
        if (!s) {
            if (root.state !== "error" && root.pendingAction !== "start") root.state = "idle"
            return
        }
        const isLive = root._liveStates.indexOf(s.state) >= 0
        root.session = s.session || ""
        root.backendPid = s.pid || 0
        root.gpu = s.gpu || ""
        root.encoder = s.encoder || ""

        if (isLive) {
            // A live report from a unit that is gone is a leftover, never a recording to show.
            // While a start is in flight the helper can report before systemd-run has returned.
            if (!root.unitActive && root.pendingAction !== "start") {
                if (!root.probed) {
                    // Just after a reload: keep showing the recording until the probe says whether its
                    // unit still runs, rather than flashing idle. The clock waits for a fresh report.
                    root._synced = false
                    root.currentPath = s.path || ""
                    root.state = s.state
                    return
                }
                root.currentPath = ""
                root.state = "idle"
                return
            }
            root._liveSessions[s.session] = true
            root.currentPath = s.path || ""
            root.errorText = ""
            root.errorKind = ""
            root.state = s.state
            root.pendingAction = ""
            root._watchdog.stop()
            root._refreshElapsed()
            return
        }

        // Terminal reports only matter for a session this shell watched run, or the one it just started:
        // a helper failing its checks can finish before its "starting" report was ever read.
        const ours = root.pendingAction === "start" && (Number(s.writtenAt) || 0) >= root._startRequestedAt - 1000
        const watched = root._liveSessions[s.session] === true || ours
        // The previous recording's report, re-read before the new helper has written anything.
        if (!watched && root.pendingAction === "start") return
        delete root._liveSessions[s.session]
        root.unitActive = false
        root.pendingAction = ""
        root._watchdog.stop()
        root.currentPath = ""
        if (s.state === "saved") {
            root.state = "idle"
            root.lastSavedPath = s.path || ""
            if (watched && s.path) root.saved(s.path)
        } else if (s.state === "error" && watched && s.errorKind !== "cancelled") {
            root.errorKind = s.errorKind || "backend"
            root.errorText = s.error || "Recording failed"
            root.state = "error"
        } else if (root.state !== "error") {
            root.state = "idle"
        }
        root._refreshElapsed()
    }

    // ---- commands

    function start() {
        if (root.pendingAction !== "" || root.live) return false
        if (!root.available) {
            root._localError("dependency", root.probed
                ? "Missing: " + root.missing.join(", ")
                : "The recorder is still checking its dependencies")
            return false
        }
        if (!root.monitorName) {
            root._localError("capture", "No monitor to record")
            return false
        }
        root.errorText = ""
        root.errorKind = ""
        root._startRequestedAt = Date.now()
        root.pendingAction = "start"
        root.state = "starting"
        root._launcher.command = [
            "systemd-run", "--user", "--unit=" + root.unit, "--collect", "--quiet",
            "--description=mugen-shell screen recording",
            // SIGINT reaches only the helper, which saves; whatever is left after it is killed.
            "-p", "KillMode=mixed", "-p", "KillSignal=SIGINT", "-p", "TimeoutStopSec=300",
            // Logging out stops the session target, and with it the recording, saved.
            "-p", "PartOf=graphical-session.target", "-p", "After=graphical-session.target",
            "-p", "ExecStopPost=/usr/bin/python3 -I \"" + root.helper + "\" reap --state \"" + root.stateFile + "\"",
            "--", "/usr/bin/python3", "-I", root.helper, "run",
            "--state", root.stateFile,
            "--monitor", root.monitorName,
            "--width", String(root.monitorWidth), "--height", String(root.monitorHeight),
            "--fps", String(root.fps),
            "--audio", root.systemAudio ? "1" : "0",
            "--mic", root.microphone ? "1" : "0",
            "--dir", root.videosDir
        ]
        root._launcher.running = true
        root._watchdog.interval = 20000
        root._watchdog.restart()
        return true
    }

    function pause() {
        if (root.pendingAction !== "" || !root.recording) return false
        root._send("pause", "SIGUSR1")
        return true
    }

    function resume() {
        if (root.pendingAction !== "" || !root.paused) return false
        root._send("resume", "SIGUSR2")
        return true
    }

    function stop() {
        if (root.pendingAction !== "" || !root.active) return false
        root._send("stop", "SIGINT")
        return true
    }

    function togglePause() {
        return root.paused ? root.resume() : root.pause()
    }

    function toggle() {
        return root.active ? root.stop() : root.start()
    }

    function dismissError() {
        if (root.state !== "error") return
        root.state = "idle"
        root.errorText = ""
        root.errorKind = ""
    }

    function _send(action, sig) {
        root.pendingAction = action
        // Scoped to this unit's main process: never another recorder's.
        root._signaller.command = ["systemctl", "--user", "kill", "--kill-whom=main", "--signal=" + sig, root.unit]
        root._signaller.running = true
        root._watchdog.interval = 6000
        root._watchdog.restart()
    }

    // After a reload the last report is stale; the helper rewrites it on SIGHUP.
    function _sync() {
        root._synced = false
        root._syncer.command = ["systemctl", "--user", "kill", "--kill-whom=main", "--signal=SIGHUP", root.unit]
        root._syncer.running = true
    }

    property Process _launcher: Process {
        stderr: StdioCollector { id: launcherErr }
        onExited: (exitCode) => {
            if (exitCode === 0) {
                root.unitActive = true
                return
            }
            const text = launcherErr.text.trim()
            if (text.indexOf("already loaded") >= 0 || text.indexOf("already exists") >= 0) {
                // A recording this shell did not start is already ours to show: adopt the unit, then resync.
                root.unitActive = true
                root.pendingAction = ""
                root._sync()
                return
            }
            root.pendingAction = ""
            root._watchdog.stop()
            root._localError("backend", "Could not start the recorder: " + (text || ("systemd-run exited " + exitCode)))
        }
    }

    property Process _signaller: Process {
        onExited: (exitCode) => {
            if (exitCode === 0) return
            // No such unit: whatever the file says, nothing is recording.
            root.unitActive = false
            root.pendingAction = ""
            root._watchdog.stop()
            root._reconcile()
        }
    }

    property Process _syncer: Process {
        onExited: (exitCode) => {
            if (exitCode === 0) return
            root.unitActive = false
            root._synced = true
            root._reconcile()
        }
    }

    property Timer _watchdog: Timer {
        repeat: false
        onTriggered: {
            if (root.pendingAction === "") return
            const what = root.pendingAction
            root.pendingAction = ""
            if (what === "start" && root.state === "starting") {
                root._localError("backend", "The recorder did not respond")
                return
            }
            root._sync()
        }
    }

    // ---- startup: dependencies, a unit left running across a reload, partials a crash left

    property Process _probe: Process {
        running: true
        command: ["/usr/bin/python3", "-I", root.helper, "probe"]
        stdout: StdioCollector {
            onStreamFinished: {
                let info = null
                try {
                    info = JSON.parse(text)
                } catch (e) {
                    root.missing = ["python3"]
                    root.probed = true
                    return
                }
                root.missing = info.missing || []
                root.canTrash = !!info.trash
                root.canCopy = !!info.clipboard
                if (info.videosDir) root.videosDir = info.videosDir
                root.unitActive = !!info.unitActive
                root.probed = true
                if (root.unitActive) {
                    root._sync()
                } else {
                    root._reconcile()
                    if ((info.partials || []).length > 0) root._rescue.running = true
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0 && !root.probed) {
                root.missing = ["python3"]
                root.probed = true
            }
        }
    }

    property Process _rescue: Process {
        command: ["/usr/bin/python3", "-I", root.helper, "rescue"]
    }

    // ---- the inventory

    readonly property var videoFilters: ["*.mp4", "*.mkv", "*.webm", "*.mov"]

    // Hidden partials (".Recording_….mp4.part") never match, so an unfinished file is never listed.
    property FolderListModel recordings: FolderListModel {
        folder: Theme.Paths.fileUrl(root.videosDir)
        nameFilters: root.videoFilters
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Time
        sortReversed: false
    }

    function filePath(index) {
        if (index < 0 || index >= root.recordings.count) return ""
        return root.recordings.get(index, "filePath")
    }

    // Thumbnails and durations, keyed by path; `sig` says which version of the file they describe.
    property var thumbs: ({})
    property int thumbsRevision: 0
    property var _thumbQueue: []
    property var _thumbQueued: ({})
    // Set by the open inventory; closing it stops any decoding in flight.
    property bool thumbsWanted: false

    onThumbsWantedChanged: thumbsWanted ? _thumbFlush.restart() : cancelThumbs()

    function thumbFor(path) {
        return root.thumbs[path] || null
    }

    function requestThumb(path, sig) {
        if (!path) return
        const have = root.thumbs[path]
        if (have && have.sig === sig) return
        if (root._thumbQueued[path] === sig) return
        root._thumbQueued[path] = sig
        root._thumbQueue.push(path)
        // A page of delegates completes in one go; batch it into one helper run.
        root._thumbFlush.restart()
    }

    function cancelThumbs() {
        root._thumbQueue = []
        root._thumbQueued = ({})
        if (root._thumbProc.running) root._thumbProc.signal(15)
    }

    property Timer _thumbFlush: Timer {
        interval: 30
        onTriggered: root._runThumbs()
    }

    function _runThumbs() {
        if (root._thumbProc.running || root._thumbQueue.length === 0 || !root.thumbsWanted) return
        const batch = root._thumbQueue.splice(0, 48)
        root._thumbProc.command = ["/usr/bin/python3", "-I", root.helper, "thumbs", "--jobs", "2", "--"].concat(batch)
        root._thumbProc.running = true
    }

    property Process _thumbProc: Process {
        stdout: SplitParser {
            onRead: line => root._onThumbLine(line)
        }
        onExited: Qt.callLater(root._runThumbs)
    }

    function _onThumbLine(line) {
        let r = null
        try {
            r = JSON.parse(line)
        } catch (e) {
            return
        }
        if (!r || !r.path) return
        delete root._thumbQueued[r.path]
        root.thumbs[r.path] = {
            sig: r.sig,
            thumb: r.thumb ? Theme.Paths.fileUrl(r.thumb) : "",
            durationMs: r.durationMs || 0,
            broken: !!r.broken
        }
        root.thumbsRevision++
    }

    // ---- inventory actions

    function open(path) {
        if (!path) return
        // The exec runs through /bin/sh, so quotes in the filename must be escaped.
        const escaped = path.replace(/'/g, "'\"'\"'")
        Theme.Hypr.whenSettled(() => {
            root._opener.command = Theme.Hypr.execArgv("xdg-open '" + escaped + "'")
            root._opener.running = true
        })
    }

    property Process _opener: Process {}

    property var _trashQueue: []

    function trash(path) {
        if (!path || root._trashQueue.indexOf(path) >= 0) return
        root._trashQueue.push(path)
        root._nextTrash()
    }

    function _nextTrash() {
        if (root._trasher.running || root._trashQueue.length === 0) return
        root._trasher.target = root._trashQueue[0]
        root._trasher.command = ["gio", "trash", "--", root._trasher.target]
        root._trasher.running = true
    }

    property Process _trasher: Process {
        property string target: ""
        stderr: StdioCollector { id: trashErr }
        onExited: (exitCode) => {
            const path = root._trasher.target
            root._trashQueue = root._trashQueue.filter(p => p !== path)
            if (exitCode !== 0) {
                root._localError("trash", "Could not move " + path.split("/").pop() + " to the trash: " + trashErr.text.trim())
            } else {
                delete root.thumbs[path]
                root.thumbsRevision++
                root._prune.running = true
            }
            Qt.callLater(root._nextTrash)
        }
    }

    property Process _prune: Process {
        command: ["/usr/bin/python3", "-I", root.helper, "thumbs", "--prune"]
    }

    function copy(path) {
        if (!path || root._copier.running) return
        // A file reference, the way file managers put one on the clipboard, not the video's bytes.
        root._copier.command = ["wl-copy", "--type", "text/uri-list", "--", Theme.Paths.fileUrl(path)]
        root._copier.running = true
    }

    property Process _copier: Process {}

    // ---- notifications: the helper posts its own; these cover what fails before it runs

    function _localError(kind, message) {
        root.errorKind = kind
        root.errorText = message
        if (kind !== "trash") root.state = "error"
        root._notifier.command = ["notify-send", "-a", "Screen recorder",
            "-h", "string:image-path:" + Theme.Paths.fileUrl(Quickshell.shellDir + "/assets/icons/notify/recorder.svg"), "--",
            kind === "dependency" ? "Screen recorder unavailable" : (kind === "trash" ? "Could not delete recording" : "Recording failed"),
            message]
        root._notifier.running = true
    }

    property Process _notifier: Process {}

    // "Open" on a saved-recording notification carries its file in the x-mugen-open hint.
    property Connections _notificationActions: Connections {
        target: root.notificationManager
        function onActionInvoked(entry, identifier, hints) {
            const path = hints ? hints["x-mugen-open"] : undefined
            if (typeof path === "string" && path !== "" && (identifier === "open" || identifier === "default")) root.open(path)
        }
    }

    // ---- keybinds: qs -c mugen-shell ipc call recorder <toggle|start|stop|pause|resume|status>

    property IpcHandler _ipc: IpcHandler {
        target: "recorder"

        function toggle(): string {
            return root.toggle() ? "ok" : "busy"
        }

        function start(): string {
            return root.start() ? "ok" : (root.live ? "already recording" : (root.errorText || "unavailable"))
        }

        function stop(): string {
            return root.stop() ? "ok" : "not recording"
        }

        function pause(): string {
            return root.pause() ? "ok" : "not recording"
        }

        function resume(): string {
            return root.resume() ? "ok" : "not paused"
        }

        function toggle_pause(): string {
            return root.togglePause() ? "ok" : "not recording"
        }

        function status(): string {
            return JSON.stringify({
                state: root.state, pending: root.pendingAction, elapsedMs: Math.round(root.currentElapsed()),
                path: root.currentPath, lastSaved: root.lastSavedPath, error: root.errorText,
                monitor: root.monitorName, width: root.monitorWidth, height: root.monitorHeight, fps: root.fps,
                audio: root.systemAudio, mic: root.microphone, gpu: root.gpu, encoder: root.encoder,
                available: root.available, missing: root.missing, recordings: root.recordings.count
            })
        }
    }
}
