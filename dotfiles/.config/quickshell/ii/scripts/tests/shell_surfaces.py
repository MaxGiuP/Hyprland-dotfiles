"""Offscreen shell controls. All service inputs are inert, including the launcher."""
from pathlib import Path
import os, tempfile, shutil, subprocess
ROOT=Path(__file__).resolve().parents[2]
def setup(folder):
    def put(path, data):
        target=folder/path
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_text(data)
    def module(path, singletons, components={}):
        rows=['module '+path.replace('/','.')]
        for name,body in singletons.items():
            rows.append('singleton '+name+' 1.0 '+name+'.qml')
            put(path+'/'+name+'.qml','pragma Singleton\nimport QtQuick\nQtObject {'+body+'}')
        for name,body in components.items():
            rows.append(name+' 1.0 '+name+'.qml')
            put(path+'/'+name+'.qml','import QtQuick\nimport QtQuick.Controls\n'+body)
        put(path+'/qmldir','\n'.join(rows)+'\n')
    module('qs',{'GlobalStates':''})
    module('qs/modules/common/functions',{'AppLaunch':''})
    module('Quickshell',{'Quickshell':'function iconPath(n){return ""}'})
    module('Quickshell/Widgets',{}, {'IconImage':'Image {property real implicitSize}'})
    module('qs/modules/common',{
        'Appearance':'''property var colors: ({colOnLayer0:"white",colOnLayer1:"white",colLayer0:"#15191f",colLayer1:"#222631",colPrimary:"#96ceff",colOnPrimary:"#03192a",colLayer0Border:"#3a4658",colPrimaryContainer:"#334456",colOnPrimaryContainer:"white",colOnSurface:"white",colOnSurfaceVariant:"#c3cfda"})
            property var m3colors:({darkmode:true,m3surfaceContainer:"#282b35",m3surfaceContainerLow:"#242a38",m3error:"red",m3outlineVariant:"#555",m3onSurfaceVariant:"#bec5ca",m3onSurface:"white",m3outline:"#778899"})
            property var rounding:({normal:14,large:16,small:8,full:999})
            property var sizes:({osdWidth:180,elevationMargin:6})
            property bool reduceMotion:true
            property var font:({pixelSize:{small:15,smaller:13,title:19},family:{monospace:"monospace",main:"sans-serif"}})''',
        'Config':'property var options:({})',
        'Persistent':'property var states:({drawer:{recentAppIds:[]}})'
    })
    module('qs/modules/common/widgets',{},{
        'StyledText':'Text {color:"white";font.pixelSize:15}',
        'MaterialSymbol':'Text {property real iconSize:20; font.family:"Material Symbols Rounded"; font.pixelSize:iconSize}',
        'StyledProgressBar':'ProgressBar {}',
        'StyledRectangularShadow':'Item {property var target;property var offset}'
    })
    module('qs/services',{
        'Translation':'function tr(s){return s}',
        'AppSearch':'property var list:["Aa","Ab","Ac","Ad","B","Ca","Cb","Cc","Cd"].map(n=>({name:n,id:n}));function resolvedIconPath(s){return ""}',
    })
    for source in ('overview/DrawerAppList.qml','onScreenDisplay/OsdValueIndicator.qml'):
        shutil.copyfile(ROOT/'modules/ii'/source,folder/Path(source).name)
    source=(ROOT/'modules/ii/overview/Overview.qml').read_text()
    route=source[source.index('        function routeDrawerKey'):source.index('        function handleOverviewClosed')]
    put('tst_daily.qml','''import QtQuick
import QtTest
import qs.services
Item {
    width:960;height:640
    property QtObject global: QtObject {property bool overviewDrawerMode:true; property bool overviewOpen:true}
    QtObject {id:searchWidget;property string displayedText:"typed"}
    QtObject {id:drawerPanel;property bool drawerActive:global.overviewDrawerMode && !searchWidget.displayedText}
    QtObject {id:drawerLoader;property int calls:0;property var item:({handleKey:k=>calls++})}
    '''+route.replace("GlobalStates.","global.")+'''

    DrawerAppList {id:drawer;width:900;height:320;visible:false}
    OsdValueIndicator {id:osd;value:0.52;name:"Helligkeit";icon:"volume_up";visible:false}
    TestCase {
        name:"DailyShell"
        when:windowShown
        function test_drawer() {
            drawer.selectedAppIndex=3
            drawer.moveVerticalSelection(1)
            compare(drawer.navigationApps[drawer.selectedAppIndex].name,"B")
            drawer.moveVerticalSelection(1)
            compare(drawer.navigationApps[drawer.selectedAppIndex].name,"Cd")
            drawer.width=420
            wait(20)
            verify(drawer.columns<=4)
            compare(drawer.navigationApps[drawer.selectedAppIndex].name,"Cd")
        }
        function test_routing() {
            routeDrawerKey(Qt.Key_Return)
            compare(drawerLoader.calls,0)
            searchWidget.displayedText=""
            routeDrawerKey(Qt.Key_Return)
            compare(drawerLoader.calls,1)
        }
        function test_percent() {
            osd.value=0.54
            compare(osd.valueLabel,"54%")
            osd.value=1.23
            compare(osd.valueLabel,"123%")
            compare(osd.level,1)
            osd.value=NaN
            compare(osd.valueLabel,"—")
        }
    }
}''')
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:
        setup(Path(tmp))
        for style in ['Basic','Material']:
            result=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',tmp],capture_output=True,text=True,timeout=15,env=os.environ|dict(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',QML_IMPORT_PATH=tmp,QT_QUICK_CONTROLS_STYLE=style))
            logs=result.stdout+result.stderr
            print(logs)
            assert result.returncode==0 and 'QWARN' not in logs
