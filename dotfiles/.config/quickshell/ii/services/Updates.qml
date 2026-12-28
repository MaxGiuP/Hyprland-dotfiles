pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.functions as CF
import QtQuick
import Quickshell
import Quickshell.Io

/*
 * System updates service. Currently only supports Arch.
 */
Singleton {
    id: root
    readonly property bool settingsApp: Quickshell.env("II_SETTINGS_APP") === "1"

    property bool available: true
    property alias checking: checkUpdatesProc.running
    property int count: 0
    property string updateTitle: "QSUpdate"
    readonly property string homeDir: Quickshell.env("HOME") || ""
    property string updateScriptPath: `${root.homeDir}/.config/hypr/hyprland/scripts/update.sh`
    property string pendingOverlayCommand: ""
    property string pendingOverlayCommandLabel: ""
    property int pendingOverlayCommandNonce: 0
    readonly property int watchIntervalMs: Math.max(1, Config.options?.updates?.checkInterval ?? 120) * 60 * 1000
    
    readonly property bool updateAdvised: available && count > Config.options.updates.adviseUpdateThreshold
    readonly property bool updateStronglyAdvised: available && count > Config.options.updates.stronglyAdviseUpdateThreshold

    function load() {}
    // Startup checks wait for game detection, including when the shell reloads mid-game.
    readonly property bool deferred: !settingsApp && (!SmartGameMode.ready || SmartGameMode.deferBackgroundWork)
    property bool refreshPending: false

    function requestAutomaticRefresh() {
        if (root.deferred) {
            root.refreshPending = true;
            return;
        }
        root.refresh();
    }
    onDeferredChanged: {
        if (!deferred && refreshPending)
            Qt.callLater(root.requestAutomaticRefresh);
    }

    function refresh() {
        root.refreshPending = false;
        if (root.settingsApp || !root.available) return;
        if (checkUpdatesProc.running) return;
        print("[Updates] Checking for system updates")
        checkUpdatesProc.running = true;
    }
    function queueOverlayCommand(command, label = "") {
        const trimmed = (command ?? "").trim()
        if (!trimmed)
            return

        root.pendingOverlayCommand = trimmed
        root.pendingOverlayCommandLabel = label
        root.pendingOverlayCommandNonce += 1
        GlobalStates.openOverlayWidget("terminal")
    }

    function updateScriptCommand() {
        const scriptPath = CF.StringUtils.shellSingleQuoteEscape(root.updateScriptPath)
        const languageCode = CF.StringUtils.shellSingleQuoteEscape(Translation.languageCode || Qt.locale().name)
        return `'${scriptPath}' '${languageCode}'`
    }

    function launchUpdateScript() {
        if (!root.available)
            return;
        root.queueOverlayCommand(root.updateScriptCommand(), Translation.tr("System update"))
    }

    Timer {
        interval: root.watchIntervalMs
        repeat: true
        running: !root.settingsApp && Config.ready
        onTriggered: root.requestAutomaticRefresh()
    }

    Process {
        id: checkAvailabilityProc
        running: !root.settingsApp
        command: ["/bin/bash", "-c", `[ -x "${root.updateScriptPath}" ]`]
        onExited: (exitCode, exitStatus) => {
            root.available = (exitCode === 0);
            if (root.available)
                root.requestAutomaticRefresh();
        }
    }

    Process {
        id: checkUpdatesProc
        environment: ({
            HOME: root.homeDir,
            USER: Quickshell.env("USER") || "",
            LOGNAME: Quickshell.env("LOGNAME") || Quickshell.env("USER") || "",
            SHELL: Quickshell.env("SHELL") || "/bin/bash",
            PATH: `/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin:${root.homeDir}/.local/bin`,
            XDG_CACHE_HOME: Quickshell.env("XDG_CACHE_HOME") || `${root.homeDir}/.cache`,
            XDG_DATA_HOME: Quickshell.env("XDG_DATA_HOME") || `${root.homeDir}/.local/share`,
            XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME") || `${root.homeDir}/.config`
        })
        command: ["/bin/bash", "-lc", `"${root.updateScriptPath}" --count-only 2>&1 || true`]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = (text || "").trim()
                if (!out.length) return

                const lines = out.split(/\r?\n/).map(s => s.trim()).filter(Boolean)
                for (let i = lines.length - 1; i >= 0; i--) {
                    if (!/^\d+$/.test(lines[i])) continue
                    const n = parseInt(lines[i], 10)
                    if (Number.isFinite(n)) {
                        root.count = n
                        return
                    }
                }
            }
        }
    }
}
