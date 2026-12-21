"""Render production shared controls against real Appearance, never live services/state."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = Path(os.environ.get('SETTINGS_THEME_EVIDENCE', '/tmp/settings-theme-evidence'))


def contrast(a, b):
    def luminance(value):
        channels = [int(value[i:i+2], 16) / 255 for i in (1, 3, 5)]
        linear = [c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in channels]
        return sum(c * w for c, w in zip(linear, (.2126, .7152, .0722)))
    x, y = sorted([luminance(a), luminance(b)])
    return (y + .05) / (x + .05)


class SettingsThemeWidgets(unittest.TestCase):
    def test_real_controls_follow_palette_not_qt_system_theme(self):
        EVIDENCE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='settings-theme-') as temporary:
            r = Path(temporary)
            def put(path, content):
                dest = r / path
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_text(content)
            widgets = ['MaterialTextField', 'MaterialTextArea', 'MaterialEditContextMenu',
                       'StyledTextInput', 'StyledText', 'MaterialSymbol', 'StyledSpinBox',
                       'RippleButtonWithIcon', 'RippleButton', 'PointingHandInteraction',
                       'StyledComboBox', 'StyledScrollBar', 'StyledRectangularShadow',
                       'ContentSection', 'ContentSubsection', 'ContentSubsectionLabel',
                       'ConfigSwitch', 'AnimatedValue', 'StyledSwitch', 'ConfigSpinBox', 'ConfigSlider',
                       'OptionalMaterialSymbol', 'StyledSlider', 'WavyLine', 'StyledToolTip', 'StyledToolTipContent',
                       'SettingsActionBar', 'SettingsHeaderSearch', 'SettingsSearchIndex', 'ToolbarTextField',
                       'IconToolbarButton', 'ToolbarButton']
            for name in widgets:
                put(f'modules/common/widgets/{name}.qml', (ROOT/f'modules/common/widgets/{name}.qml').read_text())
            for path in ['modules/common/Appearance.qml', 'modules/common/functions/ColorUtils.qml']:
                put(path, (ROOT/path).read_text())
            put('modules/common/functions/FileUtils.qml', 'pragma Singleton\nimport QtQuick\nQtObject {function isVideoWallpaper(path){return false;}}')
            put('services/Fixture.qml', 'import QtQuick\nQtObject {}')
            put('modules/common/Config.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property QtObject options: QtObject {
  property QtObject accessibility: QtObject {property bool reduceMotion:false;property real textScale:1;property string cursorTheme:"";property int cursorSize:24}
  property var appearance: ({transparency:{enable:false,automatic:false,contentTransparency:0,backgroundTransparency:0},fonts:{}})
  property var background: ({wallpaperPath:"",thumbnailPath:""})
  property var bar: ({cornerStyle:0,bottom:false})
 }
}''')
            put('modules/common/Translation.qml', 'pragma Singleton\nimport QtQuick\nQtObject {function tr(s){return s;}}')
            for mode in ['dark', 'light']:
                with self.subTest(mode=mode):
                    screenshot = EVIDENCE / f'widgets-{mode}.png'
                    popup = EVIDENCE / f'widgets-{mode}-popup.png'
                    put('shell.qml', '''import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
ShellRoot {
 function labels(o, result) {
  if(o.text !== undefined && o.color !== undefined && o.visible) result.push({text:o.text,color:String(o.color)});
  for(let c of o.children??[]) labels(c,result);
  return result;
 }
 Window {id:win;visible:true;width:660;height:960;color:Appearance.m3colors.m3surface
  Rectangle {anchors.fill:parent;color:Appearance.m3colors.m3surface}
  Column {id:controls;x:24;y:20;width:612;spacing:16
   StyledText {text:"Shared settings controls — MODE";font.pixelSize:22}
   MaterialTextField {id:field;width:parent.width;text:"Readable text field";placeholderText:"Placeholder"}
   MaterialTextField {id:empty;width:parent.width;placeholderText:"Readable placeholder"}
   MaterialTextArea {id:area;width:parent.width;height:80;text:"Multiline settings text"}
   ContentSection {id:section;width:parent.width;title:"Section heading";icon:"tune";description:"Readable section description"}
   ContentSubsection {id:subsection;width:parent.width;title:"Subsection";tooltip:"Useful help"}
   ConfigSwitch {id:toggle;width:parent.width;text:"Settings toggle"}
   ConfigSpinBox {id:configSpin;width:parent.width;text:"Setting number";icon:"tune";value:42}
   ConfigSlider {id:configSlider;width:parent.width;text:"Setting amount";from:0;to:100;value:40}
   StyledSpinBox {id:spin;value:42;from:0;to:100}
   RippleButtonWithIcon {id:button;mainText:"Settings action";materialIcon:"settings"}
   SettingsActionBar {id:actionBar;width:parent.width}
   SettingsHeaderSearch {id:search;width:280;height:36}
   StyledComboBox {id:combo;width:parent.width;model:["First option", "Second option", "Third option"]}
  }
 }
 Timer {interval:450;running:true;onTriggered:{
  Appearance.m3colors.darkmode = DARK;
  if(!DARK) {
   let colors={m3surface:"#fffbfe",m3background:"#fffbfe",m3onBackground:"#1c1b1f",m3onSurface:"#1c1b1f",m3onSurfaceVariant:"#49454f",m3outline:"#79747e",m3outlineVariant:"#cac4d0",m3primary:"#6750a4",m3onPrimary:"#ffffff",m3primaryContainer:"#eaddff",m3onPrimaryContainer:"#21005d",m3secondaryContainer:"#e8def8",m3onSecondaryContainer:"#1d192b",m3surfaceContainerLow:"#f7f2fa",m3surfaceContainer:"#f3edf7",m3surfaceContainerHigh:"#ece6f0",m3surfaceContainerHighest:"#e6e0e9"};
   for(let key in colors) Appearance.m3colors[key]=colors[key];
  }
  capture.start();
 }}
 Timer {id:capture;interval:450;onTriggered:{
  let report={mode:"MODE",theme:field.Material.theme,expectedTheme:DARK?Material.Dark:Material.Light,
   field:String(field.color),area:String(area.color),foreground:String(Appearance.m3colors.m3onSurface),
   placeholder:String(empty.placeholderTextColor),placeholderExpected:String(Appearance.m3colors.m3onSurfaceVariant),
   surface:String(Appearance.m3colors.m3surface),layer2:String(Appearance.colors.colLayer2),layer2Text:String(Appearance.colors.colOnLayer2),
   actionBarLabels:labels(actionBar,[]),searchLabels:labels(search,[]),
   sectionLabels:labels(section,[]),configLabels:labels(toggle,[]).concat(labels(configSpin,[]),labels(configSlider,[])),
   layer1:String(Appearance.colors.colLayer1),layer1Text:String(Appearance.colors.colOnLayer1),
   actionLabels:labels(button,[]),spinLabels:labels(spin,[])};
  spin.forceActiveFocus();
  report.focusedStepper=String(spin.stepperColor);
  report.focusedLabels=labels(spin,[]);
  console.log("THEME_REPORT "+JSON.stringify(report));
  win.contentItem.grabToImage(function(image){
   image.saveToFile("SCREENSHOT");combo.popup.open();popupCapture.start();
  });
 }}
 Timer {id:popupCapture;interval:450;onTriggered:{
  win.contentItem.grabToImage(function(image){image.saveToFile("POPUPSHOT");console.log("THEME_WIDGET_PASS");Qt.quit();});
 }}
}'''.replace('MODE', mode).replace('DARK', 'true' if mode == 'dark' else 'false').replace('SCREENSHOT', str(screenshot)).replace('POPUPSHOT', str(popup)))
                    env = {**os.environ, 'QT_QPA_PLATFORM': 'xcb', 'QSG_RHI_BACKEND': 'opengl',
                           'LIBGL_ALWAYS_SOFTWARE': '1', 'MESA_SHADER_CACHE_DISABLE': 'true',
                           'QT_QUICK_CONTROLS_STYLE': 'Material',
                           'QT_QUICK_CONTROLS_MATERIAL_THEME': 'Light' if mode == 'dark' else 'Dark',
                           'II_STANDALONE_APP': '1', 'XDG_CONFIG_HOME': str(r/'config'),
                           'XDG_STATE_HOME': str(r/'state'), 'XDG_CACHE_HOME': str(r/'cache'),
                           'XDG_RUNTIME_DIR': str(r/'runtime')}
                    (r/'runtime').mkdir(mode=0o700, exist_ok=True)
                    result = subprocess.run(['xvfb-run', '-a', 'quickshell', '-p', str(r), '--no-color'],
                                            env=env, text=True, capture_output=True, timeout=15)
                    output = result.stdout + result.stderr
                    self.assertIn('THEME_WIDGET_PASS', output, output)
                    for error in ['TypeError', 'ReferenceError', 'WARN scene:', 'Binding loop', 'Error:']:
                        self.assertNotIn(error, output, output)
                    data = json.loads(next(line.split('THEME_REPORT ', 1)[1] for line in output.splitlines() if 'THEME_REPORT ' in line))
                    (EVIDENCE/f'widgets-{mode}.json').write_text(json.dumps(data, indent=2))
                    self.assertEqual(data['theme'], data['expectedTheme'], 'Qt system theme overrides shell palette')
                    self.assertEqual(data['field'], data['foreground'])
                    self.assertEqual(data['area'], data['foreground'])
                    self.assertEqual(data['placeholder'], data['placeholderExpected'])
                    self.assertGreaterEqual(contrast(data['field'], data['surface']), 4.5)
                    self.assertGreaterEqual(contrast(data['placeholder'], data['surface']), 4.5)
                    action = next(label for label in data['actionLabels'] if label['text'] == 'Settings action')
                    self.assertEqual(action['color'], data['layer2Text'])
                    self.assertGreaterEqual(contrast(action['color'], data['layer2']), 4.5)
                    status = next(label for label in data['actionBarLabels'] if label['text'] == 'Up to date')
                    self.assertEqual(status['color'], data['placeholderExpected'])
                    self.assertGreaterEqual(contrast(status['color'], data['layer1']), 4.5)
                    search_icon = next(label for label in data['searchLabels'] if label['text'] == 'search')
                    self.assertEqual(search_icon['color'], data['placeholderExpected'])
                    description = next(label for label in data['sectionLabels'] if label['text'] == 'Readable section description')
                    self.assertEqual(description['color'], data['placeholderExpected'])
                    self.assertGreaterEqual(contrast(description['color'], data['surface']), 4.5)
                    for label in data['configLabels']:
                        if label['text'] in ['Settings toggle', 'Setting number', 'Setting amount']:
                            self.assertEqual(label['color'], data['layer1Text'])
                            self.assertGreaterEqual(contrast(label['color'], data['surface']), 4.5)
                    section_icon = next(label for label in data['sectionLabels'] if label['text'] == 'tune')
                    self.assertEqual(section_icon['color'], data['layer1Text'])
                    for label in data['focusedLabels']:
                        if label['text'] in ['add', 'remove']:
                            self.assertGreaterEqual(contrast(label['color'], data['focusedStepper']), 3)
                    for image in [screenshot, popup]:
                        self.assertTrue(image.exists() and image.stat().st_size > 1000)


if __name__ == '__main__':
    unittest.main()
