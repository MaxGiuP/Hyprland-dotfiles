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
        || desktopEntry === "phonelink"
        || appName === "kde connect"
        || appName === "kdeconnect"
        || appName === "phone link"
        || appIcon === "kdeconnect"
        || ((appName === "notify-send" || appName === "shell" || appName === "")
            && (summary === "kde connect" || summary === "kdeconnect" || summary === "phone link"));
}

var MAIL_CLIENT_DESKTOP_IDS = [
    "io.github.MaxGiuP.QuickMail.desktop",
    "Mailspring.desktop",
    "org.mozilla.Thunderbird.desktop",
    "thunderbird.desktop",
    "org.gnome.Evolution.desktop",
    "org.kde.kmail2.desktop",
    "org.gnome.Geary.desktop",
    "eu.betterbird.Betterbird.desktop",
    "betterbird.desktop",
    "proton-mail.desktop",
    "tutanota-desktop.desktop"
];

var MAIL_WINDOW_TOKENS = [
    "io.github.maxgiup.quickmail",
    "quickmail",
    "quickmail-ui",
    "mailspring",
    "thunderbird",
    "org.mozilla.thunderbird",
    "evolution",
    "org.gnome.evolution",
    "kmail",
    "org.kde.kmail2",
    "geary",
    "org.gnome.geary",
    "betterbird",
    "eu.betterbird.betterbird",
    "proton-mail",
    "tutanota-desktop",
    "bluemail"
];

var BROWSER_WINDOW_TOKENS = [
    "brave-browser",
    "brave",
    "firefox",
    "org.mozilla.firefox",
    "chromium",
    "google-chrome",
    "chrome",
    "zen",
    "zen-browser",
    "vivaldi",
    "vivaldi-stable",
    "microsoft-edge",
    "librewolf",
    "epiphany",
    "org.gnome.epiphany",
    "thorium-browser"
];

function classifyMailProvider(value) {
    const norm = stripDesktopSuffix(value);
    if (!norm) return "";
    if (norm === "gmail" || norm === "google mail" || norm === "com.google.android.gm")
        return "gmail";
    if (norm === "outlook" || norm === "microsoft outlook" || norm === "hotmail" || norm === "com.microsoft.office.outlook")
        return "outlook";
    if (norm === "proton mail" || norm === "protonmail" || norm === "proton-mail" || norm === "ch.protonmail.android")
        return "proton";
    if (norm === "yahoo mail" || norm === "yahoo! mail" || norm === "com.yahoo.mobile.client.android.mail")
        return "yahoo";
    if (norm === "fastmail" || norm === "com.fastmail.app")
        return "fastmail";
    if (norm === "tuta" || norm === "tuta mail" || norm === "tutanota" || norm === "tutanota-desktop" || norm === "de.tutao.tutanota")
        return "tuta";
    if (norm === "icloud mail" || norm === "apple mail")
        return "icloud";
    if (norm === "zoho mail")
        return "zoho";
    if (norm === "gmx" || norm === "gmx mail")
        return "gmx";
    if (norm === "web.de" || norm === "web.de mail")
        return "webde";
    if (MAIL_WINDOW_TOKENS.indexOf(norm) !== -1
        || /^(?:k-?9\s*mail|fairemail|spark(?:\s+mail)?|bluemail|samsung\s+email|aquamail|canary\s+mail|edison\s+mail|superhuman|hey(?:\s+email)?|nine(?:\s+mail)?|libero\s+mail|virgilio\s+mail|tim\s+mail|mail|e-?mail|posta)$/.test(norm)) {
        return "generic";
    }
    return "";
}

function webmailUrlForProvider(provider) {
    switch (normalize(provider)) {
    case "gmail":
        return "https://mail.google.com/";
    case "outlook":
        return "https://outlook.live.com/mail/";
    case "proton":
        return "https://mail.proton.me/";
    case "yahoo":
        return "https://mail.yahoo.com/";
    case "fastmail":
        return "https://app.fastmail.com/";
    case "tuta":
        return "https://app.tuta.com/";
    case "icloud":
        return "https://www.icloud.com/mail/";
    case "zoho":
        return "https://mail.zoho.com/";
    case "gmx":
        return "https://navigator.gmx.net/mail";
    case "webde":
        return "https://web.de/email/";
    default:
        return "";
    }
}

