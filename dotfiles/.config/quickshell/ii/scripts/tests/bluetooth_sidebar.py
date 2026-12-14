#!/usr/bin/env python3
"""Exercise the sidebar and real Qt controls offscreen without touching BlueZ."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SIDEBAR = ROOT / 'modules/ii/sidebarRight/bluetoothDevices'
WIDGETS = ROOT / 'modules/common/widgets'


class BluetoothSidebar(unittest.TestCase):
    def test_device_rows(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            for source in [SIDEBAR / 'BluetoothDeviceItem.qml', SIDEBAR / 'BluetoothDialog.qml',
                           SIDEBAR.parent / 'SidebarDialog.qml', *[
                WIDGETS / f'{name}.qml' for name in ('DialogButton', 'RippleButton', 'WindowDialogButtonRow',
                                                     'WindowDialogSeparator', 'WindowDialogTitle')
            ]]:
                qml = '\n'.join(line for line in source.read_text().splitlines()
                                if not line.startswith(('import qs', 'import Quickshell')))
                qml = qml.replace('required property BluetoothDevice modelData', 'required property var modelData')
                qml = qml.replace('model: ScriptModel {\n                    values: BluetoothStatus.enabled ? BluetoothStatus.friendlyDeviceList : []\n                }',
                                  'model: BluetoothStatus.enabled ? BluetoothStatus.friendlyDeviceList : []')
                (folder / source.name).write_text(qml)
            (folder / 'StyledFlickable.qml').write_text('import QtQuick\nFlickable {}')
            (folder / 'StyledIndeterminateProgressBar.qml').write_text(
                'import QtQuick.Controls\nProgressBar {}')
            service = (ROOT / 'services/BluetoothStatus.qml').read_text()
            ordering = service[service.index('    function sortFunction'):service.index('    IpcHandler')]
            (folder / 'StyledText.qml').write_text('import QtQuick\nText { font.pixelSize: 15 }')
            (folder / 'MaterialSymbol.qml').write_text('import QtQuick\nText { property real iconSize: 20; font.pixelSize: iconSize; width: iconSize }')
            singletons = {
                'Translation': 'function tr(s) { return s }',
                'Icons': 'function getBluetoothDeviceMaterialSymbol(icon) { return "♪" }',
                'ColorUtils': 'function transparentize(c) { return c } function bestTextColor(c) { return "white" }',
                'BluetoothDeviceState': 'enum State { Disconnected, Connected, Disconnecting, Connecting }',
                'BluetoothStatus': '''
 id: root
 property bool enabled: true
 property var activeAdapter: null
 property var devices: []
''' + ordering,
                'Appearance': '''
 property bool reduceMotion: false
 property bool disableVariableFonts: true
 property var sizes: ({hyprlandGapsOut: 5})
 property var font: ({family: {title:"Sans"}, pixelSize: {smaller: 12, small: 15, larger: 20, title: 22}})
 property var colors: ({
     colOutline:"grey", colScrim:"black", colLayer1Hover:"white", colLayer1Active:"blue", colLayer3:"white", colLayer3Hover:"grey",
     colLayer3Active:"cyan", colOnLayer3:"black", colOnSurface:"black", colOnSurfaceVariant:"black",
     colPrimary:"blue", colPrimaryHover:"navy", colPrimaryActive:"blue", colOnPrimary:"white",
     colPrimaryContainer:"cyan", colOnPrimaryContainer:"navy", colSecondaryContainer:"grey",
     colOnSecondaryContainer:"black", colSubtext:"grey", colError:"red", colErrorHover:"red",
     colErrorActive:"red", colOnError:"white"
 })
 property var m3colors: ({m3outline: "grey", m3surfaceContainerHigh: "white"})
 property var rounding: ({screenRounding: 20, large: 24, small: 8, full: 999})
 property var animationCurves: ({standardDecel: [0,0,1,1,1,1]})
 property QtObject animation: QtObject {
   property QtObject elementMoveEnter: QtObject { property int type: Easing.Linear }
   property QtObject elementMoveFast: QtObject {
     property int duration: Appearance.reduceMotion ? 0 : 60
     property Component numberAnimation: Component { NumberAnimation { duration: Appearance.animation.elementMoveFast.duration } }
     property Component colorAnimation: Component { ColorAnimation { duration: Appearance.animation.elementMoveFast.duration } }
   }
   property QtObject elementMove: elementMoveFast
 }'''
            }
            with (folder / 'qmldir').open('w') as metadata:
                for name, source in singletons.items():
                    metadata.write(f'singleton {name} 1.0 {name}.qml\n')
                    (folder / f'{name}.qml').write_text(
                        'pragma Singleton\nimport QtQuick\nQtObject {\n' + source + '\n}')
            (folder / 'tst_device.qml').write_text(ROW_TESTS)
            result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-o', '-,txt', '-input', str(folder)],
                                    env=dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software'),
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20, text=True)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertNotIn('QWARN', result.stdout, result.stdout)


ROW_TESTS = '''import QtQuick
import QtTest
import "."
TestCase {
    width: 350
    height: 450
    visible: true
    when: windowShown
    name: "BluetoothSidebar"
    component Device: QtObject {
        property string name: "A very long device name that must be elided on a narrow sidebar"
        property string icon: ""
        property bool connected: state === BluetoothDeviceState.Connected
        property bool paired: true
        property bool pairing: false
        property bool batteryAvailable: false
        property int state: BluetoothDeviceState.Disconnected
        property int attempts: 0
        function connect() { attempts++ }
        function disconnect() { attempts++ }
        function pair() { attempts++ }
        function forget() { attempts++ }
    }
    Device { id: headset }
    Device { id: other }
    Column {
        id: rows
        width: parent.width
        BluetoothDeviceItem { id: row; width: parent.width; device: headset }
        BluetoothDeviceItem { id: next; width: parent.width; device: other }
    }
    function init() {
        Appearance.reduceMotion = false
        BluetoothStatus.enabled = true
        row.device = null
        findChild(row, "actionDeadline").interval = 25000
        headset.state = BluetoothDeviceState.Disconnected
        headset.attempts = 0
        headset.paired = true
        headset.pairing = false
        row.device = headset
        row.expanded = true
        rows.width = 350
        wait(130)
    }
    Component {
        id: panel
        BluetoothDialog { width: 310; height: 350; show: true }
    }
    function test_dialogPlacementAndReordering() {
        BluetoothStatus.devices = [other, headset]
        const dialog = createTemporaryObject(panel, this)
        verify(!!dialog)
        wait(130)
        const viewport = findChild(dialog, "bluetoothViewport")
        verify(!!viewport)
        const list = findChild(dialog, "bluetoothRows")
        verify(!!list)
        compare(list.count, 2)
        list.itemAt(0).expanded = true
        list.itemAt(1).expanded = true
        wait(120)
        verify(list.itemAt(1).y >= list.itemAt(0).height)
        verify(viewport.contentHeight > viewport.height)
        viewport.contentY = viewport.contentHeight - viewport.height
        const bottom = list.itemAt(1).mapToItem(viewport, 0, list.itemAt(1).height)
        verify(bottom.y <= viewport.height + 1)
        headset.state = BluetoothDeviceState.Connected
        wait(60)
        compare(list.count, 2)
        compare(list.itemAt(0).device, headset)
        compare(list.itemAt(1).device, other)
        verify(list.itemAt(1).y >= list.itemAt(0).height)
        BluetoothStatus.devices = []
        tryCompare(list, "count", 0)
    }
    function test_clickImmediateAndSuccess() {
        const button = findChild(row, "connectionAction")
        verify(!!button, "Missing connection action")
        mouseClick(button)
        compare(headset.attempts, 1)
        compare(row.statusText, "Connecting…")
        verify(!button.enabled)
        const indicator = findChild(row, "pendingIndicator")
        verify(indicator.visible)
        tryVerify(() => indicator.rotation > 0)
        button.click()
        compare(headset.attempts, 1)
        headset.state = BluetoothDeviceState.Connecting
        headset.state = BluetoothDeviceState.Connected
        tryCompare(row, "busy", false)
        compare(row.statusText, "Connected")
        tryCompare(indicator, "rotation", 0)
        button.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Space)
        compare(row.statusText, "Disconnecting…")
        headset.state = BluetoothDeviceState.Disconnected
        tryCompare(row, "statusText", "Paired")
    }
    function test_failureRetryAndRemoval() {
        const button = findChild(row, "connectionAction")
        verify(!!button)
        button.click()
        headset.state = BluetoothDeviceState.Connecting
        headset.state = BluetoothDeviceState.Disconnected
        tryCompare(row, "busy", false)
        verify(row.failedAction.length > 0)
        button.click()
        compare(headset.attempts, 2)
        compare(row.statusText, "Connecting…")
        row.device = other
        compare(row.busy, false)
        compare(row.failedAction, "")
    }
    function test_overdueNativeStateIsAuthoritative() {
        const button = findChild(row, "connectionAction")
        const timer = findChild(row, "actionDeadline")
        const icon = findChild(row, "pendingIndicator")
        timer.interval = 60
        button.click()
        headset.state = BluetoothDeviceState.Connecting
        wait(140)
        compare(row.statusText, "Still connecting…")
        verify(row.busy && !button.enabled && !timer.running)
        verify(button.buttonText !== "Retry")
        compare(icon.rotation, 0)
        wait(60)
        compare(icon.rotation, 0)
        headset.state = BluetoothDeviceState.Connected
        tryCompare(row, "statusText", "Connected")
        verify(button.enabled)
        button.click()
        headset.state = BluetoothDeviceState.Disconnecting
        wait(140)
        compare(row.statusText, "Still disconnecting…")
        headset.state = BluetoothDeviceState.Connected
        tryCompare(button, "buttonText", "Retry")
        verify(button.enabled)
    }
    function test_externalConnectionAfterFailure() {
        const button = findChild(row, "connectionAction")
        findChild(row, "actionDeadline").interval = 60
        button.click()
        tryCompare(button, "buttonText", "Retry")
        headset.state = BluetoothDeviceState.Connecting
        compare(row.statusText, "Connecting…")
        verify(button.buttonText !== "Retry")
        wait(140)
        compare(row.statusText, "Still connecting…")
        headset.state = BluetoothDeviceState.Connected
        tryCompare(row, "statusText", "Connected")
        verify(button.enabled)
    }
    function test_timeoutAndPowerOff() {
        const button = findChild(row, "connectionAction")
        verify(!!button)
        const timeout = findChild(row, "actionDeadline")
        timeout.interval = 40
        button.click()
        tryCompare(row, "busy", false)
        verify(row.failedAction.length > 0)
        button.click()
        BluetoothStatus.enabled = false
        compare(row.busy, false)
        compare(row.failedAction, "")
        verify(!button.enabled)
    }
    function test_externalPairingReducedMotion() {
        Appearance.reduceMotion = true
        headset.paired = false
        headset.pairing = true
        compare(row.statusText, "Pairing…")
        const indicator = findChild(row, "pendingIndicator")
        verify(!!indicator)
        wait(120)
        compare(indicator.rotation, 0)
        headset.pairing = false
        tryCompare(row, "busy", false)
    }
    function test_narrowNamesAndMotion() {
        rows.width = 222
        for (let i = 0; i < 3; ++i) {
            row.expanded = !row.expanded
            for (let frame = 0; frame < 6; ++frame) {
                wait(16)
                verify(next.y + 1 >= row.y + row.height, "Rows overlap while expanding")
            }
        }
        row.expanded = true
        wait(125)
        const button = findChild(row, "connectionAction")
        verify(!!button)
        const bottom = button.mapToItem(row, button.width, button.height)
        verify(bottom.x <= row.width && bottom.y <= row.height)
        const label = findChild(row, "deviceName")
        verify(label.truncated)
        verify(label.mapToItem(row, label.width, 0).x < row.width)
    }
}
'''

if __name__ == '__main__':
    unittest.main()
