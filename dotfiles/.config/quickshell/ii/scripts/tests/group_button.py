"""Exercise real pointer and keyboard delivery to grouped controls with inert actions."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class GroupButtonInput(unittest.TestCase):
    def test_hold_routes_only_one_action(self):
        with tempfile.TemporaryDirectory() as temp:
            fixture = Path(temp)
            def put(file, text):
                target = fixture/file
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(text)

            put('qs/modules/common/qmldir', 'module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\n')
            put('qs/modules/common/Appearance.qml', '''pragma Singleton
import QtQuick
QtObject {
    property bool reduceMotion: false
    property var rounding: ({small:8})
    property var colors: ({colPrimary:"#665588",colPrimaryHover:"#554477",colPrimaryActive:"#332244",
        colLayer1Hover:"#cccccc",colLayer1Active:"#999999",colSecondary:"#ddee44"})
    property Component numberTween: Component { NumberAnimation { duration: 80 } }
    property Component colorTween: Component { ColorAnimation { duration: 80 } }
    property var animation: ({clickBounce:{numberAnimation:numberTween},
        elementMoveFast:{numberAnimation:numberTween,colorAnimation:colorTween}})
}''')
            put('qs/modules/common/functions/qmldir','module qs.modules.common.functions\nsingleton ColorUtils 1.0 ColorUtils.qml\n')
            put('qs/modules/common/functions/ColorUtils.qml','''pragma Singleton
import QtQuick
QtObject {
    function transparentize(color, amount) { return Qt.alpha(color, 1 - amount) }
    function bestTextColor(color) { return "black" }
}''')
            widgets = 'qs/modules/common/widgets/'
            put(widgets + 'qmldir', 'module qs.modules.common.widgets\nGroupButton 1.0 GroupButton.qml\nAnimatedValue 1.0 AnimatedValue.qml\nStyledText 1.0 StyledText.qml\n')
            put(widgets + 'StyledText.qml', 'import QtQuick\nText {}')
            for name in ['GroupButton.qml', 'AnimatedValue.qml']:
                shutil.copyfile(ROOT/'modules/common/widgets'/name, fixture/widgets/name)
            put('tst_groups.qml','''import QtQuick
import QtQuick.Layouts
import QtTest
import qs.modules.common
import qs.modules.common.widgets

TestCase {
    id: test
    name: "GroupButtonInput"
    visible: true
    when: windowShown
    width: 400; height: 200
    property int primary: 0
    property int secondary: 0
    RowLayout {
        property int clickIndex: -1
        width: 200
        GroupButton {
            id: coffee
            baseWidth: 98; baseHeight: 52
            buttonText: "Keep awake"
            onClicked: test.primary++
            mouseArea.pressAndHoldInterval: 60
        }
        GroupButton {
            id: bluetooth
            baseWidth: 98; baseHeight: 52
            buttonText: "Bluetooth"
            onClicked: test.primary++
            altAction: () => test.secondary++
            mouseArea.pressAndHoldInterval: 60
        }
    }
    function init() {
        primary = 0
        secondary = 0
        Appearance.reduceMotion = false
    }
    function test_noMenuHold() {
        const x = bluetooth.x
        mousePress(coffee,30,20,Qt.LeftButton)
        wait(125)
        compare(primary,0)
        compare(bluetooth.x,x)
        mouseRelease(coffee,30,20,Qt.LeftButton)
        compare(primary,1)
        verify(!coffee.down)
    }
    function test_alternateHold() {
        mousePress(bluetooth,30,20,Qt.LeftButton)
        tryCompare(test,"secondary",1)
        mouseRelease(bluetooth,30,20,Qt.LeftButton)
        compare(primary,0)
        compare(secondary,1)
        verify(!bluetooth.down)
        mouseClick(bluetooth,30,20,Qt.LeftButton)
        compare(primary,1)
        compare(secondary,1)
    }
    function test_rightHold() {
        mousePress(bluetooth,30,20,Qt.RightButton)
        wait(125)
        mouseRelease(bluetooth,30,20,Qt.RightButton)
        compare(secondary,1)
        compare(primary,0)
    }
    function test_keyboard() {
        bluetooth.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Space)
        compare(primary,1)
        keyClick(Qt.Key_Menu)
        keyClick(Qt.Key_F10,Qt.ShiftModifier)
        compare(secondary,2)
        compare(primary,1)
    }
    function test_cancel() {
        mousePress(coffee,30,20,Qt.LeftButton)
        mouseMove(coffee,-20,20)
        mouseRelease(coffee,-20,20,Qt.LeftButton)
        verify(!coffee.down)
        compare(primary,0)
    }
}''')
            for style in ("Basic","Material"):
                with self.subTest(style=style):
                    result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', temp],
                        env=dict(os.environ, QML_IMPORT_PATH=temp, QT_QUICK_BACKEND='software',
                            QT_QUICK_CONTROLS_STYLE=style, QT_QPA_PLATFORM='offscreen'),
                        text=True,capture_output=True,timeout=12)
                    output = result.stdout + result.stderr
                    self.assertEqual(result.returncode, 0, output)
                    self.assertNotIn('QWARN', output)


if __name__ == '__main__':
    unittest.main()
