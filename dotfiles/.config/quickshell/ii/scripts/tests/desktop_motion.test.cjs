const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {test} = require('node:test');
const root = path.resolve(__dirname, '../..');
const appearance = fs.readFileSync(path.join(root, 'modules/common/Appearance.qml'), 'utf8');
function duration(name, reduced) {
    const match = appearance.match(new RegExp(`readonly property real ${name}: ([^\\n]+)`));
    assert.ok(match, `Missing motion token ${name}`);
    return vm.runInNewContext(match[1], {root: {reduceMotion: reduced}});
}
test('spatial transitions stay animated and finish promptly', () => {
    for (const [name, expected] of Object.entries({expressiveFastSpatialDuration: 220, expressiveDefaultSpatialDuration: 320, expressiveSlowSpatialDuration: 450, expressiveEffectsDuration: 150})) {
        assert.equal(duration(name, false), expected);
        assert.equal(duration(name, true), 0);
    }
});
test('the settings window and overlay use the same interruptible reveal', () => {
    for (const file of ['settings.qml', 'modules/ii/overlay/settingsMenu/SettingsMenu.qml']) {
        assert.match(fs.readFileSync(path.join(root, file), 'utf8'), /SettingsPageLoader \{/);
    }
    const loader = fs.readFileSync(path.join(root, 'modules/common/widgets/SettingsPageLoader.qml'), 'utf8');
    assert.match(loader, /instant: Appearance\.reduceMotion/);
    assert.match(loader, /onInstantChanged: if \(instant\) finish\(\)/);
});
