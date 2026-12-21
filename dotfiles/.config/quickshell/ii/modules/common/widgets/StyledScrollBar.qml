import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.functions

ScrollBar {
    id: root

    policy: ScrollBar.AsNeeded
    topPadding: vertical ? Appearance.rounding.normal : 0
    bottomPadding: topPadding
    leftPadding: horizontal ? Appearance.rounding.normal : 0
    rightPadding: leftPadding
    active: hovered || pressed

    contentItem: Rectangle {
        implicitWidth: 4
        // The thumb length is assigned by ScrollBar. Deriving its minimum
        // size from visualSize would feed back into that same calculation.
        implicitHeight: 4
        radius: Math.min(width, height) / 2
        color: Appearance.colors.colOnSurfaceVariant
        
        opacity: root.policy === ScrollBar.AlwaysOn || (root.active && root.size < 1.0) ? 0.5 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Appearance.reduceMotion ? 0 : 350
                easing.type: Appearance.animation.elementMoveFast.type
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
        }
    }
}
