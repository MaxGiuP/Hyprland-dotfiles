pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    // PeripheralSettings already refreshes on layout, hotplug and config events.
    // Use one snapshot so an event from a different keyboard cannot relabel the bar.
    readonly property var keyboard: {
        const devices = PeripheralSettings.keyboards;
        const main = devices.find(kb => kb.main);
        if (!main?.name?.startsWith("hl-virtual-keyboard-")) return main ?? null;
        return devices.find(kb => !kb.name?.startsWith("hl-virtual-keyboard-")
            && kb.layout === main.layout && kb.variant === main.variant && kb.options === main.options) ?? main;
    }
    readonly property list<string> layoutCodes: keyboard?.layout ? keyboard.layout.split(",") : []
    readonly property string currentLayoutCode: layoutCodes[keyboard?.active_layout_index ?? -1] ?? ""
    readonly property string currentLayoutName: keyboard?.active_keymap ?? ""
    readonly property string oskLayoutName: (PeripheralSettings.keyboards.find(kb => kb.name?.startsWith("ydotool"))?.active_keymap ?? currentLayoutName).split(" (")[0]

    function switchLayout() {
        if (layoutCodes.length > 1 && !switchProc.running)
            switchProc.running = true;
    }

    readonly property string label: Translation.tr("Keyboard layout") + " · " + Translation.tr(currentLayoutName)
    readonly property string hint: label + "\n" + Translation.tr("Switch keyboard layout") + " · Super+Backspace"
    property bool switchFailed: false

    Process {
        id: switchProc
        command: ["python3", FileUtils.trimFileProtocol(Directories.config) + "/hypr/hyprland/scripts/keyboard_layout.py", "next"]
        onExited: (code, status) => {
            root.switchFailed = code !== 0 || status !== 0;
            if (root.switchFailed)
                clearFailure.restart();
            PeripheralSettings.refreshDevices();
        }
    }

    Timer {
        id: clearFailure
        interval: 3000
        onTriggered: root.switchFailed = false
    }
}
