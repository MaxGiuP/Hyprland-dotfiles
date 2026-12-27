pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root
    property var appEntryCache: new Map()

    function normalizeAppId(appId) {
        return String(appId ?? "").trim().toLowerCase();
    }

    function resolveDesktopEntry(appId) {
        const rawInput = String(appId ?? "").trim();
        const strippedInput = rawInput.replace(/\.desktop$/i, "");
        const normalized = root.normalizeAppId(strippedInput);
        if (normalized.length === 0)
            return null;

        const directEntry = DesktopEntries.byId(rawInput)
            ?? DesktopEntries.byId(strippedInput)
            ?? DesktopEntries.byId(normalized);
        if (directEntry)
            return directEntry;

        const baseName = normalized.split(".").slice(-1)[0];
        let bestEntry = null;
        let bestScore = -1;

        for (const entry of DesktopEntries.applications.values) {
            const entryId = root.normalizeAppId(entry?.id).replace(/\.desktop$/i, "");
            const startupClass = root.normalizeAppId(entry?.startupClass).replace(/\.desktop$/i, "");
            const entryName = root.normalizeAppId(entry?.name);
            if (entryId.length === 0)
                continue;

            let score = -1;
            if (entryId === normalized) score = 100;
            else if (startupClass === normalized) score = 95;
            else if (entryId.endsWith("." + normalized)) score = 90;
            else if (entryName === normalized) score = 89;
            else if (normalized.endsWith("." + entryId)) score = 88;
            else if (entryName === normalized + " web" || entryName === normalized + " desktop") score = 87;
            else if (baseName.length >= 3 && entryId === baseName) score = 85;
            else if (baseName.length >= 3 && startupClass === baseName) score = 84;
            else if (baseName.length >= 3 && entryId.endsWith("." + baseName)) score = 82;
            else if (baseName.length >= 3 && startupClass.endsWith("." + baseName)) score = 80;
            else continue;

            if (score > bestScore) {
                bestEntry = entry;
                bestScore = score;
            }
        }

        return bestEntry ?? DesktopEntries.heuristicLookup(strippedInput)
            ?? DesktopEntries.heuristicLookup(normalized);
    }

    function resolvedDesktopEntryId(appId) {
        return String(root.resolveDesktopEntry(appId)?.id ?? "").trim();
    }

    function matchingPinnedAppId(appId) {
        const normalized = root.normalizeAppId(appId);
        if (normalized.length === 0 || normalized === "separator")
            return "";

        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const pinnedId of pinnedApps) {
            if (root.normalizeAppId(pinnedId) === normalized)
                return pinnedId;
        }

        const resolvedEntry = root.resolveDesktopEntry(appId);
        const resolvedEntryId = root.normalizeAppId(resolvedEntry?.id);
        const resolvedStartupClass = root.normalizeAppId(resolvedEntry?.startupClass);
        const resolvedBaseName = resolvedEntryId.split(".").slice(-1)[0];

        for (const pinnedId of pinnedApps) {
            const normalizedPinnedId = root.normalizeAppId(pinnedId);
            const pinnedEntry = root.resolveDesktopEntry(pinnedId);
            const pinnedEntryId = root.normalizeAppId(pinnedEntry?.id);
            const pinnedStartupClass = root.normalizeAppId(pinnedEntry?.startupClass);
            const pinnedBaseName = root.normalizeAppId(pinnedEntry?.id ?? pinnedId).split(".").slice(-1)[0];

            if (resolvedEntryId.length > 0) {
                if (pinnedEntryId === resolvedEntryId
                    || (pinnedStartupClass.length > 0 && pinnedStartupClass === resolvedStartupClass)
                    || normalizedPinnedId === resolvedEntryId
                    || pinnedEntryId === resolvedStartupClass
                    || pinnedStartupClass === resolvedEntryId
                    || pinnedBaseName === resolvedBaseName
                    || pinnedBaseName === resolvedStartupClass)
                    return pinnedId;
            }

            if (normalizedPinnedId.endsWith("." + normalized) || normalized.endsWith("." + normalizedPinnedId))
                return pinnedId;
        }

        return "";
    }

    function canonicalAppId(appId) {
        const normalized = root.normalizeAppId(appId);
        if (normalized.length === 0 || normalized === "separator")
            return normalized;

        const pinnedId = root.matchingPinnedAppId(appId);
        if (pinnedId.length > 0)
            return pinnedId;

        const resolvedEntryId = root.resolvedDesktopEntryId(appId);
        return resolvedEntryId.length > 0 ? resolvedEntryId : normalized;
    }

    function preferredPinnedAppId(appId) {
        const normalized = root.normalizeAppId(appId);
        if (normalized.length === 0 || normalized === "separator")
            return normalized;

        const pinnedId = root.matchingPinnedAppId(appId);
        if (pinnedId.length > 0)
            return pinnedId;

        const resolvedEntryId = root.resolvedDesktopEntryId(appId);
        return resolvedEntryId.length > 0 ? resolvedEntryId : normalized;
    }

    function isPinned(appId) {
        return root.matchingPinnedAppId(appId).length > 0;
    }

    function togglePin(appId) {
        const existingPinnedId = root.matchingPinnedAppId(appId);
        if (existingPinnedId.length > 0) {
            const normalizedPinnedId = root.normalizeAppId(existingPinnedId);
            Config.options.dock.pinnedApps = (Config.options?.dock.pinnedApps ?? []).filter(id => root.normalizeAppId(id) !== normalizedPinnedId)
            return;
        }

        const targetId = root.preferredPinnedAppId(appId);
        if (root.normalizeAppId(targetId).length === 0)
            return;

        Config.options.dock.pinnedApps = (Config.options?.dock.pinnedApps ?? []).concat([targetId])
    }

    function movePinnedApp(appId, targetAppId = "") {
        const pinnedApps = [...(Config.options?.dock.pinnedApps ?? [])];
        const resolvedAppId = root.preferredPinnedAppId(appId);
        const normalizedResolvedAppId = root.normalizeAppId(resolvedAppId);
        const resolvedTargetAppId = targetAppId.length === 0 ? "" : root.preferredPinnedAppId(targetAppId);
        const normalizedResolvedTargetAppId = root.normalizeAppId(resolvedTargetAppId);
        // Filter out appId whether it was pinned or not (pins it at the new position)
        const reorderedApps = pinnedApps.filter(id => root.normalizeAppId(id) !== normalizedResolvedAppId);
        let targetIndex = normalizedResolvedTargetAppId.length === 0
            ? reorderedApps.length
            : reorderedApps.findIndex(id => root.normalizeAppId(id) === normalizedResolvedTargetAppId);
        if (targetIndex < 0) targetIndex = reorderedApps.length;
        reorderedApps.splice(targetIndex, 0, resolvedAppId);
        Config.options.dock.pinnedApps = reorderedApps;
    }

    function sameToplevels(first, second) {
        if (first.length !== second.length)
            return false;

        for (let index = 0; index < first.length; ++index) {
            if (first[index] !== second[index])
                return false;
        }
        return true;
    }

    function cachedAppEntry(appId, value) {
        const cached = root.appEntryCache.get(appId);
        if (cached
                && cached.pinned === value.pinned
                && cached.desktopEntry === value.desktopEntry
                && root.sameToplevels(cached.toplevels, value.toplevels))
            return cached.object;

        const object = appEntryComp.createObject(root, {
            appId: appId,
            desktopEntry: value.desktopEntry,
            toplevels: value.toplevels,
            pinned: value.pinned
        });
        root.appEntryCache.set(appId, ({
            object: object,
            pinned: value.pinned,
            desktopEntry: value.desktopEntry,
            toplevels: value.toplevels.slice()
        }));

        if (cached?.object)
            Qt.callLater(() => cached.object.destroy());
        return object;
    }

    function pruneAppEntryCache(activeAppIds) {
        for (const [appId, cached] of root.appEntryCache) {
            if (activeAppIds.has(appId))
                continue;
            root.appEntryCache.delete(appId);
            if (cached?.object)
                Qt.callLater(() => cached.object.destroy());
        }
    }

    property list<var> apps: {
        var map = new Map();

        // Pinned apps
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            const key = root.canonicalAppId(appId);
            const desktopEntry = root.resolveDesktopEntry(appId);
            if (!map.has(key)) map.set(key, ({
                pinned: true,
                desktopEntry: desktopEntry,
                toplevels: []
            }));
        }

        // Separator
        if (pinnedApps.length > 0) {
            map.set("SEPARATOR", { pinned: false, desktopEntry: null, toplevels: [] });
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const key = root.canonicalAppId(toplevel.appId);
            const desktopEntry = root.resolveDesktopEntry(toplevel.appId);
            if (!map.has(key)) map.set(key, ({
                pinned: false,
                desktopEntry: desktopEntry,
                toplevels: []
            }));
            else if (!map.get(key).desktopEntry && desktopEntry)
                map.get(key).desktopEntry = desktopEntry;
            map.get(key).toplevels.push(toplevel);
        }

        var values = [];
        const activeAppIds = new Set();

        for (const [key, value] of map) {
            activeAppIds.add(key);
            values.push(root.cachedAppEntry(key, value));
        }

        root.pruneAppEntryCache(activeAppIds);

        return values;
    }

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property var desktopEntry
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
