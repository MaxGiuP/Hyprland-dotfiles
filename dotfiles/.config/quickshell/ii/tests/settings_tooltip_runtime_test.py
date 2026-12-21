"""Real hover events must not expose every non-Control settings tooltip."""
import os
from pathlib import Path
import subprocess
import tempfile

from settings_personalisation_runtime_test import fixture


def test_layout_and_mousearea_tooltips_follow_real_hover():
    with tempfile.TemporaryDirectory(prefix='settings-tooltip-') as temp:
        root = Path(temp)
        fixture(root, 'normal')
        (root / 'shell.qml').write_text('''import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtTest
import Quickshell
import qs.modules.common.widgets
ShellRoot {
 Window {
  id: win; visible:true; width:600; height:400
  RowLayout {id:row;x:100;y:100;width:300;height:50
   Text {text:"Layout owner"}
   StyledToolTip {id:rowTip;text:"Layout help"}
  }
  MouseArea {id:area;x:100;y:200;width:300;height:50;hoverEnabled:true
   StyledToolTip {id:areaTip;text:"Mouse area help"}
  }
  Item {x:450;y:300;width:50;height:50
   StyledToolTip {id:alternative;text:"Explicit help";extraVisibleCondition:false}
  }
  TestCase {id: input;name:"SettingsTooltipHover";when:false}
  Timer {interval:100;running:true;repeat:true;property int phase:0
   function check(value,label) {if(!value)throw Error(label)}
   onTriggered: {
    try {
     if(phase===0) input.mouseMove(win.contentItem,10,10)
     else if(phase===1) {
      check(!rowTip.visible,"non-hovered layout tooltip hidden")
      check(!areaTip.visible,"non-hovered MouseArea tooltip hidden")
      input.mouseMove(row,10,10)
     } else if(phase===2) {
      check(rowTip.visible,"layout tooltip responds to real hover")
      input.mouseMove(area,10,10)
     } else if(phase===3) {
      check(!rowTip.visible,"layout tooltip hides on leave")
      check(areaTip.visible,"MouseArea tooltip follows containsMouse")
      input.mouseMove(win.contentItem,10,10)
     } else if(phase===4) {
      check(!areaTip.visible,"MouseArea tooltip hides on leave")
      alternative.alternativeVisibleCondition=true
     } else if(phase===5) {
      check(alternative.visible,"explicit display condition preserved")
      alternative.alternativeVisibleCondition=false
     } else {
      check(!alternative.visible,"explicit display condition can clear")
      console.log("TOOLTIP_RUNTIME_PASS");Qt.quit()
     }
     phase++
    } catch(e) {console.error("TOOLTIP_RUNTIME_FAIL "+e);Qt.quit()}
   }
  }
 }
}
''')
        env = {**os.environ, 'HOME': str(root), 'QT_QPA_PLATFORM': 'offscreen',
               'QSG_RHI_BACKEND': 'software', 'II_STANDALONE_APP': '1',
               'XDG_CONFIG_HOME': str(root / 'config'), 'XDG_STATE_HOME': str(root / 'state'),
               'XDG_CACHE_HOME': str(root / 'cache')}
        env.pop('WAYLAND_DISPLAY', None)
        run = subprocess.run(['qs', '-p', str(root), '--no-color'], env=env,
                             capture_output=True, text=True, timeout=20)
        output = run.stdout + run.stderr
        assert 'TOOLTIP_RUNTIME_PASS' in output, output
        assert 'TOOLTIP_RUNTIME_FAIL' not in output, output
        for error in ('TypeError', 'ReferenceError', 'WARN scene:', 'Binding loop'):
            assert error not in output, output
