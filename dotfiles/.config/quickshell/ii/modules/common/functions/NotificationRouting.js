.pragma library

function normalize(value) {
    return String(value ?? "").trim().toLowerCase();
}

function stripDesktopSuffix(value) {
    return normalize(value).replace(/\.desktop$/i, "");
}

function plainText(value) {
    return String(value ?? "")
        .replace(/<[^>]*>/g, " ")
        .replace(/&quot;/gi, '"')
        .replace(/&(?:apos|#39|#x27);/gi, "'")
        .replace(/&lt;/gi, "<")
        .replace(/&gt;/gi, ">")
        .replace(/&amp;/gi, "&")
        .replace(/\s+/g, " ")
        .trim();
}

function isKdeConnectNotification(notif) {
    if (!notif) return false;
    if (notif.isPhoneNotif) return true;
    const desktopEntry = stripDesktopSuffix(notif.desktopEntry);
    const appName = normalize(notif.appName);
    const appIcon = normalize(notif.appIcon);
    const summary = normalize(plainText(notif.summary));
    return desktopEntry.startsWith("org.kde.kdeconnect")
        || desktopEntry === "kdeconnect"
        || appName === "kde connect"
        || appName === "kdeconnect"
        || appIcon === "kdeconnect"
        || ((appName === "notify-send" || appName === "shell" || appName === "")
            && (summary === "kde connect" || summary === "kdeconnect"));
}

function resolveSpecialDestination(notif) {
    if (!notif) return null;

    if (isKdeConnectNotification(notif)) {
        return {
            kind: "kde_connect",
            deviceId: String(notif.deviceId ?? ""),
            deviceName: String(notif.deviceName ?? ""),
            appName: String(notif.appName ?? ""),
            summary: plainText(notif.summary),
            body: plainText(notif.body)
        };
    }

    const appName = normalize(notif.appName);
    const desktopEntry = stripDesktopSuffix(notif.desktopEntry);
    const appIcon = normalize(notif.appIcon);
    const summary = normalize(plainText(notif.summary));
    const body = normalize(plainText(notif.body));

    const isShellOrInternal = appName === "shell"
        || appName === "quickshell"
        || appName === "notify-send"
        || (appName === "" && desktopEntry === "");

    if (appName === "recorder") {
        return { kind: "recordings_dir" };
    }

    if (appName === "wallpaper switcher"
        || appIcon === "image-missing"
        || (isShellOrInternal && summary.includes("wallpaper"))) {
        return { kind: "wallpaper_selector" };
    }

    if (appName === "quickmail") {
        return { kind: "settings", pageId: "accounts", subTab: 1 };
    }

    if (appName === "text selection query") {
        return { kind: "sidebar_left_tab", tab: "ai" };
    }

    if (appName === "udiskie") {
        const mountedPath = extractFirstLocalPath(notif.body) || extractFirstLocalPath(notif.summary);
        if (mountedPath.length > 0) {
            return { kind: "path", target: mountedPath };
        }
        return { kind: "settings", pageId: "system-tools", subTab: 2 };
    }

    if (appName === "drive health") {
        return { kind: "settings", pageId: "system", subTab: 1 };
    }

    if (isShellOrInternal) {
        if (summary.includes("timer") || summary.includes("pomodoro") || summary.includes("countdown")) {
            return { kind: "timer" };
        }
        if (summary.includes("calendar") || summary.includes("kalender") || summary.includes("calendario") || summary.includes("agenda")) {
            return { kind: "calendar" };
        }
        if (summary === "todo" || summary.includes("task reminder") || summary.includes("aufgabe")) {
            return { kind: "todo" };
        }
        if (summary.includes("weather") || summary.includes("wetter") || summary.includes("meteo")) {
            return { kind: "sidebar_today" };
        }
        if (summary.includes("agent desk") || summary.includes("agent session")) {
            return { kind: "sidebar_left_tab", tab: "agents" };
        }
        if (summary.includes("ollama") || summary.includes("gemini") || summary.includes("ai response")) {
            return { kind: "sidebar_left_tab", tab: "ai" };
        }
        if (summary.includes("translation") || summary.includes("übersetzung") || summary.includes("traduzione")) {
            return { kind: "settings", pageId: "language", subTab: 2 };
        }
        if (summary.includes("bluetooth")) {
            return { kind: "settings", pageId: "connectivity", subTab: 1 };
        }
        if (summary.includes("warp") || summary.includes("vpn") || summary.includes("wi-fi") || summary.includes("wifi")
            || summary.includes("ethernet") || summary.includes("network") || summary.includes("netzwerk") || summary.includes("rete")) {
            return { kind: "settings", pageId: "connectivity", subTab: 0 };
        }
        if (summary.includes("night light") || summary.includes("nachtlicht") || summary.includes("luce notturna") || summary.includes("hyprsunset")) {
            return { kind: "settings", pageId: "display", subTab: 1 };
        }
        if (summary.includes("battery") || summary.includes("akku") || summary.includes("batterie") || summary.includes("batteria")
            || body.includes("automatic suspend")) {
            return { kind: "settings", pageId: "display", subTab: 2 };
        }
        if (summary.includes("storage space") || summary.includes("speicherplatz") || summary.includes("spazio di archiviazione")
            || summary.includes("disk space") || summary.includes("backup missed") || summary.includes("nvme")
            || body.includes("btrfs") || body.includes("boot partition")) {
            return { kind: "settings", pageId: "system", subTab: 1 };
        }
        if (summary.includes("removable drive") || summary.includes("usb drive")) {
            return { kind: "settings", pageId: "system-tools", subTab: 2 };
        }
        if (summary.includes("superpaste") || summary.includes("clipboard") || summary.includes("zwischenablage")
            || summary.includes("appunti") || summary === "screen text") {
            return { kind: "settings", pageId: "clipboard" };
        }
        if (summary.includes("bar layout") || summary.includes("leistenlayout")) {
            return { kind: "settings", pageId: "bar-layout" };
        }
        if (summary === "dock" || summary === "andocken" || summary.includes("colloid-kde")
            || summary.includes("theme required") || summary.includes("desktop preset")) {
            return { kind: "settings", pageId: "personalisation" };
        }
        if (summary.includes("layout")) {
            return { kind: "settings", pageId: "hyprland" };
        }
        if (summary.includes("gpu") || appIcon === "nvidia"
            || summary.includes("steam cannot start")
            || summary.includes("dampf kann nicht starten")
            || summary.includes("vapore non può partire")
            || summary.includes("quickshell recovery")
            || appName === "quickshell") {
            return { kind: "settings", pageId: "system", subTab: 3 };
        }
        if (summary.includes("music") || summary.includes("musik") || summary.includes("musica")
            || summary.includes("audio") || summary.includes("volume") || summary.includes("lautstärke")) {
            return { kind: "settings", pageId: "audio", subTab: 0 };
        }
        if (summary.includes("welcome") || summary.includes("willkommen") || summary.includes("benvenuto")) {
            return { kind: "settings", pageId: "home" };
        }
        if (appName === "shell") {
            return { kind: "settings", pageId: "notifications", subTab: 1 };
        }
    }

    return null;
}

function cleanTrailingPunctuation(urlOrPath) {
    let result = String(urlOrPath ?? "").trim();
    while (/[.,;:!?'"\])>]+$/.test(result)) {
        const lastChar = result.slice(-1);
        if (lastChar === ")" && (result.match(/\(/g) || []).length >= (result.match(/\)/g) || []).length)
            break;
        if (lastChar === "]" && (result.match(/\[/g) || []).length >= (result.match(/\]/g) || []).length)
            break;
        result = result.slice(0, -1);
    }
    return result;
}

function extractFirstUrl(rawText) {
    const raw = String(rawText ?? "");
    const hrefMatch = raw.match(/<a\b[^>]*?\bhref\s*=\s*["'](https?:\/\/[^"'<>]+|file:\/\/[^"'<>]+|mailto:[^"'<>]+)["']/i);
    if (hrefMatch && hrefMatch[1]) {
        return hrefMatch[1].trim();
    }

    const decoded = plainText(raw);
    const urlMatch = decoded.match(/\b(https?:\/\/[^\s<>"']+|file:\/\/[^\s<>"']+)/i);
    if (urlMatch && urlMatch[1]) {
        return cleanTrailingPunctuation(urlMatch[1]);
    }

    return "";
}

function extractFirstLocalPath(rawText) {
    const decoded = plainText(rawText);
    const pathMatch = decoded.match(/(?:^|[\s"'`(])((?:\/home\/[^\s"'`<>)|]+|~\/[^\s"'`<>)|]+|\/tmp\/[^\s"'`<>)|]+|\/run\/media\/[^\s"'`<>)|]+|\/media\/[^\s"'`<>)|]+|\/mnt\/[^\s"'`<>)|]+))/);
    if (pathMatch && pathMatch[1]) {
        return cleanTrailingPunctuation(pathMatch[1]);
    }
    return "";
}

function resolveContentDestination(notif) {
    if (!notif) return null;

    const url = extractFirstUrl(notif.body) || extractFirstUrl(notif.summary);
    if (url.length > 0) {
        return { kind: "url", target: url };
    }

    const path = extractFirstLocalPath(notif.body) || extractFirstLocalPath(notif.summary);
    if (path.length > 0) {
        return { kind: "path", target: path };
    }

    return null;
}

function candidateAppTokens(notif, desktopEntryObj) {
    const tokens = [];
    function pushToken(val) {
        const raw = String(val ?? "").trim();
        if (!raw || raw.startsWith("/") || raw.startsWith("file://")
            || raw.startsWith("image://") || raw.startsWith("material:"))
            return;
        const cleaned = stripDesktopSuffix(raw);
        if (!cleaned || cleaned.length === 0) return;
        if (tokens.indexOf(cleaned) === -1)
            tokens.push(cleaned);
        const tail = cleaned.split(".").slice(-1)[0];
        if (tail && tail.length >= 3 && tokens.indexOf(tail) === -1)
            tokens.push(tail);
    }

    pushToken(desktopEntryObj?.startupClass);
    pushToken(desktopEntryObj?.id);
    pushToken(notif?.desktopEntry);
    pushToken(notif?.appIcon);

    const appName = normalize(notif?.appName);
    if (appName.length > 0
        && appName !== "shell"
        && appName !== "quickshell"
        && appName !== "notify-send"
        && appName !== "kde connect"
        && appName !== "kdeconnect") {
        pushToken(appName);
        const slug = appName.replace(/\s+/g, "-");
        pushToken(slug);
        const firstWord = appName.split(/\s+/)[0];
        if (firstWord && firstWord.length >= 4)
            pushToken(firstWord);
    } else if (appName === "notify-send") {
        const summaryToken = normalize(plainText(notif?.summary));
        if (summaryToken.length >= 3 && /^[a-z0-9._-]+$/.test(summaryToken)) {
            pushToken(summaryToken);
        }
    }

    const entryName = normalize(desktopEntryObj?.name);
    if (entryName.length > 0) {
        pushToken(entryName);
        pushToken(entryName.replace(/\s+/g, "-"));
    }

    return tokens;
}

var _GENERIC_NOTIF_WORDS = {
    "ready": true, "input": true, "needs": true, "confirmation": true,
    "finished": true, "complete": true, "completed": true, "started": true,
    "stopped": true, "failed": true, "error": true, "warning": true,
    "alert": true, "message": true, "messages": true, "notification": true,
    "new": true, "from": true, "with": true, "your": true, "that": true,
    "this": true, "have": true, "been": true, "will": true, "please": true,
    "tool": true, "agent": true
};

function _extractKeywords(text, ignoredSet) {
    if (!text) return [];
    const rawWords = text.split(/[^a-z0-9]+/);
    const out = [];
    for (let i = 0; i < rawWords.length; i++) {
        const w = rawWords[i];
        if (!w || w.length < 3) continue;
        if (w.length === 3 && /^(?:the|and|for|are|but|not|you|all|can|her|was|one|our|out|has|had|how|now|new)$/.test(w))
            continue;
        if (_GENERIC_NOTIF_WORDS[w] || ignoredSet[w]) continue;
        if (out.indexOf(w) === -1)
            out.push(w);
    }
    return out;
}

function scoreWindowMatch(win, tokens, notif) {
    if (!win || win.mapped === false || !win.address)
        return -1;

    const winClass = stripDesktopSuffix(win.class);
    const initialClass = stripDesktopSuffix(win.initialClass);
    if (!winClass && !initialClass)
        return -1;

    let baseScore = -1;
    for (let i = 0; i < tokens.length; i++) {
        const token = tokens[i];
        if (!token) continue;

        if (winClass === token || initialClass === token) {
            baseScore = Math.max(baseScore, 100);
        } else if (winClass.endsWith("." + token) || token.endsWith("." + winClass)
            || initialClass.endsWith("." + token) || token.endsWith("." + initialClass)) {
            baseScore = Math.max(baseScore, 92);
        } else if (token.length >= 4 && (winClass.indexOf(token) !== -1 || initialClass.indexOf(token) !== -1
            || token.indexOf(winClass) !== -1 && winClass.length >= 4)) {
            baseScore = Math.max(baseScore, 80);
        }
    }

    if (baseScore < 0)
        return -1;

    // Slight preference for visible windows over inactive group tabs / hidden special workspaces
    // when title relevance is otherwise tied.
    if (win.hidden !== true)
        baseScore += 2;

    const title = normalize((win.title || "") + " " + (win.initialTitle || "")).trim();
    if (title.length === 0)
        return baseScore;

    const appName = normalize(notif?.appName);
    const ignoredWords = {};
    if (appName.length > 0) {
        const appParts = appName.split(/[^a-z0-9]+/);
        for (let k = 0; k < appParts.length; k++) {
            if (appParts[k]) ignoredWords[appParts[k]] = true;
        }
    }
    for (let t = 0; t < tokens.length; t++) {
        const tokParts = String(tokens[t]).split(/[^a-z0-9]+/);
        for (let k = 0; k < tokParts.length; k++) {
            if (tokParts[k]) ignoredWords[tokParts[k]] = true;
        }
    }

    const summary = normalize(plainText(notif?.summary));
    const body = normalize(plainText(notif?.body));
    let titleBonus = 0;

    if (summary.length >= 3 && summary !== appName && !ignoredWords[summary] && title.indexOf(summary) !== -1) {
        titleBonus += 30;
    }

    if (body.length >= 4) {
        const colonIdx = body.indexOf(":");
        const afterColon = colonIdx >= 0 ? body.slice(colonIdx + 1).trim() : "";
        if (afterColon.length >= 4 && title.indexOf(afterColon) !== -1) {
            titleBonus += 28;
        } else if (body.length <= 120 && !ignoredWords[body] && title.indexOf(body) !== -1) {
            titleBonus += 22;
        }
    }

    const keywords = _extractKeywords(summary + " " + body, ignoredWords);
    let matchedKeywords = 0;
    for (let j = 0; j < keywords.length; j++) {
        if (title.indexOf(keywords[j]) !== -1) {
            matchedKeywords++;
            if (matchedKeywords >= 3) break;
        }
    }
    titleBonus += matchedKeywords * 10;

    return baseScore + titleBonus;
}

function findMatchingWindow(notif, desktopEntryObj, windows) {
    if (!Array.isArray(windows) || windows.length === 0)
        return null;

    const tokens = candidateAppTokens(notif, desktopEntryObj);
    if (tokens.length === 0)
        return null;

    let bestWin = null;
    let bestScore = -1;
    let bestFocusHistory = 2147483647;

    for (let i = 0; i < windows.length; i++) {
        const win = windows[i];
        const score = scoreWindowMatch(win, tokens, notif);
        if (score < 0)
            continue;

        const focusHistory = Number.isFinite(Number(win.focusHistoryID))
            ? Number(win.focusHistoryID)
            : 2147483646;

        if (score > bestScore || (score === bestScore && focusHistory < bestFocusHistory)) {
            bestScore = score;
            bestFocusHistory = focusHistory;
            bestWin = win;
        }
    }

    return bestWin;
}
