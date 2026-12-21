pragma Singleton
import QtQuick
import Quickshell
import "WindowActionCommands.js" as Commands
Singleton {
    id: root
    property bool dryRun: false
    property var lastCommand: []
    signal dispatched(var command)
    function perform(action, address, destination) {
        const command = Commands.command(action, address, destination);
        if (!command.length) return false;
        lastCommand = command;
        dispatched(command);
        if (!dryRun) Quickshell.execDetached(command);
        return true;
    }
    function focus(address) { return perform("focus", address); }
}
