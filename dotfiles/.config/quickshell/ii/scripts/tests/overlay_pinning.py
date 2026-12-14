"""Exercise the real overlay drag handlers without a running desktop."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
WIDGET = ROOT / 'modules/ii/overlay/StyledOverlayWidget.qml'
CANVAS = ROOT / 'modules/common/widgets/widgetCanvas'


class PinnedOverlay(unittest.TestCase):
    def test_interaction(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            for path in [CANVAS / 'AbstractWidget.qml', CANVAS / 'AbstractOverlayWidget.qml', WIDGET]:
                src = re.sub(r'^import (?:Quickshell|qs).*$', '', path.read_text(), flags=re.M)
                src = src.replace('root.QsWindow.window?.screen?.name ?? "Unknown-1"', '"test"')
                src = src.replace('Appearance.animation.elementMove.numberAnimation.createObject(this)',
                                  'NumberAnimation { duration: 180 }')
                (d / path.name).write_text(src)
            singletons = {
                'Appearance': 'property var rounding: ({windowRounding: 12}); property var sizes: ({hyprlandGapsOut: 6}); property var colors: ({colLayer1Base:"gray",colOutlineVariant:"white",colSecondaryContainer:"white",colSecondaryContainerHover:"white",colSecondaryContainerActive:"white",colOnSecondaryContainer:"white",colOnSurface:"white"})',
                'GlobalStates': 'property bool overlayOpen: true; property var barTopClearanceByScreen: ({}); function rememberOverlayScreen(name) {}',
                'Persistent': 'property bool ready: true; property var states: ({overlay:{open:["sample"]}})',
                'Config': 'property var options: ({overlay:{clickthroughOpacity:0.75}})',
                'OverlayContext': 'property bool clickable: false; function pin(id,v) {} function registerClickableWidget(widget,v){ if (widget && widget.objectName === "body") clickable = v }',
                'Translation': 'function tr(s){return s}',
                'ColorUtils': 'function transparentize(c,v){return "transparent"}'
            }
            (d/'qmldir').write_text(''.join(f'singleton {n} 1.0 {n}.qml\n' for n in singletons))
            for name,content in singletons.items():
                (d/f'{name}.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { '+content+' }\n')
            for name,body in {
                'RippleButton': 'Item { property real buttonRadius; property real padding; property bool toggled; property color colBackgroundToggled; property color colBackgroundToggledHover; property color colBackgroundToggledActive; property color colRippleToggled; property color colRippleToggledHover; property color colRippleToggledActive; property Item contentItem; signal clicked() }',
                'MaterialSymbol':'Text { property real iconSize; property bool fill }',
                'StyledText':'Text {}', 'StyledToolTip':'Item { property string text }'
            }.items():
                (d/f'{name}.qml').write_text('import QtQuick\n'+body+'\n')
            (d/'tst_overlay.qml').write_text(TEST)
            result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',tmp],
                    capture_output=True,text=True,timeout=25,
                    env=dict(os.environ,QT_QUICK_BACKEND='software',QT_QPA_PLATFORM='offscreen',
                             QML_DISABLE_DISK_CACHE='1'))
            report = result.stdout+result.stderr
            self.assertEqual(result.returncode,0,report)
            self.assertNotIn('QWARN',report)

TEST = r'''import QtQuick
import QtTest
import "."

Item {
    id: screen
    width: 1000; height: 700
    QtObject {
        id: saved
        property real x: 0.21
        property real y: 0.28
        property real width: 0.4
        property real height: 0.32
        property bool pinned: false
        property bool clickthrough: false
        property bool draggableWhenPinned: false
    }
    StyledOverlayWidget {
        id: panel
        modelData: ({identifier:"sample",materialSymbol:"a"})
        persistentStateEntry: saved
        useOpacityMaskLayer: false
        contentItem: Rectangle {
            id: body
            objectName: "body"
            implicitWidth: 160; implicitHeight: 90
            anchors.fill: parent
        }
    }
    TestCase {
        name: "PinnedGeometry"
        when: windowShown
        function state() {
            let pt=body.mapToItem(screen,0,0)
            return [pt.x,pt.y,body.width,body.height]
        }
        function geometry() { return [saved.x,saved.y,saved.width,saved.height] }
        function init() {
            GlobalStates.overlayOpen=true
            saved.pinned=false; saved.clickthrough=false; saved.draggableWhenPinned=false
            saved.x=0.21; saved.y=0.28; saved.width=0.4; saved.height=0.32
            screen.width=1000
            wait(230)
        }
        function test_noJump() {
            const p=state()
            panel.togglePinned()
            wait(20)
            compare(state(),p)
            for(let i=0;i<3;++i) {
                GlobalStates.overlayOpen=false
                wait(30)
                compare(state(),p,"content must remain still during dismissal")
                wait(200)
                compare(state(),p)
                GlobalStates.overlayOpen=true
                wait(30)
                compare(state(),p)
            }
        }
        function test_pinned_noEdit() {
            panel.togglePinned(); wait(25)
            const p=geometry()
            mouseDrag(panel,80,22,100,60,Qt.LeftButton)
            wait(35)
            compare(geometry(),p,"header moved a locked panel")
            mouseDrag(panel,2,90,40,12,Qt.LeftButton)
            wait(35)
            compare(geometry(),p,"edge resized a locked panel")
        }
        function test_disabled_body() {
            panel.togglePinned(); GlobalStates.overlayOpen=false; wait(240)
            const g=geometry()
            mouseDrag(body,80,35,120,25,Qt.LeftButton); wait(35)
            compare(geometry(),g,"disabled handler wrote geometry")
            mouseDrag(panel,1,90,30,0,Qt.LeftButton); wait(30)
            compare(geometry(),g,"closed overlay accepted an edge gesture")
            verify(OverlayContext.clickable)
            panel.toggleClickthrough()
            verify(!OverlayContext.clickable)
        }
        function test_explicit_drag() {
            panel.togglePinned(); panel.toggleDraggableWhenPinned()
            GlobalStates.overlayOpen=false; wait(220)
            const p=state()
            mouseDrag(body,80,60,95,40,Qt.LeftButton); wait(30)
            verify(state()[0]>p[0]+40)
            const after=state(), g=geometry()
            panel.toggleDraggableWhenPinned()
            mouseDrag(body,70,45,80,45,Qt.LeftButton)
            compare(state(),after); compare(geometry(),g)
            GlobalStates.overlayOpen=true; wait(40); compare(state(),after)
        }
        function test_editable() {
            const p=state()
            mouseDrag(panel,80,22,105,45,Qt.LeftButton); wait(30)
            verify(state()[0]>p[0]+30,"title drag")
            mouseDrag(panel,panel.width-3,125,60,0,Qt.LeftButton); wait(30)
            verify(state()[2]>p[2]+30,"right edge resize")
        }
        function test_clamp() {
            saved.x=870; saved.y=660; saved.width=350; saved.height=180
            wait(235)
            verify(panel.x>=0 && panel.x+panel.width<=screen.width+1)
            verify(panel.y>=0 && panel.y+panel.height<=screen.height+1)
            compare(geometry(),[870,660,350,180])
            screen.width=800; wait(230)
            verify(panel.x+panel.width<=800+1)
        }
    }
}
'''

if __name__ == '__main__':
    unittest.main()
