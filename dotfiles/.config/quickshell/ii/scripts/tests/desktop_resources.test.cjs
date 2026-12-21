const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {test} = require('node:test');
const source = fs.readFileSync(path.resolve(__dirname, '../../modules/ii/bar/Resources.qml'), 'utf8');
test('original resource-rich bar is restored', () => {
    assert.ok(!source.includes('function showMetric('), 'Compact resource policy must not hide original bar content');
    assert.ok(source.includes('shown: root.gpuAvailable || root.gpuDriverMismatch'));
    assert.ok(!/id: netSlot\s+visible:/.test(source), 'Network graph stays visible');
    assert.ok(source.includes('Config.options.bar.resources.alwaysShowCpu'));
    assert.ok(source.includes('Config.options.bar.resources.alwaysShowSwap'));
});
