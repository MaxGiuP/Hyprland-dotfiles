"""Exercise responsive system tools and confirmation requests against a fake transport."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

from settings_page_theme_runtime_test import fixture, ROOT


def test_process_privacy_and_confirmation():
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        fixture(folder)
        helpers = ROOT / 'tests/expansion_system_tools_qml'
        shutil.copytree(helpers/'imports/Quickshell', folder/'Quickshell')
        shutil.copyfile(ROOT/'services/DesktopSystemTools.qml',folder/'services/DesktopSystemTools.qml')
        (folder/'services/qmldir').write_text('module qs.services\nDesktopSystemTools 1.0 DesktopSystemTools.qml\n')
        (folder/'qs').mkdir()
        for name in ('modules','services'):
            (folder/'qs'/name).symlink_to(folder/name)
        cases = (helpers/'tst_page.qml').read_text().replace('../../modules/settings','modules/settings')
        cases = cases.rstrip()[:-1] + '''
    function test_vpn_layout() {
        const page = createTemporaryObject(pageComponent, test)
        page.controller.transportEnabled = false
        page.panelActive = true
        page.applySubTab(1)
        const file = findChild(page,"vpnFile")
        const button = findChild(page,"vpnImport")
        for (const w of [320,460,720,1000]) {
            page.width=w
            wait(50)
            verify(button.x+button.width<=button.parent.width+1)
            verify(file.width>120)
            verify(file.x+file.width<=button.x || button.y+button.height<=file.y)
        }
    }
    function test_privacy() {
        const page = createTemporaryObject(pageComponent, test)
        page.controller.transportEnabled = false
        page.panelActive = true
        const command = "/opt/browser --token=EXAMPLE --name=<b>text</b>"
        const process = {pid:123,start:456,name:"browser",command,memory:1024,cpu:3.2,protected:false}
        page.controller.acceptResponse(JSON.stringify({ok:true,data:{available:true,items:[process]}}))
        wait(50)
        const title = findChild(page,"name_123")
        verify(!!title)
        compare(title.text,"browser")
        compare(title.textFormat,Text.PlainText)
        const details = findChild(page,"command_123")
        compare(details.text,"")
        mouseClick(findChild(page,"details_123"))
        compare(details.text,command)
        compare(details.textFormat,Text.PlainText)
        for (const w of [320,460,720,1000]) {
            page.width=w
            wait(50)
            const end = findChild(page,"force_123")
            verify(end.mapToItem(page,0,0).x+end.width<=w)
            verify(title.width>70)
        }
        mouseClick(findChild(page,"details_123"))
        compare(details.text,"")
        mouseClick(findChild(page,"terminate_123"))
        compare(page.controller.pending.identity.command,command)
        page.controller.cancelPending()
    }
}'''
        (folder/'tst_page.qml').write_text(cases)
        for style in ['Basic','Material']:
            env = os.environ | dict(QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                                    QT_QUICK_CONTROLS_STYLE=style,QML_IMPORT_PATH=tmp)
            proc = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(folder/'tst_page.qml')],
                                  env=env,capture_output=True,text=True,timeout=16)
            output = proc.stdout+proc.stderr
            assert proc.returncode == 0 and 'QWARN' not in output, output
            print(style, output)


if __name__ == '__main__':
    test_process_privacy_and_confirmation()
