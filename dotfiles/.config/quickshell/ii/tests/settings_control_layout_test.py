"""Responsive shared Settings controls under Quickshell with no real user state."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
WIDGETS = """
    ContentPage ContentSection ContentSubsection ContentSubsectionLabel ConfigRow
    ConfigSwitch ConfigSlider ConfigSpinBox StyledSlider AnimatedValue StyledSwitch StyledSpinBox
    OptionalMaterialSymbol StyledFlickable StyledScrollBar StyledText StyledTextInput
    MaterialSymbol RippleButton RippleButtonWithIcon StyledToolTip StyledToolTipContent
    PointingHandInteraction WavyLine StyledProgressBar SettingsActionBar IconToolbarButton ToolbarButton
    SecondaryTabBar SecondaryTabButton WheelStepAccumulator StyledRectangularShadow
    MaterialEditContextMenu
""".split()
CONFIG = """pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property QtObject options: QtObject {
  property QtObject accessibility: QtObject {property bool reduceMotion:true;property real textScale:1;property string cursorTheme:"";property int cursorSize:24}
  property var appearance: ({transparency:{enable:false,automatic:false,contentTransparency:0,backgroundTransparency:0},fonts:{}})
  property var background: ({wallpaperPath:"",thumbnailPath:""})
  property var bar: ({cornerStyle:0,bottom:false})
  property var interactions: ({scrolling:{touchpadScrollFactor:1,mouseScrollFactor:1,mouseScrollDeltaThreshold:120,fasterTouchpadScroll:false}})
 }
}"""
UI = """import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
ShellRoot {
 id: host
 property var issues: []
 property bool stored: false
 /* INFO_ROW */
 function check(ok, reason) { if(!ok) {issues.push(reason); console.warn(reason)} }
 function findText(item,text) {
    if (item.text === text && item.paintedWidth !== undefined) return item
    for (const child of item.children ?? []) {
      const found = findText(child,text)
      if (found) return found
    }
    return null
 }
 function fits(control,label) {
    const item = findText(control,label)
    if (!item) {check(false,"missing label " + label); return}
    const pos = item.mapToItem(control,0,0)
    check(!item.truncated && item.paintedWidth <= item.width + 1 && pos.x >= -1
        && pos.x + item.width <= control.width + 1 && pos.y >= -1
        && pos.y + item.paintedHeight <= control.height + 1,
        label + " clipped at " + win.width + "px " + pos + " " + item.width + "/" + item.paintedWidth + " h"+item.height + "/"+control.height)
 }
 Window {
    id:win
    Component.onCompleted: requestActivate()
    width: 320; height: 1000; visible: true; color:Appearance.m3colors.m3surface
    Rectangle { anchors.fill: parent; color: Appearance.m3colors.m3surface }
    ContentPage {
      id: page; anchors.fill:parent
      SecondaryTabBar {
        id: tabs
        SecondaryTabButton { buttonIcon:"desktop_windows"; buttonText:"Bildschirme" }
        SecondaryTabButton { buttonIcon:"power"; buttonText:"Energieverwaltung" }
        SecondaryTabButton { buttonIcon:"light_mode"; buttonText:"Helligkeit" }
      }
      ContentSection {
        id: section
        title: "Bildschirmhelligkeit und Stromversorgung"; icon:"monitor"
        description:"Die Helligkeit der externen Bildschirme lässt sich einzeln einstellen."
        ContentSubsection {
          id: sub
          title:"Einstellungen für die Bildschirmabschaltung"
          tooltip:"Hilfe"
          ConfigSwitch {
            id: toggle
            text:"Bildschirm beim Abspielen von Videos eingeschaltet lassen"
            buttonIcon:"display_settings"
            checked: host.stored
            onCheckedChanged: host.stored = checked
          }
          ConfigSlider { id: slider; text:"Zeigergeschwindigkeit (1,00)";buttonIcon:"mouse"; textWidth: 190; from: 0; to: 2; value: 1 }
          ConfigSpinBox { id: spin; text:"Wartezeit vor dem Ausschalten (Minuten)";icon:"schedule"; value: 15 }
        }
        InfoRow { id:memory; label:"Arbeitsspeicher"; value:"Unbekannt" }
        InfoRow { id:gpu; label:"Grafikkarte"; value:"Grafikadapter mit einer langen Gerätebezeichnung" }
        SettingsActionBar {id: actions; pending:true; applyText:"Änderungen übernehmen"; pendingText:"Änderungen noch nicht übernommen"}
      }
      Item {Layout.preferredHeight:750}
      ConfigSwitch {id:last; text:"Weitere Optionen anzeigen"}
    }
 }
 Timer {
    id: step; interval: 240; running:true; repeat:true
    property int phase: 0
    onTriggered: {
      if (phase <= 2) {
        fits(section,section.title)
        fits(section,section.description)
        fits(sub,sub.title)
        fits(toggle,toggle.text)
        fits(slider,slider.text)
        fits(spin,spin.text)
        for (const row of [memory,gpu]) {
            fits(row,row.label)
            fits(row,row.value)
            const name=findText(row,row.label), entry=findText(row,row.value)
            check(name.x + name.paintedWidth + 4 <= entry.x,"system summary overlap " + row.label)
        }
        fits(actions,actions.pendingText)
        fits(actions,actions.applyText)
        for (let i=0;i<tabs.count;i++) {
           let tab=tabs.itemAt(i), text=findText(tab,tab.buttonText)
           check(tab.Accessible.name === tab.buttonText, "missing tab name")
           if (text?.visible) {
              let p=text.mapToItem(tab,0,0)
              check(p.x>=-1 && p.x+text.paintedWidth<=tab.width+1, "tab overflow "+tab.buttonText)
           }
        }
        if (phase===0) {
            let button=toggle.children[0]
            button.click()
            check(toggle.checked && host.stored,"switch click")
            host.stored=false
            check(!toggle.checked,"switch lost its binding when clicked")
            const indicator = findText(toggle,toggle.text).parent.children.find(item => item.checked !== undefined)
            check(!!indicator && button.nextItemInFocusChain(true) !== indicator,"two tab stops on switch")
        }
        const file=Quickshell.env("CONTROLS_CAPTURE")
        function advance() {
            step.phase++
            if (step.phase===1) win.width=480
            else if (step.phase===2) { win.width=840; Config.options.accessibility.textScale=1.25 }
            else last.children[0].forceActiveFocus(Qt.TabFocusReason)
        }
        if (file) {
            step.stop()
            const fileName = file + "-" + win.width + ".png"
            win.contentItem.grabToImage(image => {image.saveToFile(fileName);advance();step.start()})
        } else advance()
      } else {
        check(last.mapToItem(page,0,last.height).y <= page.height+1,"Tab left focus outside viewport")
        if(!host.issues.length) console.log("CONTROL_LAYOUT_PASS")
        Qt.quit()
      }
    }
 }
}
"""


MOTION_UI = """import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
ShellRoot {
 id: host
 property bool failed: false
 property int writes: 0
 property real sample: 10
 function check(ok, reason) { if (!ok) {failed = true; console.warn(reason)} }
 Window {
    id: win
    visible: true; width: 480; height: 400
    SecondaryTabBar {
      id: tabs; width: 480
      SecondaryTabButton { buttonText:"Start" }
      SecondaryTabButton { buttonText:"Audio" }
      SecondaryTabButton { buttonText:"Sprache" }
      SecondaryTabButton { buttonText:"Geräte" }
    }
    StyledSwitch { id: toggle; y: 70 }
    StyledSlider {
       id: slider; width: 420; y: 120
       from: 0; to: 100; value: host.sample
       onValueChanged: host.writes++
    }
    StyledSlider { id: wave; y: 190; width: 420; value: 0.6; wavy: true }
    StyledProgressBar { id: progress; y: 250; width: 420; value: 0.5; wavy: true }
    RippleButton { id: button; y: 300; width: 180; height: 48; buttonText: "Wiedergabe" }
 }
 Timer {
    id: steps
    interval: 170; running: true; repeat: true
    property int phase: 0
    function waving(parent) {
        return parent.children.some(item => item.item?.animating === true)
    }
    property real initialThumb: 0
    property real offSwitch: 0
    property real onSwitch: 0
    property real firstX: 0
    property real lastX: 0
    onTriggered: {
      const indicator = tabs.background.children.find(item => item.height === 3)
      const ink = button.background.children[0]
      if (phase === 0) {
          firstX = indicator.x
          offSwitch = toggle.indicator.x
          tabs.currentIndex = 3
          toggle.checked = true
          lastX = indicator.x
          onSwitch = toggle.indicator.x
          check(lastX > firstX && onSwitch > offSwitch, "reduced motion must settle immediately")
          tabs.currentIndex = 0
          toggle.checked = false
          Config.options.accessibility.reduceMotion = false
      } else if (phase === 1) {
          interval = 55
          initialThumb = slider.handle.x
          host.writes = 0
          host.sample = 90
          tabs.currentIndex = 3
          toggle.checked = true
          button.startRipple(90, 24)
          check(slider.value === 90 && host.writes === 1, "logical slider value delayed")
          check(slider.handle.x === initialThumb, "slider jumped before the first frame")
      } else if (phase === 2) {
          check(host.writes === 1, "animation sent intermediate settings writes")
          check(slider.handle.x > initialThumb && slider.handle.x < 370, "slider lacks visual interpolation")
          check(toggle.indicator.x > offSwitch && toggle.indicator.x < onSwitch, "switch not transitioning")
          check(indicator.x > firstX && indicator.x < lastX, "tab not transitioning")
          check(indicator.width < 145, "tab indicator stretched across unrelated tabs")
          check(ink.visible, "press feedback absent")
          Config.options.accessibility.reduceMotion = true
          check(!ink.visible, "ink survived motion change")
          check(slider.handle.x > 370 && toggle.indicator.x === onSwitch && indicator.x === lastX,
                "motion change left controls in flight")
          check(!waving(wave.background) && !waving(progress.contentItem), "wave still animates")
          Config.options.accessibility.reduceMotion = false
          check(!ink.visible, "stale press feedback reappeared")
          host.sample = 25
          host.sample = 65
          host.sample = 0
          check(host.writes === 4, "slider should update once per requested value")
          slider.visible = false
          tabs.currentIndex = 1
          tabs.currentIndex = 0
          interval = 320
      } else {
          check(slider.handle.x < 5 && slider.value === 0, "hidden slider left out of sync")
          check(indicator.x === firstX, "rapid tab changes landed on wrong tab")
          check(!ink.visible, "press feedback survived the interrupt")
          check(waving(wave.background) && waving(progress.contentItem), "visible wave should animate")
          check(!slider.background.children.some(item => item.item?.animating !== undefined), "ordinary slider allocated a wave")
          slider.visible = true
          host.sample = 90
          Appearance.gameModeActive = true
          check(slider.handle.x > 370 && !waving(progress.contentItem), "game mode did not settle the controls")
          Appearance.gameModeActive = false
          wave.visible = false
          check(!waving(wave.background), "hidden wave still animates")
          if (!host.failed) console.log("CONTROL_MOTION_PASS")
          Qt.quit()
      }
      phase++
    }
 }
}
"""


class SettingsControlLayout(unittest.TestCase):
    def test_motion(self):
        self.exercise(MOTION_UI, 'CONTROL_MOTION_PASS')

    def test_controls(self):
        self.exercise(UI, 'CONTROL_LAYOUT_PASS')

    def exercise(self, source_ui, expected):
        with tempfile.TemporaryDirectory() as temp:
            r = Path(temp)
            (r/'modules/common/widgets').mkdir(parents=True)
            for file in WIDGETS:
                p = Path('modules/common/widgets', file + '.qml')
                shutil.copyfile(ROOT/p, r/p)
            for p in ['modules/common/Appearance.qml', 'modules/common/functions/ColorUtils.qml',
                      'modules/common/models/AnimatedTabIndexPair.qml']:
                (r/p).parent.mkdir(parents=True,exist_ok=True)
                shutil.copyfile(ROOT/p,r/p)
            (r/'modules/common/functions/FileUtils.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {function isVideoWallpaper(w){return false}}')
            (r/'services').mkdir()
            (r/'services/Fixture.qml').write_text('import QtQuick\nQtObject {}')
            (r/'modules/common/Config.qml').write_text(CONFIG)
            (r/'modules/common/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {function tr(s){return s;}}')
            # Include the real summary rows without starting any device discovery.
            source=(ROOT/'modules/settings/SystemInfoUpdateConfig.qml').read_text()
            row=source[source.index('    component InfoRow:'):source.index('    SecondaryTabBar {')]
            (r/'shell.qml').write_text(source_ui.replace('/* INFO_ROW */',row))
            env = dict(os.environ, QT_QPA_PLATFORM='xcb', QSG_RHI_BACKEND='opengl',LIBGL_ALWAYS_SOFTWARE='1',
                       MESA_SHADER_CACHE_DISABLE='true', II_STANDALONE_APP='1',XDG_CONFIG_HOME=str(r/'config'),
                       XDG_STATE_HOME=str(r/'state'),XDG_CACHE_HOME=str(r/'cache'),XDG_RUNTIME_DIR=str(r/'runtime'))
            (r/'runtime').mkdir(mode=0o700)
            for style in ('Basic','Material'):
                with self.subTest(style=style):
                    env['QT_QUICK_CONTROLS_STYLE'] = style
                    result=subprocess.run(['xvfb-run','-a','quickshell','-p',temp,'--no-color'],env=env,
                                          capture_output=True,text=True,timeout=12)
                    logs=result.stdout+result.stderr
                    self.assertIn(expected, logs, logs)
                    self.assertNotRegex(logs,'Binding loop|TypeError|ReferenceError|WARN scene:')


if __name__ == '__main__':
    unittest.main()
