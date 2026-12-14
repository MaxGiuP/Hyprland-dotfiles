// Qt's JavaScript engine uses doubles for numbers and truncates bitwise
// operands to 32 bits. Store each word as an exact, fixed-width binary string.
const digits = "0123456789ABCDEF";
const priority = {or: 1, nor: 1, xor: 2, and: 3, nand: 3, shl: 4, shr: 4,
    ushr: 4, "+": 5, "-": 5, "*": 6, "/": 6, mod: 6};
const signs = {"+": "+", "-": "−", "*": "×", "/": "÷", mod: "%",
    shl: "<<", shr: ">>", ushr: ">>>", and: "AND", nand: "NAND",
    or: "OR", nor: "NOR", xor: "XOR"};

function create() {
    const s = {width: 64, base: 10, memory: null};
    reset(s);
    return s;
}

function reset(s) {
    s.value = "0".repeat(s.width);
    s.entry = "";
    s.label = "";
    s.tokens = [];
    s.groups = [];
    s.repeat = null;
    s.summary = "";
    s.waiting = false;
    s.error = "";
    s.carry = 0;
}

// Multiply and accumulate one digit at a time. Even with a QWORD, the
// intermediate values in this conversion never exceed 255.
function convert(text, from, to) {
    const out = [0];
    for (let i = 0; i < text.length; ++i) {
        let carry = digits.indexOf(text[i]);
        if (carry < 0 || carry >= from) throw "Invalid input";
        for (let j = 0; j < out.length; ++j) {
            carry += out[j] * from;
            out[j] = carry % to;
            carry = Math.floor(carry / to);
        }
        while (carry) {
            out.push(carry % to);
            carry = Math.floor(carry / to);
        }
    }
    return out.reverse().map(n => digits[n]).join("");
}

function format(bits, base) {
    if (base === 10 && bits[0] === "1") return "-" + convert(negate(bits), 2, 10);
    if (base === 2) return bits.replace(/^0+(?=.)/, "");
    return convert(bits, 2, base);
}

function inputBits(text, base, width) {
    const negative = text[0] === "-";
    const raw = negative ? text.slice(1) : text;
    if (!raw || raw.length > 64) throw "Invalid input";
    const bits = convert(raw, base, 2);
    if (bits.length > width || (base === 10 && bits.length === width &&
            !(negative && bits.indexOf("1", 1) < 0))) throw "Overflow";
    const word = bits.padStart(width, "0");
    return negative ? negate(word) : word;
}

function add(x, y, carry) {
    let result = "";
    for (let i = x.length - 1; i >= 0; --i) {
        carry += Number(x[i]) + Number(y[i]);
        result = (carry & 1) + result;
        carry >>= 1;
    }
    return result;
}

function invert(x) {
    return x.replace(/[01]/g, bit => bit === "1" ? "0" : "1");
}

function negate(x) {
    return add(invert(x), "0".repeat(x.length), 1);
}

function multiply(x, y) {
    let result = "0".repeat(x.length);
    for (let i = 0; i < y.length; ++i) {
        result = result.slice(1) + "0";
        if (y[i] === "1") result = add(result, x, 0);
    }
    return result;
}

function divide(x, y, remainder) {
    if (!y.includes("1")) throw "Cannot divide by zero";
    const a = x[0] === "1" ? negate(x) : x;
    const b = y[0] === "1" ? negate(y) : y;
    const minusB = negate(b);
    let r = "0".repeat(a.length);
    let q = "";
    for (let i = 0; i < a.length; ++i) {
        r = r.slice(1) + a[i];
        if (r >= b) {
            r = add(r, minusB, 0);
            q += "1";
        } else q += "0";
    }
    if (remainder) return x[0] === "1" ? negate(r) : r;
    return x[0] === y[0] ? q : negate(q);
}

