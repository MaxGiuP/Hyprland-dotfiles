pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent.py`
    readonly property string voiceScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_voice.py`
    readonly property string ttsScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_tts.py`
    readonly property string memoryScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_memory.py`
    readonly property string homeDir: Quickshell.env("HOME") || "/home/linmax"

    property bool running: false
    property bool unreadDone: false
    property bool modelsLoading: false
    property bool stateInitialized: false
    property string selectedModel: "auto"
    property string activeModelId: ""
    property string activeModelLabel: "Auto"
    property string statusText: ""
    property string lastSwitchNotice: ""
    property string conversationId: ""
    property var availableModels: [
        { id: "auto", label: "Auto (Smart Fallback)", provider: "auto" }
    ]
    property var messages: []
    property string _seenCompletedJobId: ""

    // Voice activation, control & TTS state
    readonly property bool wakeWordEnabled: Persistent.ready ? (Persistent.states.ai.quickAgentWakeWord ?? true) : true
    readonly property bool voiceReplyEnabled: Persistent.ready ? (Persistent.states.ai.quickAgentVoiceReply ?? true) : true
    property bool voiceDaemonReady: false
    property bool voiceListening: false
    property bool voiceTranscribing: false
    property string voiceListeningSource: ""
    property real voiceLevel: 0
    property string voicePartialText: ""
    property string voiceStatusNotice: ""
    property int learnedVoiceSamples: 0
    property int learnedCorrections: 0
    property int learnedAliases: 0
    readonly property bool speaking: ttsProc.running
    property var _pendingVoiceCmds: []
    property bool _voiceDaemonStartedOnce: false

    Component.onCompleted: {
        syncState();
        refreshModels();
        refreshProfileStats();
        if (Persistent.ready) {
            root._ensureVoiceDaemonStartup();
        }
    }

    onWakeWordEnabledChanged: {
        if (!Persistent.ready)
            return;
        if (root._voiceDaemonStartedOnce || root.wakeWordEnabled) {
            root._sendVoiceCmd({ cmd: "set_wake", enabled: root.wakeWordEnabled });
        }
        if (root.wakeWordEnabled && !voiceDaemonProc.running) {
            voiceRestartTimer.restart();
        }
    }

    Connections {
        target: Persistent
        function onReadyChanged() {
            if (Persistent.ready) {
                root._ensureVoiceDaemonStartup();
            }
        }
    }

    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() {
            if (GlobalStates.sidebarLeftOpen) {
                root.unreadDone = false;
                root.syncState();
                if (root.availableModels.length <= 1 && !root.modelsLoading) {
                    root.refreshModels();
                }
            }
        }
    }

    Timer {
        id: statePollTimer
        interval: 220
        repeat: true
        running: root.running
        onTriggered: root.syncState()
    }

    Timer {
        id: voiceStartupFallbackTimer
        interval: 500
        repeat: false
        running: true
        onTriggered: {
            root._ensureVoiceDaemonStartup();
        }
    }

    Timer {
        id: voiceRestartTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (root.wakeWordEnabled && !voiceDaemonProc.running) {
                root._startVoiceDaemon();
            }
        }
    }

    Timer {
        id: voiceNoticeTimer
        interval: 3200
        repeat: false
        onTriggered: {
            root.voiceStatusNotice = "";
        }
    }

    function openHomeSurface() {
        if (Persistent.ready) {
            Persistent.states.sidebar.leftTab = "agent";
        }
        GlobalStates.sidebarLeftTabRequest = "agent";
        GlobalStates.sidebarLeftNavigationSerial += 1;
        GlobalStates.openSidebarLeft();
        root.unreadDone = false;
    }

    function toggleHomeSurface() {
        if (GlobalStates.sidebarLeftOpen && (!Persistent.ready || Persistent.states.sidebar.leftTab === "agent")) {
            GlobalStates.closeSidebarLeft();
        } else {
            root.openHomeSurface();
        }
    }

    function _applyPersistedState(st, isInitial) {
        if (!st || typeof st !== "object")
            return;

        const prevRunning = root.running;
        root.selectedModel = String(st.selectedModel || "auto");
        root.activeModelId = String(st.activeModelId || "");
        root.activeModelLabel = String(st.activeModelLabel || root.modelLabelFor(root.selectedModel));
        root.conversationId = String(st.conversationId || "");
        root.statusText = String(st.statusText || "");
        root.lastSwitchNotice = String(st.lastSwitchNotice || "");
        root.running = Boolean(st.running);
        root.messages = Array.isArray(st.messages) ? st.messages : [];

        const completedId = String(st.lastCompletedJobId || "");
        if (isInitial) {
            root._seenCompletedJobId = completedId;
            root.stateInitialized = true;
            return;
        }

        if (completedId && completedId !== root._seenCompletedJobId && !root.running) {
            root._seenCompletedJobId = completedId;
            const replyText = String(st.lastCompletedResponse || "");
            const isError = Boolean(st.lastCompletedError);
            const fromVoice = Boolean(st.lastCompletedFromVoice);
            if (isError) {
                root._notifyIfHidden("Quick Agent error", replyText || "Agent failed.");
            } else {
                root._notifyIfHidden(`Quick Agent (${root.activeModelLabel})`, replyText);
                if (root.voiceReplyEnabled && fromVoice && replyText.trim().length > 0) {
                    root.speakText(replyText);
                }
            }
        } else if (prevRunning && !root.running && !GlobalStates.sidebarLeftOpen) {
            root.unreadDone = true;
        }
    }

    function syncState() {
        if (stateReadProc.running)
            return;
        stateReadProc.buffer = "";
        stateReadProc.exec(["python3", root.scriptPath, "--state-read"]);
    }

    function _ensureVoiceDaemonStartup() {
        if (root._voiceDaemonStartedOnce)
            return;
        root._voiceDaemonStartedOnce = true;
        if (root.wakeWordEnabled) {
            root._startVoiceDaemon();
        }
    }

    function _startVoiceDaemon() {
        if (voiceDaemonProc.running)
            return;
        root._voiceDaemonStartedOnce = true;
        voiceDaemonProc.command = [
            "python3", "-u",
            root.voiceScriptPath,
            "--daemon",
            "--wake-enabled", root.wakeWordEnabled ? "true" : "false"
        ];
        voiceDaemonProc.stdinEnabled = true;
        voiceDaemonProc.running = true;
    }

    function _sendVoiceCmd(obj) {
        if (!obj)
            return;
        if (!voiceDaemonProc.running) {
            root._pendingVoiceCmds = root._pendingVoiceCmds.concat([obj]);
            root._startVoiceDaemon();
            return;
        }
        try {
            voiceDaemonProc.write(JSON.stringify(obj) + "\n");
        } catch (e) {
            console.warn("[QuickAgent] Failed to send voice command:", e);
        }
    }

    function _showVoiceNotice(text) {
        root.voiceStatusNotice = String(text ?? "").trim();
        if (root.voiceStatusNotice.length > 0) {
            voiceNoticeTimer.restart();
        }
    }

    function setWakeWord(enabled) {
        const next = Boolean(enabled);
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentWakeWord = next;
        }
        root._sendVoiceCmd({ cmd: "set_wake", enabled: next });
        root._showVoiceNotice(next ? 'Wake word "Hey Agent" enabled.' : "Wake word paused.");
    }

    function toggleWakeWord() {
        root.setWakeWord(!root.wakeWordEnabled);
    }

    function toggleVoiceReply() {
        const next = !root.voiceReplyEnabled;
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentVoiceReply = next;
        }
        if (!next && root.speaking) {
            root.stopSpeaking();
        }
        root._showVoiceNotice(next ? "Spoken replies enabled." : "Spoken replies muted.");
    }

    function triggerVoiceCommand() {
        if (root.voiceListening) {
            root._sendVoiceCmd({ cmd: "finish" });
            return;
        }
        root.openHomeSurface();
        root.stopSpeaking();
        root.voiceStatusNotice = "";
        root._sendVoiceCmd({ cmd: "listen" });
    }

    function cancelVoiceCommand() {
        root._sendVoiceCmd({ cmd: "cancel" });
        root.voiceListening = false;
        root.voiceTranscribing = false;
        root.voiceLevel = 0;
        root.voicePartialText = "";
    }

    function _latestAssistantText() {
        for (let i = root.messages.length - 1; i >= 0; --i) {
            const msg = root.messages[i];
            if (msg && msg.role === "assistant" && !msg.error && String(msg.text || "").trim().length > 0) {
                return String(msg.text);
            }
        }
        return "";
    }

    function speakText(text) {
        const cleaned = String(text ?? "").trim();
        if (!cleaned)
            return;
        if (ttsProc.running) {
            ttsProc.running = false;
        }
        ttsProc.pendingText = cleaned;
        ttsProc.command = ["timeout", "90s", "python3", "-B", root.ttsScriptPath];
        ttsProc.stdinEnabled = true;
        ttsProc.running = true;
    }

    function speakLastAnswer() {
        const latest = root._latestAssistantText();
        if (!latest) {
            root._showVoiceNotice("No answer to read yet.");
            return;
        }
        root.speakText(latest);
    }

    function stopSpeaking() {
        if (ttsProc.running) {
            ttsProc.running = false;
        }
    }

    function _handleVoiceControl(action, arg) {
        const act = String(action ?? "").trim();
        const val = String(arg ?? "").trim().toLowerCase();

        if (act === "stop") {
            if (root.speaking)
                root.stopSpeaking();
            if (root.running)
                root.stop();
            root._showVoiceNotice("Stopped.");
        } else if (act === "close") {
            root.stopSpeaking();
            GlobalStates.closeSidebarLeft();
        } else if (act === "open") {
            root.openHomeSurface();
        } else if (act === "new_chat") {
            root.newChat();
            root.openHomeSurface();
            root._showVoiceNotice("Started a new chat.");
        } else if (act === "copy") {
            const latest = root._latestAssistantText();
            if (latest) {
                root.copyText(latest);
                root._showVoiceNotice("Copied last answer.");
            } else {
                root._showVoiceNotice("No answer to copy.");
            }
        } else if (act === "speak_last") {
            root.speakLastAnswer();
        } else if (act === "open_terminal") {
            root.openInTerminal();
        } else if (act === "disable_wake") {
            root.setWakeWord(false);
        } else if (act === "switch_model") {
            let chosen = null;
            if (val === "auto") {
                chosen = { id: "auto", label: "Auto (Smart Fallback)" };
            } else {
                for (let i = 0; i < root.availableModels.length; ++i) {
                    const m = root.availableModels[i];
                    if (!m)
                        continue;
                    const mid = String(m.id || "").toLowerCase();
                    const lbl = String(m.label || "").toLowerCase();
                    const prov = String(m.provider || "").toLowerCase();
                    if ((val === "ollama" && prov === "ollama") || mid.includes(val) || lbl.includes(val)) {
                        chosen = m;
                        break;
                    }
                }
            }
            if (chosen) {
                root.selectModel(chosen.id);
                root.openHomeSurface();
                root._showVoiceNotice(`Switched model to ${chosen.label}.`);
            } else {
                root._showVoiceNotice(`Model "${val}" not found.`);
            }
        }
    }

    function modelLabelFor(modelId) {
        if (!modelId || modelId === "auto")
            return "Auto";
        for (let i = 0; i < root.availableModels.length; ++i) {
            const m = root.availableModels[i];
            if (m && m.id === modelId)
                return m.label;
        }
        return modelId;
    }

    function selectModel(modelId) {
        const nextId = modelId || "auto";
        const nextLabel = root.modelLabelFor(nextId);
        root.selectedModel = nextId;
        if (!root.running) {
            root.activeModelLabel = nextLabel;
        }
        stateActionProc.buffer = "";
        stateActionProc.exec(["python3", root.scriptPath, "--set-model", nextId, "--model-label", nextLabel]);
    }

    function refreshModels() {
        if (modelsProc.running)
            return;
        root.modelsLoading = true;
        modelsProc.buffer = "";
        modelsProc.exec(["python3", root.scriptPath, "--list-models"]);
    }

    function refreshProfileStats() {
        if (profileStatsProc.running)
            return;
        profileStatsProc.buffer = "";
        profileStatsProc.exec(["python3", root.memoryScriptPath, "--stats"]);
    }

    function correctAndResend(heardText, intendedText) {
        const heard = String(heardText ?? "").trim();
        const intended = String(intendedText ?? "").trim();
        if (!intended)
            return;
        if (heard && heard.toLowerCase() !== intended.toLowerCase()) {
            learnProc.buffer = "";
            learnProc.exec(["python3", root.memoryScriptPath, "--learn-correction", heard, intended]);
            root._showVoiceNotice("Saved voice correction & re-running…");
        }
        if (root.running)
            root.stop();
        Qt.callLater(() => root.sendPrompt(intended, false));
    }

    function sendPrompt(rawText, fromVoice = false) {
        const text = String(rawText ?? "").trim();
        if (!text || root.running)
            return;

        root.stopSpeaking();
        root.unreadDone = false;
        root.lastSwitchNotice = "";
        root.statusText = "Thinking…";
        root.running = true;

        const cmd = [
            "python3",
            root.scriptPath,
            "--start-job",
            "--prompt", text,
            "--model", root.selectedModel || "auto",
            "--cwd", root.homeDir
        ];
        if (fromVoice) {
            cmd.push("--from-voice");
        }
        jobLaunchProc.buffer = "";
        jobLaunchProc.exec(cmd);
    }

    function stop() {
        root.statusText = "Stopping…";
        stateActionProc.buffer = "";
        stateActionProc.exec(["python3", root.scriptPath, "--stop-job"]);
    }

    function newChat() {
        root.stopSpeaking();
        root.unreadDone = false;
        stateActionProc.buffer = "";
        stateActionProc.exec(["python3", root.scriptPath, "--new-chat"]);
    }

    function copyText(text) {
        if (!text)
            return;
        Quickshell.clipboardText = String(text);
    }

    function openInTerminal() {
        root.stopSpeaking();
        if (root.conversationId.length > 0) {
            Quickshell.execDetached(["kitty", "-1", "-e", "agy", "--dangerously-skip-permissions", "-r", root.conversationId]);
        } else {
            Quickshell.execDetached(["kitty", "-1", "-e", "agy", "--dangerously-skip-permissions"]);
        }
        GlobalStates.closeSidebarLeft();
    }

    function _notifyIfHidden(title, body) {
        if (GlobalStates.sidebarLeftOpen)
            return;
        root.unreadDone = true;
        const preview = String(body ?? "").replace(/\s+/g, " ").trim().slice(0, 140);
        Quickshell.execDetached([
            "notify-send",
            "-a", "Quick Agent",
            "-i", "sparkles",
            title,
            preview || "Response ready."
        ]);
    }

    Process {
        id: stateReadProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { stateReadProc.buffer += line; }
        }
        onExited: exitCode => {
            if (exitCode !== 0 || !stateReadProc.buffer.trim())
                return;
            try {
                const parsed = JSON.parse(stateReadProc.buffer);
                root._applyPersistedState(parsed, !root.stateInitialized);
            } catch (e) {
                console.warn("[QuickAgent] Failed to parse state:", e);
            }
        }
    }

    Process {
        id: jobLaunchProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { jobLaunchProc.buffer += line; }
        }
        onExited: exitCode => {
            if (exitCode !== 0 || !jobLaunchProc.buffer.trim()) {
                root.running = false;
                root.statusText = "";
                return;
            }
            try {
                const parsed = JSON.parse(jobLaunchProc.buffer);
                if (parsed && parsed.state) {
                    root._applyPersistedState(parsed.state, false);
                } else {
                    root.syncState();
                }
            } catch (e) {
                root.syncState();
            }
        }
    }

    Process {
        id: stateActionProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { stateActionProc.buffer += line; }
        }
        onExited: exitCode => {
            if (exitCode !== 0 || !stateActionProc.buffer.trim()) {
                root.syncState();
                return;
            }
            try {
                const parsed = JSON.parse(stateActionProc.buffer);
                root._applyPersistedState(parsed, false);
            } catch (e) {
                root.syncState();
            }
        }
    }

    Process {
        id: voiceDaemonProc
        stdinEnabled: true
        onStarted: {
            const queued = root._pendingVoiceCmds.slice();
            root._pendingVoiceCmds = [];
            for (let i = 0; i < queued.length; ++i) {
                try {
                    voiceDaemonProc.write(JSON.stringify(queued[i]) + "\n");
                } catch (e) {
                    console.warn("[QuickAgent] Failed to flush voice command:", e);
                }
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const trimmed = String(line ?? "").trim();
                if (!trimmed)
                    return;
                let ev = null;
                try {
                    ev = JSON.parse(trimmed);
                } catch (e) {
                    return;
                }
                if (!ev || !ev.type)
                    return;

                if (ev.type === "ready") {
                    root.voiceDaemonReady = true;
                } else if (ev.type === "listening") {
                    root.stopSpeaking();
                    root.voiceListening = true;
                    root.voiceTranscribing = false;
                    root.voiceListeningSource = ev.source || "manual";
                    root.voicePartialText = "";
                    root.openHomeSurface();
                } else if (ev.type === "level") {
                    root.voiceLevel = Number(ev.rms || 0);
                } else if (ev.type === "partial") {
                    root.voicePartialText = String(ev.text || "");
                } else if (ev.type === "transcribing") {
                    root.voiceListening = false;
                    root.voiceTranscribing = true;
                    root.voiceLevel = 0;
                } else if (ev.type === "listening_stopped") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                } else if (ev.type === "control") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                    root._handleVoiceControl(ev.action, ev.arg);
                } else if (ev.type === "learned") {
                    root._showVoiceNotice(ev.message || "Voice correction learned.");
                    root.refreshProfileStats();
                } else if (ev.type === "utterance") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                    const spokenText = String(ev.text || "").trim();
                    if (spokenText.length > 0) {
                        root.openHomeSurface();
                        if (root.running)
                            root.stop();
                        Qt.callLater(() => root.sendPrompt(spokenText, true));
                    }
                    root.refreshProfileStats();
                } else if (ev.type === "voice_error") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root._showVoiceNotice(ev.message || "Voice error");
                }
            }
        }
        onExited: () => {
            root.voiceDaemonReady = false;
            root.voiceListening = false;
            root.voiceTranscribing = false;
            root.voiceLevel = 0;
            if (root.wakeWordEnabled) {
                voiceRestartTimer.restart();
            }
        }
    }

    Process {
        id: ttsProc
        property string pendingText: ""
        onStarted: {
            if (voiceDaemonProc.running) {
                root._sendVoiceCmd({ cmd: "mute_wake", muted: true });
            }
            ttsProc.write(ttsProc.pendingText);
            ttsProc.stdinEnabled = false;
        }
        onExited: () => {
            ttsProc.pendingText = "";
            if (voiceDaemonProc.running) {
                root._sendVoiceCmd({ cmd: "mute_wake", muted: false });
            }
        }
    }

    Process {
        id: profileStatsProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { profileStatsProc.buffer += line; }
        }
        onExited: exitCode => {
            if (exitCode !== 0 || !profileStatsProc.buffer.trim())
                return;
            try {
                const st = JSON.parse(profileStatsProc.buffer);
                root.learnedVoiceSamples = Number(st.speakerSamples || 0);
                root.learnedCorrections = Number(st.corrections || 0);
                root.learnedAliases = Number(st.aliases || 0);
            } catch (e) {
            }
        }
    }

    Process {
        id: learnProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { learnProc.buffer += line; }
        }
        onExited: () => {
            root.refreshProfileStats();
        }
    }

    Process {
        id: modelsProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => {
                modelsProc.buffer += line;
            }
        }
        onExited: exitCode => {
            root.modelsLoading = false;
            if (exitCode !== 0 || !modelsProc.buffer.trim())
                return;
            try {
                const parsed = JSON.parse(modelsProc.buffer);
                if (parsed && Array.isArray(parsed.models) && parsed.models.length > 0) {
                    root.availableModels = parsed.models;
                    if (!root.running)
                        root.activeModelLabel = root.modelLabelFor(root.selectedModel);
                }
            } catch (e) {
                console.warn("[QuickAgent] Failed to parse model list:", e);
            }
        }
    }
}
