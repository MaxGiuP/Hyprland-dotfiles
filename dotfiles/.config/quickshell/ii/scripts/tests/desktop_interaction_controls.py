#!/usr/bin/env python3
"""Executable JS popup positioning plus source accessibility/motion contracts."""
from pathlib import Path
import re
import unittest
from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine
ROOT = Path(__file__).resolve().parents[2]
APP = QCoreApplication.instance() or QCoreApplication([])

def read(path):
    return (ROOT / path).read_text()

class DesktopInteraction(unittest.TestCase):
    def test_audio_dropdown_fits_1080p_and_small_containers(self):
        helper = ROOT / 'modules/ii/sidebarRight/DialogGeometry.js'
        engine = QJSEngine()
        if helper.exists():
            source = helper.read_text().replace('.pragma library', '')
        else:
            old = read('modules/common/widgets/StyledComboBox.qml')
            y = re.search(r'popup: Popup \{\s*y: ([^\n]+)', old)[1]
            source = 'function popupGeometry(anchorY, anchorHeight, desiredHeight, containerHeight) { const combo = {height: anchorHeight}; return {y: '+y+', height: Math.min(desiredHeight, 300, containerHeight - 24)}; }'
        self.assertFalse(engine.evaluate(source).isError())
        for container, anchor, count in [(1030, 850, 30), (400, 290, 30), (1390, 1080, 30), (1030, 60, 2)]:
            g = engine.evaluate(f'JSON.stringify(popupGeometry({anchor}, 40, {count * 42 + 16}, {container}))').toString()
            import json
            geometry = json.loads(g)
            self.assertGreaterEqual(anchor + geometry['y'], 8)
            self.assertLessEqual(anchor + geometry['y'] + geometry['height'], container - 8, 'dropdown bottom spills off display')
            self.assertGreater(geometry['height'], 0)

    def test_keyboard_focus_and_accessible_names(self):
        for name in ['RippleButton', 'NavigationRailButton', 'IconToolbarButton']:
            source = read(f'modules/common/widgets/{name}.qml')
            self.assertIn('Accessible.name:', source, name)
            if name != 'IconToolbarButton':
                self.assertIn('visualFocus', source, name)
                self.assertIn('focusPolicy: Qt.StrongFocus', source, name)
        rail = read('modules/common/widgets/NavigationRailButton.qml')
        self.assertNotIn('font.pixelSize: 14', rail)
        self.assertIn('Math.max(baseSize', rail)
        ripple = read('modules/common/widgets/RippleButton.qml')
        self.assertNotIn('Behavior on opacity', ripple, 'explicit ripple fade must not compete with a Behavior')
        self.assertIn('Appearance.reduceMotion', ripple)

    def test_bluetooth_actions_fade_without_second_height_animation(self):
        source = read('modules/ii/sidebarRight/bluetoothDevices/BluetoothDeviceItem.qml')
        self.assertIn('id: deviceActions', source)
        self.assertIn('Behavior on opacity', source)
        self.assertNotIn('Behavior on implicitHeight', source, 'DialogListItem already animates height')

    def test_sidebar_diagnostic_ipc_is_available(self):
        source = read('modules/ii/sidebarRight/SidebarRight.qml')
        for function in ['openOn(screenName: string)', 'showDialogOn(screenName: string, kind: string)', 'state(): string']:
            self.assertIn(function, source)
        self.assertIn('function interactionState()', read('modules/ii/sidebarRight/SidebarRightContent.qml'))
        self.assertIn('function geometryState()', read('modules/ii/sidebarRight/SidebarDialog.qml'))

    def test_dialog_lifecycle_keeps_exit_animation_alive(self):
        source = read('modules/ii/sidebarRight/SidebarRightContent.qml')
        self.assertIn('onLoaded:', source, 'focus/show must run after the dialog item exists')
        self.assertNotIn('active: shown', source, 'closing must not unload before exit completes')

    def test_motion_and_transparency_precedence(self):
        for path in ['modules/ii/sidebarLeft/SidebarLeft.qml', 'modules/ii/sidebarRight/SidebarRight.qml']:
            source = read(path)
            for fixed in re.findall(r'duration:\s*(\d+)', source):
                self.fail(f'{path}: fixed {fixed}ms animation ignores Reduce motion')
        source = read('modules/ii/bar/BarContent.qml')
        self.assertLess(source.index('if (Appearance.reduceTransparency)'), source.index('if (!Config.options.bar.showBackground)'))

    def test_bar_reservation_precedes_pinned_sidebars(self):
        for path in ['modules/ii/bar/Bar.qml', 'modules/ii/verticalBar/VerticalBar.qml']:
            source = read(path)
            self.assertIn('id: barReservation', source, path)
            reservation = source[source.index('id: barReservation'):source.index('id: barRoot')]
            self.assertIn('visible: barRoot.reservationActive', reservation, path)
            self.assertIn('WlrLayershell.layer: WlrLayer.Bottom', reservation, path)
            self.assertIn('mask: Region {}', reservation, path)
        sidebar = read('modules/ii/sidebarLeft/SidebarLeft.qml')
        self.assertIn('WlrLayershell.layer: WlrLayer.Top', sidebar)
        self.assertIn('exclusionMode: ExclusionMode.Normal', sidebar)

if __name__ == '__main__':
    unittest.main()
