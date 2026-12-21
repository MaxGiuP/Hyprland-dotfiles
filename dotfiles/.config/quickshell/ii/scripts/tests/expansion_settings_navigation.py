"""Exercise production navigation/activity functions and real catalog/index in Qt.
Individual feature pages have separate actual-component/runtime suites.
"""
from pathlib import Path
import os, re, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[2]
source=(ROOT/'settings.qml').read_text()
source+='\n'+(ROOT/'modules/common/widgets/SettingsPageLoader.qml').read_text()
functions=[]
for name in ['applyNavigation','applyNavigationById','prepareLoadedPage','applyRequestedNavigationTo','syncPageActivity']:
    start=source.index('    function '+name+'(')
    end=source.index('\n    }',start)+6
    functions.append(source[start:end])
with tempfile.TemporaryDirectory(prefix='expansion-nav-') as temp:
    root=Path(temp)
    def put(name,text):
        p=root/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text)
    for name in ['SettingsCatalog','SettingsSearchIndex']:
        original=ROOT/('modules/common/SettingsCatalog.qml' if name=='SettingsCatalog' else 'modules/common/widgets/SettingsSearchIndex.qml')
        put('qs/modules/common/'+name+'.qml',original.read_text())
    put('qs/modules/common/qmldir','module qs.modules.common\nsingleton SettingsCatalog 1.0 SettingsCatalog.qml\nsingleton SettingsSearchIndex 1.0 SettingsSearchIndex.qml\n')
    put('qs/services/qmldir','module qs.services\nsingleton Translation 1.0 Translation.qml\n')
    put('qs/services/Translation.qml','pragma Singleton\nimport QtQuick\nQtObject {function tr(text) {return text}}')
    put('tst_navigation.qml','''import QtQuick
import QtTest
import qs.modules.common
Item {
 id: root
 property var host:root
 property var pages: SettingsCatalog.pages
 property int currentPage: 0
 property int requestedSubTab: -1
 property string requestedSectionId: ""
 property var pageLoaders: ({itemAt:function(i){return null;}})
 '''+'\n'.join(functions)+'\n'+'''
 QtObject { id: selected; property bool panelActive:false; property bool pageActive:false; property var settingsHost:null; property int selectedTab:-1; property string selectedSection:""; function applySubTab(tab,section){selectedTab=tab;selectedSection=section;} }
 TestCase {
  name:"ExpansionSettingsNavigation"
  function test_all_destinations() {
   for(let id of ["bar-layout","presets","audio-scenes","clipboard","system-tools","focus-tools","file-search","sidebar-widgets"]) {
    verify(SettingsCatalog.pages.some(p=>p.id===id),"missing destination "+id);
    root.applyNavigationById(id, id==="system-tools"?2:0,"integration-target");
    compare(SettingsCatalog.pages[root.currentPage].id,id);
    root.prepareLoadedPage(selected); compare(selected.settingsHost,root);
    root.applyRequestedNavigationTo(selected);
    compare(selected.selectedTab,id==="system-tools"?2:0); compare(selected.selectedSection,"integration-target");
    compare(root.requestedSubTab,-1); compare(root.requestedSectionId,"");
   }
  }
  function test_activity_tracks_hidden_and_current() {
   root.syncPageActivity(selected,true); verify(selected.panelActive); verify(selected.pageActive);
   root.syncPageActivity(selected,false); verify(!selected.panelActive); verify(!selected.pageActive);
  }
  function test_search_reaches_expansion_destinations() {
   for(let id of ["bar-layout","presets","audio-scenes","clipboard","system-tools","focus-tools","file-search","sidebar-widgets"])
    verify(SettingsSearchIndex.entries.some(e=>SettingsCatalog.pages[e.page].id===id),"missing indexed destination "+id);
  }
 }
}''')
    env={**os.environ,'QT_QPA_PLATFORM':'offscreen','QML_IMPORT_PATH':str(root)}
    result=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(root),'-o','-,txt'],env=env,capture_output=True,text=True,timeout=20)
    print(result.stdout+result.stderr)
    raise SystemExit(result.returncode)
