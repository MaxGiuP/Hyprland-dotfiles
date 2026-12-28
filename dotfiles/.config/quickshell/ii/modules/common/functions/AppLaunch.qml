pragma Singleton

import Quickshell
import Quickshell.Hyprland
import qs.modules.common

Singleton {
    id: root
    signal desktopAppLaunched(string appId)

    readonly property string launcherScriptPath: Quickshell.shellPath("scripts/launch_detached.sh")
    readonly property var desktopLaunchCounts: {
        try {
            const parsed = JSON.parse(Persistent.states.drawer.appLaunchCountsJson);
            return new Map(Object.entries(parsed).filter(([, count]) => Number.isSafeInteger(count) && count > 0));
        } catch (_) {
            return new Map();
        }
    }

    function normalizeCommand(command) {
        if (typeof command === "string" || typeof command?.length !== "number") {
            const stringCommand = String(command ?? "").trim();
            return stringCommand.length > 0 ? ["bash", "-lc", stringCommand] : [];
        }

        // Desktop entry arguments are a Qt string list, including lists that
        // JavaScript does not recognise as an Array.
        return Array.from(command)
            .filter(part => part !== undefined && part !== null)
            .map(part => `${part}`);
    }

    function trimFileProtocol(path) {
        const stringPath = String(path ?? "").trim();
        if (!stringPath.startsWith("file://"))
            return stringPath;

        return decodeURIComponent(stringPath.slice(7));
    }

    function desktopFilePath(entry) {
        return trimFileProtocol(entry?.desktopFilePath ?? entry?.path ?? "");
    }

    function desktopLaunchId(entry) {
        return String(entry?.id ?? "").trim().replace(/\.desktop$/i, "");
    }

    function terminalWrapperCommand(command) {
        const normalized = normalizeCommand(command);
        if (normalized.length === 0)
            return [];

        return [
            "bash",
            "-lc",
            `${Config.options.apps.terminal} -e ${normalized.map(part => `'${StringUtils.shellSingleQuoteEscape(part)}'`).join(" ")}`
        ];
    }

    function launchCommand(command, appId = "") {
        const normalized = normalizeCommand(command);
        if (normalized.length === 0)
            return false;

        const cleanAppId = String(appId ?? "").trim().replace(/\.desktop$/i, "");
        const launchArgs = cleanAppId.length > 0
            ? [root.launcherScriptPath, "--app-id", cleanAppId, ...normalized]
            : [root.launcherScriptPath, ...normalized];
        if (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")) {
            // Give each launch its own workspace token before the app starts.
            // The detached launcher preserves it through the systemd scope.
            const shellCommand = launchArgs
                .map(part => `'${StringUtils.shellSingleQuoteEscape(part)}'`).join(" ");
            const luaCommand = shellCommand.replace(/\\/g, "\\\\")
                .replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\r/g, "\\r");
            Hyprland.dispatch(`hl.dsp.exec_cmd("${luaCommand}")`);
        } else {
            Quickshell.execDetached(launchArgs);
        }
        return true;
    }

    function launchShellCommand(command) {
        const stringCommand = String(command ?? "").trim();
        if (stringCommand.length === 0)
            return false;

        return launchCommand(["bash", "-lc", stringCommand]);
    }

    function launchDesktopId(appId) {
        const launchId = String(appId ?? "").trim().replace(/\.desktop$/i, "");
        if (launchId.length === 0)
            return false;

        return launchCommand(["gtk-launch", launchId], launchId);
    }

    function launchDesktopFile(entry) {
        const launchId = desktopLaunchId(entry);
        const desktopPath = desktopFilePath(entry);
        if (desktopPath.length > 0)
            return launchCommand(["gio", "launch", desktopPath], launchId);

        if (launchId.length > 0)
            return launchDesktopId(launchId);

        return false;
    }

    function fallbackLaunch(entryOrAction) {
        if (entryOrAction && typeof entryOrAction.execute === "function") {
            entryOrAction.execute();
            return true;
        }

        return false;
    }

    function recordDesktopEntryLaunch(entry) {
        if (!Persistent.ready || !entry)
            return;

        const appId = String(entry.id ?? "").trim();
        if (appId.length === 0)
            return;

        const previousIds = Array.from(Persistent.states.drawer.recentAppIds ?? []);
        Persistent.states.drawer.recentAppIds = [
            appId,
            ...previousIds.filter(id => id !== appId)
        ].slice(0, 32);

        const counts = Object.create(null);
        for (const [id, count] of root.desktopLaunchCounts)
            counts[id] = count;
        counts[appId] = (counts[appId] ?? 0) + 1;
        Persistent.states.drawer.appLaunchCountsJson = JSON.stringify(counts);
        root.desktopAppLaunched(appId);
    }

    function launchDesktopEntry(entry) {
        if (!entry)
            return false;

        const launchId = desktopLaunchId(entry);
        let launched = false;
        if (!entry.runInTerminal && launchDesktopFile(entry))
            launched = true;
        else if (!entry.runInTerminal && launchCommand(entry.command, launchId))
            launched = true;
        else if (entry.runInTerminal && launchCommand(terminalWrapperCommand(entry.command), launchId))
            launched = true;
        else
            launched = fallbackLaunch(entry);

        if (launched)
            recordDesktopEntryLaunch(entry);

        return launched;
    }

    function launchDesktopAction(action) {
        if (!action)
            return false;

        if (!action.runInTerminal && launchCommand(action.command))
            return true;

        if (action.runInTerminal && launchCommand(terminalWrapperCommand(action.command)))
            return true;

        return fallbackLaunch(action);
    }
}
