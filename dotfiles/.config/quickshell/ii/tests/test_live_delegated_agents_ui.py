"""Offscreen QML UI verification for Live Delegated Agents progress bar & verbose output in Left Sidebar."""
from pathlib import Path
import shutil
import subprocess
import tempfile

STAGE = Path(__file__).resolve().parents[1]


def test_voice_agent_page_and_process_bar_render_live_agent_progress_and_verbose_output():
    with tempfile.TemporaryDirectory() as temp:
        r = Path(temp)
        (r / "modules/ii/sidebarLeft").mkdir(parents=True)
        (r / "modules/common/widgets").mkdir(parents=True)
        (r / "modules/common/functions").mkdir(parents=True)
        (r / "services").mkdir(parents=True)

        shutil.copy(STAGE / "modules/ii/sidebarLeft/VoiceAgentPage.qml", r / "modules/ii/sidebarLeft/")
        shutil.copy(STAGE / "modules/ii/sidebarLeft/SidebarAgentProcessBar.qml", r / "modules/ii/sidebarLeft/")

        for w in [
            "RippleButton",
            "StyledText",
            "MaterialSymbol",
            "StyledToolTip",
            "PointingHandInteraction",
        ]:
            src = STAGE / f"modules/common/widgets/{w}.qml"
            if src.exists():
                shutil.copy(src, r / "modules/common/widgets/")
        # Minimal tooltip stub so headless test has zero popup dependencies
        (r / "modules/common/widgets/StyledToolTip.qml").write_text(
            "import QtQuick\nItem { property string text: '' }\n",
            encoding="utf-8",
        )
        (r / "modules/common/widgets/WritingField.qml").write_text(
            "import QtQuick\nQtObject { property var editor }\n",
            encoding="utf-8",
        )

        for fn in ["ColorUtils.qml", "StringUtils.qml", "FileUtils.qml"]:
            src = STAGE / f"modules/common/functions/{fn}"
            if src.exists():
                shutil.copy(src, r / "modules/common/functions/")
        (r / "modules/common/functions/qmldir").write_text(
            "module qs.modules.common.functions\n"
            "singleton ColorUtils 1.0 ColorUtils.qml\n"
            "singleton StringUtils 1.0 StringUtils.qml\n"
            "singleton FileUtils 1.0 FileUtils.qml\n",
            encoding="utf-8",
        )

        (r / "qmldir").write_text("module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n", encoding="utf-8")
        (r / "GlobalStates.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool sidebarLeftOpen: true }\n",
            encoding="utf-8",
        )

        (r / "modules/common/qmldir").write_text(
            "module qs.modules.common\n"
            "singleton Appearance 1.0 Appearance.qml\n"
            "singleton Translation 1.0 Translation.qml\n"
            "singleton Persistent 1.0 Persistent.qml\n"
            "singleton Config 1.0 Config.qml\n",
            encoding="utf-8",
        )
        (r / "modules/common/Translation.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s; } }\n",
            encoding="utf-8",
        )
        (r / "modules/common/Persistent.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool ready: true; property var states: ({ ai: {}, sidebar: {} }) }\n",
            encoding="utf-8",
        )
        (r / "modules/common/Config.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool ready: true; property var options: ({}) }\n",
            encoding="utf-8",
        )
        (r / "modules/common/Appearance.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool reduceMotion: true
    property bool disableVariableFonts: true
    property real accessibilityTextScale: 1.0
    property var colors: ({
        colPrimary: '#aabbff', colOnPrimary: '#101420', colPrimaryHover: '#bbccff', colPrimaryActive: '#ccddff',
        colPrimaryContainer: '#223355', colOnPrimaryContainer: '#ddeeff',
        colSecondaryContainer: '#2a3042', colOnSecondaryContainer: '#dce2f5', colSecondaryContainerHover: '#343b50',
        colTertiary: '#7dd3fc', colOnTertiary: '#082f49', colTertiaryContainer: '#164e63', colOnTertiaryContainer: '#cffafe',
        colError: '#ffb4ab', colOnError: '#690005', colErrorContainer: '#93000a', colOnErrorContainer: '#ffdad6',
        colLayer0: '#16171d', colOnLayer0: '#eeeeee',
        colLayer1: '#202128', colLayer1Hover: '#303138', colLayer1Active: '#404148', colOnLayer1: '#eeeeee',
        colLayer2: '#2a2c36', colLayer2Hover: '#363946', colLayer2Active: '#424656', colOnLayer2: '#e2e4f0',
        colOutlineVariant: '#555868', colSubtext: '#b6bac8'
    })
    property var m3colors: ({ darkmode: true, m3onBackground: '#eeeeee', m3onSurface: '#eeeeee', m3primary: '#aabbff', m3outline: '#999999', m3onSurfaceVariant: '#bbbbbb', m3error: '#ffb4ab' })
    property var rounding: ({ small: 8, normal: 12, full: 999 })
    property var font: ({
        family: { main: 'Sans Serif', reading: 'Sans Serif', monospace: 'Monospace', numbers: 'Sans Serif', iconMaterial: 'Sans Serif' },
        pixelSize: { smaller: 12, smallie: 13, small: 15, normal: 16, large: 18, larger: 20 },
        variableAxes: { main: {} }
    })
    property Component colorAnimation: ColorAnimation { duration: 0 }
    property var animation: ({
        scroll: { duration: 0, type: 0, bezierCurve: [] },
        elementMoveEnter: { duration: 0, type: 0 },
        elementMoveFast: { duration: 0, type: 0, bezierCurve: [], colorAnimation: colorAnimation }
    })
    property var animationCurves: ({ standardDecel: [], expressiveFastSpatial: [], expressiveFastSpatialDuration: 0 })
}
""",
            encoding="utf-8",
        )

        # Mock QuickAgent & AgentProcessMonitor with an active Live Voice session + 1 working delegated system agent
        (r / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton QuickAgent 1.0 QuickAgent.qml\n"
            "singleton AgentProcessMonitor 1.0 AgentProcessMonitor.qml\n",
            encoding="utf-8",
        )
        (r / "services/QuickAgent.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool running: false
    property bool modelsLoading: false
    property string selectedModel: "auto"
    property string activeModelId: "gemini-4-live"
    property string activeModelLabel: "Gemini 4 Live"
    property string statusText: ""
    property string lastSwitchNotice: ""
    property string conversationId: ""
    property var availableModels: [{ id: "auto", label: "Auto (Smart Router)", provider: "auto" }]
    property var messages: []
    property bool wakeWordEnabled: true
    property bool voiceReplyEnabled: true
    property string liveVoiceName: "Aoede"
    property string liveThinkingLevel: "minimal"
    property string liveSessionMode: "assistant"
    property string liveTranslateLang: "de"
    property var liveVoiceOptions: ["Aoede"]
    property var liveThinkingOptions: [{ id: "minimal", label: "Instant" }]
    property var liveTranslateLangOptions: [{ id: "de", label: "DE" }]
    property bool geminiApiConfigured: true
    property string geminiApiMaskedKey: "AIza••••1234"
    property string geminiApiKeySource: "keyring"
    property string geminiApiTier: "paid"
    property bool geminiApiProbing: false
    property bool geminiApiSaving: false
    property bool liveScreenShare: false
    property string attachedImagePath: ""
    property bool capturingScreen: false
    property bool voiceDaemonReady: true
    property bool wakeMicAvailable: true
    property string activeWakeMicSource: "bluez_input.80_99_E7_F0_7D_6F.0"
    property bool voiceListening: true
    property bool voiceTranscribing: false
    property string voiceListeningSource: "live"
    property real voiceLevel: 0.25
    property string voicePartialText: ""
    property string lastTranscribedText: "Create two agents to fix my PipeWire audio and bar layout"
    property string lastDetectedLanguage: "en"
    property string voiceStatusNotice: ""
    property bool liveVoiceActive: true
    property bool liveMicMuted: false
    property string liveEngine: "gemini-4-live"
    property bool geminiLiveConnecting: false
    property bool geminiLiveConnected: true
    property bool geminiLiveSpeaking: false
    property int liveCallSeconds: 42
    property string liveCallDurationText: "00:42"
    property string livePhase: "listening"
    property string liveAssistantPreview: ""
    property int learnedVoiceSamples: 0
    property int learnedCorrections: 0
    property int learnedAliases: 0
    property bool speaking: false
    property int activeDelegatedCount: 1
    property var delegatedAgents: [{
        jobId: "live-agent-test1",
        convId: "conv-1234",
        task: "Fix PipeWire audio scene switching",
        taskSummary: "Fix PipeWire audio scene switching",
        status: "working",
        model: "Carbon High",
        statusText: "Editing AudioScenes.qml",
        stepText: "2/4",
        progress: 0.55,
        nearlyFinished: false,
        startedAt: 1797963600,
        durationSec: 38,
        toolCount: 4,
        steps: [
            { status: "done", title: "Inspect AudioScenes.qml" },
            { status: "done", title: "Write failing unit test" },
            { status: "in_progress", title: "Patch sink switching" },
            { status: "pending", title: "Run pytest verification" }
        ],
        verboseLog: [
            "▶ Task: Fix PipeWire audio scene switching",
            "📖 Reading AudioScenes.qml",
            "✏️ Editing AudioScenes.qml",
            "⚡ Running: pytest tests/test_audio_scenes.py"
        ],
        resultSummary: "",
        spawnedByLive: true
    }]
    function modelLabelFor(m) { return "Auto"; }
    function dismissFinishedDelegatedAgents() {}
}
""",
            encoding="utf-8",
        )
        (r / "services/AgentProcessMonitor.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool drawerOpen: false
    property int effectiveWorkingAgents: 1
    property int effectiveTotalAgents: 1
    property int effectiveNearlyFinishedCount: 0
    property var processes: []
    property var agents: [{
        id: "agy:9001",
        provider: "Live System Agent",
        shortProvider: "Live Agent",
        icon: "engineering",
        pid: 9001,
        spawnedByLive: true,
        convId: "conv-1234",
        model: "Carbon High",
        state: "working",
        statusText: "Editing AudioScenes.qml",
        stageLabel: "Patch sink switching",
        stepText: "2/4",
        progress: 0.55,
        nearlyFinished: false,
        startedAt: 1797963600,
        elapsedSec: 38,
        sessionStartedAt: 1797963600,
        sessionElapsedSec: 38,
        cpuPct: 8.5,
        windowAddress: "",
        workspaceId: 0,
        taskSummary: "Fix PipeWire audio scene switching",
        toolCount: 4,
        steps: [
            { status: "done", title: "Inspect AudioScenes.qml" },
            { status: "in_progress", title: "Patch sink switching" }
        ],
        verboseLog: [
            "📖 Reading AudioScenes.qml",
            "✏️ Editing AudioScenes.qml"
        ]
    }]
    property var backgroundSystemAgents: agents
    property var leadAgent: agents[0]
    function acquire(t) {}
    function release(t) {}
    function refresh() {}
    function liveElapsedFor(s, f) { return f || 38; }
    function formatDuration(sec) { return sec + "s"; }
    function focusAgentWindow(a) { return false; }
}
""",
            encoding="utf-8",
        )

        (r / "shell.qml").write_text(
            """import QtQuick
