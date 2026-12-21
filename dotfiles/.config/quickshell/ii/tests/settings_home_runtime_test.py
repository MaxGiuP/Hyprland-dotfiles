"""Exercise both dashboard sizes and German labels with inert system services."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def fixture(folder):
    def put(p, s):
        path = folder / p
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_text(s)

    def singleton(p, code):
        put(p, "pragma Singleton\nimport QtQuick\nQtObject {\n" + code + "\n}")

    put("modules/settings/HomeConfig.qml", (ROOT / "modules/settings/HomeConfig.qml").read_text())
    dates = "modules/ii/sidebarRight/calendar/agenda_dates.js"
    put(dates, (ROOT / dates).read_text())
    locale = json.loads((ROOT / "translations/de_DE.json").read_text())
    labels = {k: v for k, v in locale.items() if len(k) < 70}
    services = {
        "Translation": "property var locale:Qt.locale('de_DE'); property var labels: (" + json.dumps(labels) + "); function tr(s){return labels[s] || s}",
        "Audio": '''property string currentSinkDisplayName:"Kopfhörer mit einem sehr langen Gerätenamen"
            property bool muted:false; property bool micMuted:false
            function toggleMicMute(){micMuted=!micMuted}''',
        "Network": '''property bool wifi:true; property bool wifiEnabled:true
            property bool ethernet:false; property string wifiStatus:"connected"
            property string networkName:"Home Wi-Fi"''',
        "BluetoothStatus": '''property bool enabled:true; property bool connected:true
            property var firstActiveDevice:({name:"Kopfhörer"})''',
        "SystemHealth": 'property bool healthy:true; property bool refreshing:false; property double lastRefresh:1',
        "Notifications": "property bool silent:false",
        "Idle": "property bool inhibit:false; function toggleInhibit(){inhibit=!inhibit}",
        "DateTime": 'property string longDate:"Montag, 14. Dezember 2026"; property string time:"12:23"',
        "DesktopModes": '''property string currentMode:"balanced"
            property var modes:[{id:"balanced",name:"Ausgeglichen",icon:"tune",detail:"Originaleinstellungen wiederherstellen"},
                {id:"focus",name:"Fokus",icon:"center_focus_strong",detail:"Benachrichtigungen stummschalten"}]
            function apply(mode){currentMode=mode}''',
        "Todo": '''property string lastTask; function addTask(text){ lastTask=text }''',
        "UnifiedAgenda": '''
            property bool loading:false; property string mailError
            property int upcomingDays:7; property int unreadCount:4; property int openLocalTaskCount:1; property int openRemoteTaskCount:0
            property var upcomingEvents:[{kind:"event",externalId:"1",title:"Calendar",account:"Home",timestamp:Date.now()+3600000}]
            property var agendaItems:upcomingEvents.concat([{kind:"task",title:"One task",timestamp:0}])
            property var recentMail:[{id:"1",accountId:"test",author:"James",title:"An unread email",account:"Home",timestamp:Date.now()}]
            property string last
            function addEventAsTask(item){last=item.title}
            function addMailAsTask(item){last=item.title}
            function hasTaskForExternalId(id){return false}
            function openCalendar(){last="calendar"}
            function openMail(){last="mail"}
            function openCompose(){last="compose"}
            function refresh(){last="refresh"}
        ''',
    }
    for key, code in services.items():
        singleton(f"qs/services/{key}.qml", code)
    put("qs/services/qmldir","module qs.services\n"+"".join(f"singleton {key} 1.0 {key}.qml\n" for key in services))
    common = "qs/modules/common/"
    put(common+"SettingsCatalog.qml",(ROOT/"modules/common/SettingsCatalog.qml").read_text())
    singleton(common+"Appearance.qml",'''property bool reduceMotion:true
        property var colors:({colLayer0:"#edf2f6",colLayer1:"#e6edf4",colLayer2:"#dee6ed",colLayer1Hover:"#d6e1eb",colLayer2Hover:"#d6e1eb",colPrimary:"#255b78",colOnPrimary:"#ffffff",colSecondaryContainer:"#d2e6f5",colOnSecondaryContainer:"#103851",colOnLayer1:"#202327",colSubtext:"#4b5963",colOutlineVariant:"#c7ccd0",colError:"#970000"})
        property var m3colors:({darkmode:false,m3onSurface:"#19232d",m3onSurfaceVariant:"#455764",m3outline:"#81939d"})
        property var font:({pixelSize:{normal:16,small:15,smaller:13,larger:19},family:{main:"sans-serif"}})
        property var rounding:({small:10,normal:15,full:999})''')
    put(common+"qmldir","module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\nsingleton SettingsCatalog 1.0 SettingsCatalog.qml\n")
    widgets = {
        "StyledText":"Text {font.pixelSize:15;verticalAlignment:Text.AlignVCenter}",
        "MaterialSymbol":'Text {property real iconSize; property real fill; font.family:"Material Symbols Rounded";font.pixelSize:iconSize;verticalAlignment:Text.AlignVCenter}',
        "StyledFlickable":"Flickable {}",
        "MaterialTextField":"TextField {implicitHeight:42}",
    }
    put(common+"widgets/ContentPage.qml",(ROOT/"modules/common/widgets/ContentPage.qml").read_text())
    for name, body in widgets.items():
        put(common+"widgets/"+name+".qml","import QtQuick\nimport QtQuick.Controls\n"+body)
    put(common+"widgets/qmldir","module qs.modules.common.widgets\nContentPage 1.0 ContentPage.qml\n"+"".join(f"{key} 1.0 {key}.qml\n" for key in widgets))


CHECKS = '''import QtQuick
import QtTest
import qs.services
import qs.modules.common
import "modules/settings"
Item {
    width: 1024; height: 740
    QtObject {
        id: host
        property string page
        property int subTab
        function applyNavigation(page, tab, section) {
            host.page = SettingsCatalog.pages[page].id
            host.subTab = tab
        }
    }
    HomeConfig { id: home; width: 700; height: parent.height; settingsHost:host }
    TestCase {
        name:"SettingsHome"
        when:windowShown
        function item(name) {
            const result = findChild(home,name)
            verify(!!result, name)
            return result
        }
        function checkBounds(parent) {
            for(const child of parent.children) {
                if (!child.visible || child.width < 1) continue
                if (child.objectName.startsWith("home_")) {
                    const left = child.mapToItem(home,0,0).x
                    verify(left>=-1 && left+child.width<=home.width+1, child.objectName+" out of bounds at "+home.width)
                    verify(child.height>=32)
                }
                checkBounds(child)
            }
        }
        function test_keys_and_visibility() {
            home.dashboardTab=0
            item("home_tab_0").forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(home.dashboardTab,3)
            keyClick(Qt.Key_Right)
            compare(home.dashboardTab,1)
            item("home_quickTask").text="Keep draft on idle"
            home.pageActive=false
            wait(20)
            verify(!findChild(home,"home_quickTask"))
            home.pageActive=true
            wait(20)
            compare(item("home_quickTask").text,"Keep draft on idle")
            item("home_tab_1").forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(home.dashboardTab,3)
        }
        function test_overview() {
            home.dashboardTab=0
            wait(30)
            verify(!findChild(home,"home_mailRow"))
            item("home_bluetooth").forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(host.page,"connectivity")
            compare(host.subTab,1)
            item("home_health").click()
            compare(host.page,"system")
            compare(host.subTab,3)
            item("home_display").click()
            compare(host.page,"display")
            item("home_language").click()
            compare(host.page,"language")
            item("home_mic").click()
            verify(Audio.micMuted)
            Audio.micMuted=false
            compare(item("home_mic").active,false)
        }
        function test_sections() {
            home.dashboardTab=1
            wait(30)
            item("home_eventRow").click()
            compare(UnifiedAgenda.last,"Calendar")
            const field = item("home_quickTask")
            field.forceActiveFocus()
            field.text=" Draft "
            keyClick(Qt.Key_Return)
            compare(Todo.lastTask,"Draft")
            field.text="Keep this"
            home.dashboardTab=2
            wait(30)
            item("home_mailRow").click()
            compare(UnifiedAgenda.last,"An unread email")
            home.dashboardTab=1
            wait(30)
            compare(item("home_quickTask").text,"Keep this")
            home.dashboardTab=3
            wait(30)
            item("home_mode_focus").click()
            compare(DesktopModes.currentMode,"focus")
        }
        function test_sizes() {
            for (const width of [320,460,700,1000]) {
                home.width=width
                for(const page of [0,1,2,3]) {
                    home.dashboardTab=page
                    wait(35)
                    compare(home.contentWidth,width)
                    checkBounds(home)
                }
            }
        }
    }
}'''


def test_settings_home_layout():
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        fixture(folder)
        (folder / "tst_home.qml").write_text(CHECKS)
        for style in ["Basic", "Material"]:
            env = os.environ | dict(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                                    QT_QUICK_CONTROLS_STYLE=style, QML_IMPORT_PATH=tmp)
            result = subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", tmp],
                                    env=env, capture_output=True, text=True, timeout=25)
            logs = result.stdout + result.stderr
            assert result.returncode == 0 and "QWARN" not in logs, logs
            print(style, logs)


if __name__ == "__main__":
    test_settings_home_layout()
