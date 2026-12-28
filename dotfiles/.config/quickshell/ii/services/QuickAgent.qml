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
    readonly property string geminiLiveScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_gemini_live.py`
    readonly property string geminiAuthScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_gemini_auth.py`
    readonly property string ttsScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_tts.py`
    readonly property string memoryScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/quick_agent_memory.py`
    readonly property string homeDir: Quickshell.env("HOME") || "/home/linmax"

    property bool running: false
    property bool unreadDone: false
    property bool unreadError: false
    property int runStartedEpoch: 0
    property bool modelsLoading: false
    property bool stateInitialized: false
    property string selectedModel: "auto"
    property string activeModelId: ""
    property string activeModelLabel: "Auto"
    property string statusText: ""
    property string lastSwitchNotice: ""
    property string conversationId: ""
    property var availableModels: [
        { id: "auto", label: "Auto (Smart Router)", provider: "auto" }
    ]
    property var messages: []
    property string _seenCompletedJobId: ""

    // Voice activation, control, Gemini API & TTS state
    readonly property bool wakeWordEnabled: Persistent.ready ? (Persistent.states.ai.quickAgentWakeWord ?? true) : true
    readonly property bool voiceReplyEnabled: Persistent.ready ? (Persistent.states.ai.quickAgentVoiceReply ?? true) : true
    readonly property string liveVoiceName: Persistent.ready ? (Persistent.states.ai.quickAgentLiveVoice || "Aoede") : "Aoede"
    readonly property string liveThinkingLevel: Persistent.ready ? (Persistent.states.ai.quickAgentLiveThinking || "medium") : "medium"
    readonly property string liveSessionMode: Persistent.ready ? (Persistent.states.ai.quickAgentLiveMode || "assistant") : "assistant"
    readonly property string liveTranslateLang: Persistent.ready ? (Persistent.states.ai.quickAgentTranslateLang || "de") : "de"
    readonly property var liveVoiceOptions: ["Aoede", "Puck", "Kore", "Fenrir", "Charon", "Leda", "Orus", "Zephyr"]
    readonly property var liveThinkingOptions: [
        { id: "minimal", label: "Instant" },
        { id: "low", label: "Low" },
        { id: "medium", label: "Med" },
        { id: "high", label: "High" }
    ]
    readonly property var liveTranslateLangOptions: [
        { id: "de", label: "DE" },
        { id: "it", label: "IT" },
        { id: "en", label: "EN" },
        { id: "es", label: "ES" },
        { id: "fr", label: "FR" }
    ]
    property bool geminiApiConfigured: false
    property string geminiApiMaskedKey: ""
    property string geminiApiKeySource: ""
    property string geminiApiTier: "unknown"
    property bool geminiApiProbing: false
    property bool geminiApiSaving: false
    property int _creditClaimPollRemaining: 0
    property bool liveScreenShare: false
    property bool liveInputRequested: false
    property bool _pendingLiveConfigRestart: false
    property bool _pendingLiveEnd: false
    property string _pendingWakeRemainder: ""
    property string attachedImagePath: ""
    property bool capturingScreen: false
    property bool voiceDaemonReady: false
    property bool wakeMicAvailable: true
    property string activeWakeMicSource: ""
    property bool voiceListening: false
    property bool voiceTranscribing: false
    property string voiceListeningSource: ""
    property real voiceLevel: 0
    property string voicePartialText: ""
    property string lastTranscribedText: ""
    property string lastDetectedLanguage: "auto"
    property string voiceStatusNotice: ""
    property bool liveVoiceActive: false
    property bool liveMicMuted: false
    property string liveEngine: "gemini-4-live"
    property bool geminiLiveConnecting: false
    property bool geminiLiveConnected: false
    property bool geminiLiveSpeaking: false
    property int liveCallSeconds: 0
    readonly property string liveCallDurationText: {
        const mins = Math.floor(root.liveCallSeconds / 60);
        const secs = root.liveCallSeconds % 60;
        const mm = mins < 10 ? `0${mins}` : `${mins}`;
        const ss = secs < 10 ? `0${secs}` : `${secs}`;
        return `${mm}:${ss}`;
    }
    readonly property string livePhase: {
        if (!root.liveVoiceActive)
            return "idle";
        if (root.geminiLiveConnecting)
            return "connecting";
        if (root.speaking)
            return "speaking";
        if (root.voiceTranscribing)
            return "transcribing";
        if (root.running)
            return "thinking";
        if (root.liveMicMuted)
            return "muted";
        if (root.voiceListening)
            return "listening";
        return "ready";
    }
    readonly property string liveAssistantPreview: {
        for (let i = root.messages.length - 1; i >= 0; --i) {
            const msg = root.messages[i];
            if (msg && msg.role === "assistant") {
                const txt = String(msg.text || "").trim();
                if (txt.length > 0)
                    return txt;
                if (msg.streaming)
                    return root.statusText || "Thinking…";
            }
        }
        return "";
    }
    property int learnedVoiceSamples: 0
    property int learnedCorrections: 0
    property int learnedAliases: 0
    property var delegatedAgents: []
    readonly property int activeDelegatedCount: {
        let count = 0;
        const list = root.delegatedAgents || [];
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].status === "working")
                count += 1;
        }
        return count;
    }
    property int activeLiveToolCalls: 0
    readonly property bool speaking: ttsProc.running || root.geminiLiveSpeaking
    property bool _bargeInActive: false
    property var _pendingVoiceCmds: []
    property bool _voiceDaemonStartedOnce: false

    function _upsertDelegatedAgent(job) {
        if (!job || typeof job !== "object" || !job.jobId)
            return;
        const jid = String(job.jobId);
        const existing = Array.isArray(root.delegatedAgents) ? root.delegatedAgents.slice() : [];
        let replaced = false;
        let prevStatus = "";
        for (let i = 0; i < existing.length; ++i) {
            if (existing[i] && String(existing[i].jobId) === jid) {
                prevStatus = String(existing[i].status || "");
                existing[i] = job;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            existing.unshift(job);
        }
        const working = [];
        const finished = [];
        for (let k = 0; k < existing.length; ++k) {
            const item = existing[k];
            if (!item)
                continue;
            if (item.status === "working")
                working.push(item);
            else if (finished.length < 4)
                finished.push(item);
        }
        root.delegatedAgents = working.concat(finished);
        if (!replaced || prevStatus !== String(job.status || "")) {
            if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor) {
                AgentProcessMonitor.refresh();
            }
        }
    }

    function dismissFinishedDelegatedAgents() {
        const list = Array.isArray(root.delegatedAgents) ? root.delegatedAgents : [];
        root.delegatedAgents = list.filter(j => j && j.status === "working");
    }

    Component.onCompleted: {
        syncState();
        refreshGeminiKeyStatus();
        refreshModels();
        refreshProfileStats();
        reattachLiveVoiceIfRunning();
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

    function acknowledgeUnread() {
        root.unreadDone = false;
        root.unreadError = false;
    }

    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() {
            if (GlobalStates.sidebarLeftOpen) {
                root.acknowledgeUnread();
                root.syncState();
                root.refreshGeminiKeyStatus();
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
            if ((root.wakeWordEnabled || root.liveVoiceActive) && !voiceDaemonProc.running) {
                root._startVoiceDaemon();
            }
        }
    }

    Timer {
        id: liveCallTimer
        interval: 1000
        repeat: true
        running: root.liveVoiceActive
        onTriggered: {
            root.liveCallSeconds += 1;
        }
    }

    Timer {
        id: liveTurnResumeTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (root.liveVoiceActive && root.liveEngine === "local" && !root.liveMicMuted && !root.running && !root.speaking && !root.voiceListening && !root.voiceTranscribing) {
                root._sendVoiceCmd({ cmd: "listen", source: "live" });
            }
        }
    }

    Timer {
        id: creditClaimWatchTimer
        interval: 12000
        repeat: true
        running: root._creditClaimPollRemaining > 0 && root.geminiApiTier !== "paid"
        onTriggered: {
            root._creditClaimPollRemaining = Math.max(0, root._creditClaimPollRemaining - 1);
            root.refreshGeminiKeyStatus(true);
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
        root.acknowledgeUnread();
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
        const nextRunning = Boolean(st.running);
        root.selectedModel = String(st.selectedModel || "auto");
        root.activeModelId = String(st.activeModelId || "");
        root.activeModelLabel = String(st.activeModelLabel || root.modelLabelFor(root.selectedModel));
        root.conversationId = String(st.conversationId || "");
        root.statusText = String(st.statusText || "");
        root.lastSwitchNotice = String(st.lastSwitchNotice || "");
        root.running = nextRunning;
        if (nextRunning && (!prevRunning || root.runStartedEpoch <= 0)) {
            root.runStartedEpoch = Number(st.startedAt) || Math.floor(Date.now() / 1000);
        } else if (!nextRunning) {
            root.runStartedEpoch = 0;
        }
        root.messages = Array.isArray(st.messages) ? st.messages : [];
        if (!root.lastTranscribedText && root.messages.length > 0) {
            for (let i = root.messages.length - 1; i >= 0; --i) {
                const m = root.messages[i];
                if (m && m.role === "user" && m.fromVoice && String(m.text || "").trim().length > 0) {
                    root.lastTranscribedText = String(m.text).trim();
                    break;
                }
            }
        }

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
            const fromLive = Boolean(st.lastCompletedLiveVoice) || root.liveVoiceActive;
            if (isError) {
                root._notifyIfHidden("Quick Agent error", replyText || "Agent failed.", true);
                if (root.liveVoiceActive && !root.liveMicMuted) {
                    liveTurnResumeTimer.restart();
                }
            } else {
                root._notifyIfHidden(`Quick Agent (${root.activeModelLabel})`, replyText, false);
                if ((fromLive || (root.voiceReplyEnabled && fromVoice)) && replyText.trim().length > 0) {
                    root.speakText(replyText, fromLive);
                } else if (root.liveVoiceActive && !root.liveMicMuted) {
                    liveTurnResumeTimer.restart();
                }
            }
        } else if (prevRunning && !root.running && !GlobalStates.sidebarLeftOpen) {
            root.unreadDone = true;
            root.unreadError = Boolean(st.lastCompletedError);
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

    function _sendGeminiLiveCmd(obj) {
        if (!obj || !geminiLiveProc.running)
            return false;
        try {
            geminiLiveProc.write(JSON.stringify(obj) + "\n");
            return true;
        } catch (e) {
            console.warn("[QuickAgent] Failed to send Gemini Live command:", e);
            return false;
        }
    }

    function _buildGeminiLiveCommand(replaceDaemon = false) {
        const cmd = [
            "python3", "-u", root.geminiLiveScriptPath,
            "--attach",
            "--spawn-if-missing",
            "--voice", root.liveVoiceName || "Aoede",
            "--mode", root.liveSessionMode || "assistant",
            "--thinking", root.liveThinkingLevel || "medium",
            "--target-lang", root.liveTranslateLang || "de"
        ];
        if (replaceDaemon) {
            cmd.push("--replace-daemon");
        }
        if (root.liveScreenShare && root.liveSessionMode !== "translate") {
            cmd.push("--screen-share");
        }
        return cmd;
    }

    function reattachLiveVoiceIfRunning() {
        if (geminiLiveProc.running || root.liveVoiceActive)
            return;
        geminiLiveProc.command = [
            "python3", "-u", root.geminiLiveScriptPath,
            "--attach",
            "--attach-only"
        ];
        geminiLiveProc.stdinEnabled = true;
        geminiLiveProc.running = true;
    }

    function _hotRestartGeminiLive(noticeText) {
        if (noticeText) {
            root._showVoiceNotice(noticeText);
        }
        if (!root.liveVoiceActive || root.liveEngine !== "gemini-4-live")
            return;
        root.geminiLiveSpeaking = false;
        root.geminiLiveConnected = false;
        root.geminiLiveConnecting = true;
        geminiLiveProc.command = root._buildGeminiLiveCommand(true);
        if (geminiLiveProc.running) {
            root._sendGeminiLiveCmd({ cmd: "stop" });
            geminiLiveProc.running = false;
        } else {
            geminiLiveProc.stdinEnabled = true;
            geminiLiveProc.running = true;
        }
    }

    function setLiveVoiceName(name) {
        const next = String(name || "Aoede").trim();
        if (!next || next === root.liveVoiceName)
            return;
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentLiveVoice = next;
        }
        root._hotRestartGeminiLive(`Live voice: ${next}`);
    }

    function setLiveThinkingLevel(level) {
        const next = String(level || "medium").trim().toLowerCase();
        if (!next || next === root.liveThinkingLevel)
            return;
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentLiveThinking = next;
        }
        root._hotRestartGeminiLive(`Live thinking: ${next}`);
    }

    function setLiveSessionMode(mode) {
        const next = (String(mode || "assistant").trim().toLowerCase() === "translate") ? "translate" : "assistant";
        if (next === root.liveSessionMode)
            return;
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentLiveMode = next;
        }
        if (next === "translate" && root.liveScreenShare) {
            root.liveScreenShare = false;
        }
        root._hotRestartGeminiLive(next === "translate"
            ? `Live Translate → ${root.liveTranslateLang.toUpperCase()}`
            : "Gemini 4 Live Assistant");
    }

    function setLiveTranslateLang(lang) {
        const next = String(lang || "de").trim().toLowerCase();
        if (!next || next === root.liveTranslateLang)
            return;
        if (Persistent.ready) {
            Persistent.states.ai.quickAgentTranslateLang = next;
        }
        if (root.liveSessionMode === "translate") {
            root._hotRestartGeminiLive(`Translate target: ${next.toUpperCase()}`);
        }
    }

    function setLiveScreenShare(enabled) {
        const next = Boolean(enabled) && root.liveSessionMode !== "translate";
        if (next === root.liveScreenShare)
            return;
        root.liveScreenShare = next;
        if (root.liveVoiceActive && root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            root._sendGeminiLiveCmd({ cmd: "set_screen_share", enabled: next });
        }
        root._showVoiceNotice(next ? "Live screen vision enabled." : "Live screen vision off.");
    }

    function toggleLiveScreenShare() {
        root.setLiveScreenShare(!root.liveScreenShare);
    }

    function refreshGeminiKeyStatus(probeTier = false) {
        if (geminiKeyStatusProc.running)
            return;
        if (probeTier)
            root.geminiApiProbing = true;
        geminiKeyStatusProc.buffer = "";
        const cmd = ["python3", root.geminiAuthScriptPath, "--status"];
        if (probeTier)
            cmd.push("--probe-tier");
        geminiKeyStatusProc.exec(cmd);
    }

    function openAiStudioClaimCredits() {
        Quickshell.execDetached(["xdg-open", "https://aistudio.google.com/billing"]);
        Quickshell.execDetached(["xdg-open", "https://aistudio.google.com/apikey"]);
        root._creditClaimPollRemaining = 15;
        root._showVoiceNotice("Opened AI Studio Billing & API Keys — watching for Ultra credits…");
    }

    function pasteGeminiApiKeyFromClipboard() {
        const clip = String(Quickshell.clipboardText ?? "").trim();
        const match = clip.match(/AIza[0-9A-Za-z_-]{30,}/);
        if (!match) {
            root._showVoiceNotice("Copy an AIza… API key from AI Studio first.");
            return;
        }
        root.saveGeminiApiKey(match[0]);
    }

    function saveGeminiApiKey(rawKey) {
        const cleaned = String(rawKey ?? "").trim();
        if (cleaned.length < 20 || geminiKeySaveProc.running) {
            root._showVoiceNotice("Enter a valid Gemini API key (AIza…).");
            return;
        }
        root.geminiApiSaving = true;
        geminiKeySaveProc.buffer = "";
        geminiKeySaveProc.pendingKey = cleaned;
        geminiKeySaveProc.command = ["python3", root.geminiAuthScriptPath, "--set-key-stdin"];
        geminiKeySaveProc.stdinEnabled = true;
        geminiKeySaveProc.running = true;
    }

    function captureScreenAttachment() {
        if (screenCaptureProc.running)
            return;
        root.capturingScreen = true;
        screenCaptureProc.buffer = "";
        screenCaptureProc.exec(["python3", root.scriptPath, "--capture-screen"]);
    }

    function clearScreenAttachment() {
        root.attachedImagePath = "";
    }

    function triggerVoiceCommand() {
        if (root.liveVoiceActive && root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            if (root.liveMicMuted) {
                root.setLiveMute(false);
            } else if (root.speaking) {
                root.interruptLiveVoice();
            } else {
                root._sendGeminiLiveCmd({ cmd: "flush_turn" });
            }
            return;
        }
        if (root.voiceListening) {
            root._sendVoiceCmd({ cmd: "finish" });
            return;
        }
        root.openHomeSurface();
        root.stopSpeaking();
        root.voiceStatusNotice = "";
        if (root.liveVoiceActive && root.liveMicMuted) {
            root.setLiveMute(false);
            return;
        }
        root._sendVoiceCmd({ cmd: "listen", source: root.liveVoiceActive ? "live" : "manual" });
    }

    function cancelVoiceCommand() {
        if (root.liveVoiceActive && root.liveEngine === "gemini-4-live") {
            root.interruptLiveVoice();
            return;
        }
        root._sendVoiceCmd({ cmd: "cancel" });
        root.voiceListening = false;
        root.voiceTranscribing = false;
        root.voiceLevel = 0;
        root.voicePartialText = "";
    }

    function startLiveVoice() {
        if (root.liveVoiceActive) {
            root.openHomeSurface();
            if (root.liveMicMuted) {
                root.setLiveMute(false);
            } else if (root.liveEngine === "local" && !root.voiceListening && !root.running && !root.speaking) {
                root._sendVoiceCmd({ cmd: "listen", source: "live" });
            }
            return;
        }
        root.liveVoiceActive = true;
        root.liveMicMuted = false;
        root.liveInputRequested = false;
        root.liveEngine = "gemini-4-live";
        root.geminiLiveConnecting = true;
        root.geminiLiveConnected = false;
        root.geminiLiveSpeaking = false;
        root.liveCallSeconds = 0;
        root.voicePartialText = "";
        root.voiceStatusNotice = "";
        root.openHomeSurface();
        if (ttsProc.running) {
            ttsProc.running = false;
        }
        // Release local wake-word mic capture so Gemini 4 Live WebSocket owns the audio stream cleanly.
        if (voiceDaemonProc.running) {
            root._sendVoiceCmd({ cmd: "set_live", enabled: false });
            root._sendVoiceCmd({ cmd: "mute_wake", muted: true });
        }
        geminiLiveProc.command = root._buildGeminiLiveCommand();
        geminiLiveProc.stdinEnabled = true;
        geminiLiveProc.running = true;
    }

    function stopLiveVoice(closeSidebar = true) {
        if (!root.liveVoiceActive)
            return;
        liveTurnResumeTimer.stop();
        root.liveVoiceActive = false;
        root._pendingLiveEnd = false;
        root._pendingLiveConfigRestart = false;
        root._pendingWakeRemainder = "";
        root.liveMicMuted = false;
        root.liveInputRequested = false;
        root.geminiLiveConnecting = false;
        root.geminiLiveConnected = false;
        root.geminiLiveSpeaking = false;
        root.voiceListening = false;
        root.voiceTranscribing = false;
        root.voiceLevel = 0;
        root.voicePartialText = "";
        root.running = false;
        root.statusText = "";
        if (ttsProc.running) {
            ttsProc.running = false;
        }
        if (geminiLiveProc.running) {
            root._sendGeminiLiveCmd({ cmd: "stop" });
            geminiLiveKillTimer.restart();
        } else {
            Quickshell.execDetached(["python3", root.geminiLiveScriptPath, "--stop-daemon"]);
        }
        if (voiceDaemonProc.running) {
            root._sendVoiceCmd({ cmd: "set_live", enabled: false });
            root._sendVoiceCmd({ cmd: "mute_wake", muted: false });
        }
        root.syncState();
        root._showVoiceNotice("Live voice conversation ended.");
        if (closeSidebar) {
            GlobalStates.closeSidebarLeft();
        }
    }

    function toggleLiveVoice() {
        if (root.liveVoiceActive) {
            root.stopLiveVoice();
        } else {
            root.startLiveVoice();
        }
    }

    function setLiveMute(muted) {
        if (!root.liveVoiceActive)
            return;
        const next = Boolean(muted);
        root.liveMicMuted = next;
        if (root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            root._sendGeminiLiveCmd({ cmd: "set_mute", muted: next });
            if (next) {
                root.voiceListening = false;
                root.voiceLevel = 0;
                root.voicePartialText = "";
            }
            return;
        }
        root._sendVoiceCmd({ cmd: "set_live_mute", muted: next });
        if (next) {
            liveTurnResumeTimer.stop();
            root.voiceListening = false;
            root.voiceLevel = 0;
            root.voicePartialText = "";
        } else if (!root.running && !root.speaking) {
            root._sendVoiceCmd({ cmd: "listen", source: "live" });
        }
    }

    function toggleLiveMute() {
        root.setLiveMute(!root.liveMicMuted);
    }

    function interruptLiveVoice() {
        if (root.liveVoiceActive && root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            root.geminiLiveSpeaking = false;
            if (root.liveMicMuted) {
                root.setLiveMute(false);
            }
            root._sendGeminiLiveCmd({ cmd: "interrupt" });
            return;
        }
        if (root.speaking) {
            root.stopSpeaking();
        }
        if (root.running) {
            root.stop();
        }
        if (root.liveVoiceActive) {
            if (root.liveMicMuted) {
                root.setLiveMute(false);
            } else {
                root._sendVoiceCmd({ cmd: "listen", source: "live" });
            }
        }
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

    function speakText(text, isLive = false) {
        const cleaned = String(text ?? "").trim();
        if (!cleaned)
            return;
        if (ttsProc.running) {
            ttsProc.running = false;
        }
        root._bargeInActive = false;
        ttsProc.pendingText = cleaned;
        const maxChars = (isLive || root.liveVoiceActive) ? "900" : "420";
        const langHint = root.lastDetectedLanguage || "auto";
        ttsProc.command = ["timeout", "90s", "python3", "-B", root.ttsScriptPath, "--max-chars", maxChars, "--lang", langHint];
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
        if (root.liveVoiceActive && root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            root.geminiLiveSpeaking = false;
            root._sendGeminiLiveCmd({ cmd: "interrupt" });
        }
        if (ttsProc.running) {
            ttsProc.running = false;
        }
    }

    function _handleVoiceControl(action, arg) {
        const act = String(action ?? "").trim();
        const val = String(arg ?? "").trim().toLowerCase();

        if (act === "live_on") {
            root.startLiveVoice();
            return;
        } else if (act === "live_off") {
            root.stopLiveVoice();
            return;
        } else if (act === "stop") {
            if (root.speaking)
                root.stopSpeaking();
            if (root.running)
                root.stop();
            if (root.liveVoiceActive && !root.liveMicMuted) {
                liveTurnResumeTimer.restart();
            } else {
                root._showVoiceNotice("Stopped.");
            }
            return;
        } else if (act === "close") {
            if (root.liveVoiceActive) {
                root.stopLiveVoice();
            } else {
                root.stopSpeaking();
            }
            GlobalStates.closeSidebarLeft();
            return;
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
            return;
        } else if (act === "disable_wake") {
            if (root.liveVoiceActive) {
                root.stopLiveVoice();
            } else {
                root.setWakeWord(false);
            }
            return;
        } else if (act === "switch_model") {
            let chosen = null;
            if (val === "auto") {
                chosen = { id: "auto", label: "Auto (Smart Router)" };
            } else {
                const tokens = val.split(/\s+/).filter(Boolean);
                for (let i = 0; i < root.availableModels.length; ++i) {
                    const m = root.availableModels[i];
                    if (!m || m.id === "auto")
                        continue;
                    const hay = `${String(m.id || "")} ${String(m.label || "")} ${String(m.provider || "")}`.toLowerCase();
                    if (tokens.every(tok => hay.includes(tok))) {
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
        if (root.liveVoiceActive && !root.liveMicMuted && !root.speaking && !root.running) {
            liveTurnResumeTimer.restart();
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
        Qt.callLater(() => root.sendPrompt(intended, root.liveVoiceActive, root.liveVoiceActive));
    }

    function sendPrompt(rawText, fromVoice = false, isLive = false) {
        const rawTrimmed = String(rawText ?? "").trim();
        const attachImg = String(root.attachedImagePath ?? "").trim();
        const text = rawTrimmed.length > 0
            ? rawTrimmed
            : (attachImg.length > 0 ? "Inspect this screenshot of my screen and help with what is visible." : "");
        if (!text)
            return;
        if (attachImg.length === 0 && root.liveSessionMode !== "translate" && root.liveVoiceActive && root.liveEngine === "gemini-4-live" && geminiLiveProc.running) {
            root.liveInputRequested = false;
            root._sendGeminiLiveCmd({ cmd: "send_text", text: text });
            return;
        }
        if (root.running)
            return;

        root.stopSpeaking();
        root.acknowledgeUnread();
        root.lastSwitchNotice = "";
        root.statusText = attachImg.length > 0 ? "Analyzing screen…" : "Thinking…";
        root.runStartedEpoch = Math.floor(Date.now() / 1000);
        root.running = true;
        root.attachedImagePath = "";

        const cmd = [
            "python3",
            root.scriptPath,
            "--start-job",
            "--prompt", text,
            "--model", root.selectedModel || "auto",
            "--cwd", root.homeDir
        ];
        if (attachImg.length > 0) {
            cmd.push("--image", attachImg);
        }
        if (fromVoice || isLive) {
            cmd.push("--from-voice");
        }
        if (isLive || root.liveVoiceActive) {
            cmd.push("--live-voice");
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
        root.acknowledgeUnread();
        root.runStartedEpoch = 0;
        root.lastTranscribedText = "";
        root.voicePartialText = "";
        root.attachedImagePath = "";
        if (geminiLiveProc.running) {
            root._sendGeminiLiveCmd({ cmd: "new_chat" });
        }
        stateActionProc.buffer = "";
        stateActionProc.exec(["python3", root.scriptPath, "--new-chat"]);
        if (root.liveVoiceActive && root.liveEngine === "local" && !root.liveMicMuted) {
            liveTurnResumeTimer.restart();
        }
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

    function _notifyIfHidden(title, body, isError = false) {
        if (GlobalStates.sidebarLeftOpen)
            return;
        root.unreadDone = true;
        root.unreadError = Boolean(isError);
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

    Timer {
        id: geminiLiveKillTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (!root.liveVoiceActive && geminiLiveProc.running) {
                geminiLiveProc.running = false;
            }
        }
    }

    Process {
        id: geminiLiveProc
        stdinEnabled: true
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

                if (ev.type === "daemon_snapshot") {
                    // Re-attached to a detached live voice daemon that survived a Quickshell restart!
                    root.liveVoiceActive = true;
                    root.liveEngine = "gemini-4-live";
                    root.geminiLiveConnected = Boolean(ev.connected);
                    root.geminiLiveConnecting = Boolean(ev.connecting);
                    root.liveMicMuted = Boolean(ev.muted);
                    root.geminiLiveSpeaking = Boolean(ev.speaking);
                    root.voiceListening = Boolean(ev.listening) && !root.liveMicMuted;
                    root.voiceListeningSource = "live";
                    root.liveScreenShare = Boolean(ev.screen_share);
                    root.liveCallSeconds = Math.max(root.liveCallSeconds, Number(ev.uptime_s || 0));
                    if (Array.isArray(ev.delegated_agents)) {
                        root.delegatedAgents = ev.delegated_agents;
                    }
                    if (ev.label)
                        root.activeModelLabel = String(ev.label);
                    if (voiceDaemonProc.running) {
                        root._sendVoiceCmd({ cmd: "set_live", enabled: false });
                        root._sendVoiceCmd({ cmd: "mute_wake", muted: true });
                    }
                    root.syncState();
                } else if (ev.type === "connecting") {
                    root.geminiLiveConnecting = true;
                    root.activeModelLabel = ev.label || "Gemini 4 Live";
                } else if (ev.type === "ready") {
                    root.geminiLiveConnecting = false;
                    root.geminiLiveConnected = true;
                    root.activeModelLabel = ev.label || "Gemini 4 Live";
                    if (root._pendingWakeRemainder.length > 0) {
                        const rem = root._pendingWakeRemainder;
                        root._pendingWakeRemainder = "";
                        if (root.liveSessionMode !== "translate") {
                            root._sendGeminiLiveCmd({ cmd: "send_text", text: rem });
                        }
                    }
                } else if (ev.type === "listening") {
                    root.geminiLiveConnecting = false;
                    root.geminiLiveSpeaking = false;
                    root.voiceListening = !root.liveMicMuted;
                    root.voiceListeningSource = "live";
                } else if (ev.type === "listening_stopped") {
                    root.voiceListening = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                } else if (ev.type === "speaking") {
                    root.geminiLiveSpeaking = Boolean(ev.active);
                    if (root.geminiLiveSpeaking) {
                        root.voiceListening = false;
                        root.voicePartialText = "";
                    } else {
                        root.voiceLevel = 0;
                    }
                } else if (ev.type === "interrupted") {
                    root.geminiLiveSpeaking = false;
                    root.voiceListening = !root.liveMicMuted;
                    root.voiceLevel = 0;
                } else if (ev.type === "level") {
                    root.voiceLevel = Number(ev.rms || 0);
                } else if (ev.type === "partial") {
                    root.voicePartialText = String(ev.text || "");
                } else if (ev.type === "transcript") {
                    const heard = String(ev.text || "").trim();
                    if (heard.length > 0) {
                        root.lastTranscribedText = heard;
                    }
                    const detLang = String(ev.language || "").trim().toLowerCase();
                    if (detLang) {
                        root.lastDetectedLanguage = detLang;
                    }
                } else if (ev.type === "assistant_delta" || ev.type === "state_updated") {
                    root.syncState();
                } else if (ev.type === "turn_complete") {
                    root.voicePartialText = "";
                    if (root.activeLiveToolCalls <= 0) {
                        root.running = false;
                        root.statusText = "";
                    }
                    root.syncState();
                    if (root._pendingLiveEnd) {
                        root._pendingLiveEnd = false;
                        root.stopLiveVoice();
                    } else if (root._pendingLiveConfigRestart) {
                        root._pendingLiveConfigRestart = false;
                        root._hotRestartGeminiLive("");
                    }
                } else if (ev.type === "live_config_change") {
                    if (ev.end_session) {
                        root._pendingLiveEnd = true;
                    }
                    let needRestart = false;
                    if (ev.voice && Persistent.ready && Persistent.states.ai.quickAgentLiveVoice !== String(ev.voice)) {
                        Persistent.states.ai.quickAgentLiveVoice = String(ev.voice);
                        needRestart = true;
                    }
                    if (ev.target_lang && Persistent.ready && Persistent.states.ai.quickAgentTranslateLang !== String(ev.target_lang)) {
                        Persistent.states.ai.quickAgentTranslateLang = String(ev.target_lang);
                        if (root.liveSessionMode === "translate" || ev.mode === "translate")
                            needRestart = true;
                    }
                    if (ev.mode && Persistent.ready && Persistent.states.ai.quickAgentLiveMode !== String(ev.mode)) {
                        Persistent.states.ai.quickAgentLiveMode = String(ev.mode);
                        needRestart = true;
                    }
                    if (ev.thinking && Persistent.ready && Persistent.states.ai.quickAgentLiveThinking !== String(ev.thinking)) {
                        Persistent.states.ai.quickAgentLiveThinking = String(ev.thinking);
                        needRestart = true;
                    }
                    if (ev.screen_share !== undefined) {
                        root.liveScreenShare = Boolean(ev.screen_share);
                    }
                    if (needRestart) {
                        root._pendingLiveConfigRestart = true;
                    }
                } else if (ev.type === "agent_started" || ev.type === "agent_progress") {
                    if (ev.job) {
                        root._upsertDelegatedAgent(ev.job);
                    }
                } else if (ev.type === "agent_finished") {
                    if (ev.job) {
                        root._upsertDelegatedAgent(ev.job);
                    }
                    if (!GlobalStates.sidebarLeftOpen) {
                        root.unreadDone = true;
                        if (ev.job && ev.job.status === "error")
                            root.unreadError = true;
                    }
                    root.syncState();
                } else if (ev.type === "tool_active") {
                    const rawTool = String(ev.name || "tool");
                    if (rawTool !== "delegate_pc_task") {
                        root.activeLiveToolCalls += 1;
                        root.running = true;
                        const tname = rawTool.replace(/_/g, " ");
                        root.statusText = `Running ${tname}…`;
                    }
                } else if (ev.type === "tool_done") {
                    const rawDone = String(ev.name || "tool");
                    if (rawDone !== "delegate_pc_task") {
                        root.activeLiveToolCalls = Math.max(0, root.activeLiveToolCalls - 1);
                        if (root.activeLiveToolCalls === 0) {
                            root.running = false;
                            root.statusText = "";
                        }
                    }
                    root.syncState();
                } else if (ev.type === "closed") {
                    if (root.liveVoiceActive) {
                        root.liveVoiceActive = false;
                        root.geminiLiveConnecting = false;
                        root.geminiLiveConnected = false;
                        root.geminiLiveSpeaking = false;
                        root.voiceListening = false;
                        if (voiceDaemonProc.running) {
                            root._sendVoiceCmd({ cmd: "set_live", enabled: false });
                            root._sendVoiceCmd({ cmd: "mute_wake", muted: false });
                        }
                        GlobalStates.closeSidebarLeft();
                    }
                } else if (ev.type === "live_error") {
                    if (ev.code === "no_api_key") {
                        // Graceful fallback to local Faster-Whisper + Kokoro loop if no Gemini API key is set.
                        root.liveEngine = "local";
                        root.geminiLiveConnecting = false;
                        root.geminiLiveConnected = false;
                        geminiLiveProc.running = false;
                        root._sendVoiceCmd({ cmd: "mute_wake", muted: false });
                        root._sendVoiceCmd({ cmd: "set_live", enabled: true });
                        root._sendVoiceCmd({ cmd: "set_live_mute", muted: root.liveMicMuted });
                        if (!root.liveMicMuted) {
                            root._sendVoiceCmd({ cmd: "listen", source: "live" });
                        }
                    } else {
                        root._showVoiceNotice(ev.message || "Gemini Live reconnecting…");
                    }
                }
            }
        }
        onExited: () => {
            root.geminiLiveConnecting = false;
            root.geminiLiveConnected = false;
            root.geminiLiveSpeaking = false;
            if (root.liveVoiceActive && root.liveEngine === "gemini-4-live") {
                // Auto-respawn WebSocket daemon on config hot-swap or transient disconnect
                Qt.callLater(() => {
                    if (root.liveVoiceActive && root.liveEngine === "gemini-4-live" && !geminiLiveProc.running) {
                        root.geminiLiveConnecting = true;
                        geminiLiveProc.command = root._buildGeminiLiveCommand();
                        geminiLiveProc.stdinEnabled = true;
                        geminiLiveProc.running = true;
                    }
                });
            }
        }
    }

    Process {
        id: geminiKeyStatusProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { geminiKeyStatusProc.buffer += line; }
        }
        onExited: exitCode => {
            root.geminiApiProbing = false;
            if (exitCode !== 0 || !geminiKeyStatusProc.buffer.trim())
                return;
            try {
                const st = JSON.parse(geminiKeyStatusProc.buffer);
                const prevTier = root.geminiApiTier;
                root.geminiApiConfigured = Boolean(st.configured);
                root.geminiApiMaskedKey = String(st.masked || "");
                root.geminiApiKeySource = String(st.source || "");
                root.geminiApiTier = String(st.tier || (st.configured ? "unknown" : "unconfigured"));
                if (root.geminiApiTier === "paid" && prevTier !== "paid") {
                    root._creditClaimPollRemaining = 0;
                    if (prevTier === "free") {
                        root._showVoiceNotice("Ultra Paid Gemini API active — high rate limits unlocked!");
                        root.refreshModels();
                    }
                }
            } catch (e) {
            }
        }
    }

    Process {
        id: geminiKeySaveProc
        property string buffer: ""
        property string pendingKey: ""
        onStarted: {
            if (geminiKeySaveProc.pendingKey.length > 0) {
                geminiKeySaveProc.write(geminiKeySaveProc.pendingKey);
                geminiKeySaveProc.pendingKey = "";
            }
            geminiKeySaveProc.stdinEnabled = false;
        }
        stdout: SplitParser {
            onRead: line => { geminiKeySaveProc.buffer += line; }
        }
        onExited: exitCode => {
            geminiKeySaveProc.pendingKey = "";
            root.geminiApiSaving = false;
            if (exitCode === 0 && geminiKeySaveProc.buffer.trim()) {
                try {
                    const out = JSON.parse(geminiKeySaveProc.buffer);
                    if (out.ok) {
                        root.geminiApiConfigured = true;
                        root.geminiApiMaskedKey = String(out.masked || "");
                        root.geminiApiKeySource = String(out.source || "keyring");
                        root.geminiApiTier = String(out.tier || "unknown");
                        root._showVoiceNotice(root.geminiApiTier === "paid"
                            ? "Ultra Paid Gemini API key saved to keyring!"
                            : "Gemini API key saved to keyring.");
                        root.refreshModels();
                        if (root.liveVoiceActive && root.liveEngine === "local") {
                            root.stopLiveVoice(false);
                            Qt.callLater(() => root.startLiveVoice());
                        }
                        return;
                    }
                } catch (e) {
                }
            }
            root._showVoiceNotice("Failed to save Gemini API key.");
        }
    }

    Process {
        id: screenCaptureProc
        property string buffer: ""
        stdout: SplitParser {
            onRead: line => { screenCaptureProc.buffer += line; }
        }
        onExited: exitCode => {
            root.capturingScreen = false;
            if (exitCode === 0 && screenCaptureProc.buffer.trim()) {
                try {
                    const out = JSON.parse(screenCaptureProc.buffer);
                    if (out.ok && out.path) {
                        root.attachedImagePath = String(out.path);
                        root._showVoiceNotice("Screen captured — ask anything about it.");
                        return;
                    }
                } catch (e) {
                }
            }
            root._showVoiceNotice("Screen capture failed.");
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
            if (root.liveVoiceActive && root.liveEngine === "gemini-4-live") {
                try {
                    voiceDaemonProc.write(JSON.stringify({ cmd: "set_live", enabled: false }) + "\n");
                    voiceDaemonProc.write(JSON.stringify({ cmd: "mute_wake", muted: true }) + "\n");
                } catch (e) {
                }
            } else if (root.liveVoiceActive && root.liveEngine === "local" && queued.length === 0) {
                try {
                    voiceDaemonProc.write(JSON.stringify({ cmd: "set_live", enabled: true }) + "\n");
                    voiceDaemonProc.write(JSON.stringify({ cmd: "set_live_mute", muted: root.liveMicMuted }) + "\n");
                    if (!root.liveMicMuted && !root.running && !root.speaking) {
                        voiceDaemonProc.write(JSON.stringify({ cmd: "listen", source: "live" }) + "\n");
                    }
                } catch (e) {
                }
            } else if (!root.liveVoiceActive) {
                try {
                    voiceDaemonProc.write(JSON.stringify({ cmd: "set_wake", enabled: root.wakeWordEnabled }) + "\n");
                    voiceDaemonProc.write(JSON.stringify({ cmd: "mute_wake", muted: false }) + "\n");
                } catch (e) {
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
                } else if (ev.type === "mic_status") {
                    root.wakeMicAvailable = Boolean(ev.available);
                    root.activeWakeMicSource = String(ev.source || "");
                } else if (ev.type === "wake_live") {
                    const rem = String(ev.remainder || "").trim();
                    const wakeLang = String(ev.wake_lang || "").trim().toLowerCase();
                    if (wakeLang)
                        root.lastDetectedLanguage = wakeLang;
                    root._pendingWakeRemainder = rem;
                    root.startLiveVoice();
                } else if (ev.type === "barge_in") {
                    root._bargeInActive = true;
                    root.stopSpeaking();
                    if (root.running) {
                        root.stop();
                    }
                } else if (ev.type === "listening") {
                    if (!root._bargeInActive) {
                        root.stopSpeaking();
                    }
                    root._bargeInActive = false;
                    root.voiceListening = true;
                    root.voiceTranscribing = false;
                    root.voiceListeningSource = ev.source || (root.liveVoiceActive ? "live" : "manual");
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
                } else if (ev.type === "transcript") {
                    const heard = String(ev.text || "").trim();
                    if (heard.length > 0) {
                        root.lastTranscribedText = heard;
                    }
                    const detLang = String(ev.language || "").trim().toLowerCase();
                    if (detLang) {
                        root.lastDetectedLanguage = detLang;
                    }
                } else if (ev.type === "listening_stopped") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                    const reason = String(ev.reason || "");
                    if (root.liveVoiceActive && !root.liveMicMuted && reason !== "live_ended" && reason !== "muted" && reason !== "cancelled" && !root.running && !root.speaking) {
                        liveTurnResumeTimer.restart();
                    }
                } else if (ev.type === "control") {
                    root.voiceListening = false;
                    root.voiceTranscribing = false;
                    root.voiceLevel = 0;
                    root.voicePartialText = "";
                    const ctrlTranscript = String(ev.transcript || "").trim();
                    if (ctrlTranscript.length > 0) {
                        root.lastTranscribedText = ctrlTranscript;
                    }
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
                    const uttLang = String(ev.language || "").trim().toLowerCase();
                    if (uttLang) {
                        root.lastDetectedLanguage = uttLang;
                    }
                    if (spokenText.length > 0) {
                        root.lastTranscribedText = spokenText;
                        root.openHomeSurface();
                        if (root.running)
                            root.stop();
                        const isLiveTurn = root.liveVoiceActive || String(ev.source || "") === "live";
                        Qt.callLater(() => root.sendPrompt(spokenText, true, isLiveTurn));
                    } else if (root.liveVoiceActive && !root.liveMicMuted) {
                        liveTurnResumeTimer.restart();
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
            if (root.wakeWordEnabled || root.liveVoiceActive) {
                voiceRestartTimer.restart();
            }
        }
    }

    Process {
        id: ttsProc
        property string pendingText: ""
        onStarted: {
            if (voiceDaemonProc.running) {
                root._sendVoiceCmd({ cmd: "set_tts_active", active: true });
                if (!root.liveVoiceActive) {
                    root._sendVoiceCmd({ cmd: "mute_wake", muted: true });
                }
            }
            ttsProc.write(ttsProc.pendingText);
            ttsProc.stdinEnabled = false;
        }
        onExited: () => {
            ttsProc.pendingText = "";
            if (voiceDaemonProc.running) {
                root._sendVoiceCmd({ cmd: "set_tts_active", active: false });
                if (!root.liveVoiceActive) {
                    root._sendVoiceCmd({ cmd: "mute_wake", muted: false });
                }
            }
            if (root._bargeInActive) {
                root._bargeInActive = false;
                return;
            }
            if (root.liveVoiceActive && !root.liveMicMuted && !root.running && !root.voiceListening && !root.voiceTranscribing) {
                liveTurnResumeTimer.restart();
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
