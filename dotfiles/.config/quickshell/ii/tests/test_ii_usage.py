"""Unit, integration, and offscreen QML smoke tests for ii-usage."""

from __future__ import annotations

from datetime import datetime, timedelta
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time

import pytest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT_PATH = ROOT / "scripts" / "system" / "ii_usage.py"

spec = importlib.util.spec_from_file_location("ii_usage", SCRIPT_PATH)
assert spec and spec.loader
ii_usage = importlib.util.module_from_spec(spec)
sys.modules["ii_usage"] = ii_usage
spec.loader.exec_module(ii_usage)


def _env(state_dir: Path, **extra: str) -> dict[str, str]:
    env = dict(os.environ)
    env["II_USAGE_STATE_DIR"] = str(state_dir)
    env["II_USAGE_SKIP_SYSTEMCTL"] = "1"
    env.update(extra)
    return env


def test_state_dir_mode_and_spool_drain(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    state_dir = tmp_path / "usage-state"
    monkeypatch.setenv("II_USAGE_STATE_DIR", str(state_dir))
    monkeypatch.setenv("II_USAGE_SKIP_SYSTEMCTL", "1")

    conn = ii_usage.open_db(state_dir)
    conn.close()
    assert stat.S_IMODE(state_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((state_dir / "usage.db").stat().st_mode) == 0o600

    now = int(time.time())
    spool = state_dir / "keybinds.jsonl"
    spool.write_text(
        json.dumps({"ts": now, "spec": "Super+Ctrl+T"}) + "\n"
        + json.dumps({"ts": now, "spec": "Ctrl + Super + T"}) + "\n"
        + "not-json\n",
        encoding="utf-8",
    )
    stats = ii_usage.ingest_spools(state_dir)
    assert stats["keybinds"] == 2
    assert not spool.exists()

    # Ingesting again does not double count
    stats2 = ii_usage.ingest_spools(state_dir)
    assert stats2["keybinds"] == 0

    conn = ii_usage.open_db(state_dir)
    row = conn.execute(
        "SELECT action_count, keybind_count FROM daily_features WHERE feature_id = ?",
        ("keybind:SUPER + CTRL + T",),
    ).fetchone()
    conn.close()
    assert row is not None
    assert row["action_count"] == 2
    assert row["keybind_count"] == 2


def test_pause_and_reset_cli(tmp_path: Path):
    state_dir = tmp_path / "state"
    env = _env(state_dir)

    res = subprocess.run([sys.executable, str(SCRIPT_PATH), "pause", "on"], env=env, capture_output=True, text=True, check=True)
    assert json.loads(res.stdout)["paused"] is True

    payload = json.dumps({"features": [{"feature_id": "app:kitty", "category": "app", "action": 3, "dwell": 120}]})
    res = subprocess.run([sys.executable, str(SCRIPT_PATH), "ingest-json", payload], env=env, capture_output=True, text=True, check=True)
    assert json.loads(res.stdout)["features"] == 0

    spool = state_dir / "keybinds.jsonl"
    spool.write_text(json.dumps({"ts": int(time.time()), "spec": "SUPER + A"}) + "\n", encoding="utf-8")
    res = subprocess.run([sys.executable, str(SCRIPT_PATH), "ingest"], env=env, capture_output=True, text=True, check=True)
    assert json.loads(res.stdout)["discarded"] == 1
    assert not spool.exists()

    subprocess.run([sys.executable, str(SCRIPT_PATH), "pause", "off"], env=env, check=True)
    subprocess.run([sys.executable, str(SCRIPT_PATH), "ingest-json", payload], env=env, check=True)

    rep = json.loads(
        subprocess.run([sys.executable, str(SCRIPT_PATH), "report", "--days", "30", "--json"], env=env, capture_output=True, text=True, check=True).stdout
    )
    assert rep["top_apps"][0]["id"] == "app:kitty"

    # Reset requires --confirm
    bad = subprocess.run([sys.executable, str(SCRIPT_PATH), "reset"], env=env, capture_output=True, text=True)
    assert bad.returncode == 2
    subprocess.run([sys.executable, str(SCRIPT_PATH), "reset", "--confirm"], env=env, check=True)
    rep2 = json.loads(
        subprocess.run([sys.executable, str(SCRIPT_PATH), "report", "--days", "30", "--json"], env=env, capture_output=True, text=True, check=True).stdout
    )
    assert rep2["top_apps"] == []


def test_recommendations_maturity_exempt_and_brief(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    state_dir = tmp_path / "state"
    monkeypatch.setenv("II_USAGE_STATE_DIR", str(state_dir))
    monkeypatch.setenv("II_USAGE_SKIP_SYSTEMCTL", "1")

    today = datetime.now().astimezone().date()
    conn = ii_usage.open_db(state_dir)
    # 1 active day -> NOT confident yet
    d0 = today.strftime("%Y-%m-%d")
    ii_usage.upsert_feature(conn, d0, "surface:sidebarLeft", "surface", action=8, exposure=8, dwell=120)
    ii_usage.upsert_feature(conn, d0, "sidebar_left:calculator", "sidebar_left", action=7, exposure=7, dwell=60)
    ii_usage.upsert_feature(conn, d0, "app:brave-browser", "app", action=12, dwell=900)
    ii_usage.upsert_feature(conn, d0, "app:kitty", "app", action=10, dwell=600)
    ii_usage.upsert_transition(conn, d0, "app:brave-browser", "app:kitty", "focus", 10)
    ii_usage.upsert_hourly(conn, d0, 10, active_sec=1500, actions=30)
    ii_usage.upsert_notification(conn, d0, "NoisyApp", shown=12, activated=0, dismissed=4, expired=8)
    conn.commit()
    conn.close()

    rep = ii_usage.build_report(state_dir, days=30)
    assert rep["maturity"]["prune_confident"] is False
    recs = rep["recommendations"]
    assert any(r["kind"] == "shortcut" and r["feature_id"] == "surface:sidebarLeft" for r in recs)
    assert any(r["kind"] == "declutter" and r["feature_id"] == "notif:noisyapp" for r in recs)
    assert any(r["kind"] == "promote" and "pair:" in r["feature_id"] for r in recs)

    prune_recs = [r for r in recs if r["kind"] == "prune"]
    assert prune_recs and all(r["preliminary"] is True for r in prune_recs)
    # Safety & glanceable items must never appear as prune candidates
    cat_roles = {c["id"]: c["role"] for c in rep["catalog"]}
    for r in prune_recs:
        assert cat_roles.get(r["feature_id"]) not in ("safety", "glanceable")

    # Workflow graph has nodes & directed edge with probability
    assert len(rep["graph"]["nodes"]) >= 3
    assert any(e["src"] == "app:brave-browser" and e["dst"] == "app:kitty" for e in rep["graph"]["edges"])

    # Brief formatting
    brief = ii_usage.format_brief_markdown(rep)
    assert "# ii-usage Brief (Last 30 days)" in brief
    assert "NoisyApp" in brief

    # Exempt removes recommendation
    subprocess.run(
        [sys.executable, str(SCRIPT_PATH), "override", "notif:noisyapp", "exempt"],
        env=_env(state_dir),
        check=True,
    )
    rep_ex = ii_usage.build_report(state_dir, days=30)
    assert not any(r["feature_id"] == "notif:noisyapp" for r in rep_ex["recommendations"])

    # 7 active days -> prune_confident becomes True
    conn = ii_usage.open_db(state_dir)
    for offset in range(1, 7):
        d = (today - timedelta(days=offset)).strftime("%Y-%m-%d")
        ii_usage.upsert_hourly(conn, d, 11, active_sec=600, actions=10)
    conn.commit()
    conn.close()
    rep_mature = ii_usage.build_report(state_dir, days=30)
    assert rep_mature["maturity"]["prune_confident"] is True
    mature_prunes = [r for r in rep_mature["recommendations"] if r["kind"] == "prune"]
    assert mature_prunes and all(r["preliminary"] is False for r in mature_prunes)


def test_usage_insights_qml_smoke():
    """Verify UsageInsightsConfig.qml loads and switches across all 4 sub-tabs offscreen."""
    with tempfile.TemporaryDirectory(prefix="ii-usage-qml-") as tmp:
        root = Path(tmp)
        state_dir = root / "usage-state"
        env = _env(
            state_dir,
            QT_QPA_PLATFORM="offscreen",
            QML_IMPORT_PATH=str(root),
            USAGE_TEST_REPORT=str(root / "report.json"),
            XDG_CONFIG_HOME=str(root / "cfg"),
            XDG_STATE_HOME=str(root / "xdg-state"),
            XDG_CACHE_HOME=str(root / "cache"),
        )
        # Seed a little data so charts and graph render real objects
        subprocess.run(
            [
                sys.executable,
                str(SCRIPT_PATH),
                "ingest-json",
                json.dumps(
                    {
                        "features": [
                            {"feature_id": "app:brave-browser", "category": "app", "action": 5, "dwell": 300},
                            {"feature_id": "surface:sidebarLeft", "category": "surface", "action": 6, "dwell": 45},
                        ],
                        "transitions": [{"src": "app:brave-browser", "dst": "surface:sidebarLeft", "kind": "surface", "count": 4}],
                        "hourly": [{"hour": 14, "active_sec": 345, "actions": 11}],
                        "notifications": [{"app_name": "Mail", "shown": 10, "activated": 0, "dismissed": 2, "expired": 8}],
                    }
                ),
            ],
            env=env,
            check=True,
        )

        def put(rel: str, text: str) -> None:
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding="utf-8")

        put("modules/settings/UsageInsightsConfig.qml", (ROOT / "modules/settings/UsageInsightsConfig.qml").read_text(encoding="utf-8"))
        put("modules/common/SettingsCatalog.qml", (ROOT / "modules/common/SettingsCatalog.qml").read_text(encoding="utf-8"))
        put("modules/common/widgets/ContentPage.qml", (ROOT / "modules/common/widgets/ContentPage.qml").read_text(encoding="utf-8"))
        put("modules/common/widgets/ContentSection.qml", (ROOT / "modules/common/widgets/ContentSection.qml").read_text(encoding="utf-8"))
        put("modules/common/functions/FileUtils.qml", 'pragma Singleton\nimport QtQuick\nQtObject { function trimFileProtocol(s) { return String(s || "").replace(/^file:\\/\\//, "") } }')
        put("modules/common/functions/qmldir", "module qs.modules.common.functions\nsingleton FileUtils 1.0 FileUtils.qml\n")
        put("services/Translation.qml", "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s } }")
        put("services/qmldir", "module qs.services\nsingleton Translation 1.0 Translation.qml\n")
        put("modules/common/Appearance.qml", '''pragma Singleton
import QtQuick
QtObject {
    property bool reduceMotion: true
    property var colors: ({colLayer0:"#202020", colLayer1:"#2a2a2a", colLayer2:"#333333", colPrimary:"#8ab4f8", colOnPrimary:"#102030", colSecondaryContainer:"#344055", colOnSecondaryContainer:"#e0ecff", colOnLayer1:"#f0f0f0", colError:"#f28b82"})
    property var m3colors: ({m3onSurface:"#f0f0f0", m3onSurfaceVariant:"#b0b0b0", m3outline:"#666666", m3secondary:"#9aa0a6", m3tertiary:"#c58af9"})
    property var font: ({pixelSize:{large:20, larger:16, normal:14, small:13, smaller:11}})
    property var rounding: ({normal:12, small:8, full:999})
}''')
        put("modules/common/qmldir", "module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\nsingleton SettingsCatalog 1.0 SettingsCatalog.qml\n")
        put("scripts/system/ii_usage.py", SCRIPT_PATH.read_text(encoding="utf-8"))
        for name, body in {
            "StyledFlickable": "import QtQuick\nFlickable {}",
            "StyledText": "import QtQuick\nText {}",
            "MaterialSymbol": "import QtQuick\nText { property real iconSize: 18; property real fill: 0 }",
            "RippleButton": "import QtQuick\nimport QtQuick.Controls\nButton { property real buttonRadius: 8; property color colBackground: 'transparent' }",
            "RippleButtonWithIcon": "import QtQuick\nimport QtQuick.Controls\nButton { property string materialIcon: ''; property string mainText: '' }",
            "SecondaryTabBar": "import QtQuick\nimport QtQuick.Layouts\nRowLayout { property int currentIndex: 0 }",
            "SecondaryTabButton": "import QtQuick\nimport QtQuick.Controls\nButton { property string buttonIcon: ''; property string buttonText: '' }",
            "ConfigRow": "import QtQuick\nimport QtQuick.Layouts\nRowLayout { property bool uniform: false }",
            "MaterialTextField": "import QtQuick\nimport QtQuick.Controls\nTextField {}",
        }.items():
            put(f"modules/common/widgets/{name}.qml", body)
        put(
            "modules/common/widgets/qmldir",
            "module qs.modules.common.widgets\nContentPage 1.0 ContentPage.qml\nContentSection 1.0 ContentSection.qml\n"
            + "".join(
                f"{n} 1.0 {n}.qml\n"
                for n in (
                    "StyledFlickable",
                    "StyledText",
                    "MaterialSymbol",
                    "RippleButton",
                    "RippleButtonWithIcon",
                    "SecondaryTabBar",
                    "SecondaryTabButton",
                    "ConfigRow",
                    "MaterialTextField",
                )
            ),
        )
        put(
            "shell.qml",
            '''import QtQuick
import Quickshell
import Quickshell.Io
import "modules/settings"
Window {
    width: 960; height: 720; visible: true
    UsageInsightsConfig {
        id: page
        anchors.fill: parent
        pageActive: true
    }
    FileView { id: out; path: Quickshell.env("USAGE_TEST_REPORT") }
    property int step: 0
    Timer {
        interval: 250; repeat: true; running: true
        onTriggered: {
            if (step < 4) {
                page.applySubTab(step, "")
                step++
            } else {
                const st = page.diagnosticState()
                out.setText(JSON.stringify({ok: true, state: st}))
                Qt.quit()
            }
        }
    }
}''',
        )
        # Symlink real script path inside fixture? No, test checks page loads cleanly & handles tab switch without errors
        proc = subprocess.run(["timeout", "15s", "qs", "-p", str(root / "shell.qml")], env=env, capture_output=True, text=True)
        assert proc.returncode == 0, f"qs failed: {proc.stderr}\n{proc.stdout}"
        data = json.loads((root / "report.json").read_text(encoding="utf-8"))
        assert data["ok"] is True
        assert data["state"]["subTab"] == 3
        assert "TypeError" not in proc.stderr and "ReferenceError" not in proc.stderr
