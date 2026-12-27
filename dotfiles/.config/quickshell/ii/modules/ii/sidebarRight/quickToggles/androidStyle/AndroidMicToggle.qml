import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.models.quickToggles
import qs.modules.common.widgets
import qs.modules.ii.sidebarRight
import qs.services
import QtQuick
import Quickshell

AndroidQuickToggleButton {
    id: root

    toggleModel: MicToggle {}
    extraContent: Config.options.sidebar.showAudioStream ? audioStreamComponent : null

    Component {
        id: audioStreamComponent
        Item {
            implicitHeight: 12
            AudioStreamLine {
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    topMargin: 3
                    rightMargin: 4
                }
                height: 9
                isInput: true
                activeColor: Appearance.colors.colPrimary
                idleColor: ColorUtils.transparentize(root.colText, 0.72)
            }
        }
    }
}
