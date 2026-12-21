// Executes the actual service QML JavaScript functions, without desktop interaction.
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const base = require('path').resolve(__dirname, '../..');
function load(file, names, state) {
    const source = fs.readFileSync(base + '/' + file, 'utf8');
    const context = vm.createContext(state); context.root = context;
    for (const name of names) {
        const start = source.indexOf('function ' + name + '(');
        assert(start >= 0, `${file}: missing behavior ${name}`);
        const open = source.indexOf('{', start); let end = open + 1, depth = 1;
        while (depth && end < source.length) { if (source[end] === '{') depth++; if (source[end] === '}') depth--; end++; }
        vm.runInContext(source.slice(start, end), context);
    }
    return context;
}
const which = process.argv[2] || 'demand';
if (which === 'demand') {
    for (const file of ['services/SystemMetrics.qml', 'services/ResourceUsage.qml']) {
        const s = load(file, ['setConsumerDemand', 'releaseConsumer', 'hasDemand'], { consumers: [], demandTrackingEnabled: false });
        const bar = {}, popup = {};
        assert.equal(s.hasDemand('network'), true, 'unmigrated consumers keep safe fallback');
        s.demandTrackingEnabled = true;
        assert.equal(s.hasDemand('network'), false);
        s.setConsumerDemand(bar, true, ['network', 'gpu', 'resources']);
        s.setConsumerDemand(popup, true, ['resources']);
        assert.equal(s.hasDemand('network'), true);
        s.setConsumerDemand(bar, false, ['network', 'gpu', 'resources']);
        assert.equal(s.hasDemand('network'), false);
        assert.equal(s.hasDemand('resources'), true, 'one hidden consumer must not stop another');
        s.setConsumerDemand(popup, true, ['resources']);
        assert.equal(s.consumers.length, 2, 'updates must not duplicate registrations');
        s.releaseConsumer(popup); assert.equal(s.hasDemand('resources'), false);
        s.releaseConsumer(bar); assert.equal(s.consumers.length, 0);
    }
} else if (which === 'metadata') {
    const s = load('services/WallpaperMetadata.qml', ['request', 'invalidate', 'acceptResult'], {
        path: '/a', cache: {}, revision: 0, generation: 0, requestPending: false,
        refresh: { restart() {} }, identify: { running: false, sampledPath: '/a', sampledGeneration: 0 }
    });
    s.request('/a');
    s.requestPending = false;
    s.identify.running = true;
    s.request('/a'); assert.equal(s.requestPending, false, 'in-flight lookup shared across monitors');
    s.identify.running = false;
    s.acceptResult('/a', 0, '1920 1080', 0);
    assert.equal(s.cache['/a'].width, 1920);
    s.requestPending = false; s.request('/a'); assert.equal(s.requestPending, false, 'cache hit should not spawn');
    s.invalidate('/a'); assert.equal(s.cache['/a'], undefined);
    s.acceptResult('/a', 0, '800 600', 0); assert.equal(s.cache['/a'], undefined, 'stale result cannot refill invalidated cache');
    s.acceptResult('/a', 1, '800 600', 0); assert.equal(s.cache['/a'].height, 600);
    s.invalidate('/a'); s.acceptResult('/a', 2, 'bad', 1); assert.equal(s.cache['/a'].width, 0);
    s.requestPending = false; s.request('/a'); assert.equal(s.requestPending, false, 'failure cached until invalidation');
} else if (which === 'layout') {
    const source = fs.readFileSync(base + '/modules/ii/layoutSwitcher/LayoutSwitcher.qml', 'utf8');
    const active = source.match(/id: layoutSwitcherLoader[\s\S]*?active: ([^\n]+)/)[1].trim();
    assert.equal(vm.runInNewContext(active, {root:{isOpen:false}}), false, 'closed dialog must unload');
    assert.equal(vm.runInNewContext(active, {root:{isOpen:true}}), true);
    const s = load('modules/ii/layoutSwitcher/LayoutSwitcher.qml', ['selectCurrentLayout'], {
        layouts: [{command:'master'}], currentLayoutCommand: '', layoutSwitcherLoader: {item:null}
    });
    s.selectCurrentLayout('master'); assert.equal(s.currentLayoutCommand, 'master', 'late process result is safe after closing');
    s.layoutSwitcherLoader.item = {selectedIndex:3}; s.selectCurrentLayout('master'); assert.equal(s.layoutSwitcherLoader.item.selectedIndex, 0);
} else if (which === 'transition') {
    const source = fs.readFileSync(base + '/modules/ii/background/Background.qml', 'utf8');
    const expression = source.match(/id: wallpaperRevealTexture[\s\S]*?sourceItem: ([^\n]+)/)[1];
    const item = {};
    assert.equal(vm.runInNewContext(expression, {bgRoot:{wallpaperRevealActive:false}, wallpaperRevealSourceItem:item}), null, 'idle shader texture must release source');
    assert.equal(vm.runInNewContext(expression, {bgRoot:{wallpaperRevealActive:true}, wallpaperRevealSourceItem:item}), item);
} else if (which === 'scale') {
    const queued = [];
    const s = load('modules/ii/background/Background.qml', ['updateZoomScale', 'applyWallpaperScale'], {
        Qt: {callLater(fn) {queued.push(fn)}}, wallpaperWidth: 1, wallpaperHeight: 1,
        wallpaperPath:'/a', screenWidth:1920, screenHeight:1080, preferredWallpaperScale:1.1,
        WallpaperMetadata: {request() {}, dimensions:{width:3840,height:2160}}
    });
    s.bgRoot = s;
    s.WallpaperMetadata.path = '/a';
    s.updateZoomScale();
    assert.equal(s.wallpaperWidth, 1, 'size-change handler must not mutate geometry reentrantly');
    assert.equal(queued.length, 1);
    queued[0]();
    assert.equal(s.wallpaperWidth, 3840);
    assert.equal(s.effectiveWallpaperScale, 1.1);
    s.WallpaperMetadata.dimensions = {width:960,height:540};
    s.applyWallpaperScale(); assert.equal(s.effectiveWallpaperScale, 2);
    s.WallpaperMetadata.path = '/b';
    s.applyWallpaperScale(); assert.equal(s.wallpaperWidth, 1920, 'never apply stale path dimensions');
} else throw Error('unknown case');
console.log('PASS ' + which);
