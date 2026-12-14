import qs.services

QuickToggleModel {
    name: Translation.tr("Game mode")
    toggled: SmartGameMode.active
    icon: "gamepad"
    mainAction: () => SmartGameMode.toggle()
    tooltipText: Translation.tr("Game mode")
}
