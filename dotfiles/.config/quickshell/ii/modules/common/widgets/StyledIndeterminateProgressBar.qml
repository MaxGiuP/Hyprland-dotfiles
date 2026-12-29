import QtQuick
import QtQuick.Controls
import qs.modules.common

// Pure-QML Material 3 indeterminate ProgressBar that works identically in
// Material shell panels and Basic-styled Settings hosts while preserving
// full ProgressBar/Control compatibility (background, contentItem, indeterminate).
ProgressBar {
    id: root
    readonly property bool themeBoundary: true
    property bool running: visible && indeterminate
    property color trackColor: Qt.alpha(Appearance.colors.colPrimary, 0.18)
    property color barColor: Appearance.colors.colPrimary
    property real phase: 0

    indeterminate: true
    padding: 0
    implicitWidth: 200
    implicitHeight: 4

    readonly property bool animating: root.running && root.visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

    onAnimatingChanged: {
        if (!animating)
            root.phase = 0;
    }

    NumberAnimation on phase {
        from: 0
        to: 1
        duration: 1150
        loops: Animation.Infinite
        running: root.animating
        easing.type: Easing.InOutCubic
    }

    background: Rectangle {
        implicitWidth: 200
        implicitHeight: 4
        radius: height / 2
        color: root.trackColor
    }

    contentItem: Item {
        implicitWidth: 200
        implicitHeight: 4
        clip: true

        Rectangle {
            height: parent.height
            radius: height / 2
            color: root.barColor
            opacity: Appearance.reduceMotion ? 0.75 : 1.0
            width: Appearance.reduceMotion
                ? parent.width * 0.45
                : parent.width * (0.24 + 0.22 * Math.sin(root.phase * Math.PI))
            x: Appearance.reduceMotion
                ? (parent.width - width) / 2
                : -width + root.phase * (parent.width + width)
        }
    }
}
