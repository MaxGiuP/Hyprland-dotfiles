.pragma library

// Pure helpers shared by the QML editors and executable Node tests.
function parseList(text, regexes) {
    var value;
    try { value = JSON.parse(text); }
    catch (error) { return {ok: false, error: "Invalid JSON: " + error.message}; }
    if (!Array.isArray(value)) return {ok: false, error: "Expected an array of strings."};
    for (var i = 0; i < value.length; ++i) {
        if (typeof value[i] !== "string" || !value[i].trim().length)
            return {ok: false, error: "Row " + (i + 1) + ": enter a non-empty string."};
        if (regexes) {
            var message = validateRegex(value[i]);
            if (message) return {ok: false, error: "Row " + (i + 1) + ": " + message};
        }
    }
    return {ok: true, value: value, error: ""};
}

function moveItem(items, from, to) {
    var next = items.slice();
    if (!Number.isInteger(from) || !Number.isInteger(to)
            || from < 0 || to < 0 || from >= next.length || to >= next.length) return next;
    next.splice(to, 0, next.splice(from, 1)[0]);
    return next;
}

function validateRegex(pattern) {
    if (typeof pattern !== "string" || !pattern.trim().length)
        return "Enter a non-empty regular expression.";
    try { new RegExp(pattern); }
    catch (error) { return "Invalid regular expression: " + error.message; }
    return "";
}
