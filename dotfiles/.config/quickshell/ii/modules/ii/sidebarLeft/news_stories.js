.pragma library

// Both default feeds publish under the same source name. Keep their URLs distinct.
function channels(items) {
    return [...new Set(items.map(item => item.feed).filter(Boolean))];
}

function select(items, expanded, selectedFeed) {
    if (!expanded) return items.slice(0, 3);
    if (!selectedFeed) return items;
    const matches = items.filter(item => item.feed === selectedFeed);
    return matches.length ? matches : items;
}

// Only the news helper's normalized local thumbnails may reach Image.source.
function previewPath(path) {
    return typeof path === "string" && /^file:\/\/\/.*\/sidebar-news\/previews\/[a-f0-9]{64}\.jpg$/.test(path) ? path : "";
}
