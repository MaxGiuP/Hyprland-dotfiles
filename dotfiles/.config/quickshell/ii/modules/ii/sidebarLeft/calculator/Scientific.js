// Standard and scientific modes share a serializable keystroke state. A frame
// holds the operands already entered inside one level of parentheses.
function create(scientific) {
    return {
        scientific: !!scientific, angle: "DEG", fe: false, memory: null,
        groups: [], terms: [], entry: "", value: 0, label: "",
        pending: false, done: false, repeat: null, error: ""
    };
}

function clear(s) {
    s.groups = [];
    s.terms = [];
    s.repeat = null;
    s.done = false;
    s.error = "";
    setValue(s, 0, "");
}

function checked(x) {
    if (Number.isNaN(x)) throw new Error("Invalid input");
    if (!Number.isFinite(x)) throw new Error("Overflow");
    return x;
}

function divide(a, b) {
    if (b === 0) throw new Error("Cannot divide by zero");
    return a / b;
}

function format(x, fe) {
    const rounded = Number(x.toPrecision(15));
    const n = Number.isSafeInteger(x) || !Number.isFinite(rounded) ? x : rounded;
    return fe ? n.toExponential() : String(n);
}

function setValue(s, value, label) {
    s.value = checked(value);
    s.entry = "";
    s.label = label || "";
    s.pending = false;
}

function labelFor(s) {
    return s.label || format(s.value, false);
}

function opLabel(op) {
    return ({ "*": "×", "/": "÷", "-": "−", pow: "^", root: "ʸ√", logbase: "logᵧ" })[op] || op;
}

function prefix(terms) {
    return terms.map(t => t.label + " " + opLabel(t.op) + " ").join("");
}

function expression(s) {
    const start = s.groups.map(g => prefix(g) + "(").join("") + prefix(s.terms);
    if (s.done) return s.label + " =";
    if (s.pending) return start.replace(/\s+$/, "");
    return start || s.label ? start + (s.entry || labelFor(s)) : "";
}

function view(s) {
    const typed = s.entry.replace(/e(-?)$/, "e$10");
    return {
        result: s.error || (typed && (!s.fe || typed.includes("e")) ? typed : format(s.value, s.fe)),
        expression: expression(s), error: s.error, angle: s.angle,
        memory: s.memory !== null, fe: s.fe
    };
}

function priority(op, scientific) {
    if (!op) return 0;
    if (!scientific || op === "+" || op === "-") return 1;
    if (op === "*" || op === "/" || op === "mod") return 2;
    return 3;
}

// Decimal scaling prevents common binary floating-point artifacts in chained
// sums, products and remainders, e.g. 0.3 mod 0.1. Only scale safe integers.
function decimalPair(x, y, op) {
    const a = x.toString().split("e");
    const b = y.toString().split("e");
    const ea = Number(a[1] || 0);
    const eb = Number(b[1] || 0);
    const places = Math.max(0, (a[0].split(".")[1] || "").length - ea,
        (b[0].split(".")[1] || "").length - eb);
    const left = Number(a[0] + "e" + (places + ea));
    const right = Number(b[0] + "e" + (places + eb));
    if (Number.isSafeInteger(left) && Number.isSafeInteger(right)) {
        if (op === "*") {
            const product = left * right;
            return Number.isSafeInteger(product) ? Number(product + "e-" + (2 * places)) : x * y;
        }
        const value = op === "+" ? left + right : op === "-" ? left - right : left % right;
        if (Number.isSafeInteger(value)) return Number(value + "e-" + places);
    }
    if (op === "*") return x * y;
    return op === "+" ? x + y : op === "-" ? x - y : x % y;
}

function binary(op, x, y) {
    switch (op) {
    case "+":
    case "-":
    case "*": return decimalPair(x, y, op);
    case "/": return divide(x, y);
    case "mod":
        if (y === 0) throw new Error("Cannot divide by zero");
        return decimalPair(x, y, op);
    case "pow": return Math.pow(x, y);
    case "root":
        if (y === 0) throw new Error("Invalid input");
        if (x < 0 && Math.abs(y % 2) === 1) return -Math.pow(-x, 1 / y);
        return Math.pow(x, 1 / y);
    case "logbase":
        if (x <= 0 || y <= 0 || y === 1) throw new Error("Invalid input");
        return Math.log(x) / Math.log(y);
    }
    throw new Error("Invalid expression");
}

// Compute the visible subtotal without collapsing the input. Replacing the
// pending operator can change precedence, so the original operands must survive.
function subtotal(s, next) {
    const stack = [];
    let repeat = null;
    function reduce(value, op) {
        while (stack.length && priority(stack[stack.length - 1].op, s.scientific) >= priority(op, s.scientific)) {
            const term = stack.pop();
            repeat = {op: term.op, value: value};
            value = checked(binary(term.op, term.value, value));
        }
        return value;
    }
    for (const t of s.terms)
        stack.push({value: reduce(t.value, t.op), op: t.op});
    return {value: reduce(s.value, next), repeat: repeat};
}

function operate(s, op) {
    if (s.done) {
        s.done = false;
        s.label = "";
    }
    if (s.pending) {
        const previous = s.terms.pop();
        setValue(s, previous.value, previous.label);
    }
    if (s.terms.length >= 256) throw new Error("Invalid expression");
    const visible = subtotal(s, op).value;
    if (!s.scientific) {
        s.terms = [];
        setValue(s, visible);
    }
    s.terms.push({value: s.value, label: labelFor(s), op: op});
    setValue(s, visible);
    s.pending = true;
}

function closeGroup(s) {
    if (!s.groups.length) return;
    const value = subtotal(s).value;
    const label = "(" + prefix(s.terms) + labelFor(s) + ")";
    s.terms = s.groups.pop();
    setValue(s, value, label);
}

function equals(s) {
    if (s.done && s.repeat) {
        s.terms.push({value: s.value, op: s.repeat.op, label: format(s.value, false)});
        setValue(s, s.repeat.value);
    }
    while (s.groups.length) closeGroup(s);
    const answer = subtotal(s);
    const expr = prefix(s.terms) + (s.done && !s.terms.length ? format(s.value, false) : labelFor(s));
    setValue(s, answer.value, expr);
    s.terms = [];
    s.done = true;
    s.repeat = answer.repeat;
    return {expr: expr, out: format(s.value, s.fe)};
}

function trig(op, x, angle) {
    const quarter = angle === "DEG" ? 90 : angle === "GRAD" ? 100 : Math.PI / 2;
    const scale = (Math.PI / 2) / quarter;
    const inverse = op[0] === "a";
    const name = inverse ? op.slice(1) : op;
    const hyperbolic = name.endsWith("h");
    const base = name.slice(0, 3);
    const reciprocal = {sec: "cos", csc: "sin", cot: "tan"}[base];
    const fn = reciprocal || base;
    if (inverse) {
        if (op === "acot") return Math.atan2(1, x) / scale;
        const argument = reciprocal ? divide(1, x) : x;
        if (hyperbolic) return Math["a" + fn + "h"](argument);
        return Math["a" + fn](argument) / scale;
    }
    if (hyperbolic) {
        const value = Math[fn + "h"](x);
        return reciprocal ? divide(1, value) : value;
    }
    // Exact quadrants avoid showing residuals for sin(pi) and tan(90°).
    const q = x / quarter;
    const k = (q % 4 + 4) % 4;
    const exact = Number.isInteger(q);
    const sn = exact ? [0, 1, 0, -1][k] : Math.sin(x * scale);
    const cs = exact ? [1, 0, -1, 0][k] : Math.cos(x * scale);
    switch (base) {
    case "sin": return sn;
    case "cos": return cs;
    case "tan": return divide(sn, cs);
    case "sec": return divide(1, cs);
    case "csc": return divide(1, sn);
    case "cot": return divide(cs, sn);
    }
}

