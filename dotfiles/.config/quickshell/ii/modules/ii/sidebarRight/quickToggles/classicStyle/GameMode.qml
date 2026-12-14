import qs.modules.common.widgets
import qs.services

QuickToggleButton {
    buttonIcon: "gamepad"
    toggled: SmartGameMode.active
    onClicked: SmartGameMode.toggle()

    StyledToolTip {
        text: Translation.tr("Game mode")
    }
}
