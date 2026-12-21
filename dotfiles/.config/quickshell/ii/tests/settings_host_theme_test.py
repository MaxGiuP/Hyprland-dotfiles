"""Exercise native-control palette inheritance in the real settings window."""
from pathlib import Path
import os
import subprocess
import tempfile

import pytest
from expansion_settings_root_runtime_test import fixture

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize('mode', ['dark', 'light'])
@pytest.mark.parametrize('host', ['window', 'overlay'])
def test_actual_settings_window_native_palette(mode, host):
    with tempfile.TemporaryDirectory(prefix='settings-host-theme-') as temp:
        root = Path(temp)
        fixture(root)
        appearance = root / 'modules/common/Appearance.qml'
        text = appearance.read_text()
        dark = mode == 'dark'
        values = {
            'darkmode': 'true' if dark else 'false',
            'm3surface': '"#141313"' if dark else '"#fff8f8"',
            'm3onSurface': '"#e6e1e1"' if dark else '"#201a1b"',
            'm3onSurfaceVariant': '"#cbc5ca"' if dark else '"#514348"',
            'm3surfaceContainer': '"#201f20"' if dark else '"#f3e9ec"',
            'm3surfaceContainerHighest': '"#363435"' if dark else '"#eadddf"',
            'm3primary': '"#ebbac7"' if dark else '"#815361"',
            'm3onPrimary': '"#492532"' if dark else '"#ffffff"',
            'm3outline': '"#948f94"' if dark else '"#837378"',
            'm3error': '"#ffb4ab"' if dark else '"#ba1a1a"',
        }
        start = text.index('property var m3colors:')
        end = text.index('\n', start)
        text = text[:start] + 'property var m3colors: ({' + ','.join(k + ':' + v for k, v in values.items()) + ',m3background:' + values['m3surface'] + ',m3surfaceContainerLow:' + values['m3surfaceContainer'] + '})' + text[end:]
        appearance.write_text(text)
        config = root / 'modules/common/Config.qml'
        config.write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property bool ready: true
 property int readWriteDelay: 100
 property var options: ({windows: {showTitlebar:true,centerTitle:true}})
 property var host: null
 function remember(name,item) {}
}
''')
        page = '''import QtQuick
import QtQuick.Controls
import qs.modules.common
Item {
 id: page
 property var settingsHost
 Label { id: label; text: "Native label" }
 TextField { id: field; text: "Native input"; y: 60 }
 Button { id: button; text: "Native button"; y: 120 }
 ComboBox { id: combo; model: ["First", "Second"]; y: 180 }
 Timer {
  interval: 350; running: true
  onTriggered: {
   const expected = Appearance.m3colors
   const checks = [
     [label.color, expected.m3onSurface, "label foreground"],
     [field.color, expected.m3onSurface, "input foreground"],
     [field.selectionColor, expected.m3primary, "input selection"],
     [field.selectedTextColor, expected.m3onPrimary, "selection text"],
     [button.palette.button, expected.m3surfaceContainerHighest, "button surface"],
     [button.palette.buttonText, expected.m3onSurface, "button label"],
     [combo.palette.base, expected.m3surfaceContainer, "combo surface"]
   ]
   for (const c of checks) {
    if (String(c[0]) !== String(c[1])) {
      console.error("HOST_THEME_FAIL " + c[2] + " actual=" + c[0] + " expected=" + c[1]); Qt.quit(); return
    }
   }
   console.log("HOST_THEME_PASS"); Qt.quit()
  }
 }
}
'''
        (root / 'modules/settings/HomeConfig.qml').write_text(page)
        env = {**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QSG_RHI_BACKEND': 'software',
               'XDG_CONFIG_HOME': str(root / 'config'), 'XDG_STATE_HOME': str(root / 'state'),
               'XDG_CACHE_HOME': str(root / 'cache'), 'II_SETTINGS_PAGE': 'home'}
        env.pop('WAYLAND_DISPLAY', None)
        entry = root / 'settings.qml'
        if host == 'overlay':
            (root / 'modules/common/widgets/NavigationRailExpandButton.qml').write_text('import QtQuick.Controls\nButton {property var downAction}')
            target = root / 'modules/ii/overlay/settingsMenu/SettingsMenu.qml'
            target.parent.mkdir(parents=True)
            target.write_text((ROOT / 'modules/ii/overlay/settingsMenu/SettingsMenu.qml').read_text())
            (target.parent.parent / 'StyledOverlayWidget.qml').write_text('''import QtQuick
Item {
 property string title
 property bool showCenterButton
 property real minimumWidth
 property real minimumHeight
 property real contentRadius: 12
 property string screenName: "fixture"
 property Item contentItem
 Component.onCompleted: contentItem.parent = this
}
''')
            (root / 'GlobalStates.qml').write_text('''pragma Singleton
import Quickshell
Singleton {
 property int settingsNavigationSerial: 0
 property int settingsPageRequest: 0
 property int settingsSubTabRequest: -1
 property string settingsSectionRequest: ""
}
''')
            (root / 'modules/common/Persistent.qml').write_text('''pragma Singleton
import Quickshell
Singleton { property var states: ({overlay:{settingsMenu:{currentPage:0}}}) }
''')
            entry = root / 'shell.qml'
            entry.write_text('''import QtQuick
import QtQuick.Window
import qs.modules.ii.overlay.settingsMenu
Window {visible:true;width:1100;height:750;SettingsMenu {anchors.fill:parent}}
''')
        run = subprocess.run(['qs', '-p', str(entry), '--no-color'], env=env,
                             capture_output=True, text=True, timeout=15)
        output = run.stdout + run.stderr
        assert 'HOST_THEME_PASS' in output and 'HOST_THEME_FAIL' not in output, output
        assert 'Failed to load configuration' not in output, output
        for error in ('TypeError', 'ReferenceError', 'Unable to assign', 'Binding loop', 'WARN scene:'):
            assert error not in output, output
