import qs.modules.common
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls

/**
 * Material 3 switch. See https://m3.material.io/components/switch/overview
 */
Switch {
    id: root
    property real scale: 0.75
    implicitHeight: 32 * root.scale
    implicitWidth: 52 * root.scale
    property color activeColor: Appearance?.colors.colPrimary ?? "#685496"
    property color inactiveColor: Appearance?.colors.colSurfaceContainerHighest ?? "#45464F"

    PointingHandInteraction {}

    // One position drives the track, thumb and colour together. Dragging is
    // direct, while keyboard changes and button taps settle in place.
    AnimatedValue {
        id: travel
        destination: root.position
        enabled: root.visible && !root.pressed
        duration: 155
    }
    AnimatedValue {
        id: press
        destination: root.pressed || root.down ? 1 : 0
        enabled: root.visible
        duration: 90
    }

    background: Rectangle {
        radius: height / 2
        color: ColorUtils.mix(root.activeColor, root.inactiveColor, travel.value)
        border.width: 2 * root.scale
        border.color: ColorUtils.mix(root.activeColor, Appearance.m3colors.m3outline, travel.value)
    }

    indicator: Rectangle {
        readonly property real progress: root.mirrored ? 1 - travel.value : travel.value
        readonly property color checkedColor: ColorUtils.bestTextColor(root.activeColor)
        width: (16 + 8 * travel.value + (12 - 8 * travel.value) * press.value) * root.scale
        height: width
        radius: width / 2
        color: ColorUtils.mix(checkedColor, Appearance.m3colors.m3outline, travel.value)
        anchors.verticalCenter: parent.verticalCenter
        x: (16 + 20 * progress) * root.scale - width / 2
    }
}
