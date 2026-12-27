"""Regression tests for Qt 6.12 layer safety and notification keyboard/right-click navigation."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def test_no_geometry_dependent_layer_toggles_in_modules():
    bad = []
    for path in sorted((ROOT / "modules").rglob("*.qml")):
        text = path.read_text()
        if re.search(r"layer\.enabled\s*:.*\b(width|height|contentWidth|contentHeight)\b", text):
            bad.append(str(path.relative_to(ROOT)))
    assert not bad, f"Geometry-dependent layer.enabled risks Qt 6.12 geometryChange UAF: {bad}"


def test_ripple_button_avoids_dynamic_opacity_mask_fbo():
    text = (ROOT / "modules/common/widgets/RippleButton.qml").read_text()
    assert "OpacityMask {" not in text
    assert "layer.enabled" not in text


def test_sidebar_right_resets_all_dialogs():
    text = (ROOT / "modules/ii/sidebarRight/SidebarRightContent.qml").read_text()
    for prop in (
        "showWifiDialog",
        "showBluetoothDialog",
        "showAudioOutputDialog",
        "showAudioInputDialog",
        "showNightLightDialog",
        "showIdleLockDialog",
    ):
        assert f"root.{prop} = false;" in text, f"Missing reset for {prop}"


def _run_quickshell_expand_case(popup: bool):
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        os.symlink(ROOT / "modules", t / "modules")
        os.symlink(ROOT / "translations", t / "translations")
        (t / "services").mkdir()
        (t / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton Notifications 1.0 Notifications.qml\n"
            "singleton Translation 1.0 Translation.qml\n"
        )
        (t / "services/Translation.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s } }\n"
        )
        (t / "services/Notifications.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property bool silent: false\n"
            "  property var list: []\n"
            "  property var popupList: []\n"
            "  property var appNameList: []\n"
            "  property var popupAppNameList: []\n"
            "  property var groupsByAppName: ({})\n"
            "  property var popupGroupsByAppName: ({})\n"
            "  function canActivateNotification(id, skipCodeInsert) { return true }\n"
            "  function liveActionForNotification(id, a) { return null }\n"
            "  function defersPopupDismissalOnActivate(id, skipCodeInsert) { return false }\n"
            "  function activateNotification(id, src, skipCodeInsert, popupIds) { return false }\n"
            "  function cancelTimeout(id) {}\n"
            "  function resumeTimeout(id) {}\n"
            "  function timeoutNotification(id) {}\n"
            "  function discardNotification(id) {}\n"
            "  function copyCode(id) {}\n"
            "  function insertCode(id) { return false }\n"
            "  signal codeCopyResult(int id, bool ok)\n"
            "  signal codeInsertResult(int id, bool ok)\n"
            "}\n"
        )
        (t / "GlobalStates.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool sidebarRightOpen: true }\n"
        )
        (t / "qmldir").write_text("module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
        popup_lit = "true" if popup else "false"
        (t / "shell.qml").write_text(f"""
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

ShellRoot {{
    FloatingWindow {{
        id: win
        visible: true
        implicitWidth: 420
        implicitHeight: 700
        color: "#1e1e2e"

        function makeGroup(name, startId, count) {{
            return {{
                appName: name,
                appIcon: "kdeconnect",
                time: Date.now(),
                notifications: Array.from({{length: count}}, (_, i) => ({{
                    notificationId: startId + i,
                    popup: {popup_lit},
                    appName: name,
                    appIcon: "kdeconnect",
                    summary: "Gmail",
                    body: "Security alert line 1\\nLine 2\\nhttps://example.com",
                    image: "",
                    time: Date.now() - i * 1000,
                    urgency: "1",
                    verificationCode: "",
                    codeSender: "",
                    transferProgress: -1,
                    timeoutDurationMs: {5000 if popup else 0},
                    timeoutProgress: {0.5 if popup else 0},
                    timeoutPaused: false,
                    actions: i % 2 === 0
                        ? [{{ identifier: "1", text: "Elimina" }}]
                        : [
                            {{ identifier: "1", text: "Long Action Button One" }},
                            {{ identifier: "2", text: "Long Action Button Two" }},
                            {{ identifier: "3", text: "Long Action Button Three" }}
                        ]
                }}))
            }}
        }}

        property var groupsMap: ({{
            "KDE Connect": win.makeGroup("KDE Connect", 8982, 24),
            "System": win.makeGroup("System", 9100, 2)
        }})

        NotificationListView {{
            id: listview
            anchors.fill: parent
            anchors.margins: 10
            popup: {popup_lit}
            customAppNameList: ["KDE Connect", "System"]
            customGroupsByAppName: win.groupsMap
        }}

        Timer {{
            interval: 200
            repeat: true
            running: true
            property int step: 0
            onTriggered: {{
                step++
                const group = listview.itemAtIndex(0)
                if (step === 1 && !{popup_lit}) {{
                    if (!listview.focusNotificationAt(0)) throw Error("focusNotificationAt(0) failed")
                    if (!listview.stepNotificationFocus(0, 1)) throw Error("stepNotificationFocus(0, 1) failed")
                    if (!listview.stepNotificationFocus(1, -1)) throw Error("stepNotificationFocus(1, -1) failed")
                }}
                if (group) {{
                    group.toggleExpanded()
                }}
                if (step >= 6) {{
                    console.log("NOTIF_EXPAND_OK popup={popup_lit}")
                    Qt.quit()
                }}
            }}
        }}
    }}
}}
""")
        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QS_NO_RELOAD_POPUP"] = "1"
        res = subprocess.run(
            ["/usr/bin/quickshell", "-p", str(t / "shell.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
        )
        output = res.stdout + res.stderr
        assert res.returncode == 0, f"quickshell crashed (rc={res.returncode}):\n{output}"
        assert f"NOTIF_EXPAND_OK popup={popup_lit}" in output, output
        assert "TypeError" not in output and "ReferenceError" not in output.replace("ReferenceError: SystemInfo is not defined", ""), output


def test_notification_group_expand_collapse_sidebar_and_popup():
    _run_quickshell_expand_case(popup=False)
    _run_quickshell_expand_case(popup=True)


if __name__ == "__main__":
    test_no_geometry_dependent_layer_toggles_in_modules()
    test_ripple_button_avoids_dynamic_opacity_mask_fbo()
    test_sidebar_right_resets_all_dialogs()
    test_notification_group_expand_collapse_sidebar_and_popup()
    print("OK")
