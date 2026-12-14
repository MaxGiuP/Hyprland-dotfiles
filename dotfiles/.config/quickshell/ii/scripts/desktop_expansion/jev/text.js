.pragma library
// Count Unicode scalar values like Rust str::chars, not UTF-16 units.
function characterCount(text) {
    return text.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
}
