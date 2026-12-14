import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    // Telemetry state
    property string mode: "auto"           // auto | manual | full
    property string level: "auto"          // auto | disengaged | 0-7
    property int stepIndex: 0
    property int maxStep: 5
    property int rpm1: 0
    property int rpm2: 0
    property bool hasFan2: false
    property int maxRpm: 4800
    property int cpuTemp: 0
    property int safeOffTemp: 80
    property bool writable: true
    property var stepsModel: [
        { "index": 0, "level": "0", "hint": "Off" },
        { "index": 1, "level": "1", "hint": "~1800 RPM" },
        { "index": 2, "level": "2", "hint": "~2400 RPM" },
        { "index": 3, "level": "3", "hint": "~3800 RPM" },
        { "index": 4, "level": "7", "hint": "~3900 RPM" },
        { "index": 5, "level": "full", "hint": "Full (~4800)" }
    ]
    property var tempsModel: []
    property string errorText: ""
    property bool loaded: false

    // Command coordination (single-flight write queue + coalescing)
    property bool pollInFlight: false
    property bool writeInFlight: false
    property int cmdSeq: 0
    property var queuedAction: null        // { type: "step"|"auto"|"full"|"toggle", value?: int }

    readonly property int warnTemp: Plasmoid.configuration.warnTemp
    readonly property bool isHot: root.cpuTemp >= root.warnTemp
    readonly property bool isWarm: !root.isHot && root.cpuTemp >= Math.max(55, root.warnTemp - 12)
    readonly property url fanIconUrl: Qt.resolvedUrl("../icons/fan-symbolic.svg")

    Plasmoid.status: (root.errorText.length > 0 || !root.writable || root.isHot || root.mode !== "auto")
        ? PlasmaCore.Types.ActiveStatus
        : PlasmaCore.Types.PassiveStatus

    toolTipMainText: i18n("ThinkPad Fan Control")
    toolTipSubText: {
        if (root.errorText.length > 0) {
            return root.errorText
        }
        const rpmText = root.rpm1 > 0 ? i18n("%1 RPM", root.rpm1) : i18n("Off (0 RPM)")
        const modeText = root.mode === "auto"
            ? i18n("Auto (EC)")
            : root.mode === "full"
            ? i18n("Full speed")
            : i18n("Manual · Step %1/%2", root.stepIndex, root.maxStep)
        const actionHint = root.mode === "auto"
            ? i18n("Middle-click: Manual · Scroll: Set speed")
            : i18n("Middle-click: Auto · Scroll: Adjust speed")
        return i18n("%1 · %2 · CPU %3°C\n%4", modeText, rpmText, root.cpuTemp, actionHint)
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: root.mode === "auto" ? i18n("Switch to Manual Control") : i18n("Return to Auto (EC)")
            icon.name: root.mode === "auto" ? "configure-symbolic" : "emblem-default-symbolic"
            enabled: root.writable
            onTriggered: root.requestToggle()
        },
        PlasmaCore.Action {
            text: i18n("Auto (EC)")
            icon.name: "emblem-default-symbolic"
            enabled: root.writable && root.mode !== "auto"
            onTriggered: root.requestAuto()
        },
        PlasmaCore.Action {
            text: i18n("Full Speed")
            icon.name: "speedometer-symbolic"
            enabled: root.writable && root.mode !== "full"
            onTriggered: root.requestFull()
        },
        PlasmaCore.Action {
            text: i18n("Refresh Now")
            icon.name: "view-refresh-symbolic"
            onTriggered: root.refresh(true)
        }
    ]

    onExpandedChanged: {
        if (root.expanded) {
            root.refresh(true)
        }
    }

    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    function buildCommand(args, tag) {
        const custom = (Plasmoid.configuration.fanctlPath || "").trim()
        const base = custom.length > 0
            ? shellQuote(custom) + " " + args
            : "PATH=\"$HOME/.local/bin:$PATH\" fanctl " + args
        return tag ? (base + " # " + tag) : base
    }

    function stepInfo(index) {
        if (index >= 0 && index < root.stepsModel.length) {
            return root.stepsModel[index]
        }
        return { "index": index, "level": String(index), "hint": "" }
    }

    function tempColor(temp) {
        if (temp >= root.warnTemp) {
            return Kirigami.Theme.negativeTextColor
        }
        if (temp >= Math.max(55, root.warnTemp - 12)) {
            return Kirigami.Theme.neutralTextColor
        }
        if (temp <= 45) {
            return Kirigami.Theme.positiveTextColor
        }
        return Kirigami.Theme.textColor
    }

    function modeAccentColor() {
        if (root.errorText.length > 0 || !root.writable) {
            return Kirigami.Theme.negativeTextColor
        }
        if (root.isHot) {
            return Kirigami.Theme.negativeTextColor
        }
        if (root.mode === "full") {
            return Kirigami.Theme.neutralTextColor
        }
        if (root.mode === "manual") {
            return Kirigami.Theme.highlightColor
        }
        return Kirigami.Theme.textColor
    }

    function refresh(forceTemps) {
        if (root.pollInFlight) {
            return
        }
        const withTemps = forceTemps || root.expanded
        root.pollInFlight = true
        root.cmdSeq += 1
        const args = withTemps ? "json --temps" : "json"
        exec.connectSource(buildCommand(args, "poll-" + root.cmdSeq))
    }

    function enqueueAction(action, immediate) {
        root.queuedAction = action
        if (immediate) {
            writeDebounce.stop()
            flushQueuedAction()
        } else {
            writeDebounce.restart()
        }
    }

    function flushQueuedAction() {
        if (root.writeInFlight || !root.queuedAction) {
            return
        }
        const action = root.queuedAction
        root.queuedAction = null

        let args = ""
        if (action.type === "auto") {
            args = "auto"
        } else if (action.type === "full") {
            args = "set full"
        } else if (action.type === "step") {
            args = "set " + action.value
        } else if (action.type === "toggle") {
            args = "toggle"
        } else {
            return
        }

        root.writeInFlight = true
        root.cmdSeq += 1
        exec.connectSource(buildCommand(args, "write-" + root.cmdSeq))
    }

    function requestStep(targetStep, immediate) {
        if (!root.writable) {
            return
        }
        const clamped = Math.max(0, Math.min(root.maxStep, Math.round(targetStep)))
        const info = root.stepInfo(clamped)
        root.stepIndex = clamped
        root.mode = (info.level === "full") ? "full" : "manual"
        root.level = info.level
        root.errorText = ""
        enqueueAction({ "type": "step", "value": clamped }, !!immediate)
    }

    function requestDelta(delta) {
        if (!root.writable) {
            return
        }
        requestStep(root.stepIndex + delta, false)
    }

    function requestAuto() {
        if (!root.writable) {
            return
        }
        root.mode = "auto"
        root.level = "auto"
        root.errorText = ""
        enqueueAction({ "type": "auto" }, true)
    }

    function requestFull() {
        if (!root.writable) {
            return
        }
        root.mode = "full"
        root.level = "disengaged"
        root.stepIndex = root.maxStep
        root.errorText = ""
        enqueueAction({ "type": "full" }, true)
    }

    function requestManual() {
        if (!root.writable) {
            return
        }
        if (root.mode === "manual") {
            return
        }
        // Keep current estimated step when taking manual control from auto,
        // or step down one notch from full so clicking Manual actually enters manual.
        const target = root.mode === "full"
            ? Math.max(0, root.maxStep - 1)
            : root.stepIndex
        requestStep(target, true)
    }

    function requestToggle() {
        if (!root.writable) {
            return
        }
        if (root.mode === "auto") {
            requestStep(root.stepIndex, true)
        } else {
            requestAuto()
        }
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            exec.disconnectSource(sourceName)
            const isPoll = sourceName.indexOf("# poll-") !== -1
            const isWrite = sourceName.indexOf("# write-") !== -1
            const exitCode = data["exit code"]
            const stdoutText = (data["stdout"] || "").trim()
            const stderrText = (data["stderr"] || "").trim()

            if (isPoll) {
                root.pollInFlight = false
                if (exitCode !== 0) {
                    root.errorText = stderrText.length > 0
                        ? stderrText
                        : i18n("Could not run fanctl (exit %1). Check installation.", exitCode)
                    return
                }
                // Skip overwriting optimistic state while user is actively changing speed
                if (root.writeInFlight || writeDebounce.running || root.queuedAction !== null) {
                    return
                }
                try {
                    const parsed = JSON.parse(stdoutText)
                    root.mode = parsed.mode || "auto"
                    root.level = String(parsed.level !== undefined ? parsed.level : "auto")
                    root.stepIndex = Number(parsed.step) || 0
                    root.maxStep = Math.max(1, Number(parsed.maxStep) || 5)
                    root.rpm1 = Number(parsed.rpm1) || 0
                    root.rpm2 = Number(parsed.rpm2) || 0
                    root.hasFan2 = Boolean(parsed.hasFan2)
                    root.maxRpm = Math.max(1000, Number(parsed.maxRpm) || 4800)
                    root.cpuTemp = Number(parsed.cpuTemp) || 0
                    root.safeOffTemp = Number(parsed.safeOffTemp) || 80
                    root.writable = parsed.writable !== false
                    if (Array.isArray(parsed.steps) && parsed.steps.length > 0) {
                        root.stepsModel = parsed.steps
                    }
                    if (Array.isArray(parsed.temps) && (parsed.temps.length > 0 || root.expanded)) {
                        root.tempsModel = parsed.temps
                    }
                    root.loaded = true
                    // Clear stale transient poll errors (keep write errors until next write/dismiss)
                    if (root.errorText.indexOf("Could not run") === 0 || root.errorText.indexOf("hwmon") !== -1) {
                        root.errorText = ""
                    }
                } catch (e) {
                    root.errorText = i18n("Unexpected fanctl output: %1", stdoutText.slice(0, 120))
                }
                return
            }

            if (isWrite) {
                root.writeInFlight = false
                if (exitCode !== 0) {
                    root.errorText = stderrText.length > 0
                        ? stderrText
                        : i18n("fanctl command failed (exit %1)", exitCode)
                } else {
                    root.errorText = ""
                }
                if (root.queuedAction !== null) {
                    root.flushQueuedAction()
                } else {
                    quickRefreshTimer.restart()
                    settleRefreshTimer.restart()
                }
            }
        }
    }

    Timer {
        id: pollTimer
        interval: Math.max(500, Plasmoid.configuration.pollInterval)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh(false)
    }

    Timer {
        id: writeDebounce
        interval: 90
        repeat: false
        onTriggered: root.flushQueuedAction()
    }

    Timer {
        id: quickRefreshTimer
        interval: 250
        repeat: false
        onTriggered: root.refresh(false)
    }

    // Secondary refresh so RPM catches up after fan physically spins up/down
    Timer {
        id: settleRefreshTimer
        interval: 1500
        repeat: false
        onTriggered: root.refresh(false)
    }

    compactRepresentation: CompactRepresentation {
        controller: root
    }

    fullRepresentation: FullRepresentation {
        controller: root
    }
}
