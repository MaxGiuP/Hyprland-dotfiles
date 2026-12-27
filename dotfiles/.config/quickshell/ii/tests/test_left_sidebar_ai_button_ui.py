"""Offscreen QML & telemetry tests for top-left AI bar status pill, completion tracking, and hover popup."""

from pathlib import Path
import shutil
import subprocess
import tempfile

STAGE = Path(__file__).resolve().parents[1]


def _setup_common_stage(r: Path) -> None:
    (r / "modules/ii/bar").mkdir(parents=True, exist_ok=True)
    (r / "modules/common/widgets").mkdir(parents=True, exist_ok=True)
    (r / "modules/common/functions").mkdir(parents=True, exist_ok=True)
    (r / "services").mkdir(parents=True, exist_ok=True)
    (r / "assets/icons").mkdir(parents=True, exist_ok=True)

    for w in [
        "RippleButton",
        "StyledText",
        "MaterialSymbol",
        "StyledToolTip",
        "PointingHandInteraction",
        "StyledRectangularShadow",
    ]:
        src = STAGE / f"modules/common/widgets/{w}.qml"
        if src.exists():
            shutil.copy(src, r / "modules/common/widgets/")

    # Headless-safe stubs for CustomIcon / Shadow / ToolTip
    (r / "modules/common/widgets/CustomIcon.qml").write_text(
        "import QtQuick\nItem { property string source: ''; property bool colorize: true; property color color: '#ffffff'; width: 19.5; height: 19.5 }\n",
        encoding="utf-8",
    )
    (r / "modules/common/widgets/StyledToolTip.qml").write_text(
        "import QtQuick\nItem { property string text: '' }\n",
        encoding="utf-8",
    )
    (r / "modules/common/widgets/StyledRectangularShadow.qml").write_text(
        "import QtQuick\nItem { property Item target: null }\n",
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

    (r / "qmldir").write_text(
        "module qs\n"
        "singleton GlobalStates 1.0 GlobalStates.qml\n",
        encoding="utf-8",
    )
    (r / "GlobalStates.qml").write_text(
        """pragma Singleton
import QtQuick
QtObject {
    property bool sidebarLeftOpen: false
    property string sidebarLeftScreen: ""
    property string sidebarLeftTabRequest: ""
    property int sidebarLeftNavigationSerial: 0
    function toggleSidebarLeft(screen) {
        if (sidebarLeftOpen && sidebarLeftScreen === (screen || "")) {
            sidebarLeftOpen = false;
            sidebarLeftScreen = "";
        } else {
            sidebarLeftScreen = screen || "";
            sidebarLeftOpen = true;
        }
    }
    function openSidebarLeftTab(tab, screen) {
        sidebarLeftTabRequest = tab || "";
        sidebarLeftNavigationSerial += 1;
        sidebarLeftScreen = screen || "";
        sidebarLeftOpen = true;
    }
}
""",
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
        "pragma Singleton\nimport QtQuick\nQtObject { property bool ready: true; property var states: ({ ai: {}, sidebar: { leftTab: 'today' } }) }\n",
        encoding="utf-8",
    )
    (r / "modules/common/Config.qml").write_text(
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property var options: ({
        policies: { ai: 1 },
        sidebar: { translator: { enable: false } },
        bar: {
            topLeftIcon: 'spark',
            borderless: true,
            vertical: false,
            bottom: false,
            cornerStyle: 1,
            tooltips: { clickToShow: false }
        }
    })
}
""",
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
        colPrimary: '#ccc7ac', colOnPrimary: '#33311e', colPrimaryHover: '#d8d3bc', colPrimaryActive: '#e4e0cb',
        colPrimaryContainer: '#4a4733', colOnPrimaryContainer: '#e9e3c7', colPrimaryContainerHover: '#57533d',
        colSecondary: '#cbc7b5', colSecondaryContainer: '#49473a', colOnSecondaryContainer: '#e8e2d0',
        colSecondaryContainerHover: '#565446', colSecondaryContainerActive: '#636051',
        colTertiary: '#cdc7a3', colOnTertiary: '#343117', colTertiaryContainer: '#4b472c', colOnTertiaryContainer: '#eae3bd',
        colError: '#ffb4ab', colOnError: '#690005', colErrorContainer: '#93000a', colErrorContainerHover: '#a80710', colOnErrorContainer: '#ffdad6',
        colLayer0: '#141311', colOnLayer0: '#e6e2dd', colLayer0Border: '#3a3936', colLayer0Hover: '#242320',
        colLayer1: '#1c1b19', colLayer1Hover: '#2b2a27', colLayer1Active: '#363532', colOnLayer1: '#cac6c2',
        colLayer2: '#201f1d', colLayer2Hover: '#2d2c29', colLayer2Active: '#3a3935', colOnLayer2: '#e6e2dd',
        colLayer3: '#2b2a27', colLayer3Hover: '#383733', colLayer3Active: '#45443f', colOnLayer3: '#e6e2dd',
        colSurfaceContainer: '#201f1d', colSurfaceContainerHigh: '#2b2a27', colSurfaceContainerHighest: '#363532',
        colSurfaceContainerHighestHover: '#43423e',
        colOnSurface: '#e6e2dd', colOnSurfaceVariant: '#cac6c2',
        colOutline: '#93908c', colOutlineVariant: '#484743', colSubtext: '#93908c'
    })
    property var m3colors: ({
        darkmode: true, m3onBackground: '#e6e2dd', m3onSurface: '#e6e2dd',
        m3surfaceContainer: '#201f1d', m3surfaceContainerHigh: '#2b2a27', m3surfaceContainerHighest: '#363532',
        m3primary: '#ccc7ac', m3outline: '#93908c', m3outlineVariant: '#484743',
        m3onSurfaceVariant: '#cac6c2', m3onSecondaryContainer: '#e8e2d0',
        m3error: '#ffb4ab', m3errorContainer: '#93000a', m3onErrorContainer: '#ffdad6',
        m3success: '#B5CCBA', m3onSuccess: '#213528', m3successContainer: '#374B3E', m3onSuccessContainer: '#D1E9D6'
    })
    property var rounding: ({ verysmall: 8, small: 12, normal: 17, large: 23, windowRounding: 18, full: 999 })
    property var sizes: ({ barHeight: 50, baseBarHeight: 40, verticalBarWidth: 46, baseVerticalBarWidth: 46, elevationMargin: 10, hyprlandGapsOut: 5 })
    property var font: ({
        family: { main: 'Google Sans Flex', title: 'Google Sans Flex', reading: 'Readex Pro', monospace: 'JetBrains Mono', numbers: 'Google Sans Flex', iconMaterial: 'Material Symbols Rounded' },
        pixelSize: { smallest: 10, smaller: 12, smallie: 13, small: 15, normal: 16, large: 17, larger: 19 },
        variableAxes: { main: {}, numbers: {}, title: {} }
    })
    property Component colorAnimation: ColorAnimation { duration: 0 }
    property Component numberAnimation: NumberAnimation { duration: 0 }
    property var animation: ({
        scroll: { duration: 0, type: 0, bezierCurve: [] },
        elementMoveEnter: { duration: 0, type: 0, numberAnimation: numberAnimation },
        elementMoveFast: { duration: 0, type: 0, bezierCurve: [], colorAnimation: colorAnimation, numberAnimation: numberAnimation }
    })
    property var animationCurves: ({ standardDecel: [], expressiveFastSpatial: [], expressiveFastSpatialDuration: 0 })
}
""",
        encoding="utf-8",
    )


