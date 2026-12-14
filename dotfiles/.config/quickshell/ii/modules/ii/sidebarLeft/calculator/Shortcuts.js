// Keep unhandled events available for shell shortcuts and keyboard navigation.
function token(event, mode, shift) {
    const k = event.key;
    const mods = event.modifiers;
    const ctrl = !!(mods & Qt.ControlModifier);
    const upper = !!(mods & Qt.ShiftModifier);
    const scientific = mode === "scientific";
    const programmer = mode === "programmer";

    if (mods & Qt.MetaModifier) return "";
    if (mods & Qt.AltModifier) {
        if (ctrl || upper) return "";
        if (k === Qt.Key_1) return "mode:standard";
        if (k === Qt.Key_2) return "mode:scientific";
        if (k === Qt.Key_3 || k === Qt.Key_4) return "mode:programmer";
        return "";
    }

    // Letter shortcuts use the key code even when Ctrl changes the input text.
    const letter = k >= Qt.Key_A && k <= Qt.Key_Z ? String.fromCharCode(k) : "";
    if (scientific) {
        const trig = { S: "sin", T: "tan", O: "cos", U: "sec", I: "csc", J: "cot" }[letter];
        if (trig) return (upper ? "a" : "") + trig + (ctrl ? "h" : "");
    }
    if (ctrl) {
        if (upper) return k === Qt.Key_D ? "clearHistory" : "";
        if (scientific && k === Qt.Key_G) return "exp10";
        if (scientific && k === Qt.Key_N) return "expe";
        if (scientific && k === Qt.Key_Y) return "root";
        return { C: "copy", V: "paste", H: "history", M: "ms", P: "m+",
                 Q: "m-", R: "mr", L: "mc" }[letter] || "";
    }

    switch (k) {
    case Qt.Key_Escape: return "escape";
    case Qt.Key_Delete: return "ce";
    case Qt.Key_Backspace: return "bs";
    case Qt.Key_Enter:
    case Qt.Key_Return: return "=";
    case Qt.Key_F9: return "sign";
    }
    if (programmer) {
        if (k === Qt.Key_F12) return "width:64";
        if (k >= Qt.Key_F2 && k <= Qt.Key_F8)
            return ["width:32", "width:16", "width:8", "base:16",
                    "base:10", "base:8", "base:2"][k - Qt.Key_F2];
    } else if (scientific && k >= Qt.Key_F3 && k <= Qt.Key_F5) {
        return ["angle:DEG", "angle:RAD", "angle:GRAD"][k - Qt.Key_F3];
    }

    // Prefer the actual symbol typed on the user's keyboard layout.
    const symbol = event.text || (k >= 32 && k <= 126 ? String.fromCharCode(k) : "");
    if (/^[0-9()+*/=-]$/.test(symbol)) return symbol;
    if (symbol === "%") return mode === "standard" ? "%" : "mod";
    if (programmer) {
        if (/^[A-F]$/.test(letter)) return letter;
        if (symbol === "<" || (upper && k === Qt.Key_Comma))
            return ["shl", "shl", "rol", "rcl"][shift] || "shl";
        if (symbol === ">" || (upper && k === Qt.Key_Period))
            return ["shr", "ushr", "ror", "rcr"][shift] || "shr";
        if (upper && k === Qt.Key_Backslash) return "or";
        return { "|": "or", "^": "xor", "\\": "nor", "~": "not",
                 "&": "and", ".": "nand" }[symbol] || "";
    }
    if (symbol === "." || symbol === ",") return ".";
    if (symbol === "@") return "sqrt";
    if (k === Qt.Key_R) return "inv";
    if (k === Qt.Key_Q) return "square";
    if (!scientific) return "";
    if (symbol === "|" || (upper && k === Qt.Key_Backslash)) return "abs";
    if (k === Qt.Key_L) return upper ? "logbase" : "log";
    return { G: "exp2", M: "dms", N: "ln", P: "pi", V: "fe", X: "exp",
             Y: "pow", E: "e" }[letter]
        || { "[": "floor", "]": "ceil", "^": "pow", "#": "cube", "!": "fact" }[symbol] || "";
}
