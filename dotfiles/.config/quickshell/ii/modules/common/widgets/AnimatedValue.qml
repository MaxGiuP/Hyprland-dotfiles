import QtQuick
import qs.modules.common

// Ease only the display value. Writes to the underlying control remain atomic.
// A policy change interrupts even an in-flight transition on the same frame.
NumberAnimation {
    id: root
    required property real destination
    required property bool enabled
    readonly property bool animate: enabled && !Appearance.reduceMotion && duration > 0
    property real value: 0
    property bool ready: false
    target: root
    property: "value"
    duration: 160
    easing.type: Easing.OutCubic

    Component.onCompleted: {
        value = destination
        ready = true
    }
    onAnimateChanged: {
        if (ready && !animate) {
            stop()
            value = destination
        }
    }
    onDestinationChanged: {
        if (!ready) return
        stop()
        if (animate && Number.isFinite(destination) && value !== destination) {
            from = value
            to = destination
            start()
        } else {
            value = destination
        }
    }
}
