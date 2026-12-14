import QtQuick
import Quickshell
import Quickshell.Io

// Bar clicks supply the output directly. For keyboard and IPC requests,
// capture the pointer once, before mapping a window can change focus.
Scope {
    id: target
    required property var screens
    required property string fallbackScreen
    property var pending: null

    function cancel() {
        pending = null
        deadline.stop()
    }

    function resolve(preferredScreen, apply) {
        cancel()
        if (screens.length <= 1 || screens.some(s => s.name === preferredScreen)) {
            apply(screens.length <= 1 ? fallbackScreen : preferredScreen)
            return
        }
        pending = apply
        deadline.start()
        if (!cursor.running)
            cursor.running = true
    }

    function finish(text) {
        const apply = pending
        if (!apply)
            return
        cancel()
        let screen
        try {
            const { x, y } = JSON.parse(text)
            // Both use logical coordinates, including rotated and scaled outputs.
            if (Number.isFinite(x) && Number.isFinite(y))
                screen = screens.find(s => x >= s.x && x < s.x + s.width
                    && y >= s.y && y < s.y + s.height)
        } catch (error) {
            // Hyprland may be restarting. Use a currently available output.
        }
        apply(screen?.name ?? fallbackScreen)
    }

    Process {
        id: cursor
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: target.finish(text)
        }
    }
    Timer {
        id: deadline
        interval: 300
        onTriggered: {
            target.finish("")
            cursor.running = false
        }
    }
}
