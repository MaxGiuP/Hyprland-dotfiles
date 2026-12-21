#!/usr/bin/env node
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const helper = path.resolve(__dirname, '../../modules/settings/DesktopSettingsLists.js');
const context = vm.createContext({});
if (fs.existsSync(helper)) vm.runInContext(fs.readFileSync(helper, 'utf8').replace(/^\.pragma library\s*/m, ''), context);
const plain = value => JSON.parse(JSON.stringify(value));
let count = 0;
function test(name, run) { try { run(); console.log(`ok - ${name}`); count++; } catch (e) { console.error(`FAIL - ${name}: ${e.message}`); process.exitCode = 1; } }
test('parse accepts a string array and preserves exact desktop IDs', () => {
    assert.equal(typeof context.parseList, 'function', 'parseList helper must exist');
    assert.deepEqual(plain(context.parseList('["org.kde.dolphin", "kitty"]', false)), {ok: true, value: ['org.kde.dolphin', 'kitty'], error: ''});
});
test('parse reports syntax errors without returning a value', () => {
    const result = context.parseList('["kitty",', false);
    assert.equal(result.ok, false); assert.ok(result.error); assert.equal(result.value, undefined);
});
test('parse rejects objects, non-string elements and empty IDs', () => {
    for (const text of ['{}', '[7]', '[null]', '["  "]']) assert.equal(context.parseList(text, false).ok, false, text);
});
test('regex validation rejects malformed and blank patterns', () => {
    assert.equal(typeof context.validateRegex, 'function', 'validateRegex helper must exist');
    assert.ok(context.validateRegex('[')); assert.ok(context.validateRegex('   '));
});
test('regex validation preserves valid pattern text and gives row errors', () => {
    assert.equal(context.validateRegex('^steam_app_.*$'), '');
    assert.deepEqual(plain(context.parseList('["^steam_app_.*$", "foo\\\\.bar"]', true)).value, ['^steam_app_.*$', 'foo\\.bar']);
    const invalid = context.parseList('["ok", "["]', true);
    assert.equal(invalid.ok, false); assert.match(invalid.error, /Row 2/);
});
test('reorder moves the selected app without mutating the config array', () => {
    assert.equal(typeof context.moveItem, 'function', 'moveItem helper must exist');
    const source = ['a', 'b', 'c'];
    assert.deepEqual(plain(context.moveItem(source, 0, 2)), ['b', 'c', 'a']);
    assert.deepEqual(plain(context.moveItem(source, 2, 0)), ['c', 'a', 'b']);
    assert.deepEqual(source, ['a', 'b', 'c']);
});
test('reorder boundary and invalid indices leave list unchanged', () => {
    for (const [from, to] of [[0, -1], [2, 3], [-1, 0], [0, 0], [0.5, 1]])
        assert.deepEqual(plain(context.moveItem(['a', 'b', 'c'], from, to)), ['a', 'b', 'c']);
    assert.deepEqual(plain(context.moveItem([], 0, 1)), []);
});
console.log(`${count} tests passed`);
