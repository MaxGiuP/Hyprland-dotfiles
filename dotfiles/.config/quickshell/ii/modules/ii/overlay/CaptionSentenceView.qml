import QtQuick
import qs.services
import qs.modules.common

// Both panes format the same paired segments and speaker changes.
Item {
    id: root
    property var segments: []
    property bool translated: false
    property string fallbackText: ""
    property color foreground: Appearance.colors.colOnSurface
    property bool sentenceHighlighting: true
    readonly property string formattedText: visible
        ? CaptionSegments.liveText(segments, translated, sentenceHighlighting) : ""
    // Clip only at a line boundary as rolling speech fills the caption bubble.
    readonly property real rowHeight: sentenceText.height / Math.max(1, sentenceText.lineCount)
    readonly property int visibleRows: Math.max(1, Math.floor((height + 0.01) / Math.max(1, rowHeight)))
    implicitHeight: sentenceText.implicitHeight
    clip: true

    Item {
        width: parent.width
        height: Math.min(root.height, root.visibleRows * root.rowHeight)
        anchors.verticalCenter: parent.verticalCenter
        clip: true

        Text {
            id: sentenceText
            width: parent.width
            y: Math.min(0, parent.height - height)
            textFormat: root.sentenceHighlighting ? Text.StyledText : Text.PlainText
            wrapMode: Text.Wrap
            renderType: Text.QtRendering
            color: root.foreground
            font.family: Appearance.font.family.main
            font.pixelSize: CaptionAppearance.mainTextPixelSize
            lineHeightMode: Text.ProportionalHeight
            lineHeight: 1.12
            text: root.formattedText.length > 0 ? root.formattedText
                : (root.sentenceHighlighting ? LiveCaptions.escapeRichText(root.fallbackText) : root.fallbackText)
        }
    }
}