function binary(x, op, y) {
    switch (op) {
    case "+": return add(x, y, 0);
    case "-": return add(x, negate(y), 0);
    case "*": return multiply(x, y);
    case "/": return divide(x, y, false);
    case "mod": return divide(x, y, true);
    case "shl":
    case "shr":
    case "ushr": {
        if (y[0] === "1") throw "Invalid input";
        const count = Math.min(x.length, parseInt(y, 2));
        if (op === "shl") return x.slice(count) + "0".repeat(count);
        return (op === "shr" ? x[0] : "0").repeat(count) + x.slice(0, x.length - count);
    }
    case "and": return x.replace(/1/g, (_, i) => y[i]);
    case "or": return x.replace(/0/g, (_, i) => y[i]);
    case "xor": return x.replace(/[01]/g, (bit, i) => bit === y[i] ? "0" : "1");
    case "nand": return invert(binary(x, "and", y));
    case "nor": return invert(binary(x, "or", y));
    default: throw "Invalid input";
    }
}

// Each stored operand carries the operator following it. Only collapse
// operations with precedence at least as high as the incoming operator.
function calculate(tokens, value, incoming) {
    const stack = [];
    let repeat = null;
    for (let i = 0; i <= tokens.length; ++i) {
        const next = i < tokens.length ? tokens[i] : {value: value, op: incoming};
        let current = next.value;
        while (stack.length && (!next.op || priority[stack[stack.length - 1].op] >= priority[next.op])) {
            const left = stack.pop();
            repeat = {op: left.op, value: current};
            current = binary(left.value, left.op, current);
        }
        if (i === tokens.length) return {value: current, repeat: repeat};
        stack.push({value: current, op: next.op});
    }
}

function prefix(tokens, base) {
    return tokens.map(t => (t.label || format(t.value, base)) + " " + signs[t.op] + " ").join("");
}

function view(s) {
    const entry = prefix(s.tokens, s.base) + (s.waiting ? "" : s.label);
    const expression = s.summary || s.groups.map(row => prefix(row, s.base) + "(").join("") + entry;
    return {
        result: s.entry === "-" ? "-0" : format(s.value, s.base), expression: expression.trim(), error: s.error,
        base: s.base, width: s.width, hex: format(s.value, 16), dec: format(s.value, 10),
        oct: format(s.value, 8), bin: s.value, carry: s.carry, memory: s.memory !== null
    };
}

function setOperand(s, word, entry, label) {
    s.value = word;
    s.entry = entry || "";
    s.label = label || "";
    s.summary = "";
    s.repeat = null;
    s.waiting = false;
}

function resize(bits, width) {
    return bits.slice(-width).padStart(width, bits[0]);
}

function changeFormat(s, key) {
    const n = Number(key.split(":")[1]);
    if (key.startsWith("base:")) {
        if (![2, 8, 10, 16].includes(n)) return;
        s.base = n;
    } else {
        if (![8, 16, 32, 64].includes(n)) return;
        s.width = n;
    }
    s.value = resize(s.value, s.width);
    if (s.entry) s.entry = format(s.value, s.base);
    for (const row of s.groups.concat([s.tokens])) {
        for (const token of row) {
            token.value = resize(token.value, s.width);
            token.label = "";
        }
    }
    if (s.repeat) s.repeat.value = resize(s.repeat.value, s.width);
    s.summary = "";
    s.label = "";
}

function paste(s, text) {
    if (text.length > 128) throw "Invalid input";
    let raw = text.trim().replace(/[\s_]/g, "").replace(/^−/, "-").toUpperCase();
    const prefixBase = {"0X": 16, "0B": 2, "0O": 8}[raw.slice(0, 2)];
    // In HEX, a leading 0B is a valid first byte, so keep it as hex.
    const prefixed = prefixBase && !(prefixBase === 2 && s.base === 16);
    const word = inputBits(prefixed ? raw.slice(2) : raw, prefixed ? prefixBase : s.base, s.width);
    setOperand(s, word, format(word, s.base));
}

function closeGroup(s) {
    if (!s.groups.length) return;
    const label = "(" + prefix(s.tokens, s.base) + (s.label || format(s.value, s.base)) + ")";
    const value = calculate(s.tokens, s.value, "").value;
    s.tokens = s.groups.pop();
    setOperand(s, value, "", label);
}

