.pragma library
.import "../modules/ii/overview/WindowSearch.js" as Search
function windows(entries, query) { return Search.rank(entries, query); }
function settings(entries, pages, query, translate) {
    if (!String(query).trim()) return [];
    return entries.map(function(entry,i) {
        const label = translate ? translate(entry.label) : entry.label;
        const score = Math.max(Search.score(label, query), Search.score(entry.label, query));
        return {entry:entry,label:label,index:i,score:score};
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
