pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var consumers: ({})
    readonly property bool active: Object.keys(consumers).length > 0
    property bool drawerOpen: false

    property int workingAgents: 0
    property int totalAgents: 0
    property int nearlyFinishedAgents: 0
    property int activeProcesses: 0
    property int totalProcesses: 0
    property int agentSubprocesses: 0
    property real totalCpuPct: 0.0

    property var rawAgents: []
    property var processes: []
    property int nowEpoch: Math.floor(Date.now() / 1000)
    property bool busy: false
    property string lastError: ""

    readonly property string scriptPath: Qt.resolvedUrl("../scripts/desktop_expansion/agent_process_telemetry.py").toString().replace(/^file:\/\//, "")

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

        // Instant zero-latency overlay for Quickshell's own QuickAgent / Gemini 4 Live between 2.5s polls
        if (typeof QuickAgent !== "undefined" && QuickAgent) {
            const hasLiveEntry = base.some(a => String(a.id || "").startsWith("gemini-live:"));
            if (QuickAgent.liveVoiceActive && !hasLiveEntry) {
                base.unshift({
                    id: "gemini-live:ui",
                    provider: QuickAgent.liveSessionMode === "translate" ? "Live Translate" : "Gemini 4 Live",
                    shortProvider: "Live",
                    icon: "graphic_eq",
                    pid: 0,
                    ancestors: [],
                    convId: "",
                    model: "Gemini 4 Live",
                    state: "working",
                    statusText: QuickAgent.speaking ? "Speaking response" : (QuickAgent.liveMicMuted ? "Muted" : "Listening live"),
                    stageLabel: "Real-time voice session",
                    stepText: "",
                    progress: 0.5,
                    nearlyFinished: false,
                    startedAt: root.nowEpoch - Math.max(0, QuickAgent.liveCallSeconds || 0),
                    elapsedSec: Math.max(0, QuickAgent.liveCallSeconds || 0),
                    sessionStartedAt: root.nowEpoch - Math.max(0, QuickAgent.liveCallSeconds || 0),
                    sessionElapsedSec: Math.max(0, QuickAgent.liveCallSeconds || 0),
                    cpuPct: 0.0,
                    windowAddress: "",
                    workspaceId: 0
                });
            }
            const hasQuickEntry = base.some(a => String(a.id || "").startsWith("quick-agent:"));
            if (QuickAgent.running && !QuickAgent.liveVoiceActive && !hasQuickEntry) {
                base.unshift({
                    id: "quick-agent:ui",
                    provider: "Sidebar Agent",
                    shortProvider: "Sidebar",
                    icon: "smart_toy",
                    pid: 0,
                    ancestors: [],
                    convId: "",
                    model: QuickAgent.activeModelLabel || "Auto Router",
                    state: "working",
                    statusText: QuickAgent.statusText || "Thinking…",
                    stageLabel: "Answering sidebar prompt",
                    stepText: "",
                    progress: 0.6,
                    nearlyFinished: false,
                    startedAt: root.nowEpoch,
                    elapsedSec: 1,
                    sessionStartedAt: root.nowEpoch,
                    sessionElapsedSec: 1,
                    cpuPct: 0.0,
                    windowAddress: "",
                    workspaceId: 0
                });
            }
        }
        return base;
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
        if (!root.active || probeProc.running)
            return;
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
        Quickshell.execDetached([
            "hyprctl", "dispatch",
            `hl.dsp.focus({ window = "address:${addr}" })`
        ]);
        return true;
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.active
        onTriggered: root.refresh()
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.active && (root.effectiveWorkingAgents > 0 || root.drawerOpen)
        onTriggered: root.nowEpoch = Math.floor(Date.now() / 1000)
    }

    Process {
        id: probeProc
        command: ["python3", root.scriptPath]
        stdout: StdioCollector { id: stdoutBuf }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            if (!root.active)
                return;
            if (exitCode !== 0) {
                root.lastError = "Telemetry probe exited with code " + exitCode;
                return;
            }
            try {
                const payload = JSON.parse(stdoutBuf.text);
                const sum = payload.summary || ({});
                root.nowEpoch = Number(payload.timestamp) || Math.floor(Date.now() / 1000);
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
            } catch (err) {
                root.lastError = String(err);
            }
        }
    }
}
