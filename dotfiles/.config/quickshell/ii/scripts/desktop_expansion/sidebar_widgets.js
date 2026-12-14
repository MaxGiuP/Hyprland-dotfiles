.pragma library

var widgetIds = ["weather", "news", "markets"];

function validId(id) { return widgetIds.indexOf(id) !== -1; }

function cloneMap(map) {
    return map && typeof map === "object" && !Array.isArray(map)
        ? JSON.parse(JSON.stringify(map)) : {};
}

function setEnabled(map, id, value) {
    var result = cloneMap(map);
    if (!validId(id) || typeof value !== "boolean") return result;
    result.sidebarWidgets = cloneMap(result.sidebarWidgets);
    result.sidebarWidgets[id] = cloneMap(result.sidebarWidgets[id]);
    result.sidebarWidgets[id].enabled = value;
    return result;
}

function move(map, id, delta) {
    var result = cloneMap(map);
    if (!validId(id) || (delta !== -1 && delta !== 1)) return result;
    result.sidebarWidgets = cloneMap(result.sidebarWidgets);
    var order = effectiveOrder(result.sidebarWidgets);
    var from = order.indexOf(id), to = from + delta;
    if (to >= 0 && to < order.length) {
        order.splice(from, 1);
        order.splice(to, 0, id);
    }
    result.sidebarWidgets.order = order;
    return result;
}

function reset(map) {
    var result = cloneMap(map);
    widgetIds.forEach(function(id) { result = setEnabled(result, id, id !== "markets"); });
    result.sidebarWidgets.order = widgetIds.slice();
    return result;
}

// Readers take the sidebarWidgets state; writers take the full desktopExpansion map.
function effectiveOrder(state) {
    var result = [];
    // JsonAdapter restores arrays as Qt sequence wrappers; normalize to JS data
    // before Array.isArray so persisted order behaves like freshly edited order.
    var normalized = cloneMap(state);
    var order = Array.isArray(normalized.order) ? normalized.order : [];
    order.concat(widgetIds).forEach(function(id) {
        if (validId(id) && result.indexOf(id) === -1) result.push(id);
    });
    return result;
}

function enabled(state, id) {
    if (!validId(id)) return false;
    var value = state && state[id] && state[id].enabled;
    return typeof value === "boolean" ? value : id !== "markets";
}
