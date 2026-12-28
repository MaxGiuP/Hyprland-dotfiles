#!/usr/bin/env python3
"""Executable JS popup positioning plus source accessibility/motion contracts."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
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

    def test_left_sidebar_unpin_clears_permanent_pin_and_uses_themed_tooltips(self):
        sidebar = read('modules/ii/sidebarLeft/SidebarLeft.qml')
        self.assertIn('function unpinSidebar(', sidebar)
        self.assertIn('Config.options.sidebar.keepLeftSidebarPinned = false', sidebar)
        toggle_pin = sidebar[sidebar.index('function togglePin()'):sidebar.index('function pinToScreen(')]
        self.assertIn('root.unpinSidebar(true)', toggle_pin)
        self.assertNotIn('root.syncPermanentPin()', toggle_pin)
        for path in [
            'modules/ii/sidebarLeft/SidebarActionButton.qml',
            'modules/ii/sidebarLeft/SidebarLeftContent.qml',
            'modules/ii/sidebarLeft/TaskBoardPage.qml',
            'modules/ii/sidebarLeft/SidebarMarketsCard.qml',
            'modules/ii/sidebarLeft/calculator/CalcKey.qml',
            'modules/ii/sidebarRight/BottomWidgetGroup.qml',
        ]:
            self.assertNotIn('ToolTip.visible:', read(path), path)

    def test_floating_menus_and_sidebars_use_opaque_base_surface(self):
        opaque_expr = 'color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)'
        for path in [
            'modules/ii/sidebarLeft/SidebarLeft.qml',
            'modules/ii/sidebarLeft/SidebarLeftContent.qml',
            'modules/ii/sidebarRight/SidebarRightContent.qml',
            'modules/ii/bar/UtilitiesPopup.qml',
            'modules/ii/bar/SysTrayMenu.qml',
            'modules/ii/mediaControls/MediaControls.qml',
        ]:
            source = read(path)
            self.assertIn(opaque_expr, source, path)
            self.assertNotRegex(source, r'color:\s*Appearance\.colors\.colLayer0\s*$', path)

        for path in [
            'modules/ii/sidebarLeft/SidebarActionButton.qml',
            'modules/ii/sidebarLeft/calculator/CalcKey.qml',
        ]:
            self.assertNotIn('T.ToolTip', read(path), path)

    def test_sidebar_action_button_tooltip_renders_opaque_nonzero_background(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'modules/ii/sidebarLeft').mkdir(parents=True)
            (root / 'modules/common/widgets').mkdir(parents=True)
            shutil.copy2(ROOT / 'modules/ii/sidebarLeft/SidebarActionButton.qml', root / 'modules/ii/sidebarLeft/')
            (root / 'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\n')
            (root / 'modules/common/Appearance.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
    property bool reduceMotion: true
    property var rounding: ({ verysmall: 8 })
    property var font: ({ pixelSize: ({ smaller: 12 }) })
    property var m3colors: ({ m3onSurface: "#e2e2e9", m3onSurfaceVariant: "#c4c6d0", m3outline: "#8e9099" })
    property var colors: ({
        colPrimary: "#acc7ff", colOnPrimary: "#0e2f60", colPrimaryHover: "#bfc2ff", colPrimaryActive: "#9abcf8",
        colSecondaryContainer: "#3f4759", colSecondaryContainerHover: "#4d5568", colOnSecondaryContainer: "#dae2f9",
        colLayer2Hover: "#282a2f", colTooltip: "#e2e2e9", colOnTooltip: "#2e3036"
    })
}''')
            (root / 'modules/common/widgets/qmldir').write_text(
                'module qs.modules.common.widgets\nStyledText 1.0 StyledText.qml\nMaterialSymbol 1.0 MaterialSymbol.qml\n')
            (root / 'modules/common/widgets/StyledText.qml').write_text('import QtQuick\nText { font.pixelSize: 12 }\n')
            (root / 'modules/common/widgets/MaterialSymbol.qml').write_text('import QtQuick\nText { property int iconSize: 20 }\n')
            (root / 'shell.qml').write_text('''import QtQuick
import Quickshell
import "modules/ii/sidebarLeft"
ShellRoot {
    function find(o, name) {
        if (!o) return null
        if (o.objectName === name) return o
        const lists = [o.children ?? [], o.data ?? []]
        for (const list of lists) {
            for (let i = 0; i < list.length; ++i) {
                const hit = find(list[i], name)
                if (hit) return hit
            }
        }
        return null
    }
    Window {
        visible: true
        width: 240; height: 160
        SidebarActionButton {
            id: btn
            iconOnly: true
            iconName: "push_pin"
            buttonText: "Pin (Ctrl+P)"
        }
    }
    Timer {
        interval: 150; running: true
        onTriggered: {
            const tip = find(btn, "actionToolTip")
            if (!tip) throw Error("actionToolTip missing")
            tip.open()
            if (tip.width < 60 || tip.height < 20)
                throw Error("tip too small: " + tip.width + "x" + tip.height)
            if (!tip.background)
                throw Error("tip.background is null")
            if (tip.background.width < 60 || tip.background.height < 20)
                throw Error("tip.background too small: " + tip.background.width + "x" + tip.background.height)
            if (tip.background.color.a < 0.99)
                throw Error("tip.background not opaque: alpha=" + tip.background.color.a)
            console.log("ACTION_TOOLTIP_OK", tip.width, tip.height, tip.background.width, tip.background.height, tip.background.color)
            Qt.quit()
        }
    }
}''')
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_CONTROLS_STYLE='Basic', QML_IMPORT_PATH=str(root))
            env.pop('WAYLAND_DISPLAY', None)
            result = subprocess.run(['qs', '-p', str(root / 'shell.qml'), '--no-color'],
                                    env=env, capture_output=True, text=True, timeout=8)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn('ACTION_TOOLTIP_OK', output, output)

if __name__ == '__main__':
    unittest.main()
