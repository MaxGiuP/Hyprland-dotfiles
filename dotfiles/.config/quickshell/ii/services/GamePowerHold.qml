import QtQuick
import Quickshell.Io
import Quickshell.Services.UPower

// A D-Bus hold is scoped to the game. Closing the pipe also releases it if
// Quickshell is restarted. Never write a profile back over a manual choice.
Process {
    id: root
    required property bool gameActive
    readonly property bool available: PowerProfiles.hasPerformanceProfile
        && PowerProfiles.profile !== PowerProfile.PowerSaver
    command: ["powerprofilesctl", "launch", "--profile", "performance",
        "--appid", "quickshell", "--reason", "Game mode", "/usr/bin/cat"]
    stdinEnabled: true
    running: gameActive && available
}
