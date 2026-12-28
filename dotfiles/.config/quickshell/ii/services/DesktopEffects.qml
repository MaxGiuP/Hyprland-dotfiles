pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    property bool loaded: false
    property string lastError: ""
    Binding {
        target: Appearance
        property: "gameModeActive"
        value: DesktopModes.gameModeActive
    }
    function load() { root.loaded = true; applyDelay.restart() }
    function apply() {
        if (!root.loaded || !Config.ready || applyProcess.running) return
        applyProcess.running = true
    }
    Connections {
        target: Config
        function onReadyChanged() { if (Config.ready) applyDelay.restart() }
    }
    Connections {
        target: Config.options.appearance.effects
        function onPresetChanged() { if (root.loaded) applyDelay.restart() }
    }
    Connections {
        target: Config.options.accessibility
        function onReduceMotionChanged() { if (root.loaded) applyDelay.restart() }
    }
    Connections {
        target: Appearance.m3colors
        function onM3primaryChanged() { if (root.loaded) applyDelay.restart() }
        function onM3tertiaryChanged() { if (root.loaded) applyDelay.restart() }
    }
    Timer {
        id: applyDelay
        interval: 150
        repeat: false
        onTriggered: {
            if (applyProcess.running) restart()
            else root.apply()
        }
    }
    Process {
        id: applyProcess
        command: ["python3", Quickshell.shellPath("scripts/hyprland/desktop_effects.py"),
            "--preset", Config.options.appearance.effects.preset === "fullGlass" ? "fullGlass" : "balanced",
            // Only update the saved desktop policy, even during a game.
            "--reduce-motion", Config.options.accessibility.reduceMotion ? "true" : "false",
            "--accent", Appearance.m3colors.m3primary.toString(),
            "--accent-secondary", Appearance.m3colors.m3tertiary.toString()]
        stderr: StdioCollector { onStreamFinished: root.lastError = text.trim() }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) console.warn(`[DesktopEffects] ${root.lastError || 'Could not apply compositor effects'}`)
        }
    }
}
