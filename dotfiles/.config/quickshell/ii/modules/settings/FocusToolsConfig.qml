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
                    implicitHeight: 42
                    buttonRadius: 14
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover ?? Appearance.colors.colLayer1Hover ?? Appearance.colors.colSecondaryContainer
                    onClicked: DndController.startFor(modelData)
                    contentItem: StyledText {
                        text: Translation.tr("%1 minutes").arg(modelData)
                        color: Appearance.colors.colOnSecondaryContainer
                        font.weight: Font.Medium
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
            id: endQuietBtn
            objectName: "cancelAutomaticQuiet"
            implicitWidth: 250
            implicitHeight: 42
            buttonRadius: 14
            enabled: DndController.quiet
            colBackground: DndController.quiet
                ? Appearance.colors.colPrimary
                : (Appearance.colors.colLayer2 ?? Appearance.colors.colLayer1)
            colBackgroundHover: DndController.quiet
                ? (Appearance.colors.colPrimaryHover ?? Appearance.colors.colPrimary)
                : (Appearance.colors.colLayer2Hover ?? Appearance.colors.colLayer1)
            onClicked: DndController.cancelCurrent()
            Rectangle {
                visible: !endQuietBtn.enabled
                anchors.fill: parent
                radius: 14
                z: -1
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutline, 0.35)
            }
            contentItem: StyledText {
                text: Translation.tr("End automatic quiet mode")
                color: DndController.quiet
                    ? Appearance.colors.colOnPrimary
                    : Appearance.colors.colOnLayer1
                opacity: endQuietBtn.enabled ? 1.0 : 0.65
                font.weight: Font.Medium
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
