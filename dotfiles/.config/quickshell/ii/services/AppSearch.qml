pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell

/**
 * - Eases fuzzy searching for applications by name
 * - Guesses icon name for window class name
 */
Singleton {
    id: root
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property var appListCache: []
    property string appListSignature: ""
    property bool desktopEntriesObserved: false
    // Keep this cache in a stable Map. Updating a plain QML object can invalidate
    // bindings which read it, causing the full application index to be rebuilt.
    readonly property var resolvedIconPaths: new Map()
    property var substitutions: ({
        "code-url-handler": "visual-studio-code",
        "Code": "visual-studio-code",
        "gnome-tweaks": "org.gnome.tweaks",
        "pavucontrol-qt": "pavucontrol",
        "wps": "wps-office2019-kprometheus",
        "wpsoffice": "wps-office2019-kprometheus",
        "footclient": "foot",
    })
    property var regexSubstitutions: [
        {
            "regex": /^steam_app_(\d+)$/,
            "replace": "steam_icon_$1"
        },
        {
            "regex": /Minecraft.*/,
            "replace": "minecraft"
        },
        {
            "regex": /.*polkit.*/,
            "replace": "system-lock-screen"
        },
        {
            "regex": /gcr.prompter/,
            "replace": "system-lock-screen"
        }
    ]

    function normalizeText(value) {
        return String(value ?? "")
            .trim()
            .toLowerCase()
            .replace(/\s+/g, " ");
    }

    function normalizedCommand(app) {
        const command = Array.from(app?.command ?? []).map(part => String(part ?? "").trim()).filter(Boolean);
        if (command.length > 0) return command.join(" ");
        return normalizeText(app?.execString ?? "");
    }

    function searchTextForApp(app) {
        const values = [];
        const pushValue = value => {
            const normalized = normalizeText(value);
            if (normalized.length > 0)
                values.push(normalized);
        };
        const pushList = list => {
            for (const value of Array.from(list ?? []))
                pushValue(value);
        };

        pushValue(app?.name);
        pushValue(app?.name); // keep the visible app name weighted above aliases
        pushValue(app?.genericName);
        pushValue(app?.comment);
        pushValue(app?.id);
        pushValue(app?.desktopFilePath);
        pushValue(app?.startupClass);
        pushValue(app?.icon);
        pushValue(normalizedCommand(app));
        pushList(app?.keywords);
        pushList(app?.categories);

        return values.join(" ");
    }

    function iconPriority(iconName) {
        const name = String(iconName ?? "");
        if (name.length === 0 || name.includes("image-missing")) return 0;

        const resolvedPath = resolvedIconPath(name);
        if (resolvedPath.length === 0) return 0;
        const genericNames = [
            "application-x-executable",
            "application-default-icon",
            "application-octet-stream",
            "application-x-desktop",
            "image-missing"
        ];

        if (genericNames.indexOf(name) !== -1) return 0;
        if (genericNames.some(name => resolvedPath.indexOf(`/${name}`) !== -1)) return 0;
        if (resolvedPath.indexOf("/hicolor/") !== -1) return 1;
        return 2;
    }

    function resolvedIconPath(iconName) {
        const name = String(iconName ?? "");
        if (name.length === 0) return "";
        if (root.resolvedIconPaths.has(name))
            return root.resolvedIconPaths.get(name);

        const path = Quickshell.iconPath(name, true);
        root.resolvedIconPaths.set(name, path);
        return path;
    }

    function isExternalDesktopSettingsApp(app, appId, command) {
        const lowerId = String(appId ?? "").toLowerCase();
        const lowerCmd = String(command ?? "").toLowerCase();
        if (lowerId === "org.gnome.settings"
                || lowerId === "gnome-control-center"
                || lowerId === "org.gnome.tweaks"
                || /^gnome-[a-z0-9_-]+-panel$/.test(lowerId)
                || lowerId === "systemsettings"
                || lowerId === "kdesystemsettings"
                || lowerId === "org.kde.plasma.settings.open"
                || lowerId === "breezestyleconfig"
                || lowerId === "darklystyleconfig"
                || lowerId === "com.ml4w.settings"
                || lowerId === "com.ml4w.hyprlandsettings"
                || /^kcm_/.test(lowerId))
            return true;
        if (/\b(gnome-control-center|gnome-tweaks|systemsettings|systemsettings5|kcmshell5|kcmshell6|plasma-settings)\b/.test(lowerCmd))
            return true;
        if (/\bcom\.ml4w\.(settings|hyprlandsettings)\b/.test(lowerCmd))
            return true;
        return false;
    }

    function shouldShowApp(app) {
        if (!app) return false;
        if (app.noDisplay) return false;
        const normalizedName = normalizeText(app.name);
        if (normalizedName.length === 0) return false;
        const command = normalizedCommand(app);
        if (command.length === 0) return false;

        const categories = Array.from(app?.categories ?? []).map(category => String(category ?? "").trim()).filter(Boolean);
        const hasOnlyToolCategories = categories.length > 0 && categories.every(category => /(?:^|-)tools$/i.test(category));
        const appId = String(app?.id ?? "");
        if (isExternalDesktopSettingsApp(app, appId, command))
            return false;
        const iconScore = iconPriority(app?.icon ?? "");
        if (iconScore === 0) return false;
        const launchesLocalHelperScript = /(?:^|[ "'`])(?:~|\/home\/[^/]+)?\/?\.local\/share\/applications\/[^ "'`]+\.sh(?:\s|$)/i.test(command);
        const isHelperWrapper = /\bkdialog\b/i.test(command) || launchesLocalHelperScript;
        const isGeneratedToolLauncher = /^[A-Za-z0-9]+_Tools-/.test(appId);
        const isFileOperationWrapper = /(%[fFuUdDnNickvm]|\bffmpeg_[^ "'`]+\.sh\b)/i.test(command);
        const isActionNamedLauncher = /^(add|attach|backup|build|check|clean|compress|concatenate|connect|convert|download|extract|generate|install|mount|normalize|open with|record|rebuild|register|restore|rotate|search|update)\b/i.test(normalizedName);
        const hasActionPrefix = normalizedName.includes(":");
        const isGeneratedActionName = /^(audio|pdf|mp3|immagine|media|ip)\s*:/i.test(normalizedName)
            || /^(mostra|importa|ruota|esegui|imposta|trova|combina|dividi|estrai|massimizza|apri|appiattisci|calcola|cifra)\b/i.test(normalizedName);
        const isShellishLauncher = /(^|[ "'`])(bash|sh|kdialog|xterm|konsole|kitty)(\s|$)/i.test(command)
            || /\b(if|then|else|fi)\b/.test(command)
            || /&&|\|\||;/.test(command);

        if ((hasOnlyToolCategories && isHelperWrapper) || isGeneratedToolLauncher)
            return false;
        if (isActionNamedLauncher && (hasOnlyToolCategories || isHelperWrapper || isFileOperationWrapper))
            return false;
        if (isGeneratedActionName && (isHelperWrapper || isFileOperationWrapper || isShellishLauncher || launchesLocalHelperScript))
            return false;

        return true;
    }

    function dedupeKey(app) {
        const name = normalizeText(app?.name ?? "");
        const startupClass = normalizeText(app?.startupClass ?? "");
        const iconName = normalizeText(app?.icon ?? "");
        const command = normalizedCommand(app);

        if (startupClass.length > 0)
            return `${name}::wmclass:${startupClass}`;
        if (iconPriority(app?.icon ?? "") > 0 && iconName.length > 0)
            return `${name}::icon:${iconName}`;
        return `${name}::cmd:${command}`;
    }

    function preferAppEntry(current, candidate) {
        const currentPriority = iconPriority(current?.icon ?? "");
        const candidatePriority = iconPriority(candidate?.icon ?? "");
        if (candidatePriority !== currentPriority) return candidatePriority > currentPriority ? candidate : current;

        const currentId = String(current?.id ?? "");
        const candidateId = String(candidate?.id ?? "");
        if (candidateId.length !== currentId.length) return candidateId.length < currentId.length ? candidate : current;
        return candidateId.localeCompare(currentId) < 0 ? candidate : current;
    }

    function appSnapshotData(app) {
        return [
            String(app?.id ?? ""),
            String(app?.name ?? ""),
            String(app?.genericName ?? ""),
            String(app?.comment ?? ""),
            String(app?.desktopFilePath ?? ""),
            String(app?.startupClass ?? ""),
            String(app?.icon ?? ""),
            normalizedCommand(app),
            Array.from(app?.keywords ?? []).map(value => String(value ?? "")),
            Array.from(app?.categories ?? []).map(value => String(value ?? "")),
        ];
    }

    function sameAppObjects(left, right) {
        if (left === right)
            return true;
        if (!left || !right || left.length !== right.length)
            return false;
        for (let i = 0; i < left.length; ++i) {
            if (left[i] !== right[i])
                return false;
        }
        return true;
    }

    // Filter hidden/non-GUI entries and collapse duplicate desktop files for the same app.
    // DesktopEntries can emit frequent internal updates, so keep consumers on a
    // stable snapshot instead of rebuilding this index for every notification.
    readonly property var list: root.appListCache

    function refreshAppList() {
        const entries = Array.from(DesktopEntries.applications.values).filter(app => shouldShowApp(app));
        const deduped = {};
        const orderedKeys = [];

        for (const app of entries) {
            const key = dedupeKey(app);
            if (!deduped[key]) {
                deduped[key] = app;
                orderedKeys.push(key);
            } else {
                deduped[key] = preferAppEntry(deduped[key], app);
            }
        }

        const nextList = orderedKeys.map(key => deduped[key]).filter(Boolean);
        const nextSignature = JSON.stringify(nextList.map(app => root.appSnapshotData(app)));
        if (root.sameAppObjects(root.appListCache, nextList)
                && nextSignature === root.appListSignature)
            return;

        root.appListSignature = nextSignature;
        root.appListCache = nextList;
    }

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            root.desktopEntriesObserved = true;
            // Emitted once after a complete backend scan. Refresh immediately
            // so the cache cannot retain entries scheduled for deletion.
            root.refreshAppList();
        }
    }

    Timer {
        // DesktopEntries normally supplies change notifications above. Keep a
        // slow reconciliation pass for changes its backend cannot observe, and
        // retry quickly only until the initial model has appeared.
        interval: (root.appListCache.length > 0 || root.desktopEntriesObserved) ? 300000 : 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refreshAppList()
    }
    
    property string _preppedSearchSig: ""
    property var _preppedSearchTexts: []
    property string _preppedIconsSig: ""
    property var _preppedIcons: []

    function getPreppedSearchTexts() {
        if (root._preppedSearchSig !== root.appListSignature) {
            root._preppedSearchTexts = root.list.map(a => ({
                searchText: Fuzzy.prepare(`${searchTextForApp(a)} `),
                entry: a
            }));
            root._preppedSearchSig = root.appListSignature;
        }
        return root._preppedSearchTexts;
    }

    function getPreppedIcons() {
        if (root._preppedIconsSig !== root.appListSignature) {
            root._preppedIcons = root.list.map(a => ({
                name: Fuzzy.prepare(`${a.icon} `),
                entry: a
            }));
            root._preppedIconsSig = root.appListSignature;
        }
        return root._preppedIcons;
    }

    function fuzzyQuery(search: string): var { // Idk why list<DesktopEntry> doesn't work
        if (root.sloppySearch) {
            const results = list.map(obj => ({
                entry: obj,
                score: Levendist.computeScore(searchTextForApp(obj), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score)
            return results
                .map(item => item.entry)
        }

        return Fuzzy.go(search, root.getPreppedSearchTexts(), {
            all: true,
            key: "searchText"
        }).map(r => {
            return r.obj.entry
        });
    }

    function overviewQuery(search, counts, recentIds) {
        const needle = normalizeText(search);
        const recent = new Map(Array.from(recentIds, (id, index) => [id, index]));
        const fuzzy = new Map((needle ? fuzzyQuery(needle) : []).map((app, index) => [app.id, index]));
        const hits = [];

        for (const entry of root.list) {
            const name = normalizeText(entry.name);
            const words = name.split(/[^\p{L}\p{N}]+/u);
            let relevance = 0;
            if (!needle || name === needle)
                relevance = 4;
            else if (name.startsWith(needle))
                relevance = 3;
            else if (words.some(word => word.startsWith(needle)))
                relevance = 2;
            else if (name.includes(needle))
                relevance = 1;
            if (!relevance && !fuzzy.has(entry.id))
                continue;

            hits.push({entry, relevance, count: counts.get(entry.id) ?? 0,
                recent: recent.get(entry.id) ?? Infinity, fuzzy: fuzzy.get(entry.id) ?? Infinity});
        }

        return hits.sort((a, b) => b.relevance - a.relevance
            || b.count - a.count || a.recent - b.recent || a.fuzzy - b.fuzzy
            || a.entry.name.localeCompare(b.entry.name) || a.entry.id.localeCompare(b.entry.id));
    }

    function iconExists(iconName) {
        if (!iconName || iconName.length == 0) return false;
        return (resolvedIconPath(iconName).length > 0)
            && !iconName.includes("image-missing");
    }

    function getReverseDomainNameAppName(str) {
        return str.split('.').slice(-1)[0]
    }

    function getKebabNormalizedAppName(str) {
        return str.toLowerCase().replace(/\s+/g, "-");
    }

    function getUndescoreToKebabAppName(str) {
        return str.toLowerCase().replace(/_/g, "-");
    }

    function guessIcon(str) {
        if (!str || str.length == 0) return "image-missing";

        // Quickshell's desktop entry lookup
        const entry = DesktopEntries.byId(str);
        if (entry) return entry.icon;

        // Normal substitutions
        if (substitutions[str]) return substitutions[str];
        if (substitutions[str.toLowerCase()]) return substitutions[str.toLowerCase()];

        // Regex substitutions
        for (let i = 0; i < regexSubstitutions.length; i++) {
            const substitution = regexSubstitutions[i];
            const replacedName = str.replace(
                substitution.regex,
                substitution.replace,
            );
            if (replacedName != str) return replacedName;
        }

        // Icon exists -> return as is
        if (iconExists(str)) return str;


        // Simple guesses
        const lowercased = str.toLowerCase();
        if (iconExists(lowercased)) return lowercased;

        const reverseDomainNameAppName = getReverseDomainNameAppName(str);
        if (iconExists(reverseDomainNameAppName)) return reverseDomainNameAppName;

        const lowercasedDomainNameAppName = reverseDomainNameAppName.toLowerCase();
        if (iconExists(lowercasedDomainNameAppName)) return lowercasedDomainNameAppName;

        const kebabNormalizedGuess = getKebabNormalizedAppName(str);
        if (iconExists(kebabNormalizedGuess)) return kebabNormalizedGuess;

        const undescoreToKebabGuess = getUndescoreToKebabAppName(str);
        if (iconExists(undescoreToKebabGuess)) return undescoreToKebabGuess;

        // Search in desktop entries
        const iconSearchResults = Fuzzy.go(str, root.getPreppedIcons(), {
            all: true,
            key: "name"
        }).map(r => {
            return r.obj.entry
        });
        if (iconSearchResults.length > 0) {
            const guess = iconSearchResults[0].icon
            if (iconExists(guess)) return guess;
        }

        const searchResults = root.fuzzyQuery(str);
        if (searchResults.length > 0) {
            const guess = searchResults[0].icon
            if (iconExists(guess)) return guess;
        }

        // Quickshell's desktop entry lookup
        const heuristicEntry = DesktopEntries.heuristicLookup(str);
        if (heuristicEntry) return heuristicEntry.icon;

        // Give up
        return "application-x-executable";
    }
}
