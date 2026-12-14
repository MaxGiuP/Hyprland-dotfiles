// Injected into the isolated world of one top-level document on an explicit click.
function toggleTyping(fixes, url) {
    if (globalThis.stopLocalTyping) {
        globalThis.stopLocalTyping();
        return false;
    }
    if (location.href !== url || !/^https?:$/.test(location.protocol)) return false;
    const controller = new AbortController();
    const {signal} = controller;
    const words = [...new Set(Object.values(fixes))];
    const blocked = /password|passphrase|passcode|secret|private.key|seed.phrase|token|login|sign.in|verify|verification|credit|billing|payment|checkout|debit|bank|iban|cvc|cvv|one.time|otp|credential|authentic|security|recovery|seed.word|pin\b|e-?mail|url|phone|address|terminal|console|prompt.password|command|shell|script|developer|markdown|source|snippet|\bpre\b|code|monaco|ace[-_]|cm[-_]|xterm|sandbox|sql|json|passwort|geheim|sicherheits|pagamento|chiave|credenzial/i;
    const prose = /message|comment|reply|feedback|description|compose|body|chat|nachricht|kommentar|antwort|beschreibung|messaggio|commento|risposta|descrizione/i;
    let bound, active, candidate, undo, host, expiry, editing = false;

    function eligible(field) {
        if (location.href !== url || field !== document.activeElement ||
            !document.hasFocus() || !(field instanceof HTMLElement) ||
            field.getRootNode() !== document || !field.isConnected) return false;
        if (field instanceof HTMLTextAreaElement) {
            if (field.readOnly || field.disabled) return false;
        } else {
            if (!field.isContentEditable || !field.hasAttribute("contenteditable") ||
                field.getAttribute("role") !== "textbox") return false;
            // A blank composer may start with a single placeholder break.
            if (field.childNodes.length > 1 ||
                (field.firstChild && field.firstChild.nodeType !== Node.TEXT_NODE &&
                 field.firstChild.nodeName !== "BR")) return false;
        }
        if (field.inputMode && field.inputMode !== "text") return false;
        if (getComputedStyle(field).webkitTextSecurity !== "none") return false;
        if (field.closest('pre,code,kbd,samp,[spellcheck="false" i],[autocorrect="off" i],[aria-readonly="true"],[autocomplete]:not([autocomplete="on" i])')) return false;
        if (field.closest("form")?.querySelector('input[type="password"],[autocomplete^="cc-"],[autocomplete="one-time-code"]')) return false;
        const label = [field.id, field.getAttribute("name"), field.getAttribute("aria-label"),
            field.getAttribute("placeholder"), field.getAttribute("data-placeholder")].join(" ");
        if (!prose.test(label) || blocked.test(label)) return false;
        if (Array.from(field.labels || []).some(el => blocked.test(el.innerText))) return false;
        for (let el = field; el && el !== document.body; el = el.parentElement) {
            if (blocked.test([el.id, el.className, el.getAttribute("aria-label")].join(" "))) return false;
        }
        return true;
    }

    function clear() {
        host?.remove();
        host = candidate = undo = null;
        clearTimeout(expiry);
    }

    function snapshot() {
        if (!eligible(active)) return null;
        const plain = active instanceof HTMLTextAreaElement;
        const sel = getSelection();
        if (plain ? active.selectionStart !== active.selectionEnd :
            !sel.isCollapsed || !active.firstChild || sel.focusNode !== active.firstChild) return null;
        const end = plain ? active.selectionEnd : sel.focusOffset;
        const text = plain ? active.value : active.firstChild.data;
        if (!text || (text[end] && !/\s/.test(text[end]))) return null;
        const left = text.slice(Math.max(0, end - 100), end);
        if (/[{}\[\]@\\/_<>=$`]|:\/\/|\b(?:const|var|let|def|import|sudo|function|class)\s/.test(left)) return null;
        const match = /(?:^|\s)(\p{Lu}?\p{Ll}+(?:['’]\p{Ll}+)?)([ \u00a0]?)$/u.exec(left);
        if (!match || match[1].length < 2 || match[1].length > 30) return null;
        return {end, word: match[1], space: !!match[2]};
    }

    function apply(expected, replacement) {
        const now = snapshot();
        if (!now || !expected || expected.end !== now.end || expected.word !== now.word ||
            expected.space !== now.space) return false;
        const start = now.end - now.word.length - Number(now.space);
        if (active instanceof HTMLTextAreaElement) {
            if (active.maxLength >= 0 && active.value.length + replacement.length - (now.end - start) > active.maxLength)
                return false;
            active.setSelectionRange(start, now.end);
        } else {
            getSelection().setBaseAndExtent(active.firstChild, start, active.firstChild, now.end);
        }
        editing = true;
        try {
            if (!document.execCommand("insertText", false, replacement)) {
                if (active instanceof HTMLTextAreaElement) active.setSelectionRange(now.end, now.end);
                else getSelection().collapseToEnd();
                return false;
            }
            clear();
            if (active && !now.space) {
                undo = {word: replacement.trimEnd(), end: start + replacement.length, space: true, original: now.word};
                expiry = setTimeout(clear, 5000);
            }
            return true;
        } finally { editing = false; }
    }

    function input(event) {
        if (editing) return;
        clear();
        if (!event.isTrusted || event.isComposing || event.inputType !== "insertText" ||
            event.data?.length !== 1 || !/^\p{L}$/u.test(event.data)) return;
        const token = snapshot();
        if (!token || token.space) return;
        const key = token.word.toLowerCase();
        const capitalize = word => token.word[0] !== key[0] ? word[0].toUpperCase() + word.slice(1) : word;
        const fix = Object.hasOwn(fixes, key) ? capitalize(fixes[key]) : "";
        const options = words.filter(w => w.toLowerCase().startsWith(key) && w.length > key.length).map(capitalize);
        if (fix) options.unshift(fix);
        if (!options.length) return;
        candidate = {...token, fix};
        const state = candidate;
        host = document.createElement("div");
        host.style.cssText = "all:initial;position:fixed;bottom:24px;left:50%;transform:translateX(-50%);z-index:2147483647";
        const box = host.attachShadow({mode:"closed"});
        const row = document.createElement("div");
        row.style.cssText = "display:flex;gap:4px;padding:5px;background:#202124;border-radius:24px;box-shadow:0 3px 14px #0004";
        for (const word of [...new Set(options)].slice(0, 3)) {
            const chip = document.createElement("button");
            chip.type = "button";
            chip.tabIndex = -1;
            chip.textContent = word;
            chip.style.cssText = "font:500 14px system-ui;padding:8px 16px;border:0;border-radius:18px;cursor:pointer;" +
                (fix === word ? "background:#c2e7ff;color:#001d35" : "background:#35363a;color:white");
            chip.onpointerdown = e => {
                if (!e.isTrusted || e.button !== 0 || candidate !== state) return;
                e.preventDefault();
                apply(state, word + " ");
            };
            row.append(chip);
        }
        box.append(row);
        document.body.append(host);
        expiry = setTimeout(clear, 5000);
    }

    function before(event) {
        if (!event.isTrusted || editing || event.isComposing || !event.cancelable || event.defaultPrevented) return;
        if (event.inputType === "insertText" && event.data === " " && candidate?.fix) {
            if (apply(candidate, candidate.fix + " ")) event.preventDefault();
        } else if (event.inputType === "deleteContentBackward" && undo) {
            if (apply(undo, undo.original)) event.preventDefault();
        }
    }

    function detach() {
        clear();
        bound?.abort();
        active = null;
    }
    function focus() {
        detach();
        if (!eligible(document.activeElement)) return;
        active = document.activeElement;
        bound = new AbortController();
        const options = {signal: bound.signal};
        active.addEventListener("beforeinput", before, options);
        active.addEventListener("input", input, options);
        active.addEventListener("blur", detach, options);
        active.addEventListener("pointerdown", clear, options);
        active.addEventListener("compositionstart", clear, options);
    }

    globalThis.stopLocalTyping = () => {
        detach();
        controller.abort();
        delete globalThis.stopLocalTyping;
    };
    document.addEventListener("focusin", focus, {signal});
    window.addEventListener("focus", focus, {signal});
    window.addEventListener("blur", detach, {signal});
    window.addEventListener("pagehide", globalThis.stopLocalTyping, {signal});
    window.navigation?.addEventListener("currententrychange", () => {
        if (location.href === url) return;
        globalThis.stopLocalTyping();
        chrome.runtime.sendMessage("navigation").catch(() => {});
    }, {signal});
    focus();
    return true;
}
