// The engine accepts tokens independent of the user's decimal separator and language.
function keys(mode, second, shift) {
    if (mode === "standard")
        return ["%", "ce", "clear", "bs",
                "inv", "square", "sqrt", "/",
                "7", "8", "9", "*",
                "4", "5", "6", "-",
                "1", "2", "3", "+",
                "sign", "0", ".", "="]
    if (mode === "programmer") {
        const shifts = [["shl", "shr"], ["shl", "ushr"], ["rol", "ror"], ["rcl", "rcr"]][shift]
        return ["A", "B", "C", "D", "E", "F",
                shifts[0], shifts[1], "clear", "ce", "bs", "/",
                "and", "or", "7", "8", "9", "*",
                "xor", "not", "4", "5", "6", "-",
                "nand", "nor", "1", "2", "3", "+",
                "(", ")", "sign", "0", "mod", "="]
    }
    return ["second", "pi", "e", "clear", "bs",
            second ? "cube" : "square", "inv", "abs", "exp", "mod",
            second ? "cbrt" : "sqrt", "(", ")", "fact", "/",
            second ? "root" : "pow", "7", "8", "9", "*",
            second ? "exp2" : "exp10", "4", "5", "6", "-",
            second ? "logbase" : "log", "1", "2", "3", "+",
            second ? "expe" : "ln", "sign", "0", ".", "="]
}

const labels = {
    "clear":"C", "ce":"CE", "inv":"1/x", "square":"x²", "cube":"x³", "sqrt":"√x",
    "cbrt":"∛x", "root":"ʸ√x", "pow":"xʸ", "abs":"|x|", "exp":"exp", "fact":"n!",
    "exp2":"2ˣ", "exp10":"10ˣ", "expe":"eˣ", "logbase":"logᵧx", "pi":"π",
    "sign":"±", "second":"2nd", "/":"÷", "*":"×", "-":"−",
    "and":"AND", "or":"OR", "xor":"XOR", "nand":"NAND", "nor":"NOR", "not":"NOT",
    "rol":"RoL", "ror":"RoR", "rcl":"RCL", "rcr":"RCR", "shl":"≪", "shr":"≫", "ushr":">>>",
    "degrees":"→deg", "dms":"→dms", "ceil":"⌈x⌉", "floor":"⌊x⌋", "round":"round", "rand":"rand",
    "mc":"MC", "mr":"MR", "m+":"M+", "m-":"M−", "ms":"MS"
}
function label(token, decimal) {
    return token === "." ? decimal : labels[token] || token
}
function tone(token) {
    if (token === "=") return "primary"
    if (/^[0-9A-F.]$/.test(token) || token === "sign") return "number"
    if (["/", "*", "-", "+", "pow", "root"].includes(token)) return "operator"
    if (["bs", "clear", "ce"].includes(token)) return "clear"
    if (["pi", "e", "second", "square", "sqrt", "cube", "cbrt", "inv"].includes(token)) return "function"
    return "plain"
}
function word(width) {
    return ({"8":"BYTE", "16":"WORD", "32":"DWORD", "64":"QWORD"})[width]
}
function radix(base) {
    return ({"2":"BIN", "8":"OCT", "10":"DEC", "16":"HEX"})[base]
}
function groupDigits(text, length) {
    const pieces = []
    for (let i = text.length; i > 0; i -= length)
        pieces.unshift(text.slice(Math.max(0, i - length), i))
    return pieces.join("\u2009")
}
function baseValue(view, base) {
    const text = view[radix(base).toLowerCase()] || "0"
    if (base === 10) return text
    return groupDigits(text, base === 8 ? 3 : 4)
}
function resultLines(text, base) {
    if (base !== 2 || text.length <= 32) return text
    return text.slice(0, -32) + "\n" + text.slice(-32)
}
