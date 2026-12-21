#!/usr/bin/env python3
"""Offscreen Qt regression checks against live sidebar dialog QML."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

class DialogFit(unittest.TestCase):
    def test_real_dialog_is_bounded_and_last_option_scrollable(self):
        path = ROOT / 'modules/ii/sidebarRight/SidebarDialog.qml'
        if not path.exists():
            path = ROOT / 'modules/common/widgets/WindowDialog.qml'
        source = '\n'.join(line for line in path.read_text().splitlines()
                           if not line.startswith('import qs') and not line.startswith('import Quickshell'))
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            (folder / 'Dialog.qml').write_text(source)
            (folder / 'qmldir').write_text('singleton Appearance 1.0 Appearance.qml\nsingleton ColorUtils 1.0 ColorUtils.qml\n')
            (folder / 'Appearance.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
 property bool reduceMotion: false
 property var font: ({pixelSize: {normal: 14, larger: 22}})
 property var colors: ({colScrim: "#80000000", colPrimary: "#ffffff", colPrimaryHover: "#eeeeee", colPrimaryActive: "#dddddd", colLayer1Hover: "#333333", colLayer1Active: "#444444", colOnLayer1: "#ffffff", colSecondaryContainer: "#222222", colSecondaryContainerHover: "#333333", colSecondaryContainerActive: "#444444", colOnSecondaryContainer: "#ffffff", colOnSurfaceVariant: "#ffffff", colOnLayer3: "#ffffff", colLayer3Hover: "#333333", colLayer3Active: "#444444", colLayer3: "#222222"})
 property var m3colors: ({m3surfaceContainerHigh: "#333333", m3onSecondaryContainer: "#ffffff"})
 property var rounding: ({screenRounding: 20, large: 24, small: 8, full: 999})
 property var sizes: ({hyprlandGapsOut: 5})
 property var animationCurves: ({standardDecel: [0,0,1,1,1,1], emphasizedDecel: [0,0,1,1,1,1], emphasizedAccel: [0,0,1,1,1,1]})
 property QtObject animation: QtObject {
  property QtObject elementMoveEnter: QtObject { property int type: Easing.Linear; property var bezierCurve: [0,0,1,1,1,1] }
  property QtObject elementMove: QtObject { property int duration: Appearance.reduceMotion ? 0 : 80; property int type: Easing.Linear; property var bezierCurve: [0,0,1,1,1,1] }
  property QtObject elementMoveFast: QtObject {
   property int duration: Appearance.reduceMotion ? 0 : 80
   property int type: Easing.Linear
   property var bezierCurve: [0,0,1,1,1,1]
   property Component colorAnimation: Component { ColorAnimation { duration: Appearance.animation.elementMoveFast.duration } }
   property Component numberAnimation: Component { NumberAnimation { duration: Appearance.animation.elementMoveFast.duration } }
  }
 }
 property Component factory: Component { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 80 } }
 property Component numberFactory: Component { NumberAnimation { duration: Appearance.reduceMotion ? 0 : 80 } }
}''')
            (folder / 'ColorUtils.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function transparentize(c) { return "transparent" } function bestTextColor(c) { return "white" } }')
            (folder / 'tst_fit.qml').write_text('''import QtQuick
import QtQuick.Layouts
import QtTest
import "."
TestCase {
 visible: true
 name: "SidebarDialogFit"
 width: 320; height: 400
 when: windowShown
 Dialog {
  id: dialog; anchors.fill: parent; backgroundHeight: 600; show: true
  Rectangle { Layout.fillWidth: true; implicitHeight: 700; color: "red" }
  Rectangle { objectName: "lastOption"; Layout.fillWidth: true; implicitHeight: 40; color: "blue" }
 }
 function test_exitTransitionKeepsDialogVisible() {
  wait(100)
  dialog.show = false
  verify(dialog.visible, "dialog unloaded before normal fade-out")
  wait(120)
  verify(!dialog.visible)
  dialog.show = true
  wait(120)
 }
 function test_reduceMotionSkipsExitTransition() {
  Appearance.reduceMotion = true
  dialog.show = false
  wait(1)
  verify(!dialog.visible, "Reduce motion still animates the dialog exit")
  dialog.show = true
  Appearance.reduceMotion = false
  wait(120)
 }
 function test_surfaceFitsContainer() {
  wait(50)
  const surface = findChild(dialog, "dialogSurface") || dialog.children[1]
  verify(surface.width <= dialog.width - 16, "dialog wider than sidebar")
  verify(surface.height <= dialog.height - 16, "600px dialog exceeds small container")
  verify(surface.y >= 8 && surface.y + surface.height <= dialog.height - 8, "surface spills outside container")
 }
 function test_lastOptionReachable() {
  const viewport = findChild(dialog, "dialogViewport")
  verify(viewport !== null, "dialog needs a scrollable content viewport")
  verify(viewport.contentHeight > viewport.height)
  viewport.contentY = viewport.contentHeight - viewport.height
  const last = findChild(dialog, "lastOption")
  const bottom = last.mapToItem(viewport, 0, last.height).y
  verify(bottom <= viewport.height + 1 && bottom > 0, "final option unreachable")
 }
}''')
            for name in ['RippleButton', 'NavigationRailButton', 'IconToolbarButton', 'ToolbarButton']:
                widget = (ROOT / f'modules/common/widgets/{name}.qml').read_text()
                widget = '\n'.join(line for line in widget.splitlines() if not line.startswith('import qs'))
                (folder / f'{name}.qml').write_text(widget)
            (folder / 'StyledText.qml').write_text('import QtQuick\nText {}')
            (folder / 'MaterialSymbol.qml').write_text('import QtQuick\nText { property real iconSize: 24; property real fill: 0; property bool animateChange: false; font.pixelSize: iconSize }')
            (folder / 'PointingHandInteraction.qml').write_text('import QtQuick\nItem {}')
            (folder / 'StyledToolTip.qml').write_text('import QtQuick\nItem { property string text; property bool extraVisibleCondition }')
            (folder / 'tst_controls.qml').write_text('''import QtQuick
import QtQuick.Controls
import QtTest
import "."
TestCase {
 visible: true
 name: "SharedButtonAccessibility"
 width: 500; height: 400
 when: windowShown
 RippleButton { id: ripple; width: 100; height: 50; buttonText: "Activate" }
 TabBar { y: 80; width: 200
  NavigationRailButton { id: rail; buttonText: "Settings"; buttonIcon: "settings" }
 }
 IconToolbarButton { id: toolbar; y: 200; width: 40; height: 40; text: "volume_up" }
 function test_keyboardFocus() {
  ripple.forceActiveFocus(Qt.TabFocusReason)
  verify(ripple.visualFocus)
  compare(ripple.Accessible.name, "Activate")
  rail.forceActiveFocus(Qt.TabFocusReason)
  verify(rail.visualFocus)
  compare(rail.Accessible.name, "Settings")
  toolbar.forceActiveFocus(Qt.TabFocusReason)
  verify(toolbar.visualFocus)
  compare(toolbar.Accessible.name, "volume up")
 }
 function test_railTextScale() {
  Appearance.font = {pixelSize: {normal: 32}}
  wait(1)
  verify(rail.implicitHeight >= 80, "scaled rail label clips below fixed height")
 }
}''')
            volume = (ROOT / 'modules/ii/sidebarRight/volumeMixer/VolumeDialogContent.qml').read_text()
            volume = '\n'.join(line for line in volume.splitlines() if not line.startswith('import qs') and not line.startswith('import Quickshell'))
            (folder / 'VolumeDialogContent.qml').write_text(volume)
            with (folder / 'qmldir').open('a') as metadata:
                metadata.write('singleton Audio 1.0 Audio.qml\nsingleton Translation 1.0 Translation.qml\nsingleton MaterialShape 1.0 MaterialShape.qml\n')
            (folder / 'Audio.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
 property var outputAppNodes: []
 property var inputAppNodes: []
 property var selectableOutputDevices: Array.from({length:30}, (_, i) => ({name: "Device " + i}))
 property var selectableInputDevices: selectableOutputDevices
 property int chosenIndex: -1
 function friendlyDeviceName(node) { return node.name }
 function isCurrentDefaultSink(node) { return node === selectableOutputDevices[0] }
 function isCurrentDefaultSource(node) { return isCurrentDefaultSink(node) }
 function setDefaultSink(node) { chosenIndex = Number(node.name.split(" ")[1]) }
 function setDefaultSource(node) { setDefaultSink(node) }
}''')
            (folder / 'Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function tr(text) { return text } }')
            (folder / 'MaterialShape.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { enum Shape { Cookie7Sided } }')
            (folder / 'StyledFlickable.qml').write_text('import QtQuick\nFlickable {}')
            (folder / 'StyledScrollBar.qml').write_text('import QtQuick.Controls\nScrollBar {}')
            (folder / 'VolumeMixerEntry.qml').write_text('import QtQuick\nItem { property var node }')
            (folder / 'PagePlaceholder.qml').write_text('import QtQuick\nItem { property string icon; property string title; property int shape }')
            combo = (ROOT / 'modules/common/widgets/StyledComboBox.qml').read_text()
            combo = '\n'.join(line for line in combo.splitlines() if not line.startswith('import qs'))
            (folder / 'StyledComboBox.qml').write_text(combo)
            (folder / 'StyledRectangularShadow.qml').write_text('import QtQuick\nItem { property Item target }')
            (folder / 'tst_audio.qml').write_text('''import QtQuick
import QtQuick.Controls
import QtTest
import "."
TestCase {
 visible: true
 id: container
 name: "AudioDropdownSmallDisplay"
 width: 350; height: 465
 when: windowShown
 VolumeDialogContent { id: content; y: 285; width: 350; height: 170; isSink: true }
 function test_lastDeviceAndBounds() {
  const selector = content.children.find(child => child.popup !== undefined)
  verify(selector !== undefined)
  mouseClick(selector, selector.width / 2, selector.height / 2)
  tryCompare(selector.popup, "opened", true)
  wait(30)
  const top = selector.popup.contentItem.mapToItem(container, 0, -selector.popup.topPadding).y
  verify(top >= 8)
  verify(top + selector.popup.height <= container.height - 8, "audio popup spills below the available area")
  const list = selector.popup.contentItem
  keyClick(Qt.Key_End)
  tryVerify(() => list.contentY > 0, 500, "last audio option must be scroll-reachable")
  keyClick(Qt.Key_Return)
  compare(Audio.chosenIndex, 29)
 }
}''')
            result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', tmp, '-o', '-,txt'], env={**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QT_LOGGING_RULES': ''}, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertNotIn('QWARN', result.stdout + result.stderr, 'offscreen fixture must not mask QML runtime warnings')
            print(result.stdout, end='')

if __name__ == '__main__':
    unittest.main()
