// The service caches shortcuts between opens. Always format a copy.
function keyLabels(binding, symbols, split) {
    const keys = binding.mods.slice();
    if (binding.key !== "Super_L" && binding.key !== "Super_R")
        keys.push(binding.key);
    const labels = keys.map(key => symbols[key] || key);
    return split ? labels : [labels.join(" ")];
}

function words(text) {
    return text.toLowerCase().split(/[\s+]+/).filter(Boolean);
}

function matches(binding, title, terms, symbols, translated = "") {
    if (!terms.length)
        return true;
    const aliases = [];
    if (/^[←↑→↓]/.test(binding.key)) aliases.push("arrow pfeil");
    if (binding.mods.includes("Ctrl")) aliases.push("strg control");
    if (binding.mods.includes("Shift")) aliases.push("umschalt");
    if (binding.mods.includes("Super")) aliases.push("win meta");
    if (binding.key.toLowerCase() === "backspace") aliases.push("rücktaste");
    const label = keyLabels(binding, symbols, false)[0];
    const haystack = [title, binding.comment, binding.mods.join(" "), binding.key, label, aliases.join(" "), translated].join(" ").toLowerCase();
    return terms.every(term => haystack.includes(term));
}
