.pragma library

// A growing source can retain its completed exact-prefix translation. The
// untranslated suffix remains neutral; never infer alignment from word order.
function isExactSourcePrefix(source, prefix) {
    if (!prefix || !source.startsWith(prefix))
        return false
    if (source.length === prefix.length)
        return true
    const next = Array.from(source.slice(prefix.length))[0]
    if (/\s/.test(next))
        return true
    if (/['’_\-\u2010\u2011]/.test(next))
        return false
    // Qt's JavaScript engine does not reliably implement Unicode property
    // escapes. Explicit punctuation ranges cover the supported scripts while
    // conservatively rejecting an unfamiliar boundary rather than guessing.
    return /[\u0021-\u0023\u0025-\u002a\u002c-\u002f\u003a-\u003b\u003f-\u0040\u005b-\u005d\u007b\u007d]/.test(next)
        || /[¡§«¶·»¿;·،؛؟۔।॥]/.test(next)
        || /[\u2010-\u2027\u2030-\u2043\u2045-\u2051\u2053-\u205e\u3001-\u3003\u3008-\u3011\u3014-\u301f\u3030\u303d\u30a0\u30fb]/.test(next)
        || /[\uff01-\uff03\uff05-\uff0a\uff0c-\uff0f\uff1a-\uff1b\uff1f-\uff20\uff3b-\uff3d\uff5b\uff5d\uff5f-\uff65]/.test(next)
}

function sanitizeSegments(payload, maximumSegments) {
    const input = Array.isArray(payload) ? payload : payload?.translation_segments
    if (!Array.isArray(input))
        return []

    const limit = Math.max(1, Math.min(32, Math.floor(maximumSegments || 12)))
    const result = []
    const seen = new Set()
    for (let index = input.length - 1; index >= 0 && result.length < limit; index--) {
        const item = input[index]
        if (!item || typeof item !== "object" || Array.isArray(item)
                || typeof item.id !== "string" || typeof item.source !== "string")
            continue
        const id = item.id.trim()
        const source = item.source.trim()
        if (!id || !source || seen.has(id))
            continue
        seen.add(id)
        const translated = typeof item.translated === "string" ? item.translated.trim() : ""
        const requestedPrefix = typeof item.translated_source === "string"
            ? item.translated_source.trim() : (item.pending === false ? source : "")
        const pairedSource = translated.length > 0 && isExactSourcePrefix(source, requestedPrefix)
            ? requestedPrefix : ""
        const pending = item.pending !== false || pairedSource.length < source.length
        // Older workers have no separator and retain their sentence-per-line layout.
        const separator = item.separator === " " || item.separator === "" ? item.separator : "\n"
        const speaker = Number.isInteger(item.speaker) && item.speaker > 0 ? item.speaker : null
        result.push({ id, source, translated: pairedSource ? translated : "",
            translated_source: pairedSource, pending, separator, speaker })
    }
    return result.reverse()
}

// Use the same exact source/target spans everywhere in the bilingual view.
function matchingPairs(segments) {
    const pairs = []
    let lineBreak = false
    for (const segment of segments) {
        lineBreak = lineBreak || segment.separator === "\n"
        if (!segment.translated)
            continue
        const separator = !pairs.length ? "" : (lineBreak ? "\n" : " ")
        pairs.push({
            id: segment.id,
            source: segment.translated_source,
            translated: segment.translated,
            translated_source: segment.translated_source,
            pending: segment.pending,
            speaker: segment.speaker,
            separator
        })
        lineBreak = false
    }
    return pairs
}

function escapeRichText(text) {
    return String(text ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;")
        .replace(/\r\n?|\n/g, "<br>")
}

function colorIndex(id, colorCount) {
    // Backend IDs end with a monotonic sequence number. Cycling by that number
    // cycles through the palette without changing colours when older phrases
    // scroll out of view.
    const numericSuffix = String(id).match(/(\d+)$/)
    if (numericSuffix) {
        const number = Number(numericSuffix[1])
        if (Number.isSafeInteger(number))
            return number % colorCount
    }
    let hash = 2166136261
    for (let index = 0; index < String(id).length; index++)
        hash = Math.imul(hash ^ String(id).charCodeAt(index), 16777619)
    return (hash >>> 0) % colorCount
}

function colorChannels(color) {
    let hex = String(color).replace(/^#/, "")
    // QColor strings use #aarrggbb when an alpha component is present.
    if (hex.length === 8)
        hex = hex.slice(2)
    if (!/^[0-9a-f]{6}$/i.test(hex))
        return [0, 0, 0]
    return [0, 2, 4].map(offset => parseInt(hex.slice(offset, offset + 2), 16) / 255)
}

function channelsHex(channels) {
    return "#" + channels.map(value => Math.round(Math.max(0, Math.min(1, value)) * 255)
        .toString(16).padStart(2, "0")).join("")
}

function luminance(color) {
    const channels = colorChannels(color).map(value => value <= 0.04045
        ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4))
    return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722
}

function contrastRatio(foreground, background) {
    const first = luminance(foreground)
    const second = luminance(background)
    return (Math.max(first, second) + 0.05) / (Math.min(first, second) + 0.05)
}

function contrastAdjustedColor(candidate, background, minimumContrast) {
    if (contrastRatio(candidate, background) >= minimumContrast)
        return candidate

    const blackRatio = contrastRatio("#000000", background)
    const whiteRatio = contrastRatio("#ffffff", background)
    const destination = blackRatio >= whiteRatio ? 0 : 1
    const fallback = destination === 0 ? "#000000" : "#ffffff"
    if (contrastRatio(fallback, background) < minimumContrast)
        return fallback // Best available contrast on unusually mid-tone themes.

    const channels = colorChannels(candidate)
    let lower = 0
    let upper = 1
    let result = fallback
    for (let step = 0; step < 12; step++) {
        const mix = (lower + upper) / 2
        const adjusted = channelsHex(channels.map(value => value + (destination - value) * mix))
        if (contrastRatio(adjusted, background) >= minimumContrast) {
            result = adjusted
            upper = mix
        } else {
            lower = mix
        }
    }
    return result
}

function colorForId(id, palette, background, minimumContrast) {
    return contrastAdjustedColor(palette[colorIndex(id, palette.length)], background, minimumContrast)
}

function displaySegments(segments, translated) {
    const speakerFlow = segments.some(segment => segment.speaker && (!translated || segment.translated))
    const displayed = []
    let lastSpeaker = null
    let pendingBreak = false
    for (const segment of segments) {
        pendingBreak = pendingBreak || (segment.separator !== " " && segment.separator !== "")
        if (translated && !segment.translated.length)
            continue

        // A short, unlabelled fragment does not imply a change of voice.
        const speakerChanged = segment.speaker && lastSpeaker && segment.speaker !== lastSpeaker
        const lineBreak = speakerFlow ? speakerChanged : pendingBreak
        const separator = displayed.length ? (lineBreak ? "\n" : " ") : ""
        displayed.push({ segment, separator, speakerChanged })
        if (segment.speaker)
            lastSpeaker = segment.speaker
        pendingBreak = false
    }
    return displayed
}

function speakerPrefix(item, label) {
    return label && item.speakerChanged ? label.replace("%1", String(item.segment.speaker)) + ": " : ""
}

// Never attach the current live suffix to an older translation. Copy the
// displayed text at the moment the reader pauses so speaker updates can continue.
function reviewPairs(segments) {
    return segments.filter(item => item.pending === false && item.source
            && item.translated && item.source === item.translated_source)
        .map(item => ({id:item.id, source:item.source, translated:item.translated}))
}

function preparePalette(palette, background, neutralColor, minimumContrast) {
    return {
        neutral: contrastAdjustedColor(neutralColor, background, minimumContrast),
        colors: palette.map(candidate => contrastAdjustedColor(candidate, background, minimumContrast))
    }
}

function markup(segments, translated, palette, background, neutralColor, minimumContrast, speakerLabel = "") {
    return renderSegments(segments, translated,
        preparePalette(palette, background, neutralColor, minimumContrast), speakerLabel, false)
}

function renderSegments(segments, translated, palette, speakerLabel, styled) {
    // StyledText provides reliable line counts and avoids a full HTML document.
    // Its supported color tag is <font>, unlike the RichText screen reader.
    const wrap = (color, text) => styled ? `<font color="${color}">${text}</font>`
        : `<span style="color:${color};">${text}</span>`
    const lines = []
    for (const item of displaySegments(segments, translated)) {
        const segment = item.segment
        const completed = segment.translated.length > 0
        const color = completed ? palette.colors[colorIndex(segment.id, palette.colors.length)] : palette.neutral
        const separator = item.separator === "\n" ? "<br>" : item.separator
        const label = escapeRichText(speakerPrefix(item, speakerLabel))
        if (!translated && completed && segment.translated_source.length < segment.source.length) {
            const prefix = escapeRichText(segment.translated_source)
            const suffix = escapeRichText(segment.source.slice(segment.translated_source.length))
            lines.push(separator + wrap(color, label + prefix) + wrap(palette.neutral, suffix))
        } else {
            const text = translated ? segment.translated : segment.source
            lines.push(separator + wrap(color, label + escapeRichText(text)))
        }
    }
    return lines.join("")
}

function plainText(segments, translated, speakerLabel = "") {
    return displaySegments(segments, translated).map(item => {
        const text = translated ? item.segment.translated : item.segment.source
        return item.separator + speakerPrefix(item, speakerLabel) + text
    }).join("")
}
