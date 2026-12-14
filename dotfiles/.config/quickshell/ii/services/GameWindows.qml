pragma Singleton

import Quickshell

Singleton {
    id: root

    readonly property bool ready: HyprlandData.clientsReady
    readonly property bool present: ready && HyprlandData.windowList.some(win => root.isGameWindow(win))

    function appId(value) {
        return String(value ?? "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    // Index once when installed desktop entries change. Window events only need a lookup.
    readonly property var desktopGameIds: {
        const ids = new Set();
        for (const entry of DesktopEntries.applications.values) {
            if (!entry.categories.includes("Game") || entry.categories.includes("Emulator"))
                continue;
            for (const value of [entry.id, entry.startupClass]) {
                const key = root.appId(value);
                if (key)
                    ids.add(key);
            }
        }
        return ids;
    }

    readonly property var launcherIds: new Set([
        "steam", "steamwebhelper", "gameoverlayui", "lutris", "heroic", "heroicgameslauncher",
        "com.heroicgameslauncher.hgl", "bottles", "prismlauncher", "protontricks", "protontricks-launch",
        "modorganizer", "modorganizer2", "mo2lint_nxm-handler", "vortex", "epicgameslauncher",
        "battle.net", "ubisoftconnect", "eadesktop"
    ])

    function isLauncher(id) {
        const name = id.replace(/\.exe$/, "");
        return root.launcherIds.has(name) || root.launcherIds.has(name.slice(name.lastIndexOf(".") + 1));
    }

    function isGameWindow(win) {
        if (!win || win.mapped === false)
            return false;
        const current = root.appId(win.class);
        const initial = root.appId(win.initialClass);
        if (root.isLauncher(current) || root.isLauncher(initial))
            return false;

        // Proton tools can inherit the same steam_app_ID as the game they launch.
        const title = (win.title || win.initialTitle || "").trim();
        const toolTitle = /\b(?:mod organizer(?:\s*2)?|steamwebhelper|paradox launcher|rockstar games launcher)\b/i;
        if (toolTitle.test(title) || toolTitle.test(win.initialTitle ?? "")
            || /\b(?:launcher|setup|crash reporter)\s*$/i.test(title)
            || /^(?:steam|friends & chat|steam settings|steam overlay|epic games launcher|battle\.net|ubisoft connect|gog galaxy|ea app)$/i.test(title))
            return false;

        if (win.contentType === "game" || (win.tags ?? []).some(tag => /^(?:game|gaming)\*?$/i.test(tag)))
            return true;
        if (/^steam_app_[1-9]\d*$/.test(current) || /^steam_app_[1-9]\d*$/.test(initial))
            return true;
        // RPCS3 shares a window class with its library. Render windows carry a PlayStation title ID.
        if (current === "rpcs3" || initial === "rpcs3")
            return /\[[A-Z]{4}\d{5}\]/i.test(title);
        // GNOME Games registers its library and its game window with the same desktop ID.
        if (current === "org.gnome.games" || initial === "org.gnome.games" || current === "gnome-games" || initial === "gnome-games") {
            if (!root.desktopGameIds.has("org.gnome.games"))
                return false;
            const libraryName = DesktopEntries.byId("org.gnome.Games")?.name;
            return !!win.title && title !== libraryName && title !== "Games";
        }
        return root.desktopGameIds.has(current) || root.desktopGameIds.has(initial);
    }
}
