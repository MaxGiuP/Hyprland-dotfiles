"""Exercise real TypingAssistant.qml and TypingPopup.qml multi-monitor routing."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run():
    with tempfile.TemporaryDirectory(prefix='typing-multimon-') as tmp:
        stage = Path(tmp)

        def put(rel, text):
            p = stage / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding='utf-8')

        def module(name, names, singletons=()):
            lines = ['module ' + name.replace('/', '.')]
            for n in names:
                prefix = 'singleton ' if n in singletons else ''
                lines.append(f'{prefix}{n} 1.0 {n}.qml')
            put(f'{name}/qmldir', '\n'.join(lines) + '\n')

        # Quickshell core stubs
        put(
            'Quickshell/Quickshell.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property var screens: [\n'
            '    {name: "DP-1", x: 0, y: 0, width: 2560, height: 1440},\n'
            '    {name: "HDMI-A-1", x: 2560, y: 0, width: 1080, height: 1920}\n'
            '  ]\n'
            '  function shellPath(p) { return p; }\n'
            '}\n',
        )
        put(
            'Quickshell/Variants.qml',
            'import QtQuick\nItem {\n'
            '  property var model: []\n'
            '  default property Component delegate\n'
            '  Repeater { model: parent.model; delegate: parent.delegate }\n'
            '}\n',
        )
        put('Quickshell/Scope.qml', 'import QtQuick\nItem {}\n')
        put('Quickshell/Singleton.qml', 'import QtQuick\nQtObject { default property list<QtObject> _children }\n')
        module('Quickshell', ['Quickshell', 'Variants', 'Scope', 'Singleton'], ['Quickshell'])

        # Quickshell.Io stubs (Process never spawns worker in offscreen test)
        put('Quickshell/Io/IpcHandler.qml', 'import QtQuick\nQtObject { property string target: "" }\n')
        put(
            'Quickshell/Io/Process.qml',
            'import QtQuick\nQtObject {\n'
            '  property bool running: false\n'
            '  property bool stdinEnabled: false\n'
            '  property var command: []\n'
            '  property var stdout: null\n'
            '  signal started()\n'
            '  signal exited(int code, int status)\n'
            '  function write(s) {}\n'
            '}\n',
        )
        put(
            'Quickshell/Io/SplitParser.qml',
            'import QtQuick\nQtObject { signal read(string data) }\n',
        )
        module('Quickshell/Io', ['IpcHandler', 'Process', 'SplitParser'])

        # Quickshell.Wayland stubs
        put(
            'Quickshell/Wayland/ToplevelManager.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property var activeToplevel: null\n'
            '  property var toplevels: ({ values: [] })\n'
            '}\n',
        )
        put(
            'Quickshell/Wayland/PanelWindow.qml',
            'import QtQuick\nItem {\n'
            '  property var screen: null\n'
            '  property var margins: ({})\n'
            '  property color color: "transparent"\n'
            '  property int exclusiveZone: 0\n'
            '  property var mask: null\n'
            '}\n',
        )
        put('Quickshell/Wayland/Region.qml', 'import QtQuick\nQtObject { property var item: null }\n')
        put('Quickshell/Wayland/WlrLayer.qml', 'pragma Singleton\nimport QtQuick\nQtObject {}\n')
        put('Quickshell/Wayland/WlrKeyboardFocus.qml', 'pragma Singleton\nimport QtQuick\nQtObject {}\n')
        module(
            'Quickshell/Wayland',
            ['ToplevelManager', 'PanelWindow', 'Region', 'WlrLayer', 'WlrKeyboardFocus'],
            ['ToplevelManager', 'WlrLayer', 'WlrKeyboardFocus'],
        )

        # Quickshell.Hyprland stub (stuck on DP-1 to reproduce the live bug)
        put(
            'Quickshell/Hyprland/Hyprland.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property var focusedMonitor: ({name: "DP-1", id: 1})\n'
            '  property var monitors: ({ values: [{name: "HDMI-A-1", id: 0}, {name: "DP-1", id: 1}] })\n'
            '  function refreshMonitors() {}\n'
            '}\n',
        )
        module('Quickshell/Hyprland', ['Hyprland'], ['Hyprland'])

        # qs.GlobalStates
        put(
            'qs/GlobalStates.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property bool oskOpen: false\n'
            '  property bool screenLocked: false\n'
            '  property bool overlayOpen: false\n'
            '  property string overlayScreen: ""\n'
            '  property bool overviewOpen: false\n'
            '  property bool sessionOpen: false\n'
            '  property bool regionSelectorOpen: false\n'
            '  property bool sidebarRightOpen: false\n'
            '  property string sidebarRightScreen: ""\n'
            '  property bool sidebarLeftOpen: false\n'
            '  property string sidebarLeftScreen: ""\n'
            '  property bool sidebarLeftDetached: false\n'
            '  property string pinnedSidebarLeftScreen: ""\n'
            '  property bool searchOpen: false\n'
            '}\n',
        )
        module('qs', ['GlobalStates'], ['GlobalStates'])

        # qs.modules.common
        put(
            'qs/modules/common/Config.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property bool ready: true\n'
            '  property var options: ({\n'
            '    peripherals: { keyboard: { typingSuggestions: true, autoCorrect: true } },\n'
            '    dock: { enable: true },\n'
            '    bar: { bottom: false }\n'
            '  })\n'
            '}\n',
        )
        put(
            'qs/modules/common/Appearance.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property bool reduceMotion: true\n'
            '  property var sizes: ({ barHeight: 40 })\n'
            '  property var font: ({\n'
            '    pixelSize: { normal: 15, small: 14 },\n'
            '    family: { main: "sans", iconMaterial: "Material Symbols Rounded" }\n'
            '  })\n'
            '  property var colors: ({\n'
            '    colLayer3Base: "#222", colLayer1: "#111", colOutlineVariant: "#444",\n'
            '    colPrimaryContainerActive: "#333", colPrimaryContainerHover: "#333", colPrimaryContainer: "#246",\n'
            '    colLayer4Active: "#444", colLayer4Hover: "#333",\n'
            '    colOnPrimaryContainer: "#fff", colOnLayer3: "#eee", colSubtext: "#aaa"\n'
            '  })\n'
            '}\n',
        )
        put(
            'qs/modules/common/widgets/StyledText.qml',
            'import QtQuick\nText {}\n',
        )
        put(
            'qs/modules/common/widgets/MaterialSymbol.qml',
            'import QtQuick\nText { property real iconSize: 20 }\n',
        )
        module('qs/modules/common/widgets', ['StyledText', 'MaterialSymbol'])
        module('qs/modules/common', ['Config', 'Appearance'], ['Config', 'Appearance'])

        # qs.services (real TypingAssistant.qml + controlled HyprlandData stub)
        put(
            'qs/services/HyprlandData.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property var monitors: [\n'
            '    { id: 0, name: "HDMI-A-1", x: 2560, y: 0, width: 1080, height: 1920, focused: false },\n'
            '    { id: 1, name: "DP-1", x: 0, y: 0, width: 2560, height: 1440, focused: true }\n'
            '  ]\n'
            '  property var windowByAddress: ({})\n'
            '  property string lastActiveWindowAddress: ""\n'
            '  property string eventFocusedMonitorName: "DP-1"\n'
            '  property var suppressedMonitors: ({})\n'
            '  readonly property string focusedMonitorName: {\n'
            '    const n = normalizeActiveWindowAddress(lastActiveWindowAddress);\n'
            '    const w = n ? windowByAddress["0x" + n] : null;\n'
            '    return monitorNameForId(w?.monitor) || eventFocusedMonitorName || "DP-1";\n'
            '  }\n'
            '  function normalizeActiveWindowAddress(v) {\n'
            '    return `${v ?? ""}`.trim().toLowerCase().replace(/^0x/, "");\n'
            '  }\n'
            '  function monitorNameForId(id) {\n'
            '    if (id == null) return "";\n'
            '    const m = monitors.find(c => c.id === id);\n'
            '    return m ? m.name : "";\n'
            '  }\n'
            '  function clientForToplevel(t) {\n'
            '    const n = normalizeActiveWindowAddress(t?.HyprlandToplevel?.address);\n'
            '    return n ? (windowByAddress["0x" + n] ?? null) : null;\n'
            '  }\n'
            '  function monitorShouldSuppressShell(name) {\n'
            '    return Boolean(suppressedMonitors[name]);\n'
            '  }\n'
            '  function monitorShowsTvModeWorkspace(name) { return false; }\n'
            '}\n',
        )
        put(
            'qs/services/GlobalFocusGrab.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  function addPersistent(w) {}\n'
            '  function removePersistent(w) {}\n'
            '}\n',
        )
        put(
            'qs/services/Translation.qml',
            'pragma Singleton\nimport QtQuick\nQtObject {\n'
            '  property var dict: ({ "Undo": "Rückgängig", "Close": "Schließen" })\n'
            '  function tr(s) { return dict[s] ?? s; }\n'
            '}\n',
        )
        put('qs/scripts/typing/scope.js', (ROOT / 'scripts/typing/scope.js').read_text(encoding='utf-8'))
        put(
            'qs/services/TypingAssistant.qml',
            (ROOT / 'services/TypingAssistant.qml').read_text(encoding='utf-8'),
        )
        module(
            'qs/services',
            ['HyprlandData', 'GlobalFocusGrab', 'Translation', 'TypingAssistant'],
            ['HyprlandData', 'GlobalFocusGrab', 'Translation', 'TypingAssistant'],
        )

        # Real TypingPopup.qml + real TypingStrip.qml
        put(
            'TypingStrip.qml',
            (ROOT / 'modules/ii/onScreenKeyboard/TypingStrip.qml').read_text(encoding='utf-8'),
        )
        popup_src = (ROOT / 'modules/ii/onScreenKeyboard/TypingPopup.qml').read_text(encoding='utf-8')
        popup_src = '\n'.join(
            line for line in popup_src.splitlines()
            if 'WlrLayershell.' not in line
            and 'exclusionMode:' not in line
            and not any(tok in line for tok in (
                'anchors.top:', 'anchors.left:', 'anchors.bottom:',
                'margins.top:', 'margins.left:', 'margins.bottom:',
            ))
        )
        put('TypingPopup.qml', popup_src)

        put(
            'tst_typing_multimon.qml',
            '''import QtQuick
import QtTest
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services

Item {
    width: 800; height: 600
    TypingPopup { id: popup }
    Item {
        id: mockEditorWindow
        property var screen: ({ name: "HDMI-A-1" })
    }
    QtObject {
        id: mockField
        property bool eligible: true
        property var editor: ({ QsWindow: { window: mockEditorWindow } })
        property rect caretRect: Qt.rect(0, 0, 0, 0)
        property real windowHeight: 1920
    }
    TestCase {
        name: "TypingMultiMonitor"
        when: windowShown

        function findPanels(item) {
            let out = [];
            for (const c of item.children || []) {
                if (c.output !== undefined && c.shown !== undefined)
                    out.push(c);
                out = out.concat(findPanels(c));
            }
            return out;
        }
        function panelFor(name) {
            return findPanels(popup).find(p => p.output === name);
        }
        function init() {
            Hyprland.focusedMonitor = { name: "DP-1", id: 1 };
            HyprlandData.eventFocusedMonitorName = "DP-1";
            HyprlandData.suppressedMonitors = {};
            TypingAssistant.field = null;
            TypingAssistant.workerWaylandCaret = null;
            TypingAssistant.workerWindowCaret = null;
            mockField.caretRect = Qt.rect(0, 0, 0, 0);
            TypingAssistant.suggestions = ["the"];
            TypingAssistant.undoAvailable = false;
            GlobalStates.sidebarRightOpen = false;
            GlobalStates.sidebarRightScreen = "";
            GlobalStates.sidebarLeftOpen = false;
            GlobalStates.sidebarLeftScreen = "";
            GlobalStates.overlayOpen = false;
            GlobalStates.overlayScreen = "";
        }

        function test_fullscreen_on_dp1_does_not_block_hdmi_typing() {
            const winDp1 = { address: "0xdp1001", monitor: 1, pid: 1001, class: "brave-browser", title: "Video - Brave", fullscreen: 2, xwayland: false };
            const winHdmi = { address: "0xhdmi02", monitor: 0, pid: 1181825, class: "io.linmax.phonelink", title: "Phone Link", fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xdp1001": winDp1, "0xhdmi02": winHdmi };
            HyprlandData.suppressedMonitors = { "DP-1": true };
            HyprlandData.lastActiveWindowAddress = "hdmi02";

            const topDp1 = { appId: "brave-browser", title: "Video - Brave", fullscreen: true, HyprlandToplevel: { address: "dp1001" }, screens: [{ name: "DP-1" }] };
            const topHdmi = { appId: "io.linmax.phonelink", title: "Phone Link", fullscreen: false, HyprlandToplevel: { address: "hdmi02" }, screens: [{ name: "HDMI-A-1" }] };
            ToplevelManager.toplevels = { values: [topDp1, topHdmi] };
            ToplevelManager.activeToplevel = topDp1; // stale!
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);

            compare(TypingAssistant.activeScreen, "HDMI-A-1");
            compare(TypingAssistant.blocked, false);
            compare(TypingAssistant.destination, "chromium-writing:1181825");
            verify(panelFor("HDMI-A-1").shown, "popup shown on HDMI-A-1");
            compare(panelFor("DP-1").shown, false, "popup hidden on DP-1");
        }

        function test_stale_active_toplevel_follows_last_active_address_to_hdmi() {
            const winDp1 = { address: "0xaa11", monitor: 1, pid: 2222, class: "brave-browser", title: "Chat - Brave", fullscreen: 0, xwayland: false };
            const winHdmi = { address: "0xbb22", monitor: 0, pid: 52368, class: "brave-browser", title: "Instagram - Messaggi - Brave", fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xaa11": winDp1, "0xbb22": winHdmi };
            HyprlandData.lastActiveWindowAddress = "bb22";

            const topDp1 = { appId: "brave-browser", title: "Chat - Brave", fullscreen: false, HyprlandToplevel: { address: "aa11" }, screens: [{ name: "DP-1" }] };
            const topHdmi = { appId: "brave-browser", title: "Instagram - Messaggi - Brave", fullscreen: false, HyprlandToplevel: { address: "bb22" }, screens: [{ name: "HDMI-A-1" }] };
            ToplevelManager.toplevels = { values: [topDp1, topHdmi] };
            ToplevelManager.activeToplevel = topDp1;
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);

            compare(TypingAssistant.activeScreen, "HDMI-A-1");
            compare(TypingAssistant.destination, "chromium-writing:52368");
            verify(panelFor("HDMI-A-1").shown);
            compare(panelFor("DP-1").shown, false);
        }

        function test_shell_writing_field_on_hdmi_ignores_fullscreen_dp1() {
            HyprlandData.suppressedMonitors = { "DP-1": true };
            TypingAssistant.field = mockField;
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);

            compare(TypingAssistant.activeScreen, "HDMI-A-1");
            compare(TypingAssistant.blocked, false);
            compare(TypingAssistant.destination, "shell:0");
            verify(panelFor("HDMI-A-1").shown);
            compare(panelFor("DP-1").shown, false);
        }

        function test_sidebar_right_on_dp1_does_not_block_hdmi() {
            const winHdmi = { address: "0xcc33", monitor: 0, pid: 52368, class: "brave-browser", title: "ChatGPT - Brave", fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xcc33": winHdmi };
            HyprlandData.lastActiveWindowAddress = "cc33";
            ToplevelManager.toplevels = { values: [] };
            ToplevelManager.activeToplevel = null;
            GlobalStates.sidebarRightOpen = true;
            GlobalStates.sidebarRightScreen = "DP-1";
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);

            compare(TypingAssistant.activeScreen, "HDMI-A-1");
            compare(TypingAssistant.blocked, false);
            compare(TypingAssistant.destination, "chromium-writing:52368");
            verify(panelFor("HDMI-A-1").shown);
        }

        function test_window_refresh_does_not_reset_typing_session() {
            const winHdmi = { address: "0xdd44", monitor: 0, pid: 1181825, class: "io.linmax.phonelink", title: "Phone Link", fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xdd44": winHdmi };
            HyprlandData.lastActiveWindowAddress = "dd44";
            ToplevelManager.toplevels = { values: [] };
            ToplevelManager.activeToplevel = null;
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);
            const initialScope = TypingAssistant.scope;
            compare(TypingAssistant.destination, "chromium-writing:1181825");
            // Simulate hyprctl clients -j creating fresh JS objects with identical target window.
            HyprlandData.windowByAddress = {
                "0xdd44": { address: "0xdd44", monitor: 0, pid: 1181825, class: "io.linmax.phonelink", title: "Phone Link", fullscreen: 0, xwayland: false },
                "0xdp99": { address: "0xdp99", monitor: 1, pid: 52368, class: "brave-browser", title: "Updated Title - Brave", fullscreen: 0, xwayland: false }
            };
            wait(30);
            compare(TypingAssistant.scope, initialScope, "scope must not increment on client object refresh");
            compare(TypingAssistant.suggestions.length, 1, "suggestions must persist across client object refresh");
        }

        function test_near_caret_2d_placement_never_overlaps_across_monitors() {
            // 1. No caret fallback: top-center aligned with active window on HDMI-A-1 (never near bottom inputs).
            const winHdmi = { address: "0xee55", monitor: 0, pid: 51987, class: "antigravity", title: "Keep Utility Buttons Visi...", at: [2566, 988], size: [1068, 926], fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xee55": winHdmi };
            HyprlandData.lastActiveWindowAddress = "ee55";
            ToplevelManager.toplevels = { values: [] };
            ToplevelManager.activeToplevel = null;
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);

            const hdmiPanel = panelFor("HDMI-A-1");
            const fallback = TypingAssistant.popupPlacement(hdmiPanel.screen, hdmiPanel.stripTargetWidth, 44, false);
            compare(fallback.nearCaret, false);
            compare(fallback.above, false);
            const expectedWinCenter = (2566 - 2560) + 1068 / 2;
            compare(hdmiPanel.pillLeft, Math.round(expectedWinCenter - hdmiPanel.stripTargetWidth / 2));
            compare(hdmiPanel.pillTop, 70, "fallback sits below top bar, never over bottom inputs");

            // 2. Top-right AT-SPI input (Lunar search bar on DP-1): window at [1200, 60], caret [1180, 40, 4, 22] -> monitor (2380, 100).
            const winDp1 = { address: "0xff66", monitor: 1, pid: 7777, class: "lunar", title: "Lunar", at: [1200, 60], size: [1300, 900], fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xff66": winDp1 };
            HyprlandData.lastActiveWindowAddress = "ff66";
            wait(30);
            TypingAssistant.workerWindowCaret = [1180, 40, 4, 22];
            TypingAssistant.suggestions = ["the"];
            wait(20);

            const dp1Panel = panelFor("DP-1");
            const dp1Strip = dp1Panel.children.find(c => c.floating === true);
            verify(dp1Panel.shown, "popup shown on DP-1");
            compare(dp1Panel.preferAbove, false, "top-right input places strip below line");
            verify(dp1Panel.pillTop >= 100 + 22 + 20, "top-right strip clears caret below");
            compare(dp1Panel.pillLeft, Math.round(2380 - Math.round(dp1Panel.stripTargetWidth * 0.28)), "aligned near top-right caret");
            compare(dp1Panel.clampedPanelLeft + dp1Strip.x, dp1Panel.pillLeft, "strip aligns inside panel");

            // Far-right edge clamp check (monitor x=2540 -> clamped to 2560 - stripTargetWidth - 12 on show).
            TypingAssistant.suggestions = [];
            TypingAssistant.workerWindowCaret = [1340, 40, 4, 22];
            wait(10);
            TypingAssistant.suggestions = ["the"];
            wait(20);
            compare(dp1Panel.pillLeft, Math.round(2560 - dp1Panel.stripTargetWidth - 12), "clamped to right edge");
            compare(dp1Panel.clampedPanelLeft + dp1Strip.x, dp1Panel.pillLeft, "strip reaches right edge via offset inside panel");
            TypingAssistant.workerWindowCaret = null;

            // 3. Mid-screen Wayland input on DP-1: distRight=1660 (x=900), distBottom=800 (bottom=640, y=616).
            TypingAssistant.workerWaylandCaret = [1660, 800, 2, 24];
            TypingAssistant.suggestions = [];
            wait(10);
            TypingAssistant.suggestions = ["the"];
            wait(20);

            compare(dp1Panel.preferAbove, false, "mid-screen input places strip below caret");
            compare(dp1Panel.pillTop, 640 + 26, "mid-screen strip sits 26px below caret");
            const startLeft = dp1Panel.pillLeft;
            compare(startLeft, Math.round(900 - Math.round(dp1Panel.stripTargetWidth * 0.28)));

            // Small horizontal movement (+25px) stays steady inside deadzone.
            TypingAssistant.workerWaylandCaret = [1635, 800, 2, 24];
            wait(20);
            compare(dp1Panel.pillLeft, startLeft, "small horizontal typing delta stays steady");

            // Larger horizontal movement (+80px) advances pillLeft.
            TypingAssistant.workerWaylandCaret = [1555, 800, 2, 24];
            wait(20);
            verify(dp1Panel.pillLeft > startLeft + 50, "large horizontal movement advances strip");
            TypingAssistant.workerWaylandCaret = null;

            // 4. Bottom Wayland input on portrait HDMI-A-1 transitioning nearCaret false -> true while already shown.
            HyprlandData.lastActiveWindowAddress = "ee55";
            wait(30);
            TypingAssistant.suggestions = ["the"];
            wait(10);
            compare(hdmiPanel.hadNearCaret, false);
            compare(hdmiPanel.pillTop, 70);
            TypingAssistant.workerWaylandCaret = [780, 48, 2, 22];
            wait(20);

            compare(hdmiPanel.hadNearCaret, true, "nearCaret transition snaps immediately");
            compare(hdmiPanel.preferAbove, true, "bottom chat input flips strip above caret");
            verify(hdmiPanel.pillTop + 44 <= 1850 - 20, "bottom strip never overlaps caret line");
            verify(Math.abs(hdmiPanel.pillLeft - (300 - Math.round(hdmiPanel.stripTargetWidth * 0.28))) <= 1, "horizontally near bottom caret");
            TypingAssistant.workerWaylandCaret = null;

            // 5. Quickshell WritingField on HDMI-A-1: mid-window (below) vs near bottom (above).
            TypingAssistant.field = mockField;
            mockField.caretRect = Qt.rect(180, 420, 2, 24);
            wait(20);
            TypingAssistant.suggestions = ["the"];
            wait(20);
            compare(hdmiPanel.preferAbove, false, "WritingField mid-window places strip below");
            verify(hdmiPanel.pillTop >= 420 + 24 + 20, "WritingField mid-window clears caret below");

            mockField.caretRect = Qt.rect(180, 1860, 2, 24);
            wait(20);
            compare(hdmiPanel.preferAbove, true, "WritingField bottom flips strip above");
            verify(hdmiPanel.pillTop + 44 <= 1860 - 20, "WritingField bottom clears caret above");
        }

        function test_undo_chip_uses_icon_never_german_ruckgangig_text() {
            const winHdmi = { address: "0xee55", monitor: 0, pid: 51987, class: "antigravity", title: "Chat", at: [2566, 988], size: [1068, 926], fullscreen: 0, xwayland: false };
            HyprlandData.windowByAddress = { "0xee55": winHdmi };
            HyprlandData.lastActiveWindowAddress = "ee55";
            wait(30);
            TypingAssistant.suggestions = [];
            TypingAssistant.undoAvailable = true;
            wait(20);

            const hdmiPanel = panelFor("HDMI-A-1");
            const strip = hdmiPanel.children.find(c => c.floating === true);
            verify(hdmiPanel.shown, "undo strip shown after auto-correct");
            const undoChip = findChild(strip, "undo");
            verify(!!undoChip, "undo chip exists");
            compare(undoChip.symbol, "undo", "undo chip stays an icon even with zero suggestions");
            compare(undoChip.primary, false, "undo chip is not styled as primary autofill");
            compare(undoChip.contentItem.text, "undo", "never renders German Rückgängig text");
            compare(hdmiPanel.stripTargetWidth, strip.implicitHeight * 2 + 14, "compact icon-only undo pill width");
        }
    }
}
''',
        )

        env = {**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QT_FORCE_STDERR_LOGGING': '1'}
        env.pop('QT_QPA_PLATFORMTHEME', None)
        env.pop('WAYLAND_DISPLAY', None)
        result = subprocess.run(
            ['/usr/lib/qt6/bin/qmltestrunner', '-input', str(stage / 'tst_typing_multimon.qml'), '-import', str(stage)],
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )
        print(result.stdout + result.stderr)
        assert result.returncode == 0, 'Multi-monitor typing runtime test failed'


if __name__ == '__main__':
    run()
