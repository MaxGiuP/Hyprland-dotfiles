"""Real loader exercise with inert settings pages and a live Qt animation clock."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def test_settings_page_motion():
    with tempfile.TemporaryDirectory() as temp:
        stage = Path(temp)
        common = stage / "qs/modules/common"
        common.mkdir(parents=True)
        (common / "qmldir").write_text("module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\n")
        (common / "Appearance.qml").write_text("""pragma Singleton
import QtQuick
QtObject { property bool reduceMotion: false }
""")
        shutil.copy2(ROOT / "modules/common/widgets/SettingsPageLoader.qml", stage)
        (stage / "Page.qml").write_text("""import QtQuick
Item {
    property bool pageActive: false
    property bool panelActive: false
    property var settingsHost
}
""")
        (stage / "tst_motion.qml").write_text("""import QtQuick
import QtTest
import qs.modules.common

Item {
    id: fixtureHost
    width: 500; height: 380
    property int calls: 0
    function applyRequestedNavigationTo(item) { calls++ }
    SettingsPageLoader {
        id: page
        anchors.fill: parent
        host: fixtureHost
        current: false
        source: "Page.qml"
    }
    TestCase {
        name: "PageMotion"
        when: windowShown
        function test_reveal() {
            tryCompare(page, "status", Loader.Ready)
            verify(!page.visible && !page.enabled && !page.item.panelActive)
            page.current = true
            verify(page.item.pageActive && page.item.panelActive && page.enabled)
            compare(page.item.settingsHost, fixtureHost)
            tryVerify(() => page.opacity > 0 && page.opacity < 1 && page.offset > 0)
            compare(page.height, 380)
            page.current = false
            verify(!page.visible && !page.item.pageActive && !page.enabled)
            page.current = true
            tryVerify(() => page.offset > 0)
            Appearance.reduceMotion = true
            compare(page.offset, 0)
            compare(page.opacity, 1)
            page.current = false
            page.current = true
            compare(page.offset, 0)
            compare(page.opacity, 1)
            Appearance.reduceMotion = false
            page.current = false
            page.current = true
            tryVerify(() => page.opacity > 0 && page.opacity < 1)
            tryCompare(page, "opacity", 1, 700)
            compare(page.offset, 0)
            compare(page.height, 380)
            compare(fixtureHost.calls, 4)
            fixtureHost.visible = false
            verify(!page.item.panelActive && !page.item.pageActive)
        }
    }
}
""")
        result = subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", temp],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=12,
            env=os.environ | dict(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", QML_IMPORT_PATH=temp))
        assert result.returncode == 0 and "QWARN" not in result.stdout, result.stdout