function splitSenderAndMessage(rawBody) {
    const clean = plainText(rawBody);
    const sep = clean.indexOf(": ");
    if (sep > 0 && sep <= 60) {
        const candidateSender = clean.slice(0, sep).trim();
        if (!/^(?:https?|file|mailto)$/i.test(candidateSender) && !/^\d{1,2}:\d{2}$/.test(candidateSender)) {
            return {
                sender: candidateSender,
                message: clean.slice(sep + 2).trim()
            };
        }
    }
    return { sender: "", message: clean };
}

function bridgedDesktopCandidatesFor(appName) {
    const norm = normalize(appName);
    const map = {
        "telegram": ["org.telegram.desktop", "telegram-desktop", "Telegram"],
        "whatsapp": ["com.rtosta.zapzap", "whatsapp-for-linux", "whatsdesk", "WhatsApp"],
        "signal": ["signal", "signal-desktop", "org.whispersystems.Signal"],
        "discord": ["discord", "com.discordapp.Discord", "vesktop", "dev.vencord.Vesktop"],
        "slack": ["slack", "com.slack.Slack"],
        "spotify": ["com.spotify.Client", "spotify"],
        "element": ["io.element.Element", "im.riot.Riot", "element-desktop"],
        "teams": ["teams-for-linux", "com.github.IsmaelMartinez.teams_for_linux"],
        "tradingview": ["tradingview", "com.tradingview.tradingview"],
        "interactive brokers": ["tws", "ibkr"],
        "ibkr": ["tws", "ibkr"],
        "google messages": ["phonelink", "io.linmax.phonelink"],
        "google photos": ["phonelink", "io.linmax.phonelink"],
        "google find hub": ["phonelink", "io.linmax.phonelink"],
        "google quick share": ["phonelink", "io.linmax.phonelink"]
    };
    return map[norm] || [String(appName ?? "").trim()];
}

function bridgedWebUrlFor(appName, summary, body) {
    const norm = normalize(appName);
    if (!norm) return "";
    switch (norm) {
    case "whatsapp":
        return "https://web.whatsapp.com/";
    case "telegram":
        return "https://web.telegram.org/";
    case "instagram":
        return "https://www.instagram.com/";
    case "youtube":
        return "https://www.youtube.com/";
    case "youtube music":
    case "yt music":
        return "https://music.youtube.com/";
    case "discord":
        return "https://discord.com/app";
    case "slack":
        return "https://app.slack.com/";
    case "x":
    case "twitter":
        return "https://x.com/notifications";
    case "reddit":
        return "https://www.reddit.com/";
    case "github":
        return "https://github.com/notifications";
    case "linkedin":
        return "https://www.linkedin.com/notifications/";
    case "messenger":
        return "https://www.messenger.com/";
    case "facebook":
        return "https://www.facebook.com/notifications";
    case "tiktok":
        return "https://www.tiktok.com/";
    case "spotify":
        return "https://open.spotify.com/";
    case "tradingview":
        return "https://www.tradingview.com/";
    case "dexscreener":
        return "https://dexscreener.com/";
    case "ft":
    case "financial times": {
        const headline = plainText(body) || plainText(summary);
        if (headline.length >= 10)
            return "https://www.ft.com/search?q=" + encodeURIComponent(headline.slice(0, 110));
        return "https://www.ft.com/";
    }
    case "bbc":
    case "bbc news":
        return "https://www.bbc.co.uk/news";
    case "reuters":
        return "https://www.reuters.com/";
    case "bloomberg":
        return "https://www.bloomberg.com/";
    default:
        return "";
    }
}