def test_agent_process_monitor_tracks_unread_finished_agents_and_focus_clear():
    """Verify AgentProcessMonitor tracks working->idle completions without startup false positives."""
    with tempfile.TemporaryDirectory() as temp:
        r = Path(temp)
        _setup_common_stage(r)
        shutil.copy(STAGE / "services/AgentProcessMonitor.qml", r / "services/AgentProcessMonitor.qml")

        (r / "services/HyprlandData.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property string lastActiveWindowAddress: "0x1111"
    property var windowList: [
        { pid: 101, address: "0xabc1", workspace: { id: 2 } },
        { pid: 202, address: "0xdef2", workspace: { id: 3 } },
        { pid: 303, address: "0x1111", workspace: { id: 1 } }
    ]
}
""",
            encoding="utf-8",
        )
        (r / "services/QuickAgent.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool running: false
    property bool liveVoiceActive: false
    property bool unreadDone: false
    property bool unreadError: false
    property string conversationId: ""
    property string activeModelLabel: "Auto"
    property string statusText: ""
    property var delegatedAgents: []
}
""",
            encoding="utf-8",
        )
        (r / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton AgentProcessMonitor 1.0 AgentProcessMonitor.qml\n"
            "singleton HyprlandData 1.0 HyprlandData.qml\n"
            "singleton QuickAgent 1.0 QuickAgent.qml\n",
            encoding="utf-8",
        )

        (r / "shell.qml").write_text(
            """import QtQuick
import Quickshell
import qs
import qs.services

ShellRoot {
    function check(cond, msg) {
        if (!cond) {
            console.error("FAIL:", msg);
            Qt.exit(1);
            throw new Error(msg);
        }
    }
    Timer {
        interval: 60
        running: true
        onTriggered: {
            check(typeof AgentProcessMonitor.ingestSnapshot === "function", "AgentProcessMonitor.ingestSnapshot missing");

            // 1. Startup snapshot: 1 already-idle agent + 1 working agent -> 0 unread finished
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1000,
                summary: { workingAgents: 1, totalAgents: 2, nearlyFinishedAgents: 0 },
                agents: [
                    { id: "claude:99", provider: "Claude Code", shortProvider: "claude", pid: 99, ancestors: [99], state: "idle", statusText: "Idle", elapsedSec: 0 },
                    { id: "agy:101", provider: "Antigravity CLI", shortProvider: "agy", model: "Carbon High", pid: 101, ancestors: [101], state: "working", statusText: "Running pytest", taskSummary: "Fix bar indicator", startedAt: 960, elapsedSec: 40, progress: 0.8 }
                ],
                processes: []
            });
            check(AgentProcessMonitor.effectiveWorkingAgents === 1, "expected 1 working agent");
            check(AgentProcessMonitor.unreadFinishedCount === 0, "startup idle agent must not count as unread finished");

            // 2. Background agent agy:101 transitions working -> idle while user is on 0x1111
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1015,
                summary: { workingAgents: 0, totalAgents: 2, nearlyFinishedAgents: 0 },
                agents: [
                    { id: "claude:99", provider: "Claude Code", shortProvider: "claude", pid: 99, ancestors: [99], state: "idle", statusText: "Idle", elapsedSec: 0 },
                    { id: "agy:101", provider: "Antigravity CLI", shortProvider: "agy", model: "Carbon High", pid: 101, ancestors: [101], state: "idle", statusText: "Waiting for input", taskSummary: "Fix bar indicator", startedAt: 960, elapsedSec: 55, progress: 1.0 }
                ],
                processes: []
            });
            check(AgentProcessMonitor.unreadFinishedCount === 1, "background agent finishing must increment unreadFinishedCount");
            check(AgentProcessMonitor.latestFinishedAgent !== null && AgentProcessMonitor.latestFinishedAgent.shortProvider === "agy", "latestFinishedAgent should be agy");

            // 3. Focusing agy:101's window (0xabc1) auto-clears its unread completion
            HyprlandData.lastActiveWindowAddress = "0xabc1";
            check(AgentProcessMonitor.unreadFinishedCount === 0, "focusing finished agent window should clear its unread badge");

            // 4. Another background agent works and finishes; opening sidebarLeft clears it
            HyprlandData.lastActiveWindowAddress = "0x1111";
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1020,
                summary: { workingAgents: 1, totalAgents: 2 },
                agents: [
                    { id: "codex:202", provider: "Codex", shortProvider: "codex", pid: 202, ancestors: [202], state: "working", statusText: "Editing", startedAt: 1010, elapsedSec: 10, progress: 0.4 }
                ],
                processes: []
            });
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1030,
                summary: { workingAgents: 0, totalAgents: 1 },
                agents: [
                    { id: "codex:202", provider: "Codex", shortProvider: "codex", pid: 202, ancestors: [202], state: "idle", statusText: "Waiting", startedAt: 1010, elapsedSec: 20, progress: 1.0 }
                ],
                processes: []
            });
            check(AgentProcessMonitor.unreadFinishedCount === 1, "codex finishing in background should mark unreadFinishedCount=1");
            GlobalStates.sidebarLeftOpen = true;
            check(AgentProcessMonitor.unreadFinishedCount === 0, "opening left sidebar must clear unreadFinishedCount");
            GlobalStates.sidebarLeftOpen = false;

            // 5. Foreground agent finishing in currently focused window (0x1111) shows briefly then auto-expires
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1040,
                summary: { workingAgents: 1, totalAgents: 1 },
                agents: [
                    { id: "agy:303", provider: "Antigravity CLI", shortProvider: "agy", pid: 303, ancestors: [303], state: "working", statusText: "Finishing", startedAt: 1030, elapsedSec: 10, progress: 0.9 }
                ],
                processes: []
            });
            AgentProcessMonitor.ingestSnapshot({
                timestamp: 1050,
                summary: { workingAgents: 0, totalAgents: 1 },
                agents: [
                    { id: "agy:303", provider: "Antigravity CLI", shortProvider: "agy", pid: 303, ancestors: [303], state: "idle", statusText: "Waiting", startedAt: 1030, elapsedSec: 20, progress: 1.0 }
                ],
                processes: []
            });
            check(AgentProcessMonitor.unreadFinishedCount === 1, "focused agent completion should flash Done initially");
            AgentProcessMonitor.nowEpoch = 1065;
            if (typeof AgentProcessMonitor.pruneExpiredFinished === "function")
                AgentProcessMonitor.pruneExpiredFinished();
            check(AgentProcessMonitor.unreadFinishedCount === 0, "focused agent completion must auto-expire after short confirmation window");

            console.log("MONITOR_COMPLETION_OK");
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
        assert res.returncode == 0 and "MONITOR_COMPLETION_OK" in (res.stdout + res.stderr), (
            f"rc={res.returncode}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )


def test_left_sidebar_button_states_red_live_timer_working_done_and_popup():
    """Verify LeftSidebarButton renders clean idle icon, red live pill + timer, working count/progress, and emerald Done pill."""
    with tempfile.TemporaryDirectory() as temp:
        r = Path(temp)
        _setup_common_stage(r)

        shutil.copy(STAGE / "modules/ii/bar/LeftSidebarButton.qml", r / "modules/ii/bar/LeftSidebarButton.qml")
        (r / "modules/ii/bar/StyledPopup.qml").write_text(
            """import QtQuick
Item {
    property Item hoverTarget: null
    property bool alignLeftToHoverTarget: false
    property bool keepOpenOnPopupHover: false
    property real contentPadding: 10
    property real surfaceRadius: 12
    property color surfaceColor: "#2b2a27"
    property color surfaceBorderColor: "#484743"
    default property alias contentData: inner.data
    visible: false
    Item { id: inner }
}
""",
            encoding="utf-8",
        )
        popup_src = STAGE / "modules/ii/bar/AiStatusPopup.qml"
        if popup_src.exists():
            shutil.copy(popup_src, r / "modules/ii/bar/AiStatusPopup.qml")

        (r / "services/SystemInfo.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property string distroIcon: 'arch-symbolic' }\n",
            encoding="utf-8",
        )
        (r / "services/HyprlandData.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property string lastActiveWindowAddress: ''; property var windowList: [] }\n",
            encoding="utf-8",
        )
        (r / "services/QuickAgent.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool running: false
    property bool unreadDone: false
    property bool unreadError: false
    property bool voiceListening: false
    property bool voiceTranscribing: false
    property bool liveVoiceActive: false
    property bool liveMicMuted: false
    property bool speaking: false
    property string livePhase: "idle"
    property int liveCallSeconds: 0
    property string liveCallDurationText: "00:00"
    property string activeModelLabel: "Gemini 4 Live"
    property string statusText: ""
    property string liveAssistantPreview: ""
    property string lastTranscribedText: ""
    property int activeDelegatedCount: 0
    property var delegatedAgents: []
    function triggerVoiceCommand() {}
    function toggleLiveMute() { liveMicMuted = !liveMicMuted; }
    function stopLiveVoice() { liveVoiceActive = false; }
    function acknowledgeUnread() { unreadDone = false; unreadError = false; }
}
""",
            encoding="utf-8",
        )
        (r / "services/AgentProcessMonitor.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property int effectiveWorkingAgents: 0
    property int effectiveTotalAgents: 0
    property int effectiveNearlyFinishedCount: 0
    property int unreadFinishedCount: 0
    property int unreadErrorCount: 0
    property var agents: []
    property var finishedAgents: []
    property var latestFinishedAgent: null
    property var leadAgent: null
    property int nowEpoch: 2000
    function acquire(t) {}
    function release(t) {}
    function refresh() {}
    function acknowledgeFinished() {
        unreadFinishedCount = 0;
        unreadErrorCount = 0;
        finishedAgents = [];
        latestFinishedAgent = null;
    }
    function liveElapsedFor(s, f) { return f || 0; }
    function formatDuration(sec) { return sec + "s"; }
    function focusAgentWindow(a) { return false; }
}
""",
            encoding="utf-8",
        )
        (r / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton QuickAgent 1.0 QuickAgent.qml\n"
            "singleton AgentProcessMonitor 1.0 AgentProcessMonitor.qml\n"
            "singleton SystemInfo 1.0 SystemInfo.qml\n"
            "singleton HyprlandData 1.0 HyprlandData.qml\n",
            encoding="utf-8",
        )

        (r / "shell.qml").write_text(
            """import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import "modules/ii/bar"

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
        if (o.background) {
            const v3 = find(o.background, name);
            if (v3) return v3;
        }
        return null;
    }
    function check(cond, msg) {
        if (!cond) {
            console.error("FAIL:", msg);
            Qt.exit(1);
            throw new Error(msg);
        }
    }

    Window {
        visible: true
        width: 420
        height: 60
        RowLayout {
            anchors.fill: parent
            LeftSidebarButton {
                id: btn
                preferredScreen: "DP-1"
            }
            LeftSidebarButton {
                id: vertBtn
                preferredScreen: "DP-1"
                vertical: true
            }
            Item { Layout.fillWidth: true }
        }
    }

    Timer {
        interval: 120
        running: true
        onTriggered: {
            // 1. IDLE: compact icon only, no clutter
            check(btn.statusMode === "idle", "expected statusMode=idle, got: " + btn.statusMode);
            check(btn.implicitWidth <= 36, "idle button should stay compact <=36px, got: " + btn.implicitWidth);
            const label = find(btn, "aiStatusLabel");
            check(!!label && !label.visible, "status label must be hidden when idle");

            // 2. LIVE CONVERSATION: Google Material 3 tonal red (colErrorContainer) + Google Sans Flex timer (never monospace!)
            QuickAgent.liveVoiceActive = true;
            QuickAgent.livePhase = "listening";
            QuickAgent.liveCallSeconds = 84;
            QuickAgent.liveCallDurationText = "01:24";
            check(btn.statusMode === "live", "expected statusMode=live");
            const pillBg = find(btn, "aiStatusPillBg");
            check(!!pillBg && pillBg.border.width === 0, "Google Material You tonal chip must not draw retro 1px borders");
            check(btn.statusContainerColor.r > btn.statusContainerColor.g * 2.0,
                "live conversation must use Material 3 red errorContainer, got: " + btn.statusContainerColor);
            check(label.visible && String(label.text) === "01:24", "live pill must display timer 01:24, got: " + label.text);
            check(String(label.font.family) === "Google Sans Flex",
                "bar timer must use Google Sans Flex (system font), not retro monospace! got: " + label.font.family);
            check(btn.implicitWidth > 54 && btn.implicitWidth < 145, "live pill width should be sleek and non-cluttering: " + btn.implicitWidth);
            check(vertBtn.implicitWidth <= 42, "vertical bar mode must never exceed 42px width even during live call: " + vertBtn.implicitWidth);

            // Delegated background agents running alongside live call
            AgentProcessMonitor.effectiveWorkingAgents = 2;
            const subBadge = find(btn, "aiLiveAgentsBadge");
            check(!!subBadge && subBadge.visible, "live pill should show compact secondary indicator when background agents are also working");

            // 3. WORKING AGENTS (no live voice): Material 3 colPrimaryContainer tonal chip + Google Sans Flex + M3 success shift when nearly done
            QuickAgent.liveVoiceActive = false;
            AgentProcessMonitor.leadAgent = {
                id: "agy:101",
                provider: "Antigravity CLI",
                shortProvider: "agy",
                model: "Carbon High",
                state: "working",
                statusText: "Editing LeftSidebarButton.qml",
                stepText: "3/5",
                startedAt: 1932,
                elapsedSec: 68,
                progress: 0.65,
                nearlyFinished: false
            };
            AgentProcessMonitor.agents = [AgentProcessMonitor.leadAgent, { id: "codex:202", state: "working", elapsedSec: 20 }];
            check(btn.statusMode === "working", "expected statusMode=working");
            check(label.visible && String(label.text) === "2 · 1:08", "working pill should show '2 · 1:08', got: " + label.text);
            check(String(label.font.family) === "Google Sans Flex", "working pill must use Google Sans Flex, got: " + label.font.family);
            check(String(btn.statusContainerColor) === "#4a4733", "working pill must use system Material You colPrimaryContainer (#4a4733), got: " + btn.statusContainerColor);

            AgentProcessMonitor.effectiveNearlyFinishedCount = 1;
            check(String(btn.statusContainerColor).toLowerCase() === "#374b3e", "nearly finished state must shift to Material 3 m3successContainer (#374B3E), got: " + btn.statusContainerColor);

            // 4. FINISHED AGENT: Material 3 m3successContainer tonal chip when background agent finishes
            AgentProcessMonitor.effectiveWorkingAgents = 0;
            AgentProcessMonitor.effectiveNearlyFinishedCount = 0;
            AgentProcessMonitor.agents = [];
            AgentProcessMonitor.leadAgent = null;
            AgentProcessMonitor.unreadFinishedCount = 2;
            AgentProcessMonitor.finishedAgents = [
                { key: "agy:101", shortProvider: "agy", provider: "Antigravity CLI", model: "Carbon High", statusText: "Completed", durationSec: 55, failed: false },
                { key: "codex:202", shortProvider: "codex", provider: "Codex", model: "Codex", statusText: "Completed", durationSec: 20, failed: false }
            ];
            check(btn.statusMode === "done", "expected statusMode=done, got: " + btn.statusMode);
            check(String(btn.statusContainerColor).toLowerCase() === "#374b3e", "finished agent pill must use Material 3 m3successContainer (#374B3E), got: " + btn.statusContainerColor);
            check(label.visible && String(label.text) === "2 done", "expected '2 done', got: " + label.text);

            AgentProcessMonitor.unreadFinishedCount = 1;
            check(String(label.text) === "Done", "single finished agent should show 'Done', got: " + label.text);

            // Clicking while Done opens sidebarLeft directly to 'agent' tab and clears unread state
            btn.click();
            check(GlobalStates.sidebarLeftOpen === true, "clicking button must open left sidebar");
            check(GlobalStates.sidebarLeftTabRequest === "agent", "clicking non-idle AI pill should route to agent tab");
            check(AgentProcessMonitor.unreadFinishedCount === 0, "clicking Done pill must acknowledge finished agents");

            // 5. ERROR STATE: failed completion shows coral error indicator
            GlobalStates.sidebarLeftOpen = false;
            QuickAgent.unreadDone = true;
            QuickAgent.unreadError = true;
            check(btn.statusMode === "error", "expected statusMode=error, got: " + btn.statusMode);
            check(label.visible && String(label.text) === "Failed", "error state should display 'Failed', got: " + label.text);

            console.log("AI_BAR_BUTTON_UI_OK");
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
        assert res.returncode == 0 and "AI_BAR_BUTTON_UI_OK" in (res.stdout + res.stderr), (
            f"rc={res.returncode}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )


def test_ai_status_popup_renders_live_controls_and_agent_cards():
    """Verify AiStatusPopup displays live call Mute/End controls and clickable active/finished agent rows."""
    with tempfile.TemporaryDirectory() as temp:
        r = Path(temp)
        _setup_common_stage(r)

        popup_src = STAGE / "modules/ii/bar/AiStatusPopup.qml"
        assert popup_src.exists(), "modules/ii/bar/AiStatusPopup.qml does not exist yet"

        # Exact replica of StyledPopup's popupBackground sizing mechanics to catch clipping/negative-x bugs!
        (r / "modules/ii/bar/StyledPopup.qml").write_text(
            """import QtQuick
import qs.modules.common
Item {
    id: root
    property Item hoverTarget: null
    property bool alignLeftToHoverTarget: false
    property bool keepOpenOnPopupHover: false
    property real popupBackgroundMargin: 0
    property real contentPadding: 10
    property real surfaceRadius: Appearance.rounding.small
    property color surfaceColor: Appearance.m3colors.m3surfaceContainer
    property color surfaceBorderColor: Appearance.colors.colLayer0Border
    default property Item contentItem
    implicitWidth: popupBackground.implicitWidth + 20
    implicitHeight: popupBackground.implicitHeight + 20
    Rectangle {
        id: popupBackground
        objectName: "styledPopupBackground"
        readonly property real margin: root.contentPadding
        x: 10; y: 10
        width: implicitWidth
        height: implicitHeight
        implicitWidth: root.contentItem.implicitWidth + margin * 2
        implicitHeight: root.contentItem.implicitHeight + margin * 2
        color: root.surfaceColor
        radius: root.surfaceRadius
        children: [root.contentItem]
    }
}
""",
            encoding="utf-8",
        )
        shutil.copy(popup_src, r / "modules/ii/bar/AiStatusPopup.qml")

        (r / "services/QuickAgent.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property bool running: false
    property bool unreadDone: false
    property bool unreadError: false
    property bool voiceListening: true
    property bool voiceTranscribing: false
    property bool liveVoiceActive: true
    property bool liveMicMuted: false
    property bool speaking: false
    property string livePhase: "listening"
    property int liveCallSeconds: 95
    property string liveCallDurationText: "01:35"
    property string activeModelLabel: "Gemini 4 Live"
    property string statusText: ""
    property string liveAssistantPreview: "Delegating bar indicator upgrade..."
    property string lastTranscribedText: ""
    property int activeDelegatedCount: 1
    property var delegatedAgents: []
    property bool stopCalled: false
    function toggleLiveMute() { liveMicMuted = !liveMicMuted; }
    function stopLiveVoice() { stopCalled = true; liveVoiceActive = false; }
    function acknowledgeUnread() { unreadDone = false; unreadError = false; }
}
""",
            encoding="utf-8",
        )
        (r / "services/AgentProcessMonitor.qml").write_text(
            """pragma Singleton
import QtQuick
QtObject {
    property int effectiveWorkingAgents: 1
    property int effectiveTotalAgents: 2
    property int effectiveNearlyFinishedCount: 0
    property int unreadFinishedCount: 1
    property int unreadErrorCount: 0
    property string focusedAddr: ""
    property var agents: [{
        id: "agy:101",
        provider: "Antigravity CLI",
        shortProvider: "agy",
        model: "Carbon High",
        state: "working",
        statusText: "Running pytest",
        stepText: "4/5",
        startedAt: 1940,
        elapsedSec: 60,
        progress: 0.80,
        nearlyFinished: true,
        windowAddress: "0xabc1",
        workspaceId: 2,
        taskSummary: "Upgrade top-left AI bar pill"
    }]
    property var finishedAgents: [{
        key: "codex:202",
        id: "codex:202",
        provider: "Codex",
        shortProvider: "codex",
        model: "Codex",
        statusText: "Completed",
        durationSec: 25,
        failed: false,
        windowAddress: "0xdef2",
        workspaceId: 3,
        taskSummary: "Audit tests"
    }]
    property var latestFinishedAgent: finishedAgents[0]
    property var leadAgent: agents[0]
    property int nowEpoch: 2000
    function acquire(t) {}
    function release(t) {}
    function refresh() {}
    function acknowledgeFinished() { unreadFinishedCount = 0; finishedAgents = []; }
    function liveElapsedFor(s, f) { return f || 60; }
    function formatDuration(sec) { return sec + "s"; }
    function focusAgentWindow(a) { focusedAddr = String(a?.windowAddress || ""); return focusedAddr.length > 0; }
}
""",
            encoding="utf-8",
        )
        (r / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton QuickAgent 1.0 QuickAgent.qml\n"
            "singleton AgentProcessMonitor 1.0 AgentProcessMonitor.qml\n",
            encoding="utf-8",
        )

        (r / "shell.qml").write_text(
            """import QtQuick
import Quickshell
import qs
import qs.services
import "modules/ii/bar"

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
            throw new Error(msg);
        }
    }

    Window {
        visible: true
        width: 440
        height: 540
        AiStatusPopup {
            id: popup
            preferredScreen: "DP-1"
        }
    }

    Timer {
        interval: 120
        running: true
        onTriggered: {
            const bg = find(popup, "styledPopupBackground");
            const body = popup.contentItem;
            check(!!bg && !!body, "popup background and contentItem must exist");
            check(bg.color.a >= 0.99, "popup background MUST be 100% opaque, got alpha=" + bg.color.a + " color=" + bg.color);
            check(body.x >= 0 && body.y >= 0,
                "popup contentItem must NEVER have negative x/y clipping! got x=" + body.x + " y=" + body.y);
            check(body.x + body.width <= bg.width + 0.5 && body.y + body.height <= bg.height + 0.5,
                "popup contentItem (" + (body.x + body.width) + "x" + (body.y + body.height) + ") overflows popupBackground (" + bg.width + "x" + bg.height + ")!");

            const liveCard = find(popup, "popupLiveCallCard");
            check(!!liveCard && liveCard.visible, "live call card must be visible during liveVoiceActive");
            check(liveCard.radius >= 16, "Google Material 3 cards must use rounded M3 corners (>=16px), got: " + liveCard.radius);
            const timerText = find(popup, "popupLiveTimerText");
            check(!!timerText && String(timerText.font.family) === "Google Sans Flex",
                "popup timer must use Google Sans Flex, not retro monospace!");

            const muteBtn = find(popup, "popupLiveMuteButton");
            check(!!muteBtn && muteBtn.visible, "live mute button missing in popup");
            muteBtn.click();
            check(QuickAgent.liveMicMuted === true, "clicking popup mute button must toggle liveMicMuted");

            const activeRow = find(popup, "popupWorkingAgent_0");
            check(!!activeRow && activeRow.visible, "working agent row must render in popup");
            activeRow.click();
            check(AgentProcessMonitor.focusedAddr === "0xabc1", "clicking external working agent row should focus its Hyprland window");

            const finishedRow = find(popup, "popupFinishedAgent_0");
            check(!!finishedRow && finishedRow.visible, "finished agent row must render in popup");

            const endBtn = find(popup, "popupLiveEndButton");
            check(!!endBtn && endBtn.visible, "live end button missing in popup");
            endBtn.click();
            check(QuickAgent.stopCalled === true, "clicking popup end button must end live voice call");

            console.log("AI_STATUS_POPUP_OK");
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
        assert res.returncode == 0 and "AI_STATUS_POPUP_OK" in (res.stdout + res.stderr), (
            f"rc={res.returncode}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )
