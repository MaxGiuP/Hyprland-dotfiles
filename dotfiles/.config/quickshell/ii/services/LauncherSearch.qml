pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.models
import qs.services
import qs.modules.common.widgets
import "LauncherProviders.js" as Providers
import "../modules/ii/sidebarLeft/calculator/Scientific.js" as Scientific
import qs.modules.common.functions
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string query: ""
    FileLauncherModel {
        id: fileLauncher
        query: root.query
        prefixes: [Config.options.search.prefix.action, Config.options.search.prefix.app,
            Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis,
            Config.options.search.prefix.math, Config.options.search.prefix.shellCommand,
            Config.options.search.prefix.webSearch]
    }
    // Only the opt-in index can search file contents. A direct name search
    // is limited to standard folders and honors an explicit opt-out.
    readonly property string directFileQuery: {
        if (FileSearch.enabled || fileLauncher.searchText.length < 2) return "";
        if (root.query.startsWith("recall:") || root.currencyRequest) return "";
        if (root.query.startsWith("file:")) return fileLauncher.searchText;
        if (FileSearch.preferences.enabled === false || root.mathExpression) return "";
        return fileLauncher.searchText.length >= 3 ? fileLauncher.searchText : "";
    }
    onDirectFileQueryChanged: {
        directFiles.matches = [];
        fileTimer.stop();
        if (directFileQuery) fileTimer.restart();
    }
    Timer {
        id: fileTimer
        interval: 210
        onTriggered: {
            if (!root.directFileQuery) return;
            if (directFiles.running) { restart(); return; }
            directFiles.term = root.directFileQuery;
            directFiles.running = true;
        }
    }
    Process {
        id: directFiles
        property string term: ""
        property var matches: []
        command: ["timeout", "1.5s", "python3", Quickshell.shellPath("scripts/system/launcher-files.py"), term]
        stdout: StdioCollector {
            onStreamFinished: {
                if (directFiles.term !== root.directFileQuery) return;
                try {
                    directFiles.matches = JSON.parse(text).map(path => ({path}));
                } catch (_) { directFiles.matches = []; }
            }
        }
    }
    function fileResults() {
        const rows = FileSearch.enabled ? fileLauncher.results : directFiles.matches;
        return rows.slice(0, 10).map(file => resultComp.createObject(null, {
            id: "file:" + file.path,
            name: file.title || file.path.split("/").pop(),
            comment: file.preview || file.path,
            type: FileSearch.enabled ? Translation.tr("Indexed file") : Translation.tr("File"),
            verb: Translation.tr("Open"),
            iconName: "text-x-generic", iconType: LauncherSearchResult.IconType.System,
            execute: () => Quickshell.execDetached(["xdg-open", file.path])
        }));
    }

    readonly property int appResultLimit: 24
    property var appResultCache: new Map()

    function ensurePrefix(prefix) {
        if ([Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch,].some(i => root.query.startsWith(i))) {
            root.query = prefix + root.query.slice(1);
        } else {
            root.query = prefix + root.query;
        }
    }

    // https://specifications.freedesktop.org/menu/latest/category-registry.html
    property list<string> mainRegisteredCategories: ["AudioVideo", "Development", "Education", "Game", "Graphics", "Network", "Office", "Science", "Settings", "System", "Utility"]
    property list<string> appCategories: DesktopEntries.applications.values.reduce((acc, entry) => {
        for (const category of entry.categories) {
            if (!acc.includes(category) && mainRegisteredCategories.includes(category)) {
                acc.push(category);
            }
        }
        return acc;
    }, []).sort()

    // Load user action scripts from ~/.config/illogical-impulse/actions/
    // Uses FolderListModel to auto-reload when scripts are added/removed
    property var userActionScripts: {
        const actions = [];
        for (let i = 0; i < userActionsFolder.count; i++) {
            const fileName = userActionsFolder.get(i, "fileName");
            const filePath = userActionsFolder.get(i, "filePath");
            if (fileName && filePath) {
                const actionName = fileName.replace(/\.[^/.]+$/, ""); // strip extension
                actions.push({
                    action: actionName,
                    execute: ((path) => (args) => {
                        Quickshell.execDetached([path, ...(args ? args.split(" ") : [])]);
                    })(FileUtils.trimFileProtocol(filePath.toString()))
                });
            }
        }
        return actions;
    }

    FolderListModel {
        id: userActionsFolder
        folder: Qt.resolvedUrl(Directories.userActions)
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Name
    }

    property var searchActions: [
        {
            action: "accentcolor",
            execute: args => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color", ...(args != '' ? [`${args}`] : [])]);
            }
        },
        {
            action: "dark",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"]);
            }
        },
        {
            action: "light",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"]);
            }
        },
        {
            action: "superpaste",
            execute: args => {
                if (!/^(\d+)/.test(args.trim())) {
                    // Invalid if doesn't start with numbers
                    Quickshell.execDetached(["notify-send", Translation.tr("Superpaste"), Translation.tr("Usage: <tt>%1superpaste NUM_OF_ENTRIES[i]</tt>\nSupply <tt>i</tt> when you want images\nExamples:\n<tt>%1superpaste 4i</tt> for the last 4 images\n<tt>%1superpaste 7</tt> for the last 7 entries").arg(Config.options.search.prefix.action), "-a", "Shell"]);
                    return;
                }
                const syntaxMatch = /^(?:(\d+)(i)?)/.exec(args.trim());
                const count = syntaxMatch[1] ? parseInt(syntaxMatch[1]) : 1;
                const isImage = !!syntaxMatch[2];
                Cliphist.superpaste(count, isImage);
            }
        },
        {
            action: "todo",
            execute: args => {
                Todo.addTask(args);
            }
        },
        {
            action: "wallpaper",
            execute: () => {
                GlobalStates.wallpaperSelectorOpen = true;
            }
        },
        {
            action: "wipeclipboard",
            execute: () => {
                Cliphist.wipe();
            }
        },
    ]

    // Combined built-in and user actions
    property var allActions: searchActions.concat(userActionScripts)

    readonly property var shellDestinations: [
        {
            name: Translation.tr("Open settings"),
            keywords: ["settings", "preferences", "einstellungen"],
            icon: "settings",
            execute: () => GlobalStates.openSettingsPage("home")
        },
        {
            name: Translation.tr("Lock screen"),
            keywords: ["lock", "lock screen", "sperren"],
            exact: true,
            icon: "lock",
            execute: () => Quickshell.execDetached(["loginctl", "lock-session"])
        },
        {
            name: Translation.tr("Wallpaper"),
            keywords: ["wallpaper", "background", "hintergrund"],
            icon: "wallpaper",
            execute: () => { GlobalStates.wallpaperSelectorOpen = true; }
        },
        {
            name: Translation.tr("System update"),
            keywords: ["updates", "system update", "aktualisierung"],
            icon: "system_update",
            execute: () => GlobalStates.openSettingsPage("system")
        },
        {
            name: Translation.tr("Calculator"),
            keywords: ["calculator", "calculate", "arithmetic", "math"],
            icon: "calculate",
            execute: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "systemApps", "calculator"])
        },
        {
            name: Translation.tr("Timers"),
            keywords: ["timer", "countdown", "stopwatch", "pomodoro"],
            icon: "schedule",
            execute: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "systemApps", "timers"])
        },
        {
            name: Translation.tr("System Dashboard"),
            keywords: ["health", "system status", "systemzustand", "gesundheit", "gpu", "cpu", "temperatur", "modes", "workspaces", "privacy", "widgets", "today"],
            icon: "space_dashboard",
            execute: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "systemApps", "dashboard"])
        },
        {
            name: Translation.tr("Workspace Atlas"),
            keywords: ["workspace", "atlas", "overview", "monitor"],
            icon: "grid_view",
            execute: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "systemApps", "workspaces"])
        }
    ]

    function fuzzyShellDestinations(query) {
        const needle = String(query ?? "").trim().toLowerCase();
        if (needle.length === 0)
            return [];

        return root.shellDestinations.filter(destination => {
            const terms = [destination.name, ...(destination.keywords ?? [])]
                .map(term => String(term).toLowerCase());
            return terms.some(term => destination.exact ? term === needle : term.includes(needle));
        });
    }

    function windowResults(text) {
        return Providers.windows(HyprlandData.windowList, text).slice(0, 12).map(win => resultComp.createObject(null, {
            id: "window:" + win.address,
            name: win.title || win.class,
            comment: `${win.class} · ${Translation.tr("Workspace %1").arg(win.workspace?.id ?? "?")}`,
            type: Translation.tr("Window"), verb: Translation.tr("Focus"),
            iconName: AppSearch.guessIcon(win.class), iconType: LauncherSearchResult.IconType.System,
            execute: () => WindowActions.focus(win.address)
        }));
    }
    function settingResults(text) {
        return Providers.settings(SettingsSearchIndex.entries, SettingsCatalog.pages, text, label => Translation.tr(label)).slice(0, 10).map(entry => resultComp.createObject(null, {
            id: `setting:${entry.pageId}:${entry.subTab}:${entry.sourceLabel}`,
            name: entry.label, comment: entry.pageName,
            type: Translation.tr("Setting"), verb: Translation.tr("Open"),
            iconName: entry.icon || "settings", iconType: LauncherSearchResult.IconType.Material,
            execute: () => Quickshell.execDetached(["bash", Quickshell.shellPath("helpers/expansion_launcher_settings.sh"), Quickshell.shellPath("settings.qml"), entry.pageId, String(entry.subTab), entry.sectionId])
        }));
    }
    readonly property string mathExpression: Providers.expression(query, Config.options.search.prefix.math)
    property string mathResult: ""
    readonly property var currencyRequest: Providers.currency(query)
    property var currencyResult: null
    onCurrencyRequestChanged: {
        currencyTimer.stop();
        currencyResult = null;
        if (currencyRequest) currencyTimer.restart();
    }
    Timer {
        id: currencyTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!root.currencyRequest) return;
            if (currencyProc.running) { restart(); return; }
            currencyProc.requestKey = root.currencyRequest.raw;
            currencyProc.command = [
                "python3",
                Quickshell.shellPath("scripts/desktop_expansion/finance_hub.py"),
                JSON.stringify({
                    action: "convert",
                    amount: root.currencyRequest.amount,
                    from: root.currencyRequest.from,
                    to: root.currencyRequest.to
                })
            ];
            currencyProc.running = true;
        }
    }
    Process {
        id: currencyProc
        property string requestKey: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.currencyRequest || currencyProc.requestKey !== root.currencyRequest.raw) return;
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) root.currencyResult = payload.data;
                } catch (_) { root.currencyResult = null; }
            }
        }
    }
    readonly property string recallQuery: root.query.startsWith("recall:") ? root.query.slice(7).trim() : ""
    readonly property bool isRecallMode: root.query.startsWith("recall:")
    property var recallMatches: []
    onQueryChanged: {
        if (!root.isRecallMode) {
            recallTimer.stop();
            recallMatches = [];
            return;
        }
        recallTimer.restart();
    }
    Timer {
        id: recallTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!root.isRecallMode) return;
            if (recallProc.running) { restart(); return; }
            recallProc.term = root.recallQuery;
            recallProc.command = [
                "python3",
                Quickshell.shellPath("scripts/desktop_expansion/screen_recall.py"),
                JSON.stringify({
                    action: root.recallQuery.length > 0 ? "query" : "recent",
                    query: root.recallQuery,
                    limit: 12
                })
            ];
            recallProc.running = true;
        }
    }
    Process {
        id: recallProc
        property string term: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.isRecallMode || recallProc.term !== root.recallQuery) return;
                try {
                    const payload = JSON.parse(text);
                    root.recallMatches = (payload.ok && payload.data?.results) ? payload.data.results : [];
                } catch (_) { root.recallMatches = []; }
            }
        }
    }
    function recallResults() {
        return root.recallMatches.map(item => resultComp.createObject(null, {
            id: "recall:" + item.id,
            name: item.windowTitle || item.appClass || Translation.tr("Screen capture"),
            comment: item.snippet || "",
            type: item.appClass || Translation.tr("Recall"),
            verb: Translation.tr("Copy"),
            iconName: "history_edu",
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => { Quickshell.clipboardText = item.body || item.snippet || ""; }
        }));
    }
    onMathExpressionChanged: {
        nonAppResultsTimer.stop();
        mathResult = "";
        if (!mathExpression) return;
        // Reuse the calculator's bounded parser for instant basic arithmetic.
        const state = Scientific.create(true);
        Scientific.press(state, "paste:" + mathExpression);
        if (!state.error && !query.startsWith(Config.options.search.prefix.math)) {
            mathResult = Scientific.view(state).result;
        } else {
            nonAppResultsTimer.restart();
        }
    }
    property bool clipboardWorkSafetyActive: {
        const enabled = Config.options.workSafety.enable.clipboard;
        const sensitiveNetwork = (StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
        return enabled && sensitiveNetwork;
    }

    function createAppResultObject(entry) {
        const cacheKey = `${entry.id}\u0000${entry.name}\u0000${entry.icon}`;
        const cached = root.appResultCache.get(cacheKey);
        if (cached?.entry === entry)
            return cached.result;

        const result = resultComp.createObject(root, {
            type: Qt.binding(() => Translation.tr("App")),
            id: entry.id,
            name: entry.name,
            iconName: entry.icon,
            iconType: LauncherSearchResult.IconType.System,
            verb: Qt.binding(() => Translation.tr("Open")),
            execute: () => {
                AppLaunch.launchDesktopEntry(entry);
            },
            comment: entry.comment,
            runInTerminal: entry.runInTerminal,
            genericName: entry.genericName,
            keywords: entry.keywords,
            actions: (entry.actions ?? []).map(action => {
                return resultComp.createObject(null, {
                    name: action.name,
                    iconName: action.icon,
                    iconType: LauncherSearchResult.IconType.System,
                    execute: () => {
                        AppLaunch.launchDesktopAction(action);
                    }
                });
            })
        });
        root.appResultCache.set(cacheKey, {entry, result});
        cached?.result.destroy();
        return result;
    }

    function containsUnsafeLink(entry) {
        if (entry == undefined)
            return false;
        const unsafeKeywords = Config.options.workSafety.triggerCondition.linkKeywords;
        return StringUtils.stringListContainsSubstring(entry.toLowerCase(), unsafeKeywords);
    }

    Timer {
        id: nonAppResultsTimer
        interval: Math.max(120, Config.options.search.nonAppResultDelay)
        onTriggered: {
            if (!root.mathExpression) return;
            if (mathProc.running) { restart(); return; }
            mathProc.expression = root.mathExpression;
            mathProc.running = true;
        }
    }

    Process {
        id: mathProc
        property string expression: ""
        command: ["timeout", "2s", "qalc", "-t", "--", expression]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.mathExpression !== mathProc.expression) return;
                const lines = text.trim().split(/\r?\n/);
                root.mathResult = lines[lines.length - 1].slice(0, 512);
            }
        }
    }

    property list<var> results: {
        // Search results are handled here
        ////////////////// Skip? //////////////////
        if (root.query == "")
            return [];

        // Explicit providers avoid collisions with app/command prefixes.
        if (root.query.startsWith("file:")) return root.fileResults();
        if (root.query.startsWith("window:")) return root.windowResults(root.query.slice(7).trim());
        if (root.query.startsWith("setting:")) return root.settingResults(root.query.slice(8).trim());
        if (root.query.startsWith("recall:")) return root.recallResults();
        ///////////// Special cases ///////////////
        if (root.query.startsWith(Config.options.search.prefix.clipboard)) {
            // Clipboard
            const searchString = StringUtils.cleanPrefix(root.query, Config.options.search.prefix.clipboard);
            return Cliphist.fuzzyQuery(searchString).map((entry, index, array) => {
                const mightBlurImage = Cliphist.entryIsImage(entry) && root.clipboardWorkSafetyActive;
                let shouldBlurImage = mightBlurImage;
                if (mightBlurImage) {
                    shouldBlurImage = shouldBlurImage && (root.containsUnsafeLink(array[index - 1]) || root.containsUnsafeLink(array[index + 1]));
                }
                const type = `#${entry.match(/^\s*(\S+)/)?.[1] || ""}`;
                return resultComp.createObject(null, {
                    rawValue: entry,
                    name: StringUtils.cleanCliphistEntry(entry),
                    verb: "",
                    type: type,
                    execute: () => {
                        Cliphist.copy(entry);
                    },
                    actions: [resultComp.createObject(null, {
                            name: Translation.tr("Copy"),
                            iconName: "content_copy",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Cliphist.copy(entry);
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Delete"),
                            iconName: "delete",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Cliphist.deleteEntry(entry);
                            }
                        })],
                    blurImage: shouldBlurImage
                });
            }).filter(Boolean);
        } else if (root.query.startsWith(Config.options.search.prefix.emojis)) {
            // Clipboard
            const searchString = StringUtils.cleanPrefix(root.query, Config.options.search.prefix.emojis);
            return Emojis.fuzzyQuery(searchString).map(entry => {
                const emoji = entry.match(/^\s*(\S+)/)?.[1] || "";
                return resultComp.createObject(null, {
                    rawValue: entry,
                    name: entry.replace(/^\s*\S+\s+/, ""),
                    iconName: emoji,
                    iconType: LauncherSearchResult.IconType.Text,
                    verb: Translation.tr("Copy"),
                    type: Translation.tr("Emoji"),
                    execute: () => {
                        Quickshell.clipboardText = entry.match(/^\s*(\S+)/)?.[1];
                    }
                });
            }).filter(Boolean);
        }

        ////////////////// Init ///////////////////
        const answer = root.mathResult;
        const mathResultObject = answer ? resultComp.createObject(null, {
            name: answer,
            verb: Translation.tr("Copy"),
            type: Translation.tr("Math result"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'calculate',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                Quickshell.clipboardText = answer;
            }
        }) : null;
        const appHits = AppSearch.overviewQuery(
            StringUtils.cleanPrefix(root.query, Config.options.search.prefix.app),
            AppLaunch.desktopLaunchCounts, Persistent.states.drawer.recentAppIds)
            .slice(0, root.appResultLimit);
        const appResultObjects = appHits
            .map(hit => root.createAppResultObject(hit.entry));
        const firstFuzzyApp = appHits.findIndex(hit => hit.relevance === 0);
        const directAppCount = firstFuzzyApp === -1 ? appHits.length : firstFuzzyApp;
        const shellDestinationObjects = root.fuzzyShellDestinations(root.query)
            .filter(destination => !appResultObjects.some(app => app.name === destination.name))
            .map(destination => {
            return resultComp.createObject(null, {
                name: destination.name,
                verb: Translation.tr("Open"),
                type: Translation.tr("System"),
                iconName: destination.icon,
                iconType: LauncherSearchResult.IconType.Material,
                execute: destination.execute
            });
            });
        const submittedQuery = root.query;
        const commandResultObject = resultComp.createObject(null, {
            name: StringUtils.cleanPrefix(submittedQuery, Config.options.search.prefix.shellCommand).replace("file://", ""),
            verb: Translation.tr("Run"),
            type: Translation.tr("Command"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'terminal',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                let cleanedCommand = submittedQuery.replace("file://", "");
                cleanedCommand = StringUtils.cleanPrefix(cleanedCommand, Config.options.search.prefix.shellCommand);
                if (cleanedCommand.startsWith(Config.options.search.prefix.shellCommand)) {
                    cleanedCommand = cleanedCommand.slice(Config.options.search.prefix.shellCommand.length);
                }
                Quickshell.execDetached(["bash", "-c", submittedQuery.startsWith('sudo') ? `${Config.options.apps.terminal} fish -C '${cleanedCommand}'` : cleanedCommand]);
            }
        });
        const webSearchResultObject = resultComp.createObject(null, {
            name: StringUtils.cleanPrefix(root.query, Config.options.search.prefix.webSearch),
            verb: Translation.tr("Search"),
            type: Translation.tr("Web search"),
            iconName: 'travel_explore',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                let query = StringUtils.cleanPrefix(submittedQuery, Config.options.search.prefix.webSearch);
                let url = Config.options.search.engineBaseUrl + query;
                for (let site of Config.options.search.excludedSites) {
                    url += ` -site:${site}`;
                }
                Qt.openUrlExternally(url);
            }
        });
        const launcherActionObjects = root.allActions.map(action => {
            const actionString = `${Config.options.search.prefix.action}${action.action}`;
            if (actionString.startsWith(root.query) || root.query.startsWith(actionString)) {
                return resultComp.createObject(null, {
                    name: root.query.startsWith(actionString) ? root.query : actionString,
                    verb: Translation.tr("Run"),
                    type: Translation.tr("Action"),
                    iconName: 'settings_suggest',
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        action.execute(submittedQuery.split(" ").slice(1).join(" "));
                    }
                });
            }
            return null;
        }).filter(Boolean);

        //////// Prioritized by prefix /////////
        let result = [];
        const startsWithMathPrefix = root.query.startsWith(Config.options.search.prefix.math);
        const startsWithShellCommandPrefix = root.query.startsWith(Config.options.search.prefix.shellCommand);
        const startsWithWebSearchPrefix = root.query.startsWith(Config.options.search.prefix.webSearch);
        if (startsWithMathPrefix) return mathResultObject ? [mathResultObject] : [];
        if (startsWithShellCommandPrefix) return [commandResultObject];
        if (startsWithWebSearchPrefix) return [webSearchResultObject];
        if (root.query.startsWith(Config.options.search.prefix.app)) return appResultObjects;
        if (root.query.startsWith(Config.options.search.prefix.action)) return launcherActionObjects;
        if (mathResultObject) result.push(mathResultObject);
        if (root.currencyResult && root.currencyRequest) {
            const conv = root.currencyResult;
            result.push(resultComp.createObject(null, {
                id: "fx:" + root.currencyRequest.raw,
                name: conv.formatted,
                comment: `1 ${conv.from} = ${Number(conv.rate).toFixed(Number(conv.rate) < 0.1 ? 6 : 4)} ${conv.to}${conv.stale ? " · cached" : ""}`,
                verb: Translation.tr("Copy"),
                type: Translation.tr("Currency"),
                fontType: LauncherSearchResult.FontType.Monospace,
                iconName: "currency_exchange",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => { Quickshell.clipboardText = conv.formattedResult; }
            }));
        }
        const includeProviders = root.query.trim().length > 1 && !root.mathExpression && !root.currencyRequest;
        result = result.concat(Providers.blend(appResultObjects, directAppCount,
            includeProviders ? root.windowResults(root.query) : [],
            includeProviders ? root.settingResults(root.query) : [], shellDestinationObjects,
            root.fileResults()));
        if (Config.options.search.prefix.showDefaultActionsWithoutPrefix) {
            // Never run unprefixed text as a shell command on a blind Enter.
            result.push(webSearchResultObject);
            if (result.length > 1 && !root.mathExpression) result.push(commandResultObject);
        }

        return result;
    }

    Component {
        id: resultComp
        LauncherSearchResult {
            readonly property string key: this.id || (type + "\u0000" + name + "\u0000" + rawValue)
        }
    }
}