function isKdeConnectDaemonStatus(summaryText, bodyText) {
    const sum = normalize(summaryText);
    const body = normalize(bodyText);
    if (!sum || sum === "kde connect" || sum === "kdeconnect")
        return true;
    if (/\b(?:battery|batteria|akku|batterie|paired|pairing|gekoppelt|associato|file received|datei empfangen|file ricevuto|clipboard|zwischenablage|appunti|ping|ringing)\b/.test(sum))
        return true;
    if (/\b(?:pixel|galaxy|iphone|ipad|oneplus|xiaomi|nothing phone|motorola|redmi)\b/.test(sum)
        && !/\b(?:meteo|weather|wetter|mail|calendar|kalender|calendario)\b/.test(sum))
        return true;
    if (/^(?:battery|akku|batteria|low battery)\b/.test(body) && /\d+%/.test(body))
        return true;
    return false;
}

function resolveKdeConnectDestination(notif) {
    const kdeFallback = {
        kind: "kde_connect",
        deviceId: String(notif.deviceId ?? ""),
        deviceName: String(notif.deviceName ?? ""),
        appName: String(notif.appName ?? ""),
        summary: plainText(notif.summary),
        body: plainText(notif.body)
    };

    const localTransferPath = extractFirstLocalPath(notif.body) || extractFirstLocalPath(notif.summary);
    const rawSum = plainText(notif.summary);
    const rawBody = plainText(notif.body);
    if (localTransferPath.length > 0 && /\b(?:file|datei|received|empfangen|ricevuto|saved|gespeichert|salvato|download)\b/i.test(rawSum + " " + rawBody)) {
        return { kind: "path", target: localTransferPath };
    }

    let bridgedApp = "";
    let innerSummary = "";
    let innerBody = "";

    if (notif.isPhoneNotif) {
        const phoneApp = plainText(notif.appName);
        const deviceName = plainText(notif.deviceName);
        if (!phoneApp || normalize(phoneApp) === normalize(deviceName)
            || normalize(phoneApp) === "kde connect" || normalize(phoneApp) === "kdeconnect") {
            return kdeFallback;
        }
        bridgedApp = phoneApp;
        innerSummary = rawSum;
        innerBody = rawBody;
    } else {
        if (isKdeConnectDaemonStatus(rawSum, rawBody))
            return kdeFallback;
        bridgedApp = rawSum;
        const split = splitSenderAndMessage(rawBody);
        innerSummary = split.sender;
        innerBody = split.message;
    }

    const normApp = normalize(bridgedApp);
    const mailProvider = classifyMailProvider(normApp);
    if (mailProvider.length > 0) {
        return {
            kind: "email",
            provider: mailProvider,
            appName: bridgedApp,
            summary: innerSummary,
            body: innerBody
        };
    }

    if (/^(?:meteo(?:\s+pixel)?|pixel\s+weather|google\s+weather|weather|wetter|accuweather|breezy\s+weather)$/i.test(bridgedApp)) {
        return { kind: "sidebar_today" };
    }

    if (/^(?:(?:google|samsung|proton|fossify|simple|business)\s+)?(?:calendar|calendario|kalender|agenda|etar)$/i.test(bridgedApp)) {
        return { kind: "calendar" };
    }

    if (/^(?:(?:google|samsung)\s+)?(?:clock|orologio|uhr|timer|alarm|sveglia|wecker)$/i.test(bridgedApp)) {
        return { kind: "timer" };
    }

    if (/^(?:google\s+tasks|tasks|attività|aufgaben|reminders|promemoria|erinnerungen)$/i.test(bridgedApp)) {
        return { kind: "todo" };
    }

    if (/^(?:(?:google|samsung|android)\s+)?(?:messages|messaggi|nachrichten|sms|mms|phone|telefono|telefon|dialer|calls?|chiamate|anrufe)$/i.test(bridgedApp)) {
        return kdeFallback;
    }

    return {
        kind: "bridged_app",
        appName: bridgedApp,
        desktopCandidates: bridgedDesktopCandidatesFor(normApp),
        summary: innerSummary,
        body: innerBody,
        fallback: kdeFallback
    };
}

