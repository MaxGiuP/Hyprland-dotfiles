pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common

Singleton {
    id: root

    readonly property bool automatic: Config.options.gaming.automaticGameMode
    readonly property bool gamePresent: GameWindows.present
    readonly property bool profileActive: loaded && DesktopModes.currentMode === "gaming"
    readonly property bool active: profileActive || overrides.manual || (automatic && gamePresent && !overrides.suppressed)
    readonly property bool ready: loaded && Config.ready && GameWindows.ready
    readonly property bool deferBackgroundWork: ready && active && Config.options.gaming.deferBackgroundWork
    property bool loaded: false
    property var applied: null
    property bool applying: false
    property bool requested: false
    property int generation: 0
    property int requestedGeneration: 0

    PersistentProperties {
        id: overrides
        reloadableId: "sidebarGameMode"
        property bool manual: false
        property bool suppressed: false
    }

    // The helper only touches dedicated browser scopes and restores their weight on exit.
    Process {
        running: root.deferBackgroundWork
        command: [Quickshell.env("HOME") + "/.local/bin/ii-brave-performance", "--game"]
        stdinEnabled: true
    }

    // One profile hold, even when a detected game and the desktop profile overlap.
    GamePowerHold {
        gameActive: root.ready && root.active && (root.profileActive || Config.options.gaming.requestPerformance)
    }

    function load() { loaded = true }

    function toggle() {
        if (active) {
            overrides.suppressed = automatic && gamePresent
            overrides.manual = false
            if (profileActive) DesktopModes.apply("balanced")
        } else if (automatic && gamePresent) {
            overrides.suppressed = false
        } else {
            overrides.manual = true
        }
    }

    function sync() {
        if (!ready)
            return
        if (!gamePresent || !automatic)
            overrides.suppressed = false
        if (applying || applied === active)
            return
        applying = true
        requested = active
        requestedGeneration = generation
        applyMode.command = ["hyprctl", "eval", 'require("hyprland.game_mode").set_active(' + requested + ')']
        applyMode.running = true
    }

    onReadyChanged: Qt.callLater(sync)
    onActiveChanged: Qt.callLater(sync)
    onGamePresentChanged: Qt.callLater(sync)
    onAutomaticChanged: Qt.callLater(sync)

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded" && root.ready) {
                // The compositor has loaded fresh desktop options and discarded its Lua snapshot.
                ++root.generation
                root.applied = root.applying ? null : false
                Qt.callLater(root.sync)
            }
        }
    }

    Process {
        id: applyMode
        stdout: StdioCollector { id: reply }
        onExited: (code, status) => {
            const ok = code === 0 && reply.text.trim() === "ok"
            if (root.generation === root.requestedGeneration)
                root.applied = ok ? root.requested : null
            root.applying = false
            if (!ok)
                console.warn("[SmartGameMode] Could not update compositor effects", code, reply.text.trim())
            if (root.generation !== root.requestedGeneration || root.active !== root.requested)
                Qt.callLater(root.sync)
        }
    }

    IpcHandler {
        target: "gameMode"
        function toggle(): void { root.toggle() }
        function status(): string {
            return JSON.stringify({active: root.active, applied: root.applied, gamePresent: root.gamePresent,
                automatic: root.automatic, deferBackgroundWork: root.deferBackgroundWork, manual: overrides.manual, suppressed: overrides.suppressed})
        }
    }
}
