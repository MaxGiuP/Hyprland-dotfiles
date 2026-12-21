from pathlib import Path
import os, shutil, subprocess, tempfile
BASE=Path(__file__).resolve().parents[2]
assert (BASE/'services/DndController.qml').exists(), 'DND runtime controller is missing'
with tempfile.TemporaryDirectory(prefix='expansion-dnd-') as tmp:
    root=Path(tmp)
    (root/'services').mkdir()
    (root/'modules/common').mkdir(parents=True)
    (root/'scripts/desktop_expansion').mkdir(parents=True)
    shutil.copy2(BASE/'services/DndController.qml',root/'services/DndController.qml')
    shutil.copy2(BASE/'scripts/desktop_expansion/dnd_state.js',root/'scripts/desktop_expansion/dnd_state.js')
    (root/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property QtObject options: QtObject {property var desktopExpansion: ({barLayouts:{keep:true}})}; property bool ready:true}')
    (root/'services/Privacy.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property bool screenSharing:false}')
    (root/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
 Component.onCompleted: {
  DndController.load();
  if (DndController.quiet) {console.error("FAIL initial quiet");Qt.exit(1);return;}
  Privacy.screenSharing=true;
  if (DndController.quiet) {console.error("FAIL not opt-in");Qt.exit(1);return;}
  DndController.setAutomaticSharing(true);
  if (!DndController.quiet) {console.error("FAIL sharing quiet");Qt.exit(1);return;}
  DndController.manualChanged();
  if (DndController.quiet) {console.error("FAIL manual override");Qt.exit(1);return;}
  Privacy.screenSharing=false;Privacy.screenSharing=true;
  if (!DndController.quiet) {console.error("FAIL next sharing session");Qt.exit(1);return;}
  Privacy.screenSharing=false;
  DndController.startFor(0.001);
  if (!DndController.quiet || !Config.options.desktopExpansion.barLayouts.keep) {console.error("FAIL timed/isolation");Qt.exit(1);return;}
 }
 Timer {interval:1500; running:true; onTriggered: {
  if (DndController.quiet || DndController.preferences.quietUntil!==0) {console.error("FAIL expiry");Qt.exit(1);return;}
  DndController.startFor(30);DndController.cancelCurrent();
  if (DndController.quiet) {console.error("FAIL cancel");Qt.exit(1);return;}
  console.log("PASS actual QML timed expiry/sharing opt-in/manual override/session reset/config isolation");Qt.quit();
 }}
}''')
    env=dict(os.environ,QT_QPA_PLATFORM='offscreen',QSG_RHI_BACKEND='software')
    env.pop('WAYLAND_DISPLAY',None)
    result=subprocess.run(['qs','-p',str(root),'--no-color'],env=env,capture_output=True,text=True,timeout=10)
    output=result.stdout+result.stderr
    print(output)
    assert result.returncode==0 and 'PASS actual QML' in output, 'DND runtime behavior failed'