function resolveSpecialDestination(notif) {
    if (!notif) return null;

    if (isKdeConnectNotification(notif)) {
        return resolveKdeConnectDestination(notif);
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

    if (appName === "quickmail" || desktopEntry === "io.github.maxgiup.quickmail") {
        const combinedQm = summary + " " + body;
        if (/not installed|install quickmail|nicht installiert|non installato|unavailable|nicht verfügbar|non disponibile|authentication|authorization|authorize|account needs|no quickmail accounts|anmeldung|autorisierung|autenticazione|autorizzazione/.test(combinedQm)) {
            return { kind: "settings", pageId: "accounts", subTab: 1 };
        }
        if (/\b(?:calendar|kalender|calendario|agenda)\b/.test(summary)) {
            return { kind: "quickmail_calendar" };
        }
        return {
            kind: "email",
            provider: "generic",
            appName: "QuickMail",
            summary: plainText(notif.summary),
            body: plainText(notif.body)
        };
    }

    const directMailProvider = classifyMailProvider(appName) || classifyMailProvider(desktopEntry);
    if (directMailProvider.length > 0 && appName !== "notify-send" && appName !== "shell") {
        return {
            kind: "email",
            provider: directMailProvider,
            appName: String(notif.appName ?? ""),
            summary: plainText(notif.summary),
            body: plainText(notif.body)
        };
    }

    if (isShellOrInternal && (appIcon === "mail-unread" || appIcon === "mail-message-new" || appIcon === "internet-mail")) {
        return {
            kind: "email",
            provider: "generic",
            appName: "",
            summary: plainText(notif.summary),
            body: plainText(notif.body)
        };
    }

    // Background agents delegated from Live Voice / the sidebar agent have no
    // window of their own: open the left sidebar Agent tab with their progress.
    if (appName === "live agent" || appName === "sidebar agent" || appName === "agent desk") {
        return { kind: "sidebar_left_tab", tab: "agent" };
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
            || summary.includes("sleep cancelled") || body.includes("automatic suspend")) {
            return { kind: "settings", pageId: "display", subTab: 2 };
        }
        if (summary.includes("system update") || summary.includes("updates available") || summary.includes("systemaktualisierung")) {
            return { kind: "settings", pageId: "system", subTab: 2 };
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

function isBrowserWindow(win) {
    if (!win || win.mapped === false || !win.address)
        return false;
    const winClass = stripDesktopSuffix(win.class);
    const initialClass = stripDesktopSuffix(win.initialClass);
    for (let i = 0; i < BROWSER_WINDOW_TOKENS.length; i++) {
        const tok = BROWSER_WINDOW_TOKENS[i];
        if (winClass === tok || initialClass === tok
            || winClass.endsWith("." + tok) || initialClass.endsWith("." + tok)) {
            return true;
        }
    }
    return false;
}

function matchWebmailProviderInTitle(rawTitle) {
    const title = normalize(rawTitle);
    if (!title) return "";
    if (/\b(?:gmail|mail\.google\.com)\b/.test(title)
        || (/\b(?:inbox|posta in arrivo|posteingang)\b/.test(title) && /@gmail\.com\b/.test(title)))
        return "gmail";
    if (/\b(?:outlook|hotmail|outlook\.live\.com|outlook\.office)\b/.test(title))
        return "outlook";
    if (/\b(?:proton\s*mail|mail\.proton\.me)\b/.test(title))
        return "proton";
    if (/\b(?:yahoo!?\s*mail|mail\.yahoo\.com)\b/.test(title))
        return "yahoo";
    if (/\b(?:fastmail|app\.fastmail\.com)\b/.test(title))
        return "fastmail";
    if (/\b(?:tuta(?:nota)?\s*mail|app\.tuta\.com)\b/.test(title))
        return "tuta";
    if (/\b(?:icloud\s*mail)\b/.test(title))
        return "icloud";
    if (/\b(?:zoho\s*mail)\b/.test(title))
        return "zoho";
    if (/\b(?:gmx\s*mail|navigator\.gmx)\b/.test(title))
        return "gmx";
    if (/\b(?:web\.de\s*mail)\b/.test(title))
        return "webde";
    if (/\b(?:webmail|roundcube|snappymail)\b/.test(title))
        return "generic";
    return "";
}

function _titleRelevanceBonus(title, notifLike, ignoredWords) {
    if (!title || !notifLike) return 0;
    const summary = normalize(plainText(notifLike.summary));
    const body = normalize(plainText(notifLike.body));
    let bonus = 0;

    if (summary.length >= 3 && !ignoredWords[summary] && title.indexOf(summary) !== -1) {
        bonus += 25;
    }
    const keywords = _extractKeywords(summary + " " + body, ignoredWords);
    let matched = 0;
    for (let i = 0; i < keywords.length; i++) {
        if (title.indexOf(keywords[i]) !== -1) {
            matched++;
            if (matched >= 3) break;
        }
    }
    bonus += matched * 8;
    return bonus;
}

function findMatchingEmailWindow(emailDest, defaultMailDesktopId, windows) {
    if (!Array.isArray(windows) || windows.length === 0)
        return null;

    const preferredToken = stripDesktopSuffix(defaultMailDesktopId);
    const preferredProvider = normalize(emailDest?.provider);
    const ignored = { "gmail": true, "outlook": true, "proton": true, "mail": true, "email": true, "quickmail": true };

    let bestWin = null;
    let bestScore = -1;
    let bestFocusHistory = 2147483647;

    for (let i = 0; i < windows.length; i++) {
        const win = windows[i];
        if (!win || win.mapped === false || !win.address)
            continue;

        const winClass = stripDesktopSuffix(win.class);
        const initialClass = stripDesktopSuffix(win.initialClass);
        const title = normalize((win.title || "") + " " + (win.initialTitle || "")).trim();
        let score = -1;

        const isDefaultMailApp = preferredToken.length > 0
            && (winClass === preferredToken || initialClass === preferredToken
                || winClass.endsWith("." + preferredToken) || preferredToken.endsWith("." + winClass));
        const isNativeMailApp = isDefaultMailApp
            || MAIL_WINDOW_TOKENS.indexOf(winClass) !== -1
            || MAIL_WINDOW_TOKENS.indexOf(initialClass) !== -1;

        if (isNativeMailApp) {
            score = isDefaultMailApp ? 116 : 104;
        } else if (isBrowserWindow(win)) {
            const tabProvider = matchWebmailProviderInTitle(title);
            if (tabProvider.length > 0) {
                score = (preferredProvider.length > 0 && preferredProvider !== "generic" && tabProvider === preferredProvider)
                    ? 106
                    : 90;
            }
        }

        if (score < 0)
            continue;

        if (win.hidden !== true)
            score += 2;
        score += _titleRelevanceBonus(title, emailDest, ignored);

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

function _escapeRegex(text) {
    return String(text ?? "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function findMatchingBrowserWindowForApp(bridgedAppName, notifLike, windows) {
    if (!Array.isArray(windows) || windows.length === 0)
        return null;

    const appNorm = normalize(bridgedAppName);
    if (!appNorm || appNorm.length < 2)
        return null;

    const aliases = [appNorm];
    if (appNorm === "x" || appNorm === "twitter") {
        aliases.push("twitter", " / x");
    } else if (appNorm === "ibkr" || appNorm === "interactive brokers") {
        aliases.push("interactive brokers", "client portal");
    }

    const patterns = [];
    for (let a = 0; a < aliases.length; a++) {
        const term = aliases[a].trim();
        if (term.length < 2) continue;
        patterns.push(new RegExp("(?:^|[^a-z0-9])" + _escapeRegex(term) + "(?:$|[^a-z0-9])", "i"));
    }
    if (patterns.length === 0)
        return null;

    const ignored = {};
    const appWords = appNorm.split(/[^a-z0-9]+/);
    for (let w = 0; w < appWords.length; w++) {
        if (appWords[w]) ignored[appWords[w]] = true;
    }

    let bestWin = null;
    let bestScore = -1;
    let bestFocusHistory = 2147483647;

    for (let i = 0; i < windows.length; i++) {
        const win = windows[i];
        if (!isBrowserWindow(win))
            continue;

        const title = normalize((win.title || "") + " " + (win.initialTitle || "")).trim();
        if (!title)
            continue;

        let matchedBrand = false;
        for (let p = 0; p < patterns.length; p++) {
            if (patterns[p].test(title)) {
                matchedBrand = true;
                break;
            }
        }
        if (!matchedBrand)
            continue;

        let score = 92;
        if (win.hidden !== true)
            score += 2;
        score += _titleRelevanceBonus(title, notifLike, ignored);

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
