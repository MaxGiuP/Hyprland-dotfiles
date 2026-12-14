"""Exercise real calculator controls and engines with isolated Qt services."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
LEFT = ROOT / 'modules/ii/sidebarLeft'


def fixture(folder):
    shutil.copy2(LEFT / 'Calculator.qml', folder)
    shutil.copytree(LEFT / 'calculator', folder / 'calculator')

    def module(name, components):
        target = folder / name.replace('.', '/')
        target.mkdir(parents=True, exist_ok=True)
        entries = ['module ' + name]
        for component, body in components.items():
            is_singleton = body.startswith('QtObject')
            entries.append(('singleton ' if is_singleton else '') + f'{component} 1.0 {component}.qml')
            prefix = 'pragma Singleton\n' if is_singleton else ''
            (target / (component + '.qml')).write_text(prefix + 'import QtQuick\n' + body)
        (target / 'qmldir').write_text('\n'.join(entries) + '\n')

    module('Quickshell', {'Quickshell': 'QtObject { property string clipboardText }'})
    module('qs.services', {'Translation': '''QtObject {
        readonly property var locale: Qt.locale("en_US")
        function tr(label) { return label }
    }'''})
    module('qs.modules.common', {'Appearance': '''QtObject {
        property bool reduceMotion: true
        readonly property var font: ({family: {monospace: "monospace", main: "sans-serif"}})
        readonly property var m3colors: ({m3onSurface:"#fcfcfc", m3onSurfaceVariant:"#ccc", m3outline:"#aaa"})
        readonly property var colors: ({
            colLayer1:"#172132", colLayer2:"#223245", colLayer3Base:"#324255",
            colLayer2Hover:"#394656", colPrimary:"#9abcf8", colOnPrimary:"#112233",
            colSecondaryContainer:"#334457", colOnSecondaryContainer:"#cceeff",
            colTertiaryContainer:"#653756", colOnTertiaryContainer:"#ffccee", colError:"#ffaaaa"
        })
    }'''})
    module('qs.modules.common.widgets', {
        'StyledText': 'Text { font.pixelSize: 14; verticalAlignment: Text.AlignVCenter }',
        'MaterialSymbol': 'Text { property int iconSize: 20; font.pixelSize: iconSize }',
    })
    (folder / 'tst_calculator.qml').write_text(TESTS)


TESTS = r'''import QtQuick
import QtTest
import Quickshell

Item {
    id: scene
    width: 700
    height: 970
    Component { id: factory; Calculator {} }
    TestCase {
        name: "CalculatorUI"
        when: windowShown
        property var calc

        function init() {
            calc = createTemporaryObject(factory, scene, {width:520, height:760})
            verify(!!calc)
            calc.forceActiveFocus()
            Quickshell.clipboardText = ""
            polish()
        }
        function polish() {
            // Give nested Loaders and positioners a chance to schedule their layout.
            wait(15)
            waitForPolish(calc)
        }
        function control(name) {
            const item = findChild(calc, name)
            verify(!!item, "Missing " + name)
            return item
        }
        function inside(item) {
            const point = item.mapToItem(calc, 0, 0)
            verify(item.visible && item.width > 0 && item.height > 0,
                   item.objectName + " has no visible area")
            verify(point.x >= -1 && point.x + item.width <= calc.width + 1 &&
                   point.y >= -1 && point.y + item.height <= calc.height + 1,
                   item.objectName + " exceeds " + calc.width + "x" + calc.height)
        }
        function click(name) {
            const button = control(name)
            tryVerify(() => button.visible && button.width > 0 && button.height > 0)
            waitForPolish(calc)
            inside(button)
            verify(button.enabled, "Disabled " + name)
            mouseClick(button, button.width / 2, button.height / 2)
            polish()
        }
        function keys(actions) {
            for (const action of actions) click("key_" + action)
        }
        function mode(name) {
            click("mode_" + name)
            tryCompare(calc, "mode", name)
        }
        function result(value) { compare(calc.result, value) }

        function test_mouse_precedence() {
            mode("standard")
            keys(["2", "+", "3", "*", "4", "="])
            result("20")
            mode("scientific")
            keys(["2", "+", "3", "*", "4", "="])
            result("14")
            keys(["square"])
            result("196")
            keys(["sqrt"])
            result("14")
        }
        function test_menu_layout() {
            mode("scientific")
            const button = control("trig")
            const origin = button.mapToItem(calc, 0, 0)
            click("trig")
            compare(button.mapToItem(calc, 0, 0), origin)
            click("back")
            click("historyToggle")
            compare(button.mapToItem(calc, 0, 0), origin)
        }
        function test_trig_and_second() {
            mode("scientific")
            keys(["3", "0"])
            click("trig")
            click("key_sin")
            verify(Math.abs(Number(calc.result) - 0.5) < 1e-12)
            click("angle")
            keys(["clear", "pi", "/", "2", "="])
            click("trig")
            click("key_sin")
            verify(Math.abs(Number(calc.result) - 1) < 1e-12)
            keys(["clear", "3"])
            click("second")
            keys(["cube"])
            result("27")
        }
        function test_keyboard() {
            keyClick(Qt.Key_2, Qt.AltModifier)
            tryCompare(calc, "mode", "scientific")
            keyClick(Qt.Key_6)
            keyClick(Qt.Key_Asterisk)
            keyClick(Qt.Key_8)
            keyClick(Qt.Key_Backspace)
            keyClick(Qt.Key_7)
            keyClick(Qt.Key_Return)
            result("42")
            keyClick(Qt.Key_3, Qt.AltModifier)
            tryCompare(calc, "mode", "programmer")
            keyClick(Qt.Key_F4)
            keyClick(Qt.Key_F5)
            keyClick(Qt.Key_F)
            keyClick(Qt.Key_F)
            result("FF")
            keyClick(Qt.Key_F6)
            result("-1")
            keyClick(Qt.Key_F9)
            result("1")
            keyClick(Qt.Key_F9)
            result("-1")
            keyClick(Qt.Key_F7)
            result("377")
            keyClick(Qt.Key_F8)
            result("11111111")
            keyClick(Qt.Key_1, Qt.AltModifier)
            tryCompare(calc, "mode", "standard")
            keyClick(Qt.Key_5)
            keyClick(Qt.Key_Plus)
            keyClick(Qt.Key_4)
            keyClick(Qt.Key_Enter)
            result("9")
        }
        function test_word_sizes() {
            mode("programmer")
            calc.forceActiveFocus()
            keyClick(Qt.Key_F5)
            for (const [size, key] of [[8, Qt.Key_F4], [16, Qt.Key_F3],
                                       [32, Qt.Key_F2], [64, Qt.Key_F12]]) {
                keyClick(key)
                compare(calc.display.width, size)
                calc.press("clear")
                for (let i = 0; i < size/4; ++i) calc.press("F")
                result("F".repeat(size/4))
                keyClick(Qt.Key_F6)
                result("-1")
                keyClick(Qt.Key_F5)
            }
        }
        function test_shift_menu() {
            mode("programmer")
            keyClick(Qt.Key_F4)
            click("shiftMenu")
            click("key_shift:1")
            keys(["1", "sign", "ushr", "1", "="])
            result("127")
            click("shiftMenu")
            click("key_shift:3")
            keys(["clear", "1", "rcr"])
            result("0")
            verify(control("carry").selected)
        }
        function test_memory_shortcuts() {
            mode("scientific")
            verify(!control("key_mr").enabled)
            keyClick(Qt.Key_7)
            keyClick(Qt.Key_M, Qt.ControlModifier)
            verify(control("key_mr").enabled)
            keyClick(Qt.Key_P, Qt.ControlModifier)
            keyClick(Qt.Key_Escape)
            result("0")
            keyClick(Qt.Key_R, Qt.ControlModifier)
            result("14")
            keyClick(Qt.Key_Q, Qt.ControlModifier)
            keyClick(Qt.Key_R, Qt.ControlModifier)
            result("0")
            keyClick(Qt.Key_L, Qt.ControlModifier)
            verify(!control("key_mr").enabled)
        }
        function test_programmer_operations() {
            mode("programmer")
            keys(["1", "0", "sign"])
            result("-10")
            keys(["sign", "xor", "3", "="])
            result("9")
            keys(["shl", "2", "="])
            result("36")
            click("base_8")
            result("44")
            verify(!control("key_8").enabled)
            verify(!control("key_9").enabled)
            verify(control("key_7").enabled)
        }
        function test_programmer_bits() {
            mode("programmer")
            click("base_16")
            keys(["F", "F"])
            click("base_10")
            result("255")
            click("wordSize")
            click("wordSize")
            click("wordSize")
            result("-1")
            click("base_2")
            verify(!control("key_2").enabled)
            verify(!control("key_F").enabled)
            verify(control("key_1").enabled)
            click("base_10")
            click("bitsToggle")
            verify(!control("bit_8").enabled)
            verify(control("bit_0").selected)
            click("bit_0")
            result("-2")
            verify(!control("bit_0").selected)
            click("bit_7")
            result("126")
        }
        function test_qword_high_bit() {
            mode("programmer")
            click("bitsToggle")
            click("bit_63")
            result("-9223372036854775808")
            click("bit_0")
            result("-9223372036854775807")
            click("copyDisplay")
            compare(Quickshell.clipboardText, "-9223372036854775807")
            click("base_16")
            result("8000000000000001")
        }
        function test_clipboard_and_history() {
            mode("scientific")
            keys(["9", "*", "9", "="])
            result("81")
            verify(calc.history.length > 0)
            click("copyDisplay")
            compare(Quickshell.clipboardText, "81")
            keys(["clear"])
            Quickshell.clipboardText = "125"
            click("pasteDisplay")
            result("125")
            const size = calc.history.length
            const stored = JSON.parse(JSON.stringify(calc.snapshot()))
            keys(["+", "2", "="])
            mode("programmer")
            calc.restore(stored)
            compare(calc.mode, "scientific")
            result("125")
            compare(calc.history.length, size)
            mode("programmer")
            click("historyToggle")
            click("history_0")
            compare(calc.mode, "scientific")
            result("81")
            keyClick(Qt.Key_H, Qt.ControlModifier)
            polish()
            click("clearHistory")
            compare(calc.history.length, 0)
            verify(!control("clearHistory").enabled)
        }
        function test_wide_tile() {
            calc.width = 2548
            calc.height = 687
            polish()
            const seven = control("key_7")
            inside(seven)
            verify(seven.width < 3.5 * seven.height, "Stretched landscape keypad")
            inside(control("key_="))
        }
        function test_history_dock() {
            scene.width = 1050
            calc.width = 990
            calc.height = 840
            polish()
            keys(["5", "+", "2", "="])
            const key = control("key_7")
            tryVerify(() => !!findChild(calc, "history_0"))
            const entry = control("history_0")
            inside(entry)
            verify(entry.mapToItem(calc, 0, 0).x > key.mapToItem(calc, key.width, 0).x)
            keys(["clear"])
            click("history_0")
            result("7")
            click("historyToggle")
            verify(!findChild(calc, "history_0"))
            click("historyToggle")
            calc.width = 365
            calc.height = 950
            polish()
            tryVerify(() => !!findChild(calc, "history_0"))
            inside(control("history_0"))
            verify(control("history_0").mapToItem(calc, 0, 0).y > key.mapToItem(calc, 0, key.height).y)
            calc.height = 650
            polish()
            verify(!findChild(calc, "history_0"))
            scene.width = 700
        }
        function test_pending_programmer_restore() {
            mode("programmer")
            click("base_16")
            keys(["A", "B", "+"])
            const saved = JSON.parse(JSON.stringify(calc.snapshot()))
            keys(["clear"])
            click("base_10")
            calc.restore(saved)
            keys(["5", "="])
            result("B0")
        }
        function test_responsive_data() {
            return [{tag:"narrow", w:320,h:740}, {tag:"minimum",w:440,h:620},
                    {tag:"window",w:520,h:760}, {tag:"expanded",w:660,h:950}]
        }
        function test_responsive(data) {
            calc.width = data.w
            calc.height = data.h
            polish()
            for (const name of ["standard", "scientific", "programmer"]) {
                mode(name)
                const buttons = ["mode_standard", "mode_scientific", "mode_programmer",
                                 "key_0", "key_1", "key_2", "key_3", "key_4", "key_5",
                                 "key_6", "key_7", "key_8", "key_9", "key_+", "key_="]
                if (name === "programmer")
                    buttons.push("base_16", "base_10", "base_8", "base_2", "bitsToggle", "wordSize")
                if (name === "scientific")
                    buttons.push("angle", "trig", "second", "key_square", "key_sqrt")
                const seen = []
                for (const id of buttons) {
                    const item = control(id)
                    inside(item)
                    const box = item.mapToItem(calc, 0, 0, item.width, item.height)
                    for (const prior of seen) {
                        const p = prior.box
                        const dx = Math.min(p.x + p.width, box.x + box.width) - Math.max(p.x, box.x)
                        const dy = Math.min(p.y + p.height, box.y + box.height) - Math.max(p.y, box.y)
                        verify(dx <= 1 || dy <= 1, id + " overlaps " + prior.id)
                    }
                    seen.push({id, box})
                }
            }
            click("bitsToggle")
            for (let i = 0; i < 64; ++i) inside(control("bit_" + i))
            click("bit_63")
            click("base_2")
            const readout = control("readout")
            inside(readout)
            compare(readout.text.replace(/\s/g, ""), "1" + "0".repeat(63))
            verify(!readout.truncated && readout.paintedWidth <= readout.width + 1 &&
                   readout.paintedHeight <= readout.height + 1, "64-bit result clipped")
        }
    }
}
'''


def test_calculator_ui():
    with tempfile.TemporaryDirectory(prefix='calculator-ui-') as temp:
        root = Path(temp)
        fixture(root)
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                   QT_QUICK_CONTROLS_STYLE='Basic', QML_IMPORT_PATH=temp,
                   XDG_CONFIG_HOME=str(root / 'config'), XDG_CACHE_HOME=str(root / 'cache'))
        runner = '/usr/lib/qt6/bin/qmltestrunner'
        run = subprocess.run([runner, '-import', temp, '-input', temp, '-o', '-,txt'],
                             env=env, capture_output=True, text=True, timeout=40)
        report = run.stdout + run.stderr
        print(report)
        assert not run.returncode and 'QWARN' not in report, report


if __name__ == '__main__':
    test_calculator_ui()
