import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

TabBar {
    id: root
    property real indicatorPadding: 8
    // Tab widths are equal shares of the available row. Wrapped labels must
    // not feed their assigned geometry back into the bar’s size hint.
    implicitWidth: count * 120
    spacing: 0
    Layout.fillWidth: true
    Layout.minimumWidth: 0

    WheelStepAccumulator {
        id: wheelSteps
    }

    background: Item {
        WheelHandler {
            onWheel: (event) => {
                const steps = wheelSteps.takeSteps(event.angleDelta.y);
                for (let index = 0; index < Math.abs(steps); ++index) {
                    if (steps < 0) root.incrementCurrentIndex();
                    else root.decrementCurrentIndex();
                }
            }
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        Rectangle {
            id: activeIndicator
            z: 9999
            anchors.bottom: parent.bottom
            topLeftRadius: height
            topRightRadius: height
            bottomLeftRadius: 0
            bottomRightRadius: 0
            color: Appearance.colors.colPrimary
            readonly property real baseWidth: root.width / Math.max(1, root.count)
            visible: root.currentIndex >= 0
            // Glide one underline between choices. A jump across several tabs
            // should never leave every intermediate tab underlined at once.
            AnimatedValue {
                id: selection
                destination: Math.max(0, root.currentIndex)
                enabled: root.visible && root.currentIndex >= 0
                duration: 185
            }
            height: 3
            x: (root.mirrored ? root.count - 1 - selection.value : selection.value) * baseWidth + root.indicatorPadding
            width: Math.max(0, baseWidth - 2 * root.indicatorPadding)
        }

        Rectangle { // Tabbar bottom border
            id: tabBarBottomBorder
            z: 9998
            anchors.bottom: parent.bottom
            height: 1
            anchors {
                left: parent.left
                right: parent.right
            }
            color: Appearance.colors.colOutlineVariant
        }
    }
}
