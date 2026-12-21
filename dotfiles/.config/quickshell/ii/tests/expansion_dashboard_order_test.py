from pathlib import Path
import os, shutil, subprocess, tempfile, unittest
STAGE=Path(__file__).resolve().parents[1]
class DashboardOrder(unittest.TestCase):
 def test_actual_loaders_obey_preferences_and_panel_lifecycle(self):
  with tempfile.TemporaryDirectory() as tmp:
   r=Path(tmp); cards=r/'modules/ii/sidebarLeft'; cards.mkdir(parents=True)
   shutil.copy(STAGE/'modules/ii/sidebarLeft/DashboardWidgets.qml', cards/'DashboardWidgets.qml')
   scripts=r/'scripts/desktop_expansion';scripts.mkdir(parents=True)
   shutil.copy(STAGE/'scripts/desktop_expansion/sidebar_widgets.js', scripts/'sidebar_widgets.js')
   common=r/'imports/qs/modules/common';common.mkdir(parents=True)
   (common/'qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\n')
   (common/'Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property QtObject options: QtObject {property var desktopExpansion: ({sidebarWidgets:{}})}}')
   for name in ['Weather','News','Markets']:
    (cards/f'Sidebar{name}Card.qml').write_text('import QtQuick\nRectangle {property bool panelActive:false;implicitHeight:90;objectName:"'+name.lower()+'Card"}')
   (r/'tst_dashboard.qml').write_text('''import QtQuick
import QtTest
import qs.modules.common
import "modules/ii/sidebarLeft"
TestCase {
 name:"DashboardPreferencesIntegration";when:windowShown;width:400;height:800
 DashboardWidgets {id: dashboard;width:parent.width}
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let f=find(c,n);if(f)return f;}return null;}
 function test_default_hidden_open_order_and_toggle(){
  compare(dashboard.cardIds.join(","),"weather,news");
  compare(find(dashboard,"dashboardLoader_weather").item,null);
  dashboard.panelActive=true;wait(60);
  verify(find(dashboard,"weatherCard").panelActive);verify(find(dashboard,"newsCard"));verify(!find(dashboard,"marketsCard"));
  Config.options.desktopExpansion={sidebarWidgets:{order:["markets","weather","news"],markets:{enabled:true},news:{enabled:false}}};wait(60);
  compare(dashboard.cardIds.join(","),"markets,weather");verify(find(dashboard,"marketsCard"));verify(!find(dashboard,"newsCard"));
  verify(find(dashboard,"dashboardLoader_markets").y < find(dashboard,"dashboardLoader_weather").y);
  dashboard.width=320;wait(30);verify(find(dashboard,"weatherCard").width<=320);
  dashboard.panelActive=false;wait(30);compare(find(dashboard,"dashboardLoader_weather").item,null);compare(find(dashboard,"dashboardLoader_markets").item,null);
 }
}''')
   result=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(r),'-import',str(r/'imports'),'-o','-,txt'],capture_output=True,text=True,timeout=10,env={**os.environ,'QT_QPA_PLATFORM':'offscreen'})
   self.assertEqual(result.returncode,0,result.stdout+result.stderr)
if __name__=='__main__':unittest.main()
