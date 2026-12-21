import QtQuick
import QtQuick.Controls.Material as MaterialStyle
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    property var settingsHost: null
    property bool panelActive: false
    property int currentSubTab: 0
    function applySubTab(index, sectionId) { currentSubTab = 0; }
    forceWidth: true
    baseWidth: 760

    ContentSection {
        title: Translation.tr("Timed quiet mode")
        icon: "notifications_paused"
        description: DndController.reason
        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "info"
            text: Translation.tr("Automatic quiet modes suppress pop-ups without changing your manual Do not disturb setting or clearing notification history.")
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [15, 30, 60, 180]
                delegate: RippleButton {
                    required property int modelData
                    objectName: "quietFor_" + modelData
                    implicitWidth: 126
                    implicitHeight: 44
                    onClicked: DndController.startFor(modelData)
                    contentItem: StyledText {
                        text: Translation.tr("%1 minutes").arg(modelData)
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
        StyledText {
            visible: DndController.remainingSeconds > 0
            text: Translation.tr("Quiet for %1 more minutes").arg(Math.ceil(DndController.remainingSeconds / 60))
            color: Appearance.colors.colPrimary
        }
        RippleButton {
            objectName: "cancelAutomaticQuiet"
            implicitWidth: 250
            implicitHeight: 44
            enabled: DndController.quiet
            onClicked: DndController.cancelCurrent()
            contentItem: StyledText {
                text: Translation.tr("End automatic quiet mode")
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
    ContentSection {
        title: Translation.tr("Presentation privacy")
        icon: "co_present"
        ConfigSwitch {
            objectName: "automaticSharingQuiet"
            buttonIcon: "screen_share"
            text: Translation.tr("Silence pop-ups while screen capture is detected")
            checked: DndController.preferences.automaticSharing ?? false
            onClicked: DndController.setAutomaticSharing(checked)
        }
        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "privacy_tip"
            text: Translation.tr("Detection depends on PipeWire activity and is a convenience, not a privacy guarantee. Manual changes override automation for the current sharing session. Your normal notification preference remains untouched.")
        }
        ConfigSwitch {
            buttonIcon: "notifications_off"
            text: Translation.tr("Manual Do not disturb")
            checked: Notifications.silent
            onClicked: {
                DndController.manualChanged()
                Notifications.silent = checked
            }
        }
    }
}
