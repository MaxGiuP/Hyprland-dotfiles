import QtQuick
import qs
import qs.services
import qs.modules.common.widgets

Item {
    id: root
    property var brightnessMonitor
    FocusedScrollMouseArea {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: parent.width / 3
        acceptedButtons: Qt.NoButton
        onScrollDown: if (root.brightnessMonitor) root.brightnessMonitor.setBrightness(root.brightnessMonitor.brightness - 0.05)
        onScrollUp: if (root.brightnessMonitor) root.brightnessMonitor.setBrightness(root.brightnessMonitor.brightness + 0.05)
        onMovedAway: {
            // The standard shell shares a volume/brightness panel.
            GlobalStates.osdBrightnessOpen = false
            GlobalStates.osdVolumeOpen = false
        }
    }
    FocusedScrollMouseArea {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: parent.width / 3
        acceptedButtons: Qt.MiddleButton
        onScrollDown: Audio.decrementVolume()
        onScrollUp: Audio.incrementVolume()
        onScrollClick: Audio.toggleMute()
        onMovedAway: GlobalStates.osdVolumeOpen = false
    }
}
