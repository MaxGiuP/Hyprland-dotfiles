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
function windows(entries, query) {
    return entries.map(function(w, i) {
        return {window:w, index:i, score:Math.max(score(w.title,query),score(w.class,query),score((w.class || "") + " " + (w.title || ""),query))};
    }).filter(function(r) {return r.score >= 0;}).sort(function(a,b) {return b.score-a.score || a.index-b.index;}).map(function(r) {return r.window;});
}

function settings(entries, pages, query, translate) {
    if (!String(query).trim()) return [];
    return entries.map(function(entry,i) {
        const label = translate ? translate(entry.label) : entry.label;
        const match = Math.max(score(label, query), score(entry.label, query));
        return {entry:entry,label:label,index:i,score:match};
    }).filter(function(hit) {return hit.score >= 0 && pages[hit.entry.page];})
      .sort(function(a,b) {return b.score-a.score || a.index-b.index;})
      .map(function(hit) {
          const page = pages[hit.entry.page];
          return {
              label: hit.label,
              sourceLabel: hit.entry.label,
              icon: hit.entry.icon,
              pageId: page.id,
              pageName: page.displayName,
              subTab: hit.entry.subTab === undefined ? -1 : hit.entry.subTab,
              sectionId: hit.entry.sectionId || ""
          };
      });
}

// Reserve space for each provider before returning the long tail of fuzzy hits.
// The launcher displays fifteen rows, so no provider should be crowded out.
function blend(apps, directCount, windows, settings, tools, files) {
    const count = Math.min(4, directCount);
    return apps.slice(0, count).concat(tools.slice(0, 2), settings.slice(0, 3),
        windows.slice(0, 2), files.slice(0, 3), apps.slice(count, directCount),
        tools.slice(2), settings.slice(3), windows.slice(2), files.slice(3), apps.slice(directCount));
}

function expression(query, prefix) {
    const explicit = !!prefix && query.startsWith(prefix);
    const text = (explicit ? query.slice(prefix.length) : query).trim();
    if (!text || text.length > 256 || /^-+[a-z]/i.test(text)) return "";
    if (!/^[0-9a-zA-Zµπ°√×÷−+*/^!%()., -]+$/.test(text)) return "";
    if (!explicit && !/^(?:[-+.(√π0-9]|(?:abs|a?sin|a?cos|a?tan|sqrt|log|ln|exp)\s*\()/i.test(text))
        return "";
    if (!explicit && !/[0-9π]/.test(text)) return "";
    return text;
}

function fileQuery(query, prefixes, mathExpression) {
    const text = query.trim();
    if (text.startsWith("file:")) {
        const term = text.slice(5).trim();
        return term.length >= 2 && term.length <= 120 ? term : "";
    }
    if (mathExpression || text.startsWith("window:") || text.startsWith("setting:")) return "";
    if (prefixes.some(prefix => prefix && text.startsWith(prefix))) return "";
    return text.length >= 3 && text.length <= 120 ? text : "";
}

function focusCommand(address) {
    if (!/^0x[0-9a-f]+$/i.test(String(address))) return [];
    return ["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + address + '" })'];
}
