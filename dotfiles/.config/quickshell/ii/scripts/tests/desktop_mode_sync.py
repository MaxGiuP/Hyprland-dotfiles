"""Test real owner + standalone settings IPC without touching power or the compositor."""
from pathlib import Path
import os
import shutil
import unittest

import keep_awake

ROOT = Path(__file__).resolve().parents[2]
HEADER = """import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
ShellRoot {
"""
PROBES = '''
    IpcHandler {
        target: "probe"
        readonly property string mode: DesktopModes.currentMode
        readonly property bool motionReduced: Appearance.reduceMotion
        readonly property bool awake: Idle.inhibit
        readonly property bool profile: DesktopEffects.loaded
        function game(wanted: bool): void { DesktopModes.setGaming(wanted) }
        function simulatedGame(present: bool): void { GameWindows.present = present }
        function reduce(wanted: bool): void { Config.options.accessibility.reduceMotion = wanted }
    }
}
'''


class DesktopMode(unittest.TestCase):
    def test_real_mode_changes(self):
        session = keep_awake.KeepAwake()
        self.addCleanup(session.doCleanups)
        session.setUp()
        folder = session.root
        for tool in ['powerprofilesctl', 'hyprctl']:
            binary = folder / tool
            binary.write_text('#!/bin/sh\necho ok\n')
            binary.chmod(0o700)
        session.env['PATH'] = str(folder) + os.pathsep + os.environ['PATH']
        for name in ['DesktopModes', 'SmartGameMode', 'DesktopEffects']:
            shutil.copy2(ROOT/f'services/{name}.qml', folder/'services')
        (folder/'services/GamePowerHold.qml').write_text('import QtQuick\nQtObject {property bool gameActive}')
        appearance = (ROOT/'modules/common/Appearance.qml').read_text()
        policy = '\n'.join(line for line in appearance.splitlines() if 'property bool gameModeActive:' in line or 'property bool reduceMotion:' in line)
        for file, code in {
            'modules/common/Appearance': policy + '\nproperty QtObject m3colors: QtObject {property color m3primary: "#123456"}',
            'modules/common/Config': '''property bool ready:false
property QtObject options: QtObject {
    property QtObject gaming: QtObject { property bool automaticGameMode:true; property bool requestPerformance:false }
    property QtObject bar: QtObject {property QtObject autoHide: QtObject {property bool enable: false}}
    property QtObject dock: QtObject {property bool enable:true}
    property QtObject appearance: QtObject {property QtObject effects: QtObject {property string preset:"balanced"}}
    property QtObject accessibility: QtObject {property bool reduceMotion:false}
}''',
            'services/Translation': 'function tr(s) {return s}',
            'services/GameWindows': 'property bool present:false; property bool ready:false',
            'services/Notifications': 'property bool silent:false',
            'services/Idle': 'property bool inhibit:false; function toggleInhibit(v) {inhibit=v}'
        }.items():
            (folder/(file+'.qml')).write_text('pragma Singleton\nimport Quickshell\nimport QtQuick\nSingleton {\n'+code+'\n}')
        shell, app = 'shell.qml', 'settings.qml'
        real = (ROOT/shell).read_text()
        owner = real[real.index('    // The running shell owns'):real.index('    // Stuff for every panel family')]
        (folder/shell).write_text(HEADER+owner+'    Component.onCompleted: SmartGameMode.load()\n'+PROBES)
        (folder/app).write_text('//@ pragma Env II_SETTINGS_APP=1\n'+HEADER+PROBES)
        def expect(file, key, value):
            session.wait_until(lambda:session.ipc(file,'prop','get','probe',key).stdout.strip()==value)
        def call(file, function, value):
            session.ipc(file, 'call', 'probe', function, value).check_returncode()
        session.launch(['qs','-p',str(folder/shell),'--no-color'],shell)
        expect(shell,'motionReduced','false')
        settings = session.launch(['qs','-p',str(folder/app),'--no-color'],app)
        expect(app,'mode','balanced')
        call(app,'game','true')
        for file in [shell, app]:
            expect(file,'mode','gaming')
            expect(file,'motionReduced','true')
        expect(shell,'awake','true')
        session.stop(settings)
        expect(shell,'motionReduced','true')
        session.launch(['qs','-p',str(folder/app),'--no-color'],app)
        expect(app,'mode','gaming')
        call(app,'game','false')
        for file in [shell,app]:
            expect(file,'mode','balanced')
            expect(file,'motionReduced','false')
        expect(shell,'awake','false')
        call(shell,'simulatedGame','true')
        expect(app,'motionReduced','true')
        call(app,'reduce','true')
        call(shell,'simulatedGame','false')
        expect(shell,'motionReduced','false')
        expect(app,'motionReduced','true')
        call(app,'reduce','false')
        expect(app,'motionReduced','false')

if __name__ == '__main__':
    unittest.main()
