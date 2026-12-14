"""Render real Today, markets and calendar controls with a private local fixture."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from sidebar_left_layout import create_fixture

ROOT = Path(__file__).resolve().parents[2]


def dashboard(folder):
    create_fixture(folder)
    for component in ("SidebarMarketsCard", "DashboardWidgets", "SidebarInput"):
        source = Path(f"modules/ii/sidebarLeft/{component}.qml")
        if (ROOT / source).exists():
            shutil.copyfile(ROOT / source, folder / source)
    js = Path("scripts/desktop_expansion/sidebar_widgets.js")
    (folder / js).parent.mkdir(parents=True)
    shutil.copyfile(ROOT / js, folder / js)
    service = folder / "qs/services"
    with (service / "qmldir").open("a") as stream:
        stream.write("singleton SidebarMarkets 1.0 SidebarMarkets.qml\n")
    (service / "SidebarMarkets.qml").write_text("""pragma Singleton
import QtQuick
import qs.modules.common
QtObject {
    property bool enabled: true
    property bool busy: false
    property int consumers: 0
    property int requests: 0
    property string error: ""
    property string provider: "Yahoo Finance (public chart)"
    property double updatedAt: Date.now()/1000
    property var symbols: Config.options.desktopExpansion?.sidebarWidgets?.markets?.symbols ?? ["^FTSE","^GSPC"]
    property var quotes: [{name:"FTSE 100",symbol:"^FTSE",price:8500.12,changePercent:0.8,unit:"points",currency:"GBP",quotedAt:1724203200,series:[10,9,11,12]},
                          {name:"S&P 500",symbol:"^GSPC",price:5124.91,changePercent:-1.23,unit:"points",currency:"USD",quotedAt:1724203200,stale:true,series:[3,2,1]}]
    function acquire(token) { consumers++ }
    function release(token) { consumers-- }
    function refresh() { requests++ }
}
""")


TESTS = '''import QtQuick
import QtTest
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
Item {
    width: 420; height: 860
    TodayPage { id: page; anchors.fill: parent; panelActive: true }
    TestCase {
        name: "SidebarHome"
        when: windowShown
        function get(id) {
            const child=findChild(page,id)
            verify(!!child, "Missing " + id)
            return child
        }
        function init() {
            Config.options.desktopExpansion = {sidebarWidgets: {order:["markets","weather","news"],
                markets:{enabled:true}, weather:{enabled:false}, news:{enabled:false}}}
            wait(65)
        }
        function test_relevantWork() {
            const now = page.now.getTime(), day = 86400000
            TaskBoard.cards = [
                {title:"Stale",dueAt:now-30*day}, {title:"Captured",createdAt:now},
                {title:"Backlog",createdAt:now-10*day}, {title:"Unscheduled remote",remote:true},
                {title:"Soon",dueAt:now+day}, {title:"Far",dueAt:now+20*day},
                {title:"Done",done:true,dueAt:now}, {title:"Recently overdue",dueAt:now-day}
            ]
            compare(page.openTasks.map(t=>t.title).join(","),"Recently overdue,Soon,Captured")
            UnifiedAgenda.agendaItems=[{kind:"task",title:"Task",timestamp:now+30000},
                {kind:"event",title:"Past",timestamp:now-55000,endAt:now-10000},
                {kind:"event",title:"Appointment",timestamp:now+60000}]
            compare(page.nextEvents.map(e=>e.title).join(","),"Appointment")
        }
        function test_marketLayout() {
            const first = get("marketRow0")
            verify(first.mapToItem(page,0,0).y < get("todayCapture").mapToItem(page,0,0).y)
            verify(get("marketChange0").text.startsWith("+"))
            verify(get("marketChange1").text.includes("1.23"))
            verify(get("marketTrend0").visible)
            verify(get("marketStale1").visible)
            for (const width of [300,420,750]) {
                page.parent.width=width
                wait(65)
                const last=get("marketChange1")
                verify(last.mapToItem(page,last.width,0).x<=width)
                verify(get("todayCapture").width > 110)
                verify(get("marketPrice0").width>=get("marketPrice0").implicitWidth)
            }
            page.parent.width=420
            get("marketRefresh").clicked()
            compare(SidebarMarkets.requests,1)
            page.panelActive=false
            wait(30)
            verify(!findChild(page,"marketRow0"))
            page.panelActive=true
        }
        function test_watchlist() {
            get("marketPreferences").clicked()
            get("marketSymbols").text="AAPL, ^FTSE, aapl"
            get("marketSave").clicked()
            compare(Config.options.desktopExpansion.sidebarWidgets.markets.symbols.join(","),"AAPL,^FTSE")
            verify(!Config.options.desktopExpansion.sidebarWidgets.news.enabled)
        }
    }
}
'''


class HomePage(unittest.TestCase):
    def test_dashboard(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            dashboard(folder)
            (folder / "tst_home.qml").write_text(TESTS)
            result = subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", tmp],
                env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH=tmp,
                         QT_QUICK_CONTROLS_STYLE="Basic", QT_QUICK_BACKEND="software"),
                capture_output=True, text=True, timeout=20)
            logs = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, logs)
            self.assertNotRegex(logs, "QWARN|ReferenceError|TypeError|Binding loop")


if __name__ == "__main__":
    unittest.main()
