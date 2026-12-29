pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: root

    property var consumers: ({})
    readonly property bool active: Object.keys(consumers).length > 0
    property bool drawerOpen: false
    property bool popupOpen: false
    readonly property bool uiDetailOpen: root.drawerOpen
        || root.popupOpen
        || ((typeof GlobalStates !== "undefined" && GlobalStates) && GlobalStates.sidebarLeftOpen)
    onUiDetailOpenChanged: {
        if (probeProc.running)
            probeProc.write(root.uiDetailOpen ? "ui_open\n" : "ui_closed\n");
    }

    property int workingAgents: 0
    property int totalAgents: 0
    property int nearlyFinishedAgents: 0
    property int activeProcesses: 0
    property int totalProcesses: 0
    property int agentSubprocesses: 0
    property real totalCpuPct: 0.0

    property var rawAgents: []
    property var processes: []
    property var finishedAgents: []
    property bool _hasInitialSnapshot: false
    property var _trackedWorkingByKey: ({})
    property var _seenDelegatedDoneKeys: ({})

    property int nowEpoch: Math.floor(Date.now() / 1000)
    property bool busy: false
    property string lastError: ""

    readonly property int unreadFinishedCount: Array.isArray(root.finishedAgents) ? root.finishedAgents.length : 0
    readonly property int unreadErrorCount: Array.isArray(root.finishedAgents)
        ? root.finishedAgents.filter(a => Boolean(a && a.failed)).length
        : 0
    readonly property var latestFinishedAgent: (Array.isArray(root.finishedAgents) && root.finishedAgents.length > 0)
        ? root.finishedAgents[0]
        : null
    readonly property bool _hasAutoExpiringFinished: Array.isArray(root.finishedAgents)
        && root.finishedAgents.some(a => Boolean(a && Number(a.autoExpireAt) > 0))

    readonly property int pollIntervalMs: root.uiDetailOpen
        ? 2000
        : ((root.effectiveWorkingAgents > 0
            || ((typeof QuickAgent !== "undefined" && QuickAgent) && (QuickAgent.liveVoiceActive || QuickAgent.running)))
            ? 4000 : 8000)

    readonly property string nativeBinPath: `${Quickshell.env("HOME")}/.local/bin/ii-fast`
    readonly property string scriptPath: Qt.resolvedUrl("../scripts/desktop_expansion/agent_process_telemetry.py").toString().replace(/^file:\/\//, "")

    function _normalizeWindowAddr(value) {
        return String(value ?? "").trim().toLowerCase().replace(/^0x/, "");
    }

    function _resolveWindowForAgent(ag) {
        if (ag && ag.windowAddress) {
            return {
                windowAddress: String(ag.windowAddress),
                workspaceId: Number(ag.workspaceId) || 0
            };
        }
        const winList = (typeof HyprlandData !== "undefined" && HyprlandData && Array.isArray(HyprlandData.windowList))
            ? HyprlandData.windowList
            : [];
        const chain = Array.isArray(ag?.ancestors) ? ag.ancestors : (ag?.pid ? [ag.pid] : []);
        const win = chain.length > 0
            ? winList.find(w => chain.indexOf(Number(w.pid)) !== -1)
            : null;
        return {
            windowAddress: win?.address ?? "",
            workspaceId: win?.workspace?.id ?? 0
        };
    }

    readonly property var agents: {
        const winList = (typeof HyprlandData !== "undefined" && HyprlandData && Array.isArray(HyprlandData.windowList))
            ? HyprlandData.windowList
            : [];
        const base = (root.rawAgents || []).map(ag => {
            const chain = Array.isArray(ag.ancestors) ? ag.ancestors : (ag.pid ? [ag.pid] : []);
            const win = chain.length > 0
                ? winList.find(w => chain.indexOf(Number(w.pid)) !== -1)
                : null;
            return Object.assign({}, ag, {
                windowAddress: win?.address ?? "",
                workspaceId: win?.workspace?.id ?? 0
            });
        });

        // Instant zero-latency overlay for Quickshell's own QuickAgent & Live-delegated background agents between polls
        if (typeof QuickAgent !== "undefined" && QuickAgent) {
            const delegated = Array.isArray(QuickAgent.delegatedAgents) ? QuickAgent.delegatedAgents : [];
            for (let d = delegated.length - 1; d >= 0; --d) {
                const dj = delegated[d];
                if (!dj || dj.status !== "working")
                    continue;
                const djConv = String(dj.convId || "").trim();
                let matchedIdx = -1;
                if (djConv.length > 0) {
                    matchedIdx = base.findIndex(a => String(a.convId || "") === djConv);
                }
                if (matchedIdx === -1) {
                    matchedIdx = base.findIndex(a => Boolean(a.spawnedByLive) && a.state === "working" && !a._matchedLiveJob);
                }
                if (matchedIdx >= 0) {
                    const cur = base[matchedIdx];
                    const mergedLogs = (Array.isArray(cur.verboseLog) && cur.verboseLog.length > 0)
                        ? cur.verboseLog
                        : (Array.isArray(dj.verboseLog) ? dj.verboseLog : []);
                    base[matchedIdx] = Object.assign({}, cur, {
                        _matchedLiveJob: true,
                        spawnedByLive: true,
                        provider: "Live System Agent",
                        shortProvider: "Live Agent",
                        icon: "engineering",
                        taskSummary: cur.taskSummary || dj.taskSummary || dj.task || "",
                        verboseLog: mergedLogs,
                        statusText: (cur.statusText && cur.statusText !== "Working" && cur.statusText !== "Thinking…")
                            ? cur.statusText
                            : (dj.statusText || cur.statusText || "Working…")
                    });
                } else {
                    const started = Number(dj.startedAt) || root.nowEpoch;
                    const elapsed = Math.max(1, root.nowEpoch >= started ? (root.nowEpoch - started) : Math.round(Number(dj.durationSec) || 1));
                    base.unshift({
                        id: "live-delegate:" + String(dj.jobId || d),
                        provider: "Live System Agent",
                        shortProvider: "Live Agent",
                        icon: "engineering",
                        pid: 0,
                        ancestors: [],
                        spawnedByLive: true,
                        convId: djConv,
                        model: dj.model || "Auto Router",
                        state: "working",
                        statusText: dj.statusText || "Starting background agent…",
                        stageLabel: dj.taskSummary || dj.task || "Fixing system",
                        stepText: dj.stepText || "",
                        progress: Math.max(0.08, Number(dj.progress) || 0.1),
                        nearlyFinished: Boolean(dj.nearlyFinished),
                        startedAt: started,
                        elapsedSec: elapsed,
                        sessionStartedAt: started,
                        sessionElapsedSec: elapsed,
                        cpuPct: 0.0,
                        windowAddress: "",
                        workspaceId: 0,
                        taskSummary: dj.taskSummary || dj.task || "",
                        toolCount: Number(dj.toolCount) || 0,
                        steps: Array.isArray(dj.steps) ? dj.steps : [],
                        verboseLog: Array.isArray(dj.verboseLog) ? dj.verboseLog : []
                    });
                }
            }

            const hasQuickEntry = base.some(a => String(a.id || "").startsWith("quick-agent:"));
            if (QuickAgent.running && !QuickAgent.liveVoiceActive && !hasQuickEntry) {
                const qStarted = Number(QuickAgent.runStartedEpoch) > 0 ? Number(QuickAgent.runStartedEpoch) : root.nowEpoch;
                const qElapsed = Math.max(1, root.nowEpoch >= qStarted ? (root.nowEpoch - qStarted) : 1);
                base.unshift({
                    id: "quick-agent:ui",
                    provider: "Sidebar Agent",
                    shortProvider: "Sidebar",
                    icon: "smart_toy",
                    pid: 0,
                    ancestors: [],
                    spawnedByLive: false,
                    convId: "",
                    model: QuickAgent.activeModelLabel || "Auto Router",
                    state: "working",
                    statusText: QuickAgent.statusText || "Thinking…",
                    stageLabel: "Answering sidebar prompt",
                    stepText: "",
                    progress: 0.6,
                    nearlyFinished: false,
                    startedAt: qStarted,
                    elapsedSec: qElapsed,
                    sessionStartedAt: qStarted,
                    sessionElapsedSec: qElapsed,
                    cpuPct: 0.0,
                    windowAddress: "",
                    workspaceId: 0,
                    taskSummary: "",
                    toolCount: 0,
                    steps: [],
                    verboseLog: []
                });
            }
        }
        return base;
    }

    readonly property var backgroundSystemAgents: {
        const out = [];
        const liveWorking = [];
        const otherWorking = [];
        for (let i = 0; i < agents.length; ++i) {
            const ag = agents[i];
            if (!ag || ag.state !== "working")
                continue;
            if (String(ag.id || "") === "quick-agent:ui")
                continue;
            if (ag.spawnedByLive)
                liveWorking.push(ag);
            else
                otherWorking.push(ag);
        }
        for (let i = 0; i < liveWorking.length; ++i)
            out.push(liveWorking[i]);
        for (let i = 0; i < otherWorking.length; ++i)
            out.push(otherWorking[i]);

        if (typeof QuickAgent !== "undefined" && QuickAgent && Array.isArray(QuickAgent.delegatedAgents)) {
            for (let j = 0; j < QuickAgent.delegatedAgents.length; ++j) {
                const dj = QuickAgent.delegatedAgents[j];
                if (!dj || dj.status === "working")
                    continue;
                out.push({
                    id: "live-done:" + String(dj.jobId || j),
                    jobId: String(dj.jobId || ""),
                    provider: "Live System Agent",
                    shortProvider: "Live Agent",
                    icon: dj.status === "error" ? "error" : "task_alt",
                    spawnedByLive: true,
                    convId: String(dj.convId || ""),
                    model: dj.model || "Auto",
                    state: dj.status === "error" ? "error" : "done",
                    statusText: dj.statusText || (dj.status === "error" ? "Failed" : "Completed"),
                    stepText: dj.stepText || "",
                    progress: dj.status === "error" ? Math.max(0.15, Number(dj.progress) || 0.5) : 1.0,
                    nearlyFinished: false,
                    startedAt: Number(dj.startedAt) || 0,
                    elapsedSec: Math.round(Number(dj.durationSec) || 0),
                    taskSummary: dj.taskSummary || dj.task || "",
                    toolCount: Number(dj.toolCount) || 0,
                    steps: Array.isArray(dj.steps) ? dj.steps : [],
                    verboseLog: Array.isArray(dj.verboseLog) ? dj.verboseLog : [],
                    resultSummary: String(dj.resultSummary || "")
                });
            }
        }
        return out;
    }

    readonly property int effectiveWorkingAgents: {
        let count = 0;
        for (let i = 0; i < agents.length; i++) {
            if (agents[i].state === "working")
                count++;
        }
        return count;
    }

    readonly property int effectiveTotalAgents: agents.length

    readonly property int effectiveNearlyFinishedCount: {
        let count = 0;
        for (let i = 0; i < agents.length; i++) {
            if (agents[i].state === "working" && agents[i].nearlyFinished)
                count++;
        }
        for (let j = 0; j < processes.length; j++) {
            if (processes[j].agentChild && processes[j].nearlyFinished && count === 0)
                count++;
        }
        return count;
    }

    readonly property var leadAgent: {
        for (let i = 0; i < agents.length; i++) {
            if (agents[i].state === "working" && agents[i].nearlyFinished)
                return agents[i];
        }
        for (let i = 0; i < agents.length; i++) {
            if (agents[i].state === "working")
                return agents[i];
        }
        return agents.length > 0 ? agents[0] : null;
    }

    function pruneExpiredFinished() {
        if (!Array.isArray(root.finishedAgents) || root.finishedAgents.length === 0)
            return;
        const kept = root.finishedAgents.filter(item => {
            if (!item)
                return false;
            const exp = Number(item.autoExpireAt) || 0;
            return !(exp > 0 && root.nowEpoch >= exp);
        });
        if (kept.length !== root.finishedAgents.length)
            root.finishedAgents = kept;
    }

    function acknowledgeFinished() {
        if (root.finishedAgents.length > 0)
            root.finishedAgents = [];
        if (typeof QuickAgent !== "undefined" && QuickAgent && typeof QuickAgent.acknowledgeUnread === "function")
            QuickAgent.acknowledgeUnread();
    }

    function acknowledgeFinishedByKey(targetKey) {
        const k = String(targetKey || "").trim();
        if (!k || !Array.isArray(root.finishedAgents) || root.finishedAgents.length === 0)
            return;
        const kept = root.finishedAgents.filter(item => item && String(item.key || "") !== k);
        if (kept.length !== root.finishedAgents.length)
            root.finishedAgents = kept;
    }

    function _acknowledgeForFocusedWindow(addr) {
        const norm = root._normalizeWindowAddr(addr);
        if (!norm || !Array.isArray(root.finishedAgents) || root.finishedAgents.length === 0)
            return;
        const kept = root.finishedAgents.filter(item => {
            if (!item)
                return false;
            return root._normalizeWindowAddr(item.windowAddress) !== norm;
        });
        if (kept.length !== root.finishedAgents.length)
            root.finishedAgents = kept;
    }

    function _syncDelegatedCompletions() {
        if (typeof QuickAgent === "undefined" || !QuickAgent || !Array.isArray(QuickAgent.delegatedAgents))
            return;
        const sidebarOpen = (typeof GlobalStates !== "undefined" && GlobalStates) ? Boolean(GlobalStates.sidebarLeftOpen) : false;
        const seen = Object.assign({}, root._seenDelegatedDoneKeys);
        let nextFinished = Array.isArray(root.finishedAgents) ? root.finishedAgents.slice() : [];
        let changed = false;

        for (let i = 0; i < QuickAgent.delegatedAgents.length; ++i) {
            const dj = QuickAgent.delegatedAgents[i];
            if (!dj || !dj.jobId)
                continue;
            const key = String(dj.convId || ("job:" + String(dj.jobId)));
            if (dj.status === "working") {
                if (seen[key]) {
                    delete seen[key];
                    changed = true;
                }
                continue;
            }
            if (seen[key])
                continue;
            seen[key] = true;
            changed = true;
            if (sidebarOpen)
                continue;
            const failed = dj.status === "error";
            nextFinished = nextFinished.filter(item => item && String(item.key || "") !== key);
            nextFinished.unshift({
                key: key,
                id: "live-done:" + String(dj.jobId),
                provider: "Live System Agent",
                shortProvider: "Live Agent",
                model: String(dj.model || "Auto"),
                taskSummary: String(dj.taskSummary || dj.task || ""),
                statusText: String(dj.statusText || (failed ? "Failed" : "Completed")),
                finishedAt: root.nowEpoch,
                durationSec: Math.max(1, Math.round(Number(dj.durationSec) || 1)),
                failed: failed,
                windowAddress: "",
                workspaceId: 0,
                spawnedByLive: true,
                autoExpireAt: 0
            });
        }
        if (changed) {
            root._seenDelegatedDoneKeys = seen;
            root.finishedAgents = nextFinished.slice(0, 6);
        }
    }

    function ingestSnapshot(payload) {
        if (!payload || typeof payload !== "object")
            return;
        const sum = payload.summary || ({});
        const ts = Number(payload.timestamp) || Math.floor(Date.now() / 1000);
        root.nowEpoch = ts;
        root.workingAgents = Number(sum.workingAgents) || 0;
        root.totalAgents = Number(sum.totalAgents) || 0;
        root.nearlyFinishedAgents = Number(sum.nearlyFinishedAgents) || 0;
        root.activeProcesses = Number(sum.activeProcesses) || 0;
        root.totalProcesses = Number(sum.totalProcesses) || 0;
        root.agentSubprocesses = Number(sum.agentSubprocesses) || 0;
        root.totalCpuPct = Number(sum.totalCpuPct) || 0.0;
        root.rawAgents = Array.isArray(payload.agents) ? payload.agents : [];
        root.processes = Array.isArray(payload.processes) ? payload.processes : [];
        root.lastError = "";

        const quickConvId = (typeof QuickAgent !== "undefined" && QuickAgent && QuickAgent.conversationId)
            ? String(QuickAgent.conversationId).trim()
            : "";
        const currentByKey = {};
        for (let i = 0; i < root.rawAgents.length; ++i) {
            const ag = root.rawAgents[i];
            if (!ag)
                continue;
            const conv = String(ag.convId || "").trim();
            if (quickConvId.length > 0 && conv === quickConvId)
                continue;
            const key = conv.length > 0 ? conv : String(ag.id || "").trim();
            if (!key)
                continue;
            const winInfo = root._resolveWindowForAgent(ag);
            currentByKey[key] = Object.assign({}, ag, winInfo, { _trackKey: key });
        }

        const sidebarOpen = (typeof GlobalStates !== "undefined" && GlobalStates) ? Boolean(GlobalStates.sidebarLeftOpen) : false;
        const activeAddrNorm = (typeof HyprlandData !== "undefined" && HyprlandData)
            ? root._normalizeWindowAddr(HyprlandData.lastActiveWindowAddress)
            : "";
        let nextFinished = Array.isArray(root.finishedAgents) ? root.finishedAgents.slice() : [];

        // Clear any prior completion badge if the same agent session started a new working turn
        const activeKeys = Object.keys(currentByKey);
        for (let a = 0; a < activeKeys.length; ++a) {
            const ak = activeKeys[a];
            if (currentByKey[ak].state === "working") {
                nextFinished = nextFinished.filter(item => item && String(item.key || "") !== ak);
            }
        }

        if (root._hasInitialSnapshot) {
            const prevKeys = Object.keys(root._trackedWorkingByKey || ({}));
            for (let p = 0; p < prevKeys.length; ++p) {
                const pk = prevKeys[p];
                const prevAg = root._trackedWorkingByKey[pk];
                const curAg = currentByKey[pk];
                const elapsedPrev = Math.max(
                    Number(prevAg?.elapsedSec) || 0,
                    prevAg?.startedAt ? Math.max(0, ts - Number(prevAg.startedAt)) : 0
                );
                const transitionedIdle = Boolean(curAg && curAg.state !== "working");
                const exitedAfterWork = Boolean(!curAg && elapsedPrev >= 2);

                if ((transitionedIdle || exitedAfterWork) && !sidebarOpen) {
                    const winAddr = String(curAg?.windowAddress || prevAg?.windowAddress || "");
                    const winNorm = root._normalizeWindowAddr(winAddr);
                    const isFocusedWindow = winNorm.length > 0 && winNorm === activeAddrNorm;
                    const failed = String(curAg?.state || prevAg?.state || "") === "error";
                    const duration = Math.max(
                        1,
                        Number(curAg?.elapsedSec) || elapsedPrev || 1
                    );
                    nextFinished = nextFinished.filter(item => item && String(item.key || "") !== pk);
                    nextFinished.unshift({
                        key: pk,
                        id: String(curAg?.id || prevAg?.id || pk),
                        provider: String(curAg?.provider || prevAg?.provider || "Agent"),
                        shortProvider: String(curAg?.shortProvider || prevAg?.shortProvider || curAg?.provider || prevAg?.provider || "Agent"),
                        model: String(curAg?.model || prevAg?.model || ""),
                        taskSummary: String(curAg?.taskSummary || prevAg?.taskSummary || ""),
                        statusText: failed ? "Failed" : "Completed",
                        finishedAt: ts,
                        durationSec: Math.round(duration),
                        failed: failed,
                        windowAddress: winAddr,
                        workspaceId: Number(curAg?.workspaceId || prevAg?.workspaceId || 0),
                        spawnedByLive: Boolean(curAg?.spawnedByLive || prevAg?.spawnedByLive),
                        autoExpireAt: isFocusedWindow ? (ts + 10) : 0
                    });
                }
            }
        }

        const nextWorking = {};
        for (let k = 0; k < activeKeys.length; ++k) {
            const key = activeKeys[k];
            if (currentByKey[key].state === "working") {
                nextWorking[key] = currentByKey[key];
            }
        }
        root._trackedWorkingByKey = nextWorking;
        root._hasInitialSnapshot = true;

        nextFinished = nextFinished.filter(item => {
            if (!item)
                return false;
            const exp = Number(item.autoExpireAt) || 0;
            return !(exp > 0 && ts >= exp);
        }).slice(0, 6);
        root.finishedAgents = nextFinished;
    }

    onNowEpochChanged: root.pruneExpiredFinished()

    Connections {
        target: (typeof GlobalStates !== "undefined") ? GlobalStates : null
        function onSidebarLeftOpenChanged() {
            if (GlobalStates.sidebarLeftOpen)
                root.acknowledgeFinished();
        }
    }

    Connections {
        target: (typeof HyprlandData !== "undefined") ? HyprlandData : null
        function onLastActiveWindowAddressChanged() {
            root._acknowledgeForFocusedWindow(HyprlandData.lastActiveWindowAddress);
        }
    }

    Connections {
        target: (typeof QuickAgent !== "undefined") ? QuickAgent : null
        function onDelegatedAgentsChanged() {
            root._syncDelegatedCompletions();
        }
    }

    function acquire(token) {
        if (!token)
            return;
        const wasActive = root.active;
        const next = Object.assign({}, root.consumers);
        next[token] = true;
        root.consumers = next;
        if (!wasActive && root.active) {
            root.nowEpoch = Math.floor(Date.now() / 1000);
            root.refresh();
        }
    }

    function release(token) {
        if (!token || !root.consumers[token])
            return;
        const next = Object.assign({}, root.consumers);
        delete next[token];
        root.consumers = next;
        if (!root.active) {
            probeProc.running = false;
            root.busy = false;
        }
    }

    function refresh() {
        if (!root.active)
            return;
        if (probeProc.running) {
            probeProc.write("refresh\n");
            return;
        }
        root.busy = true;
        probeProc.running = true;
    }

    function liveElapsedFor(startedAt, fallbackSec) {
        if (startedAt && startedAt > 0 && root.nowEpoch >= startedAt)
            return Math.max(0, root.nowEpoch - startedAt);
        return Math.max(0, Number(fallbackSec) || 0);
    }

    function formatDuration(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        if (s < 60)
            return `${s}s`;
        const m = Math.floor(s / 60);
        const remS = s % 60;
        if (m < 60)
            return `${m}m ${remS < 10 ? "0" : ""}${remS}s`;
        const h = Math.floor(m / 60);
        const remM = m % 60;
        if (h < 24)
            return `${h}h ${remM < 10 ? "0" : ""}${remM}m`;
        const d = Math.floor(h / 24);
        return `${d}d ${h % 24}h`;
    }

    function focusAgentWindow(agent) {
        const addr = String(agent?.windowAddress ?? "");
        if (!/^0x[0-9a-f]+$/i.test(addr))
            return false;
        root.acknowledgeFinishedByKey(agent?.key || agent?.convId || agent?.id || "");
        Quickshell.execDetached([
            "hyprctl", "dispatch",
            `hl.dsp.focus({ window = "address:${addr}" })`
        ]);
        return true;
    }

    Timer {
        id: probeRestartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (root.active && !probeProc.running) {
                root.busy = true;
                probeProc.running = true;
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.active && (
            root.drawerOpen
            || root._hasAutoExpiringFinished
            || ((typeof GlobalStates !== "undefined" && GlobalStates) && GlobalStates.sidebarLeftOpen)
            || ((typeof QuickAgent !== "undefined" && QuickAgent) && (QuickAgent.running || QuickAgent.activeDelegatedCount > 0))
        )
        onTriggered: root.nowEpoch = Math.floor(Date.now() / 1000)
    }

    Process {
        id: probeProc
        command: ["sh", "-c", "if [ -x \"$1\" ]; then exec \"$1\" agent-telemetry --watch; fi; exec python3 -u \"$2\" --watch", "sh", root.nativeBinPath, root.scriptPath]
        running: root.active
        stdinEnabled: true
        onStarted: {
            if (root.uiDetailOpen)
                probeProc.write("ui_open\n");
        }
        stdout: SplitParser {
            onRead: line => {
                root.busy = false;
                if (!root.active)
                    return;
                const trimmed = (line || "").trim();
                if (!trimmed)
                    return;
                try {
                    const payload = JSON.parse(trimmed);
                    root.ingestSnapshot(payload);
                    root.lastError = "";
                } catch (err) {
                    root.lastError = String(err);
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            if (!root.active)
                return;
            if (exitCode !== 0)
                root.lastError = "Telemetry stream exited with code " + exitCode;
            probeRestartTimer.restart();
        }
    }
}
