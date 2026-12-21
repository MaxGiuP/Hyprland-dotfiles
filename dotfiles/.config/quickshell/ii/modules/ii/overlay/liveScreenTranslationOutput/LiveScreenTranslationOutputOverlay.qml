import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: CaptionAppearance.translationStyle === "literal"
        ? Translation.tr("Literal screen translation") : Translation.tr("Screen Translation")
    showCenterButton: true
    minimumWidth: 320
    minimumHeight: 80
    readonly property bool hasTranslation: String(LiveScreenTranslation.translatedText ?? "").trim().length > 0
        || CaptionSegments.hasCompletedPairs(LiveScreenTranslation.translationSegments)
    readonly property bool translationFailed: LiveScreenTranslation.status === "error" && !root.hasTranslation
    readonly property bool showSentenceColors: CaptionAppearance.sentenceHighlighting
        && LiveScreenTranslation.translationSegments.length > 0
        && !root.translationFailed

    contentItem: CaptionBubble {
        id: bubble
        anchors.fill: parent
        implicitWidth: 520
        implicitHeight: Math.min(root.screenHeight * 0.6, outputColumn.implicitHeight + 24)
        radius: root.contentRadius

        StyledFlickable {
            anchors.fill: parent
            anchors.margins: 12
            contentHeight: outputColumn.implicitHeight
            clip: true

            Column {
                id: outputColumn
                width: parent.width
                spacing: 6

                Text {
                    id: translationText
                    width: parent.width
                    textFormat: root.showSentenceColors ? Text.RichText : Text.PlainText
                    wrapMode: Text.Wrap
                    renderType: Text.QtRendering
                    color: {
                        if (root.translationFailed)
                            return Appearance.colors.colError
                        return bubble.translationForeground
                    }
                    font.family: Appearance.font.family.main
                    font.pixelSize: CaptionAppearance.mainTextPixelSize
                    text: {
                        if (root.translationFailed)
                            return LiveScreenTranslation.statusMessage || Translation.tr("OCR error")
                        if (root.showSentenceColors) {
                            const markup = CaptionSegments.markup(LiveScreenTranslation.translationSegments, true)
                            return markup.length > 0 ? markup : Translation.tr("Translating…")
                        }
                        const translated = String(LiveScreenTranslation.translatedText ?? "").trim()
                        if (translated.length > 0)
                            return translated
                        if (LiveScreenTranslation.active)
                            return Translation.tr("Watching for text…")
                        return Translation.tr("Screen translation stopped.")
                    }
                }

                Text {
                    id: sourceText
                    visible: {
                        const src = String(LiveScreenTranslation.ocrText ?? "").trim()
                        return (src.length > 0 || root.hasTranslation) && !root.translationFailed
                    }
                    width: parent.width
                    textFormat: root.showSentenceColors ? Text.RichText : Text.PlainText
                    wrapMode: Text.Wrap
                    renderType: Text.QtRendering
                    color: bubble.secondaryForeground
                    font.family: Appearance.font.family.main
                    font.pixelSize: CaptionAppearance.mainTextPixelSize
                    text: root.showSentenceColors
                        ? CaptionSegments.markup(LiveScreenTranslation.translationSegments, false)
                        : CaptionSegments.hasCompletedPairs(LiveScreenTranslation.translationSegments)
                            ? CaptionSegments.plainText(LiveScreenTranslation.translationSegments, false)
                            : String(LiveScreenTranslation.ocrText ?? "").trim()
                }

                Text {
                    visible: LiveScreenTranslation.status === "error" && root.hasTranslation
                        && String(LiveScreenTranslation.statusMessage ?? "").length > 0
                    width: parent.width
                    text: LiveScreenTranslation.statusMessage
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Appearance.colors.colError
                    font.family: Appearance.font.family.main
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
        }
    }
}