function finish(s) {
    while (s.groups.length) closeGroup(s);
    if (s.repeat) {
        s.tokens.push({value: s.value, op: s.repeat.op});
        s.value = s.repeat.value;
    }
    const expr = prefix(s.tokens, s.base) + (s.label || format(s.value, s.base));
    const answer = calculate(s.tokens, s.value, "");
    setOperand(s, answer.value);
    s.repeat = answer.repeat;
    s.tokens = [];
    s.summary = expr + " =";
    return {expr: expr, out: format(s.value, s.base)};
}

function rotate(s, op) {
    const x = s.value;
    const left = op === "rol" || op === "rcl";
    const throughCarry = op === "rcl" || op === "rcr";
    const outgoing = left ? x[0] : x[x.length - 1];
    const incoming = throughCarry ? String(s.carry) : outgoing;
    if (throughCarry) s.carry = Number(outgoing);
    setOperand(s, left ? x.slice(1) + incoming : incoming + x.slice(0, -1));
}

function apply(s, key) {
    if (key === "clear") return reset(s);
    if (s.error) reset(s);
    if (key.startsWith("base:") || key.startsWith("width:")) return changeFormat(s, key);
    if (key.startsWith("paste:")) return paste(s, key.slice(6));
    if (key === "mc") { s.memory = null; return; }
    if (key === "mr") {
        if (s.memory !== null) setOperand(s, resize(s.memory, s.width));
        return;
    }
    if (key === "ms" || key === "m+" || key === "m-") {
        const previous = s.memory === null ? "0".repeat(s.width) : resize(s.memory, s.width);
        s.memory = key === "ms" ? s.value : binary(previous, key[1], s.value);
        s.entry = "";
        return;
    }
    if (key === "ce") return setOperand(s, "0".repeat(s.width));
    if (key === "bs") {
        if (!s.entry) return;
        const next = s.entry.slice(0, -1).replace(/^-$/, "");
        return setOperand(s, inputBits(next || "0", s.base, s.width), next);
    }
    if (key.length === 1 && digits.includes(key)) {
        if (digits.indexOf(key) >= s.base) return;
        const text = (s.entry + key).replace(/^(-?)0+(?=.)/, "$1");
        try {
            setOperand(s, inputBits(text, s.base, s.width), text);
        } catch (error) {
            // The digit would exceed the selected word size. Keep the current entry.
        }
        return;
    }
    if (key.startsWith("bit:")) {
        const bit = Number(key.slice(4));
        if (!Number.isInteger(bit) || bit < 0 || bit >= s.width) return;
        const i = s.width - bit - 1;
        return setOperand(s, s.value.slice(0, i) + (s.value[i] === "1" ? "0" : "1") + s.value.slice(i + 1));
    }
    if (key === "carry") { s.carry ^= 1; return; }
    if (key === "sign") {
        if (s.waiting && s.base === 10) return setOperand(s, "0".repeat(s.width), "-");
        const value = negate(s.value);
        let entry = "";
        if (s.base === 10 && !s.waiting && (s.entry || !s.value.includes("1"))) {
            entry = !s.value.includes("1") && s.entry !== "-" ? "-" : format(value, 10);
        }
        return setOperand(s, value, entry);
    }
    if (key === "not") return setOperand(s, invert(s.value));
    if (["rol", "ror", "rcl", "rcr"].includes(key)) return rotate(s, key);
    if (key === "(") {
        if (s.groups.length >= 32) throw "Overflow";
        if (!s.waiting && (s.entry || s.label || s.value.includes("1"))) apply(s, "*");
        s.groups.push(s.tokens);
        s.tokens = [];
        return setOperand(s, "0".repeat(s.width));
    }
    if (key === ")") return closeGroup(s);
    if (key === "=") return finish(s);
    if (Object.prototype.hasOwnProperty.call(priority, key)) {
        if (s.waiting) {
            s.tokens[s.tokens.length - 1].op = key;
            return;
        }
        if (s.tokens.length >= 128) throw "Overflow";
        const value = calculate(s.tokens, s.value, key).value;
        s.tokens.push({value: s.value, op: key, label: s.label});
        setOperand(s, value);
        s.waiting = true;
    }
}

function press(s, key) {
    try {
        return apply(s, String(key)) || null;
    } catch (error) {
        s.error = typeof error === "string" ? error : "Invalid input";
        return null;
    }
}
