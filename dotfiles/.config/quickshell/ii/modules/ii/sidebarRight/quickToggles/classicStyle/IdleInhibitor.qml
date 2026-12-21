import QtQuick
import qs.modules.common.models.quickToggles
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    property IdleInhibitorToggle toggleModel: IdleInhibitorToggle {}
    toggled: toggleModel.toggled
    buttonIcon: toggleModel.icon
    Accessible.name: toggleModel.name
    Accessible.description: toggleModel.tooltipText
    Accessible.role: Accessible.CheckBox
    Accessible.checked: toggled
    onClicked: toggleModel.mainAction()
    StyledToolTip { text: root.toggleModel.tooltipText }
}
