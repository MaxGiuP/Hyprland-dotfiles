"""Real pointer drops and fresh-process persistence, with private fixture state only."""
from pathlib import Path
import json
import shutil
import subprocess
import sys
from unittest.mock import patch
from expansion_sidebar_runtime import BASE, run

BODY = '''
 Window {
  id: win; visible:true; width:900; height:650
  TaskBoardPage { id:board; anchors.fill:parent }
  Timer { interval:200; running:true; onTriggered:tester.qtest_run() }
  TestCase {
   id:tester; name:"KanbanPointer"; when:true
   function lane(key) { return TaskBoard.lane(TaskBoard.cards.find(c=>c.key===key)); }
   function drag(key, destination) {
    let source=findChild(board,"drag_"+key), target=findChild(board,"drop_"+destination);
    verify(source !== null); verify(target !== null);
    let start=source.mapToItem(board,source.width/2,15);
    let end=target.mapToItem(board,target.width/2,target.height-35);
    mousePress(board,start.x,start.y,Qt.LeftButton);
    mouseMove(board,start.x+20,start.y+20,50);
    for(let i=1;i<=12;i++) mouseMove(board,start.x+(end.x-start.x)*i/12,start.y+(end.y-start.y)*i/12,20);
    tryCompare(target,"containsDrag",true,1000);
    mouseRelease(board,end.x,end.y,Qt.LeftButton);
    tryVerify(()=>lane(key)===destination,1500,"pointer drop into "+destination);
    wait(120);
   }
   function test_pointer_and_restart() {
    tryVerify(()=>Config.ready && Todo.list.length===2,3000);
    if (RESTORE) {
     compare(lane("local:a"),"doing"); compare(lane("local:b"),"done");
     compare(Todo.list.find(c=>c.id==="a").done,false);
     compare(Todo.list.find(c=>c.id==="b").done,true);
     compare(Config.options.desktopExpansion.other.keep,true);
    } else {
     drag("local:a","doing");
     drag("local:a","todo");
     drag("local:a","done");
     drag("local:a","doing");
     drag("local:b","done");
     drag("local:b","todo");
     drag("local:b","done");
    }
    console.log("KANBAN_ASSERTIONS_PASS");
   }
   function cleanupTestCase() { console.log("EXPANSION_PASS kanban "+(RESTORE?"restart":"pointer")); Qt.quit(); }
  }
 }
'''


def main():
    original_run = subprocess.run

    def execute(command, **kwargs):
        root = Path(command[2])
        if '--negative-control' in sys.argv:
            page = root/'modules/ii/sidebarLeft/TaskBoardPage.qml'
            page.write_text(page.read_text().replace('keys: ["hermes-task"]', 'keys: ["reject-fixture-drop"]', 1))
        shutil.copy2(BASE/'modules/common/Config.qml', root/'modules/common/Config.qml')
        functions = root/'modules/common/functions'
        functions.mkdir()
        shutil.copy2(BASE/'modules/common/functions/FileUtils.qml', functions/'FileUtils.qml')
        (root/'modules/common/Directories.qml').write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property string todoPath: "TODO"
 property string shellConfigPath: "CONFIG"
 property string pictures:""; property string videos:""
}'''.replace('TODO', str(root/'todo.json')).replace('CONFIG', str(root/'settings.json')))
        appearance = root/'modules/common/Appearance.qml'
        appearance.write_text(appearance.read_text().replace('normal:14,large:18', 'normal:14,large:18,smaller:10'))
        (root/'settings.json').write_text(json.dumps({'desktopExpansion':{'other':{'keep':True},'kanban':{'lanes':{}}}}))
        shell = root/'shell.qml'
        text = 'import QtTest\n'+shell.read_text()
        for restore in (False, True):
            shell.write_text(text.replace('RESTORE', 'true' if restore else 'false'))
            result = original_run(command, **kwargs)
            output = result.stdout + result.stderr
            print(output)
            assert result.returncode == 0, output
            assert 'KANBAN_ASSERTIONS_PASS' in output, output
            assert not any(e in output for e in ('TypeError', 'ReferenceError', 'Binding loop', 'Failed to load configuration')), output
            settings = json.loads((root/'settings.json').read_text())
            assert settings['desktopExpansion']['kanban']['lanes'] == {'local:a':'doing','local:b':'done'}, settings
            assert settings['desktopExpansion']['other'] == {'keep':True}, settings
            todos = {item['id']:item for item in json.loads((root/'todo.json').read_text())}
            assert todos['a']['done'] is False and todos['b']['done'] is True, todos
        return result

    with patch('expansion_sidebar_runtime.subprocess.run', side_effect=execute):
        run(BODY, ['modules/ii/sidebarLeft/TaskBoardPage.qml','services/TaskBoard.qml','services/Todo.qml'])
    print('EXPANSION_PASS actual pointer drops, disk state, fresh-process restore')


if __name__ == '__main__':
    main()
