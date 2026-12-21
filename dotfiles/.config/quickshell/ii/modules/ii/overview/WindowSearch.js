.pragma library
function score(text, query) {
    text = String(text || "").toLowerCase();
    query = String(query || "").trim().toLowerCase();
    if (!query) return 0;
    var position = 0, total = 0, previous = -2;
    for (var i = 0; i < query.length; i++) {
        if (/\s/.test(query[i])) continue;
        var found = text.indexOf(query[i], position);
        if (found < 0) return -1;
        total += 10 + (found === previous + 1 ? 8 : 0) + (found === 0 || /[\s._-]/.test(text[found - 1]) ? 5 : 0) - Math.min(found - position, 8);
        previous = found;
        position = found + 1;
    }
    return total;
}
function rank(windows, query) {
    return windows.map(function(w, i) {
        return {window:w, index:i, score:Math.max(score(w.title,query),score(w.class,query),score((w.class || "") + " " + (w.title || ""),query))};
    }).filter(function(r) {return r.score >= 0;}).sort(function(a,b) {return b.score-a.score || a.index-b.index;}).map(function(r) {return r.window;});
}
