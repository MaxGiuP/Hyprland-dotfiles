const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), vm = require('node:vm'), path = require('node:path');
const study = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../services/StudyCards.js'), 'utf8')
    .replace(/^\.pragma library\s*/, ''), study);
const now = new Date(2026, 2, 28, 17, 34).getTime();
test('a short first session, authentic German and unique stable starter keys', () => {
    const cards = study.cards(study.empty());
    assert.ok(cards.length >= 30);
    assert.equal(cards.length, new Set(cards.map(card => card.id)).size);
    assert.ok(cards.every(c => c.front && c.back && c.hint && c.lang === 'de' && c.other === 'en'));
    assert.equal(study.queue(study.empty(), now).length, 5);
});
test('personal phrase comes first and duplicate saves work in both directions', () => {
    const data = study.empty();
    const de = study.phrase(' Thanks! ', ' Danke! ', 'en-GB', 'de', now);
    assert.equal(de.front, 'Danke!');
    const saved = study.insert(data, de);
    assert.equal(study.queue(saved, now)[0].id, de.id);
    assert.equal(study.insert(saved, study.phrase('Danke!', 'Thanks!', 'de', 'en', now+1)), null);
    assert.equal(study.insert(saved, study.phrase('Danke!', 'Very kind!', 'de', 'en', now+1)).saved.length, 2);
    assert.equal(data.saved.length, 0);
    assert.equal(study.phrase('', 'x', 'de','en',now), null);
    assert.equal(study.phrase('one','two','en','en',now), null);
    assert.equal(study.phrase('a'.repeat(3000),'two','de','en',now), null);
});
test('again returns after five minutes, success advances by local calendar days', () => {
    const data = study.empty(), first = study.queue(data, now)[0];
    const again = study.grade(data, first.id, false, now);
    assert.equal(study.queue(again, now).length, 4);
    assert.equal(study.queue(again, now + 300000)[0].id, first.id);
    const pass = study.grade(again, first.id, true, now + 300000);
    assert.equal(study.reviewed(pass, now), 1);
    assert.equal(study.reviewed(pass, now+86400000), 0);
    assert.equal(study.queue(pass, now).length, 4);
    assert.equal(study.queue(pass, new Date(2026,2,29,0,1).getTime())[0].id, first.id);
    assert.equal(study.grade(pass, first.id, true, now+86400000).reviews[first.id].days, 3);
    assert.deepEqual(Object.keys(data.reviews), []);
});
test('no infinite new cards, optional extra practice, hide and forget', () => {
    let data = study.empty();
    for (const c of study.queue(data, now)) data = study.grade(data, c.id, true, now);
    assert.equal(study.queue(data, now).length, 0);
    assert.equal(study.reviewed(data, now), 5);
    const card = study.cards(data)[0];
    assert.equal(study.cards(study.remove(data, card.id)).some(c => c.id === card.id), false);
    const custom = study.phrase('Wie schön!', 'How lovely!', 'de','en',now);
    const removed = study.remove(study.grade(study.insert(data, custom),custom.id,true,now),custom.id);
    assert.equal(removed.saved.length,0);
    assert.equal(removed.reviews[custom.id],undefined);
});
test('typed recall accepts keyboard alternatives, shows diacritics and preserves meaning', () => {
    assert.equal(study.matches('Fuehren Sie mich, bitte', 'Führen Sie mich bitte!', 'de'), true);
    assert.equal(study.matches('straße', 'Strasse', 'de'), true);
    assert.equal(study.matches('schon', 'schön', 'de'), false);
    assert.equal(study.matches(' ', '', 'de'), false);
    assert.equal(study.matches('Hallo','Danke','de'),false);
});
test('stored data round trips and rejects malformed progress instead of erasing it', () => {
    let data = study.insert(study.empty(),study.phrase('Gute Nacht!', 'Good night!', 'de','en',now));
    data = study.grade(data,data.saved[0].id,true,now);
    assert.equal(JSON.stringify(study.decode(JSON.stringify(data))), JSON.stringify(data));
    for (const invalid of ['null','[]','{}','{"v":2}',JSON.stringify({...data,reviews:{bad:{days:-1}}}),JSON.stringify({...data,saved:[null]})])
        assert.throws(() => study.decode(invalid));
});
