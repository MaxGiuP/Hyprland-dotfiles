// Translate Shell lists ISO tags, English names and endonyms in parallel columns.
function catalog(list) {
    const rows = String(list).split("\n").map(line => line.trim().split(/\s{2,}/))
        .filter(parts => parts.length === 3 && /^[\w-]+$/.test(parts[0]))
        .map(([code, english, name]) => ({code, english, name}));
    return rows.length ? rows : [
        {code:"de", english:"German", name:"Deutsch"},
        {code:"en", english:"English", name:"English"}
    ];
}

function language(rows, label) {
    const key = String(label || "auto").toLowerCase().replace("_", "-");
    return rows.find(row => [row.name,row.code,row.english].some(value => value.toLowerCase() === key))
        ?? rows.find(row => row.code === key.split("-")[0])
        ?? {code:key, name:label, english:label};
}

function parse(raw, rows, source, target) {
    const text = raw.replace(/\x1B\[[0-9;]*[A-Za-z]/g, "").replace(/\r/g, "").trim();
    if (!text || /^\[(error|warning)\]/i.test(text)) return null;
    const marker = /^\[\s*(.+?)\s*->\s*(.+?)\s*\]$/m.exec(text);
    const parts = marker ? text.split(marker[0]) : text.split(/\n\s*\n/);
    let primary = parts.shift().trim();
    if (!primary) return null;
    const details = parts.join("\n\n").trim();
    const detected = source === "auto" && marker ? language(rows, marker[1]).code : source;
    // The dictionary may contain several similar nouns with different articles.
    // Require an exact, unambiguous entry for the translated word.
    if (target === "de") {
        const articles = details.split("\n").map(line => /^\s*\((der|die|das)\)\s+(.+?)\s*$/.exec(line))
            .filter(match => match && match[2] === primary).map(match => match[1]);
        if (articles.length && articles.every(value => value === articles[0]))
            primary = articles[0] + " " + primary;
    }
    return {primary, details, detected};
}