function convertAngle(x, toDms) {
    const magnitude = Math.abs(x);
    const d = Math.floor(magnitude);
    const factor = toDms ? 60 : 100;
    const target = toDms ? 100 : 60;
    const fraction = Number(((magnitude - d) * factor).toPrecision(12));
    const m = Math.floor(fraction);
    const seconds = Number(((fraction - m) * factor).toPrecision(10));
    if (!toDms && (m >= 60 || seconds >= 60)) throw new Error("Invalid input");
    return Math.sign(x) * (d + (m + seconds / target) / target);
}

function unary(op, x, angle) {
    if (/^a?(sin|cos|tan|sec|csc|cot)h?$/.test(op)) return trig(op, x, angle);
    switch (op) {
    case "sign": return -x;
    case "square": return x * x;
    case "cube": return x * x * x;
    case "sqrt": return Math.sqrt(x);
    case "cbrt": return Math.cbrt(x);
    case "abs": return Math.abs(x);
    case "inv": return divide(1, x);
    case "fact": {
        if (x < 0 || !Number.isInteger(x)) throw new Error("Invalid input");
        if (x > 170) throw new Error("Overflow");
        let result = 1;
        for (let i = 2; i <= x; ++i) result *= i;
        return result;
    }
    case "ln":
    case "log":
        if (x <= 0) throw new Error("Invalid input");
        return op === "ln" ? Math.log(x) : Math.log10(x);
    case "exp10": return Math.pow(10, x);
    case "exp2": return Math.pow(2, x);
    case "expe": return Math.exp(x);
    case "floor": return Math.floor(x);
    case "ceil": return Math.ceil(x);
    case "round": return Math.sign(x) * Math.round(Math.abs(x));
    case "dms": return convertAngle(x, true);
    case "degrees": return convertAngle(x, false);
    case "%": return x / 100;
    }
    throw new Error("Invalid expression");
}

function unaryLabel(key, value) {
    const name = {sign: "−", square: "sqr", sqrt: "√", cbrt: "∛", inv: "1/",
        exp10: "10^", exp2: "2^", expe: "e^", degrees: "deg"}[key] || key;
    if (key === "fact") return "(" + value + ")!";
    if (key === "%") return value + "%";
    return name + "(" + value + ")";
}

function edit(s, key) {
    if (s.done) clear(s);
    let text = s.entry;
    if (key === "bs") {
        if (!text) return;
        text = text.slice(0, -1);
        if (!text || text === "-") text = "0";
    } else if (key === "sign") {
        if (!text && (s.pending || !s.value)) text = "0";
        if (!text) {
            setValue(s, -s.value, unaryLabel(key, labelFor(s)));
            return;
        }
        if (text.includes("e")) text = text.includes("e-") ? text.replace("e-", "e") : text.replace("e", "e-");
        else text = text[0] === "-" ? text.slice(1) : "-" + text;
    } else if (key === "exp") {
        if (!text) text = s.pending ? "1" : format(s.value || 1, false);
        if (text.includes("e")) return;
        text += "e";
    } else if (key === ".") {
        if (text.includes(".") || text.includes("e")) return;
        text = (text || "0") + ".";
    } else {
        if (text.replace(/\D/g, "").length >= 20) return;
        text = text.replace(/^(-?)0$/, "$1") + key;
    }
    setValue(s, Number(text.replace(/e-?$/, "")));
    s.entry = text;
}

