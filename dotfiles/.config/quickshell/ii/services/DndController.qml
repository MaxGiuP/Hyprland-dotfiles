pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common
import "../scripts/desktop_expansion/dnd_state.js" as DndState

Singleton {
    id: root
    readonly property var preferences: Config.options?.desktopExpansion?.focus ?? ({})
    property double currentTime: Date.now()
    property bool sharingSuppressed: false
    readonly property bool quiet: DndState.effective(currentTime, false, preferences, Privacy.screenSharing, sharingSuppressed)
    readonly property int remainingSeconds: Math.max(0, Math.ceil((Number(preferences.quietUntil ?? 0) - currentTime) / 1000))
    readonly property string reason: remainingSeconds > 0 ? "Timed quiet mode" : (quiet ? "Screen-sharing quiet mode" : "No automatic quiet mode")

    function load() { currentTime = Date.now(); }
    function save(changes) {
        Config.options.desktopExpansion = DndState.update(Config.options.desktopExpansion, changes);
    }
    function startFor(minutes) {
        currentTime = Date.now();
        const until = DndState.deadline(currentTime, minutes);
        if (until === null) return false;
        save({quietUntil: until});
        return true;
    }
    function setAutomaticSharing(enabled) {
        sharingSuppressed = false;
        save({automaticSharing: !!enabled});
    }
    function manualChanged() {
        // Automation is an overlay: it never writes the user's persistent DND preference.
        // Explicit manual changes cancel timing and override this sharing session.
        save({quietUntil: 0});
        sharingSuppressed = Privacy.screenSharing;
    }
    function cancelCurrent() {
        manualChanged();
    }
    Connections {
        target: Privacy
        function onScreenSharingChanged() { root.sharingSuppressed = false; }
    }
    Timer {
        interval: 1000
        repeat: true
        running: Number(root.preferences.quietUntil ?? 0) > 0
        onTriggered: {
            root.currentTime = Date.now();
            if (Number(root.preferences.quietUntil ?? 0) <= root.currentTime)
                root.save({quietUntil: 0});
        }
    }
}
