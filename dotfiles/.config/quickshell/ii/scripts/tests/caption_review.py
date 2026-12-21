"""Exercise the actual caption view and study controls without starting capture."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TESTS = '''import QtQuick
import QtTest
import qs.services
import qs.modules.ii.overlay
import "liveCaptionsTranslation"

Item {
    width: 650
    height: 350
    LiveCaptionsTranslationOverlay { id: overlay; width:320; height:80 }
    TestCase {
        when: windowShown
        name: "CaptionReview"
        function get(name) {
            const child = findChild(overlay, name)
            verify(!!child, name)
            return child
        }
        function pair(id, pending=false) {
            return { id: "sentence-" + id, source: "Satz " + id, translated_source:"Satz " + id,
                translated: "Sentence " + id, pending:pending }
        }
        function init() {
            overlay.showTitleBar = true
            LiveCaptions.sourceLanguage = "de"
            LiveCaptions.synchronizedSegments = [pair(1), pair(2), pair(3, true)]
            overlay.width = 320
            wait(10)
        }
        function cleanup() { overlay.showTitleBar = false; wait(10) }
        function test_snapshot() {
            keyClick(Qt.Key_L, Qt.ControlModifier | Qt.ShiftModifier)
            const view = get("captionReview")
            tryCompare(view, "reviewing", true)
            compare(view.current.source, "Satz 2")
            LiveCaptions.synchronizedSegments = [pair(4)]
            LiveCaptions.sourceLanguage = "it"
            keyClick(Qt.Key_Left)
            compare(view.current.source, "Satz 1")
            keyClick(Qt.Key_S, Qt.ControlModifier)
            compare(StudyDeck.saved.join("|"), "Satz 1|Sentence 1|de|en")
            keyClick(Qt.Key_Right)
            compare(view.current.source, "Satz 2")
            keyClick(Qt.Key_Escape)
            verify(!view.reviewing)
            compare(view.snapshot.length, 0)
        }
        function test_controls() {
            const view = get("captionReview")
            for (const width of [320, 520, 640]) {
                overlay.width = width
                wait(20)
                mouseClick(get("reviewCaptions"))
                tryCompare(view, "reviewing", true)
                mouseClick(get("previousCaption"))
                compare(view.current.source, "Satz 1")
                for (const name of ["previousCaption", "nextCaption", "saveCaption", "resumeCaptions"]) {
                    const b = get(name)
                    const pos = b.mapToItem(overlay, 0, 0)
                    verify(pos.x >= 0 && pos.y >= 0 && pos.x+b.width <= width && pos.y+b.height <= overlay.height, name)
                }
                mouseClick(get("nextCaption"))
                mouseClick(get("saveCaption"))
                compare(StudyDeck.saved.join("|"), "Satz 2|Sentence 2|de|en")
                mouseClick(get("resumeCaptions"))
                verify(!view.reviewing)
            }
        }
        function test_long_sentence() {
            const longPair = pair(1)
            longPair.source = "Ich brauche etwas mehr Zeit. ".repeat(8)
            longPair.translated_source = longPair.source
            longPair.translated = "I need a bit more time. ".repeat(8)
            LiveCaptions.synchronizedSegments = [pair(2), longPair]
            mouseClick(get("reviewCaptions"))
            wait(20)
            const viewport = get("reviewViewport")
            verify(viewport.contentHeight > viewport.height)
            keyClick(Qt.Key_Down)
            verify(viewport.contentY > 0)
            const position = viewport.contentY
            LiveCaptions.synchronizedSegments = [pair(3)]
            wait(20)
            compare(viewport.contentY, position)
            keyClick(Qt.Key_Left)
            compare(viewport.contentY, 0)
            overlay.showTitleBar = false
            verify(!get("captionReview").reviewing)
        }
        function test_unavailable() {
            LiveCaptions.synchronizedSegments = [pair(1,true)]
            verify(!get("reviewCaptions").visible)
            keyClick(Qt.Key_L, Qt.ControlModifier | Qt.ShiftModifier)
            verify(!get("captionReview").reviewing)
            overlay.showTitleBar = false
            LiveCaptions.synchronizedSegments = [pair(1)]
            keyClick(Qt.Key_L, Qt.ControlModifier | Qt.ShiftModifier)
            verify(!get("captionReview").reviewing)
        }
        function test_readable() {
            LiveCaptions.synchronizedSegments = Array.from({length:12}, (_,i) => pair(i))
            const caption = get("liveTranslationText")
            wait(35)
            verify(caption.formattedText.includes(CaptionSegments.colorForId("sentence-11")))
            verify(caption.implicitHeight > caption.height)
            verify(caption.visibleRows >= 2)
            verify(caption.visibleRows * caption.rowHeight <= caption.height + 0.01)
            CaptionAppearance.sentenceHighlighting = false
            verify(!caption.formattedText.includes("<font"))
            CaptionAppearance.sentenceHighlighting = true
        }
    }
}
'''


def fixture(folder):
    def put(path, text):
        target = folder / path
        target.parent.mkdir(exist_ok=True, parents=True)
        target.write_text(text)

    def module(module_name, singletons, controls):
        path = module_name.replace('.', '/')
        exports = ["module " + module_name]
        for name, body in singletons.items():
            exports.append(f'singleton {name} 1.0 {name}.qml')
            put(f'{path}/{name}.qml', body if body.startswith("pragma") else
                'pragma Singleton\nimport QtQuick\nQtObject { ' + body + ' }')
        for name, body in controls.items():
            exports.append(f'{name} 1.0 {name}.qml')
            put(f'{path}/{name}.qml', body)
        put(f'{path}/qmldir', '\n'.join(exports) + '\n')

    module('qs.modules.common', {'Appearance': '''
        property bool highContrast:false
        property bool reduceTransparency:false
        property bool reduceMotion:true
        property var colors:({colLayer1Base:"#222433",colOnSurface:"#fff",colPrimary:"#95bcff",
            colOnSurfaceVariant:"#eee",colOutlineVariant:"#666",colSecondaryContainer:"#334",
            colOnSecondaryContainer:"#fff",colLayer2:"#343747",colOnPrimary:"#102020"})
        property var m3colors:({darkmode:true,m3outline:"#aaa"})
        property var font:({family:{main:"Sans Serif"}})
    '''}, {})
    module('qs.modules.common.widgets', {}, {'MaterialSymbol':'import QtQuick\nText { property int iconSize; font.pixelSize:iconSize }'})
    module('qs.services', {
        'CaptionSegments':(ROOT / 'services/CaptionSegments.qml').read_text(),
        'CaptionAppearance':'''property string translationStyle:"natural"
            property bool sentenceHighlighting:true
            property int mainTextPixelSize:18''',
        'StudyDeck':'''property var saved:[]
            property string feedback:"Saved"
            function savePhrase(s,t,f,d) { saved = [s,t,f,d]; return true }''',
        'LiveCaptions':'''property bool translating:true
            property string translationError:""
            property bool active:true
            property string backendKind:"whisper"
            property var synchronizedSegments:[]
            property string sourceLanguage:"de"
            property string targetLanguage:"en"
            function escapeRichText(value) { return value }''',
        'Translation':'function tr(text) { return text }',
    }, {})
    put('qs/services/CaptionSegmentUtils.js',(ROOT/'services/CaptionSegmentUtils.js').read_text())
    overlay = ROOT / 'modules/ii/overlay'
    module('qs.modules.ii.overlay', {}, {
        'StyledOverlayWidget': '''import QtQuick
            Item {
                property string title
                property bool showCenterButton
                property real minimumWidth
                property real minimumHeight
                property bool showTitleBar:true
                property real contentRadius:14
                property Item contentItem
                children: [contentItem]
            }''',
        'CaptionBubble': (overlay / 'CaptionBubble.qml').read_text(),
        'CaptionSentenceView': (overlay / 'CaptionSentenceView.qml').read_text(),
    })
    shutil.copytree(overlay / 'liveCaptionsTranslation',folder / 'liveCaptionsTranslation')
    put('tst_review.qml', TESTS)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='caption-review-') as tmp:
        fixture(Path(tmp))
        for style in ['Basic', 'Material']:
            subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', tmp, '-o','-,txt'], check=True,
                env={**os.environ, 'QT_QPA_PLATFORM':'offscreen', 'QT_QUICK_BACKEND':'software',
                     'QT_QUICK_CONTROLS_STYLE':style, 'QML_IMPORT_PATH':tmp})
