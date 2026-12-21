// Pure functions shared by QML and behavioral Node tests.
var modules = ['sidebar','media','activeWindow','resources','workspaces','utilities','battery','clock','weather','tray','network','volume','notifications','keyboard'];
function clone(value) { return JSON.parse(JSON.stringify(value)); }
function starter() { return {left:['sidebar','media','activeWindow'],center:['resources','workspaces','utilities','battery'],right:['tray','clock','network'],fontScale:1,spacing:4}; }
function validate(value) {
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw Error('Layout must be an object');
    var keys = Object.keys(value);
    if (keys.some(function(k) { return ['left','center','right','fontScale','spacing'].indexOf(k)<0; })) throw Error('Unexpected layout field');
    var seen = [];
    ['left','center','right'].forEach(function(lane) {
        if (!Array.isArray(value[lane])) throw Error('Three lanes are required');
        value[lane].forEach(function(id) {
            if (modules.indexOf(id)<0 || seen.indexOf(id)>=0) throw Error('Unknown or duplicate module: '+id);
            seen.push(id);
        });
    });
    if (!seen.length) throw Error('Use reset to restore the legacy bar');
    if (typeof value.fontScale !== 'number' || !isFinite(value.fontScale) || value.fontScale<0.75 || value.fontScale>1.35) throw Error('Font scale must be 0.75–1.35');
    if (!Number.isInteger(value.spacing) || value.spacing<0 || value.spacing>24) throw Error('Spacing must be 0–24');
    return clone(value);
}
function effective(expansion, screen) {
    var p = (expansion || {}).barLayouts || {};
    var value = p.screens && Object.prototype.hasOwnProperty.call(p.screens,screen) ? p.screens[screen] : p.global;
    if (!value || !Object.keys(value).length) return null;
    try { return validate(value); } catch(e) { return null; }
}
function remove(layout, id) {
    var next = clone(layout);
    ['left','center','right'].forEach(function(lane) { next[lane] = next[lane].filter(function(x) { return x !== id; }); });
    return next;
}
function move(layout, id, lane, index) {
    if (modules.indexOf(id)<0 || ['left','center','right'].indexOf(lane)<0) throw Error('Invalid module or lane');
    var next = remove(layout,id);
    next[lane].splice(Math.max(0,Math.min(index,next[lane].length)),0,id);
    return validate(next);
}
function setLayout(expansion, screen, layout) {
    var next = clone(expansion || {}), p = clone(next.barLayouts || {});
    if (screen) {
        p.screens = clone(p.screens || {});
        if (layout === null) delete p.screens[screen]; else p.screens[screen] = validate(layout);
    } else { if (layout === null) delete p.global; else p.global = validate(layout); }
    next.barLayouts = p;
    return next;
}
