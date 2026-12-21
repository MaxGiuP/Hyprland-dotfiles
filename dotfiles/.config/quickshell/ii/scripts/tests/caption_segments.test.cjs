// Pure rendering tests: no caption worker, capture, or network access.
// Run: node --test scripts/tests/caption_segments.test.cjs
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const utils = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../services/CaptionSegmentUtils.js'), 'utf8')
    .replace(/^\.pragma library\s*/, ''), utils);
const light = ['#3156a6', '#6a3e99', '#8c2c69', '#875200', '#17673b', '#076678'];
const dark = ['#a8c7fa', '#d0bcff', '#f2b8da', '#ffd180', '#a5d6a7', '#80deea'];
const pair = id => ({ id: `sentence-${id}`, source: `Source ${id}.`, translated: `Translation ${id}.`, pending: false });
const sanitize = payload => utils.sanitizeSegments(payload, 6);
const markup = (payload, translated = false, palette = light, background = '#f7f2fa', neutral = '#1d1b20') =>
    utils.markup(sanitize(payload), translated, palette, background, neutral, 4.5);
const renderedColors = html => Array.from(html.matchAll(/color:(#[0-9a-f]+);/g), match => match[1]);

test('both panes use the same six most recent sentence pairs in original order', () => {
    const input = Array.from({ length: 9 }, (_, index) => pair(index));
    const source = markup(input);
    const translated = markup(input, true);
    assert.equal(utils.plainText(sanitize(input), false), 'Source 3.\nSource 4.\nSource 5.\nSource 6.\nSource 7.\nSource 8.');
    assert.deepEqual(renderedColors(source), renderedColors(translated));
    assert.equal(new Set(renderedColors(source)).size, 6);
    assert.equal(input[0].source, 'Source 0.', 'input is not mutated');
});

test('live bilingual panes consume only the source spans that have matching translations', () => {
    const shared = utils.matchingPairs(sanitize([
        pair(0),
        { ...pair(1), pending: true, translated: '' },
        { ...pair(2), source: 'Ready prefix with additional raw speech', translated_source: 'Ready prefix',
            translated: 'Translated prefix', pending: true, separator: ' ' },
        { ...pair(3), source: 'Waiting for translation', pending: true, translated: '' },
    ]));
    assert.equal(Array.from(shared, item => item.id).join(','), 'sentence-0,sentence-2');
    assert.equal(utils.plainText(shared, false), 'Source 0.\nReady prefix');
    assert.equal(utils.plainText(shared, true), 'Translation 0.\nTranslated prefix');
    assert.deepEqual(renderedColors(markup(shared)), renderedColors(markup(shared, true)));
    assert.equal(utils.matchingPairs(sanitize([{ ...pair(0), translated: '' }])).length, 0);
});

test('both caption panes retain the same speaker labels across a translated prefix', () => {
    const input = [
        { ...pair(0), speaker: 1 },
        { ...pair(1), speaker: 2, source: 'Yes, I can finish it.', translated_source: 'Yes',
            translated: 'Ja', pending: true },
        { ...pair(2), speaker: '3', translated: '' },
    ];
    const shared = utils.matchingPairs(sanitize(input));
    assert.equal(utils.plainText(shared, false, 'Speaker %1'), 'Source 0.\nSpeaker 2: Yes');
    assert.equal(utils.plainText(shared, true, 'Speaker %1'), 'Translation 0.\nSpeaker 2: Ja');
    assert.match(utils.markup(shared, false, light, '#f7f2fa', '#1d1b20', 4.5, 'Speaker %1'), /Speaker 2: Yes/);
    assert.equal(sanitize(input)[2].speaker, null);
});

test('one speaker reads as continuous speech through unlabelled fragments', () => {
    const shared = utils.matchingPairs(sanitize([
        { ...pair(0), speaker: 1 },
        { ...pair(1), speaker: 1 },
        { ...pair(2), speaker: null },
        { ...pair(3), speaker: 1 },
    ]));
    assert.equal(utils.plainText(shared, false, 'Speaker %1'), 'Source 0. Source 1. Source 2. Source 3.');
    assert.equal(utils.plainText(shared, true, 'Speaker %1'), 'Translation 0. Translation 1. Translation 2. Translation 3.');
    assert.doesNotMatch(utils.markup(shared, false, light, '#f7f2fa', '#1d1b20', 4.5, 'Speaker %1'), /Speaker |<br>/);
});

test('only a confirmed change creates a new labelled turn', () => {
    const speakers = [1, null, 1, 2, 2, 1];
    const shared = utils.matchingPairs(sanitize(speakers.map((speaker, id) => ({ ...pair(id), speaker }))));
    assert.equal(utils.plainText(shared, false, 'Speaker %1'),
        'Source 0. Source 1. Source 2.\nSpeaker 2: Source 3. Source 4.\nSpeaker 1: Source 5.');
    const translated = utils.markup(shared, true, light, '#f7f2fa', '#1d1b20', 4.5, 'Speaker %1');
    assert.equal((translated.match(/<br>/g) || []).length, 2);
    assert.deepEqual(translated.match(/Speaker [0-9]+:/g), ['Speaker 2:', 'Speaker 1:']);
});

test('sentence colour remains tied to its ID after reorder and removal', () => {
    const original = [pair(7), pair(8), pair(9)];
    const colors = renderedColors(markup(original));
    assert.deepEqual(renderedColors(markup([original[2], original[0]])), [colors[2], colors[0]]);
    assert.equal(utils.colorForId('a-stable-id', light, '#f7f2fa', 4.5),
        utils.colorForId('a-stable-id', light, '#f7f2fa', 4.5));
});

test('pending or missing translations are neutral and never show stale paired text', () => {
    const input = [pair(0), { ...pair(1), pending: true, translated: 'stale result' }, { ...pair(2), translated: '' }];
    const source = markup(input);
    const translated = markup(input, true);
    assert.equal(renderedColors(source)[1], '#1d1b20');
    assert.equal(renderedColors(source)[2], '#1d1b20');
    assert.equal(renderedColors(translated).length, 1);
    assert.doesNotMatch(source + translated, /stale result/);
    assert.equal(utils.plainText(sanitize(input), true), 'Translation 0.');
    assert.equal(markup([{ ...pair(1), pending: true }], true), '');
});

test('growing speech retains a completed exact prefix and leaves the tail neutral', () => {
    const first = { id: 'sentence-7', source: 'She has', translated: 'Sie hat', pending: false, separator: '' };
    const expectedColor = renderedColors(markup([first], true))[0];
    for (const suffix of [' already', ' already left', ' already left for', ' already left for the station']) {
        const payload = { translation_segments: [{ ...first, source: first.source + suffix,
            translated_source: first.source, pending: true }] };
        const source = markup(payload);
        const translated = markup(payload, true);
        assert.deepEqual(renderedColors(source), [expectedColor, '#1d1b20']);
        assert.deepEqual(renderedColors(translated), [expectedColor]);
        assert.equal(utils.plainText(sanitize(payload), false), first.source + suffix);
        assert.equal(utils.plainText(sanitize(payload), true), first.translated);
        assert.match(source, /She has<\/span><span style="color:#1d1b20;"> already/);
        assert.match(translated, /Sie hat/);
    }
});

test('changed words, contractions, and partial words invalidate earlier prefix pairs', () => {
    for (const [source, prefix] of [
        ['She had already left', 'She has'], ['she has already left', 'She has'],
        ['reading a book', 'read'], ["can't leave", 'can'], ['can’t leave', 'can'],
        ['well-known phrase', 'well'], ['old_name', 'old'], ['Äpfel', 'Äp'],
    ]) {
        const input = [{ ...pair(1), source, translated_source: prefix, pending: true }];
        assert.equal(markup(input, true), '', `${prefix} is not a completed prefix of ${source}`);
        assert.deepEqual(renderedColors(markup(input)), ['#1d1b20']);
    }
    for (const source of ['Hello there, everyone', 'Hello there — everyone', 'Hello there…']) {
        const input = [{ ...pair(1), source, translated_source: 'Hello there', pending: true }];
        assert.notEqual(markup(input, true), '');
    }
});

test('prefix pairs survive repeated service sanitization without colouring untranslated words', () => {
    const payload = { translation_segments: [
        { ...pair(1), source: 'Read <this> & then wait', translated_source: 'Read <this>',
            translated: 'Lire <ceci>', pending: true, separator: '' },
        { ...pair(2), source: 'A newer pending sentence', translated: 'stale text', pending: true, separator: '\n' },
    ] };
    const serviceState = sanitize(payload);
    const viewState = sanitize(serviceState);
    assert.equal(JSON.stringify(viewState), JSON.stringify(serviceState));
    const source = markup(viewState);
    const translated = markup(viewState, true);
    assert.match(source, /Read &lt;this&gt;<\/span><span style="color:#1d1b20;"> &amp; then wait/);
    assert.match(translated, /Lire &lt;ceci&gt;/);
    assert.doesNotMatch(translated, /stale text|newer pending|then wait|<ceci>/);
});

test('malformed pairs are rejected and newest duplicate IDs supersede old completed results', () => {
    assert.equal(sanitize(null).length, 0);
    const input = [pair(1), null, 'invalid', { id: 2, source: 'invalid' },
        { ...pair(1), source: 'Latest source', pending: true }, { id: 'empty', source: ' ' }];
    const result = sanitize({ translation_segments: input });
    assert.equal(result.length, 1);
    assert.equal(result[0].source, 'Latest source');
    assert.equal(result[0].translated, '');
    assert.equal(sanitize([{ ...pair(1), pending: 'false' }])[0].pending, true);
});

test('markup escapes untrusted HTML, quotes, and ampersands while preserving newlines', () => {
    const input = [{ id: '<script>1', source: '<img src="x"> & \'quoted\'\nnext',
        translated: '<b>literal</b>\r\nline', pending: false }];
    assert.match(markup(input), /&lt;img src=&quot;x&quot;&gt; &amp; &#39;quoted&#39;<br>next/);
    assert.match(markup(input, true), /&lt;b&gt;literal&lt;\/b&gt;<br>line/);
    assert.doesNotMatch(markup(input), /<img|<script>/);
});

test('theme palettes and adaptive colours preserve text contrast', () => {
    for (const [palette, background] of [[light, '#f7f2fa'], [dark, '#1c1b1c']]) {
        for (let index = 0; index < 6; index++) {
            const normal = utils.colorForId(`sentence-${index}`, palette, background, 4.5);
            const accessible = utils.colorForId(`sentence-${index}`, palette, background, 7);
            assert.ok(utils.contrastRatio(normal, background) >= 4.5);
            assert.ok(utils.contrastRatio(accessible, background) >= 7);
        }
    }
    for (const background of ['#777777', '#eeeeee', '#222222', '#804010']) {
        for (const candidate of light.concat(dark))
            assert.ok(utils.contrastRatio(utils.contrastAdjustedColor(candidate, background, 4.5), background) >= 4.5);
    }
    assert.notEqual(markup([pair(1)]), markup([pair(1)], false, dark, '#1c1b1c', '#e6e1e1'));
});

test('short phrases flow inline while real sentence boundaries survive pending results', () => {
    const input = [
        { ...pair(1), separator: '' },
        { ...pair(2), separator: ' ' },
        { ...pair(3), separator: '\n', pending: true },
        { ...pair(4), separator: ' ' },
    ];
    assert.match(markup(input), /<\/span> <span/);
    assert.equal((markup(input).match(/<br>/g) || []).length, 1);
    assert.equal((markup(input, true).match(/<br>/g) || []).length, 1);
    assert.equal(utils.plainText(sanitize(input), true), 'Translation 1. Translation 2.\nTranslation 4.');
    assert.deepEqual(renderedColors(markup(input)).filter((_, index) => index !== 2),
        renderedColors(markup(input, true)));
});

test('twelve shorter units retain enough history without accepting markup separators', () => {
    const input = Array.from({ length: 16 }, (_, index) => ({ ...pair(index), separator: '<img>' }));
    const result = utils.sanitizeSegments(input);
    assert.equal(result.length, 12);
    assert.equal(result[0].source, 'Source 4.');
    assert.equal(result[0].separator, '\n');
    assert.doesNotMatch(utils.markup(result, false, light, '#f7f2fa', '#1d1b20', 4.5), /<img>/);
});

test('the prepared palette keeps the original contrast and matching IDs in both text renderers', () => {
    const segments = sanitize([pair(0), { ...pair(1), source:'Fünf < 10 & „ja“', speaker:2 }]);
    for (const palette of [light, dark]) {
        for (const background of ['#f7f2fa', '#161517', '#666666']) {
            const prepared = utils.preparePalette(palette, background, '#aaaaaa', 7);
            const expected = renderedColors(markup(segments, false, palette, background));
            const styled = utils.renderSegments(segments, false, prepared, '', true);
            assert.match(styled, /Fünf &lt; 10 &amp; „ja“/);
            assert.equal(Array.from(styled.matchAll(/<font color="(#[0-9a-f]+)">/g)).length, expected.length);
            for (const segment of segments)
                assert.ok(styled.includes(utils.colorForId(segment.id, palette, background, 7)));
        }
    }
});

test('a live exact-prefix translation can be displayed but is never available for review', () => {
    const segments = sanitize([pair(1), { ...pair(2), pending:true, source:'Hier und jetzt', translated_source:'Hier' },
        { ...pair(3), translated:'' }, { ...pair(4), pending:true, translated_source:'Source 4.' }]);
    const paired = utils.matchingPairs(segments);
    assert.equal(paired.length, 3);
    const available = utils.reviewPairs(paired);
    assert.equal(available.length, 1);
    assert.equal(available[0].id, 'sentence-1');
    paired[0].source = 'revised';
    assert.equal(available[0].source, 'Source 1.');
});
