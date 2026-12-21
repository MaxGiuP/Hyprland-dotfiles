pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import "CaptionSegmentUtils.js" as SegmentUtils

QtObject {
    id: root

    readonly property int maximumSegments: 12
    readonly property string surfaceColor: Appearance.colors.colLayer1Base.toString()
    readonly property string neutralColor: Appearance.colors.colOnSurface.toString()
    readonly property real minimumContrast: Appearance.highContrast ? 7 : 4.5
    readonly property var sentencePalette: Appearance.m3colors.darkmode
        ? ["#a8c7fa", "#d0bcff", "#f2b8da", "#ffd180", "#a5d6a7", "#80deea"]
        : ["#3156a6", "#6a3e99", "#8c2c69", "#875200", "#17673b", "#076678"]

    // Contrast depends on theme, never on speech. Resolve it once for both views.
    readonly property var prepared: SegmentUtils.preparePalette(sentencePalette, surfaceColor, neutralColor, minimumContrast)

    function reviewPairs(paired) {
        return SegmentUtils.reviewPairs(paired)
    }

    function sanitizeSegments(payload) {
        return SegmentUtils.sanitizeSegments(payload, root.maximumSegments)
    }

    function matchingPairs(segments) {
        return SegmentUtils.matchingPairs(segments)
    }

    function colorForId(id) {
        return prepared.colors[SegmentUtils.colorIndex(id, prepared.colors.length)]
    }

    function markup(payload, translated = false) {
        return SegmentUtils.renderSegments(root.sanitizeSegments(payload), translated, prepared, Translation.tr("Speaker %1"), false)
    }

    // LiveCaptions already filters these once for both panes.
    function liveText(segments, translated, highlighted) {
        const speaker = Translation.tr("Speaker %1")
        return highlighted ? SegmentUtils.renderSegments(segments, translated, prepared, speaker, true)
            : SegmentUtils.plainText(segments, translated, speaker)
    }

    function plainText(payload, translated = false) {
        return SegmentUtils.plainText(root.sanitizeSegments(payload), translated, Translation.tr("Speaker %1"))
    }

    function hasCompletedPairs(payload) {
        return root.sanitizeSegments(payload).some(segment => segment.translated.length > 0)
    }
}