import QtQuick.Layouts
import Quickshell
import "modules/ii/sidebarLeft"

ShellRoot {
    function find(o, name) {
        if (!o) return null;
        if (o.objectName === name) return o;
        const kids = o.children ?? [];
        for (let i = 0; i < kids.length; ++i) {
            const v = find(kids[i], name);
            if (v) return v;
        }
        if (o.contentItem) {
            const v2 = find(o.contentItem, name);
            if (v2) return v2;
        }
        return null;
    }
    function check(cond, msg) {
        if (!cond) {
            console.error("FAIL:", msg);
            Qt.exit(1);
        }
    }
    Window {
        visible: true
        width: 390
        height: 820
        ColumnLayout {
            anchors.fill: parent
            spacing: 0
            SidebarAgentProcessBar {
                id: topBar
                panelActive: true
                Layout.fillWidth: true
            }
            VoiceAgentPage {
                id: voicePage
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
    Timer {
        interval: 250
        running: true
        onTriggered: {
            const collapsedStatus = find(topBar, "collapsedLeadStatusText");
            check(!!collapsedStatus && collapsedStatus.visible, "collapsed top bar must show lead agent live activity text");
            check(String(collapsedStatus.text).indexOf("Editing AudioScenes.qml") !== -1, "collapsed top bar status text mismatch: " + (collapsedStatus ? collapsedStatus.text : ""));

            const bgCard = find(voicePage, "liveBackgroundAgentsCard");
            check(!!bgCard && bgCard.visible && bgCard.height > 40, "liveBackgroundAgentsCard must be visible during active background agent");

            const progFill = find(voicePage, "liveAgentProgressFill_0");
            const progTrack = find(voicePage, "liveAgentProgressTrack_0");
            check(!!progFill && !!progTrack && progTrack.width > 60, "progress bar track missing");
            check(progFill.width > progTrack.width * 0.45 && progFill.width < progTrack.width * 0.70, "progress bar fill should reflect 55% progress");

            const verboseBox = find(voicePage, "liveAgentVerboseConsole_0");
            check(!!verboseBox && verboseBox.visible && verboseBox.height > 24, "verbose output console must be visible by default while working");

            const toggleBtn = find(voicePage, "toggleAgentVerboseButton");
            check(!!toggleBtn && toggleBtn.visible, "verbose toggle button missing");
            toggleBtn.clicked();
            check(!verboseBox.visible, "clicking verbose toggle should collapse verbose console");
            toggleBtn.clicked();
            check(verboseBox.visible, "clicking verbose toggle again should re-open verbose console");

            console.log("LIVE_AGENTS_UI_OK");
            Qt.exit(0);
        }
    }
}
""",
            encoding="utf-8",
        )

        env = subprocess.os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QML_IMPORT_PATH"] = str(r)
        res = subprocess.run(
            ["qs", "-p", str(r / "shell.qml")],
            capture_output=True,
            text=True,
            env=env,
            timeout=10,
            check=False,
        )
        assert res.returncode == 0 and "LIVE_AGENTS_UI_OK" in (res.stdout + res.stderr), (
            f"rc={res.returncode}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )
