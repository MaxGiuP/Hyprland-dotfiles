function clone(value) { return JSON.parse(JSON.stringify(value)); }
function preview(current, incoming, previous, name) {
    var prior = previous && previous.active ? clone(previous.prior) : {};
    Object.keys(incoming).forEach(function(key) {
        if (!Object.prototype.hasOwnProperty.call(prior,key)) {
            if (!Object.prototype.hasOwnProperty.call(current,key)) throw Error('Missing existing setting: '+key);
            prior[key] = clone(current[key]);
        }
    });
    // Switching previews restores fields absent from the next preset.
    var patch = clone(prior);
    Object.keys(incoming).forEach(function(key) { patch[key]=clone(incoming[key]); });
    return {patch:patch,state:{prior:prior,active:true,name:name}};
}
function keep(state) {
    if (!state || !state.prior) throw Error('No preview to keep');
    var next=clone(state); next.active=false; return next;
}
function restore(state) {
    if (!state || !state.prior) throw Error('No prior snapshot');
    return clone(state.prior);
}