// Clipboard language is deliberately small. No script or property access.
// Function calls use the same angle settings and domain checks as buttons.
function pasted(s, input) {
    if (input.length > 512) throw new Error("Invalid expression");
    const text = input.trim().replace(/×/g, "*").replace(/÷/g, "/")
        .replace(/−/g, "-").replace(/π/g, "pi").replace(/√/g, "sqrt")
        .replace(/,/g, ".").replace(/\*\*/g, "^");
    if (!text.length || text.length > 512) throw new Error("Invalid expression");
    let pos = 0;
    function token(re) {
        while (/\s/.test(text.charAt(pos))) ++pos;
        const match = re.exec(text.slice(pos));
        if (!match) return "";
        pos += match[0].length;
        return match[0];
    }
    function parse(min, depth, percentOf) {
        if (depth > 32) throw new Error("Invalid expression");
        const sign = token(/^[+-]/);
        const number = token(/^(?:\d+\.?\d*|\.\d+)(?:[Ee][+-]?\d+)?/);
        let value;
        if (number) value = Number(number);
        else {
            const name = token(/^[a-z]+[0-9]*/i).toLowerCase();
            if (name === "pi") value = Math.PI;
            else if (name === "e") value = Math.E;
            else {
                if (!token(/^\(/)) throw new Error("Invalid expression");
                value = parse(1, depth + 1);
                if (!token(/^\)/)) throw new Error("Invalid expression");
                if (name) value = unary(name, value, s.angle);
            }
        }
        checked(value);
        if (sign === "-") value = -value;
        while (true) {
            if (token(/^!/)) {
                value = unary("fact", value, s.angle);
                continue;
            }
            if (token(/^%/)) {
                value = unary("%", value, s.angle) * (percentOf === undefined ? 1 : percentOf);
                continue;
            }
            const op = token(/^(?:[+*/^-]|mod)/);
            const key = op === "^" ? "pow" : op;
            if (priority(key, s.scientific) < min) {
                pos -= op.length;
                break;
            }
            const relative = !s.scientific && (key === "+" || key === "-");
            const right = parse(priority(key, s.scientific) + 1, depth + 1, relative ? value : undefined);
            value = checked(binary(key, value, right));
        }
        return value;
    }
    const number = parse(1, 0);
    if (pos !== text.length) throw new Error("Invalid expression");
    const literal = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:[Ee][+-]?\d+)?$/.test(text);
    setValue(s, number, literal ? text : "(" + text + ")");
}

function press(s, key) {
    try {
        if (key === "angle") {
            s.angle = s.angle === "DEG" ? "RAD" : s.angle === "RAD" ? "GRAD" : "DEG";
            return;
        }
        if (key === "fe") { s.fe = !s.fe; return; }
        if (key === "mc") { s.memory = null; return; }
        if (key === "clear") { clear(s); return; }
        if (s.error) {
            if (!/^(?:[0-9.]|ce|bs|mr|pi|e|rand|paste:.*)$/.test(key)) return;
            clear(s);
        }
        if (key === "ms" || key === "m+" || key === "m-") {
            s.memory = checked(key === "ms" ? s.value : decimalPair(s.memory || 0, s.value, key[1]));
            s.entry = "";
            return;
        }
        if (key === "=") return equals(s);
        if (["+", "-", "*", "/", "mod", "pow", "root", "logbase"].includes(key)) {
            operate(s, key);
            return;
        }
        if (key === "bs" && s.done) return;
        if (/^[0-9.]$/.test(key) || key === "bs" || key === "exp" || key === "sign") {
            if (s.done && (key === "exp" || key === "sign")) {
                s.done = false;
                s.label = "";
            }
            edit(s, key);
            return;
        }
        if (key === "ce") {
            if (s.done) clear(s);
            setValue(s, 0);
            return;
        }
        if (key === "(") {
            if (s.groups.length >= 32) throw new Error("Invalid expression");
            if (s.done) clear(s);
            if (!s.pending && (s.entry || s.label || s.value)) operate(s, "*");
            s.groups.push(s.terms);
            s.terms = [];
            setValue(s, 0);
            return;
        }
        if (key === ")") { closeGroup(s); return; }
        if (s.done) {
            s.label = "";
            s.done = false;
        }
        if (key.startsWith("paste:")) pasted(s, key.slice(6));
        else if (key === "mr") {
            if (s.memory !== null) setValue(s, s.memory);
        }
        else if (key === "pi") setValue(s, Math.PI, "π");
        else if (key === "e") setValue(s, Math.E, "e");
        else if (key === "rand") setValue(s, Math.random(), "rand()");
        else {
            let result = unary(key, s.value, s.angle);
            const last = s.terms[s.terms.length - 1];
            if (key === "%" && !s.scientific && last && (last.op === "+" || last.op === "-"))
                result *= last.value;
            const label = unaryLabel(key, labelFor(s));
            setValue(s, result, label.length > 512 ? format(checked(result), false) : label);
        }
    } catch (e) {
        s.error = e.message || "Invalid expression";
    }
}
