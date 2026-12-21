const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {test} = require('node:test');
const root = path.resolve(__dirname, '../..');
test('grouped utilities retain named actions and bounded popup placement', () => {
    const file = path.join(root, 'modules/ii/bar/UtilitiesPopup.qml');
    assert.ok(fs.existsSync(file), 'Grouped utilities popup is not implemented');
    const text = fs.readFileSync(file, 'utf8');
    for (const token of ['PopupAdjustment.SlideX', 'PopupAdjustment.SlideY', 'StyledFlickable', 'Accessible.name', 'Appearance.reduceMotion'])
        assert.ok(text.includes(token), `Missing utility popup safeguard: ${token}`);
    const buttons = fs.readFileSync(path.join(root, 'modules/ii/bar/UtilButtons.qml'), 'utf8');
    for (const token of ['groupUtilities', 'Color picker', 'On-screen keyboard', 'Live captions', 'Settings'])
        assert.ok(buttons.includes(token), `Utility not reachable: ${token}`);
});
