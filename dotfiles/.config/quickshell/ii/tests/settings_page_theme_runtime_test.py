"""Real owned pages/native Basic controls; inert services, private XDG roots.

Shared custom widgets are boundary substitutes: this suite verifies page-local
palette propagation, errors, native popup/delegate rendering and theme changes.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PAGES = ['SystemToolsConfig', 'FileSearchConfig', 'ClipboardPrivacyConfig', 'AudioScenesConfig', 'SidebarWidgetsConfig', 'FocusToolsConfig', 'DesktopPresetsConfig']


def fixture(r):
    def put(p, s):
        p = r / p
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(s)
    for name in PAGES + ['SettingsPageButton', 'SettingsPageLabel']:
        put('modules/settings/' + name + '.qml', (ROOT / 'modules/settings' / (name + '.qml')).read_text())
    put('scripts/desktop_expansion/sidebar_widgets.js', (ROOT / 'scripts/desktop_expansion/sidebar_widgets.js').read_text())
    singleton = 'pragma Singleton\nimport QtQuick\nQtObject {\n'
    services = {
        "Jev": 'property bool enabled:false; property bool configured:false; function probe() {} function setEnabled(value) {enabled=value}', 
        'DesktopSystemTools': 'property bool demanded; property int tab; property bool busy:false; property string query; property string sort; property var pending:null; property string error:"Fixture error"; property string message:""; property bool available:true; property var items:[]; function refresh() {}',
        'FileSearch': 'property bool enabled:false; property var preferences:({}); property bool busy:false; property string lastError:"Fixture error"; property string status:"Idle"; property int indexedCount:0; function refreshStatus() {}',
        'ClipboardPrivacy': 'property var preferences:({}); property var favourites:[]; property bool busy:false; property string lastError:"Fixture error"; function refresh() {}',
        'Cliphist': 'property var entries:[]; function refresh() {}',
        'AudioRouting': 'property var sinks:[{name:"speaker"},{name:"usb"}]; property var streams:[]; property var cards:[]; property string defaultSink:"speaker"; property var effects:({available:true,presets:["Music"]}); property bool busy:false; property string lastError:"Fixture error"; function refresh() {}',
        'AudioScenes': 'property var appRules:[]; property var scenes:[]; property var savedScenes:[]; property string lastError:""',
        'DndController': 'property string reason:"Fixture quiet"; property int remainingSeconds:60; property bool quiet:true; property var preferences:({})',
        'Notifications': 'property bool silent:false',
        'DesktopPresets': 'property bool busy:false; property var names:["Fixture","Second"]; property bool canRestore:true; property bool previewActive:true; property var safePaths:["theme"]; property string storePath:"fixture-only"; property string status:"Ready"; property string error:"Fixture error"; function load() {}',
    }
    for name, text in services.items():
        put('services/' + name + '.qml', ('import QtQuick\nQtObject {\n' if name == 'DesktopSystemTools' else singleton) + text + '\n}')
    put('services/qmldir', 'module qs.services\n' + ''.join(('' if name == 'DesktopSystemTools' else 'singleton ') + name + ' 1.0 ' + name + '.qml\n' for name in services))
    put('modules/common/Translation.qml', singleton + 'function tr(t) {return t}}')
    put('modules/common/Config.qml', singleton + 'property bool ready:true; property var options:({accessibility:{reduceMotion:true},desktopExpansion:{}})}')
    put('modules/common/Appearance.qml', singleton + '''
property bool dark:false
property real accessibilityTextScale: 1.0
property var m3colors: ({darkmode:dark,m3error:dark?"#ffb4ab":"#ba1a1a",m3onError:dark?"#690005":"#ffffff",m3onSurfaceVariant:dark?"#cbc5ca":"#49454e",m3surfaceContainerHigh:dark?"#2b292a":"#ece6e8",m3tertiary:dark?"#efb8c8":"#7d5260"})
property var colors: ({colLayer0:dark?"#141313":"#fff8f7",colLayer1:dark?"#201f20":"#f4eeee",colLayer1Hover:dark?"#2a292a":"#eae4e4",colLayer2:dark?"#2b292a":"#ece6e8",colLayer2Hover:dark?"#353334":"#e2dcde",colOnLayer0:dark?"#e6e1e1":"#201a1a",colOnLayer1:dark?"#e6e1e1":"#201a1a",colSubtext:dark?"#948f94":"#79747e",colPrimary:dark?"#d0bcff":"#6750a4",colPrimaryHover:dark?"#dccbff":"#5b4595",colOnPrimary:dark?"#381e72":"#ffffff",colSecondary:dark?"#ccc2dc":"#625b71",colOutline:dark?"#948f94":"#79747e",colOutlineVariant:dark?"#49454f":"#cac4d0",colSecondaryContainer:dark?"#4d4b4d":"#e8def8",colSecondaryContainerHover:dark?"#595759":"#ddd2ee",colOnSecondaryContainer:dark?"#ece6e9":"#1d192b"})
property var rounding:({small:8})
property var font:({family:{main:"Sans",title:"Sans",monospace:"Monospace",numbers:"Sans"},pixelSize:{tiny:10,smaller:12,small:13,normal:14,large:18}})
}''')
    put('modules/common/qmldir', 'module qs.modules.common\nsingleton Translation 1.0 Translation.qml\nsingleton Config 1.0 Config.qml\nsingleton Appearance 1.0 Appearance.qml\n')
    put('modules/common/functions/FileUtils.qml', singleton + 'function trimFileProtocol(p) { return String(p).replace(/^file:\\/\\//, ""); }\n}')
    put('modules/common/functions/qmldir', 'module qs.modules.common.functions\nsingleton FileUtils 1.0 FileUtils.qml\n')
    widgets = {
        'ContentPage': 'import QtQuick\nimport QtQuick.Layouts\nFlickable {property bool forceWidth;property real baseWidth:760; default property alias items:column.data;contentHeight:column.implicitHeight;ColumnLayout{id:column;width:parent.width}}',
        'ContentSection': 'import QtQuick.Layouts\nColumnLayout {property string title;property string icon;property string description}',
        'StyledText': 'import QtQuick\nimport qs.modules.common\nText {color:Appearance.colors.colOnLayer0}',
        'StyledToolTip': 'import QtQuick\nItem {property bool themeBoundary:true;property string text;property var extraVisibleCondition:true}',
        'MaterialSymbol': 'import QtQuick\nText {property real iconSize:20;property real fill:0}',
        'RippleButton': 'import QtQuick\nimport QtQuick.Controls\nButton {property bool themeBoundary:true;property real buttonRadius:8;property color colBackground:"transparent";property color colBackgroundHover:"transparent";property color colBackgroundActive:"transparent";property color colBackgroundToggled:"transparent";property color colBackgroundToggledHover:"transparent";property color colRipple:"transparent";property bool toggled:false;property string buttonText:""}',
        'ConfigSwitch': 'import QtQuick.Controls\nCheckBox {property bool themeBoundary:true;property string buttonIcon}',
        'NoticeBox': 'import QtQuick.Controls\nLabel {property bool themeBoundary:true;property string materialIcon}',
    }
    for name, text in widgets.items():
        put('modules/common/widgets/' + name + '.qml', text)
    put('modules/common/widgets/qmldir', 'module qs.modules.common.widgets\n' + ''.join(name + ' 1.0 ' + name + '.qml\n' for name in widgets))
    put('shell.qml', '''import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import Quickshell
import qs.modules.common
import "modules/settings"
ShellRoot {
 id: driver
 property int phase:0
 property var checks:[]
 property var popups:[]
 property real minimumContrast:100
 function check(ok,label) {if(!ok)throw Error(label);checks.push(label)}
 function walk(o,seen) {seen=seen??[];if(seen.includes(o))return [];seen.push(o);let a=[o];if(o.themeBoundary)return a;for(let c of [...(o.children??[]),...(o.data??[])])a=a.concat(walk(c,seen));return a}
 function eq(a,b) {return String(a)===String(b)}
 function lum(c) {if(typeof c==="string")c=Qt.color(c);function v(x){return x<=0.04045?x/12.92:Math.pow((x+0.055)/1.055,2.4)}return 0.2126*v(c.r)+0.7152*v(c.g)+0.0722*v(c.b)}
 function ratio(a,b){let x=lum(a),y=lum(b);let result=(Math.max(x,y)+0.05)/(Math.min(x,y)+0.05);driver.minimumContrast=Math.min(driver.minimumContrast,result);return result}
 Window {id:win;visible:true;width:1000;height:800;color:Appearance.colors.colLayer0
  Loader {id:loader;anchors.fill:parent}
 }
 Timer {interval:150;running:true;repeat:true;onTriggered:{try {
   let names=''' + json.dumps(PAGES) + ''';
   let n=Math.floor(driver.phase/4),step=driver.phase%4;
   for(let popup of driver.popups){
     driver.check(popup.visible,"popup stays visible after rendering");
     driver.check(driver.eq(popup.palette.window,Appearance.colors.colLayer0),"open popup follows theme change");
     driver.check(popup.background.color.a===1,"rendered popup opaque");
     for(let item of driver.walk(popup.contentItem).filter(c=>c.palette!==undefined&&c.text!==undefined)){
       driver.check(driver.eq(item.palette.text,Appearance.colors.colOnLayer1),"popup delegate palette follows theme");
       driver.check(driver.ratio(item.palette.text,item.palette.base)>=4.5,"popup delegate contrast");
     }
     popup.close();
   }
   driver.popups=[];
   if(n>=names.length){console.log("SETTINGS_PAGE_THEME_MIN_CONTRAST "+driver.minimumContrast);console.log("SETTINGS_PAGE_THEME_PASS "+JSON.stringify(driver.checks));Qt.quit();return}
   if(step===0){Appearance.dark=false;loader.source="modules/settings/"+names[n]+".qml"}
   else if(step===1||step===3){
     let p=loader.item;driver.check(!!p,names[n]+" loaded");
     driver.check(p.Material.theme===(Appearance.dark?Material.Dark:Material.Light),names[n]+" Material follows theme");
     let nodes=driver.walk(p);
     let controls=nodes.filter(c=>c.palette!==undefined&&c.contentItem!==undefined&&c.background!==undefined&&!c.themeBoundary);
     if(n<4||n===6)driver.check(controls.length>0,names[n]+" native controls present");
     for(let t of nodes.filter(c=>c.text!==undefined&&c.color!==undefined)){
       if(t.text==="Fixture error")driver.check(driver.eq(t.color,Appearance.m3colors.m3error)&&driver.ratio(t.color,Appearance.colors.colLayer0)>=4.5,names[n]+" error contrast "+t+" "+t.color+" expected "+Appearance.m3colors.m3error+" ratio="+driver.ratio(t.color,Appearance.colors.colLayer0));
       if(n===4&&t.wrapMode===Text.WordWrap)driver.check(driver.eq(t.color,Appearance.m3colors.m3onSurfaceVariant)&&driver.ratio(t.color,Appearance.colors.colLayer0)>=4.5,names[n]+" explanatory contrast");
       if(n===6&&t.text.startsWith("Preview active"))driver.check(driver.ratio(t.color,Appearance.colors.colSecondaryContainer)>=4.5,names[n]+" preview container contrast");
     }
     for(let dialog of nodes.filter(c=>c.standardButtons!==undefined&&c.open!==undefined)){
       dialog.open();driver.check(dialog.visible,names[n]+" dialog visible");
       driver.check(driver.eq(dialog.palette.window,Appearance.colors.colLayer0),names[n]+" dialog palette");
       driver.check(dialog.background.color.a===1,names[n]+" dialog opaque");
       driver.popups.push(dialog);
     }
     for(let c of controls){
       if(c.running!==undefined)driver.check(!String(c.contentItem).includes("Material"),names[n]+" actually uses Basic style, not unqualified Material overrides");
       driver.check(driver.eq(c.palette.window,Appearance.colors.colLayer0),names[n]+" window palette "+c);
       driver.check(driver.eq(c.palette.text,Appearance.colors.colOnLayer1),names[n]+" text palette "+c);
       driver.check(driver.ratio(c.palette.text,c.palette.base)>=4.5,names[n]+" text contrast "+c);
       driver.check(driver.ratio(c.palette.highlightedText,c.palette.highlight)>=4.5,names[n]+" selected contrast "+c);
       if(c.enabled&&c.text!==undefined){
         const ink=c.color??c.contentItem?.color;
         const surface=c.background?.color?.a===1 ? c.background.color : c.palette.base;
         if(ink!==undefined)driver.check(driver.ratio(ink,surface)>=4.5,names[n]+" rendered native ink contrast "+c+" ink="+ink+" base="+surface+" self="+c.color+" child="+c.contentItem+" childcolor="+c.contentItem?.color+" childpalette="+c.contentItem?.palette?.windowText);
       }
       if(c.popup!==undefined&&c.count>0){
         c.popup.open();driver.check(c.popup.visible,names[n]+" popup visible");
         driver.check(driver.eq(c.popup.palette.window,Appearance.colors.colLayer0),names[n]+" popup inherits palette");
         driver.check(c.popup.background&&c.popup.background.color.a===1,names[n]+" opaque popup");
         driver.check(c.popup.width>0&&c.popup.height>0,names[n]+" popup geometry");driver.popups.push(c.popup);
       }
     }
     if(step===1)Appearance.dark=true;
   }
   driver.phase++;
 }catch(e){console.error("SETTINGS_PAGE_THEME_FAIL "+e);Qt.quit()}}}
}''')


class PageTheme(unittest.TestCase):
    def test_real_pages_basic_light_dark_native_palette_popups_and_contrast(self):
        with tempfile.TemporaryDirectory(prefix='settings-page-theme-') as tmp:
            r = Path(tmp)
            fixture(r)
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_CONTROLS_STYLE='Basic', XDG_CONFIG_HOME=str(r/'config'), XDG_STATE_HOME=str(r/'state'), XDG_CACHE_HOME=str(r/'cache'))
            result = subprocess.run(['qs', '-p', str(r), '--no-color'], env=env, text=True, capture_output=True, timeout=15)
            output = result.stdout + result.stderr
            self.assertIn('SETTINGS_PAGE_THEME_PASS', output, output)
            for bad in ['WARN scene:', 'TypeError', 'Binding loop', 'SETTINGS_PAGE_THEME_FAIL']:
                self.assertNotIn(bad, output, output)
            marker = re.search(r'SETTINGS_PAGE_THEME_PASS (\[.*\])', output)
            self.assertIsNotNone(marker)
            assert marker is not None
            checks = json.loads(marker.group(1))
            print('Verified', len(checks), 'real-QML palette/contrast/popup checks across', len(PAGES), 'pages in light + dark')
            minimum = re.search(r'SETTINGS_PAGE_THEME_MIN_CONTRAST ([0-9.]+)', output)
            assert minimum is not None
            print('Minimum measured contrast:', minimum.group(1), '(required >= 4.5)')


if __name__ == '__main__':
    unittest.main()
