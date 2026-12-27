import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.sidebarRight
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

SidebarDialog {
    id: root
    backgroundHeight: 620

    WindowDialogTitle {
        text: Network.friendlyEthernetDevices.length > 0
            ? Translation.tr("Network")
            : Translation.tr("Connect to Wi-Fi")
    }
    WindowDialogSeparator {
        visible: !Network.wifiScanning
    }
    StyledIndeterminateProgressBar {
        visible: Network.wifiScanning
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large
    }

    // === ETHERNET SECTION ===
    ColumnLayout {
        visible: Network.friendlyEthernetDevices.length > 0
        Layout.fillWidth: true
        spacing: 8

        Repeater {
            model: Network.friendlyEthernetDevices

            delegate: Rectangle {
                id: ethCard
                required property var modelData
                property bool detailsOpen: false
                readonly property bool isBusy: Network.ethernetActionRunning && Network.ethernetActionDevice === modelData.device

                Layout.fillWidth: true
                implicitHeight: ethCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: modelData.connected
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colLayer1

                Behavior on implicitHeight {
                    enabled: !Appearance.reduceMotion
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ethCard.detailsOpen = !ethCard.detailsOpen
                }

                ColumnLayout {
                    id: ethCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        // Tonal circular LAN badge
                        Rectangle {
                            width: 34
                            height: 34
                            radius: 17
                            color: ethCard.modelData.connected
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colLayer2

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "lan"
                                fill: ethCard.modelData.connected ? 1 : 0
                                iconSize: 18
                                color: ethCard.modelData.connected
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colSubtext
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                text: ethCard.modelData.connection || Translation.tr("Wired Ethernet")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: ethCard.modelData.connected
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: {
                                    if (ethCard.modelData.connected) {
                                        const spd = ethCard.modelData.speed > 0 ? `${ethCard.modelData.speed} Mb/s` : Translation.tr("Connected");
                                        return `${ethCard.modelData.device}  ·  ${spd}`;
                                    }
                                    if (ethCard.modelData.connecting)
                                        return `${ethCard.modelData.device}  ·  ${Translation.tr("Connecting…")}`;
                                    if (!ethCard.modelData.carrier)
                                        return `${ethCard.modelData.device}  ·  ${Translation.tr("Cable unplugged")}`;
                                    return `${ethCard.modelData.device}  ·  ${Translation.tr("Disconnected")}`;
                                }
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: ethCard.modelData.connected
                                    ? ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.22)
                                    : Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        // Compact circular Connect / Disconnect icon button
                        RippleButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: 16
                            enabled: ethCard.modelData.available && !Network.ethernetActionRunning
                            colBackground: ethCard.modelData.connected
                                ? ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.88)
                                : Appearance.colors.colLayer2
                            colBackgroundHover: ethCard.modelData.connected
                                ? ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.78)
                                : Appearance.colors.colLayer2Hover
                            onClicked: Network.toggleEthernetDevice(ethCard.modelData)

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: ethCard.isBusy
                                    ? "hourglass_top"
                                    : (ethCard.modelData.connected ? "link_off" : "link")
                                iconSize: 17
                                color: ethCard.modelData.connected
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }

                            StyledToolTip {
                                text: ethCard.modelData.connected
                                    ? Translation.tr("Disconnect Ethernet")
                                    : Translation.tr("Connect Ethernet")
                            }
                        }
                    }

                    // Clean metadata pills (IP + speed/duplex)
                    Flow {
                        visible: ethCard.modelData.connected && (ethCard.modelData.ip4.length > 0 || ethCard.modelData.duplex.length > 0)
                        Layout.fillWidth: true
                        Layout.leftMargin: 44
                        spacing: 6

                        Rectangle {
                            visible: ethCard.modelData.ip4.length > 0
                            implicitHeight: 22
                            implicitWidth: ipPillText.implicitWidth + 14
                            radius: 11
                            color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.45)

                            StyledText {
                                id: ipPillText
                                anchors.centerIn: parent
                                text: ethCard.modelData.ip4.split("/")[0]
                                font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        Rectangle {
                            visible: ethCard.modelData.duplex.length > 0
                            implicitHeight: 22
                            implicitWidth: dupPillText.implicitWidth + 14
                            radius: 11
                            color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.45)

                            StyledText {
                                id: dupPillText
                                anchors.centerIn: parent
                                text: ethCard.modelData.duplex === "full"
                                    ? Translation.tr("Full duplex")
                                    : ethCard.modelData.duplex
                                font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.15)
                            }
                        }

                        Rectangle {
                            implicitHeight: 22
                            implicitWidth: morePillRow.implicitWidth + 12
                            radius: 11
                            color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.6)

                            RowLayout {
                                id: morePillRow
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    text: ethCard.detailsOpen ? Translation.tr("Less") : Translation.tr("Info")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.2)
                                }
                                MaterialSymbol {
                                    text: ethCard.detailsOpen ? "expand_less" : "expand_more"
                                    iconSize: 13
                                    color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.2)
                                }
                            }
                        }
                    }

                    // Expandable extra details (Gateway, DNS, MAC)
                    ColumnLayout {
                        visible: ethCard.detailsOpen && ethCard.modelData.connected
                        Layout.fillWidth: true
                        Layout.leftMargin: 44
                        spacing: 3

                        StyledText {
                            visible: ethCard.modelData.gateway.length > 0
                            text: Translation.tr("Gateway: %1").arg(ethCard.modelData.gateway)
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.2)
                        }
                        StyledText {
                            visible: ethCard.modelData.dns.length > 0
                            text: Translation.tr("DNS: %1").arg(ethCard.modelData.dns)
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.2)
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        StyledText {
                            visible: ethCard.modelData.mac.length > 0
                            text: Translation.tr("MAC: %1").arg(ethCard.modelData.mac)
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.2)
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        visible: Network.friendlyEthernetDevices.length > 0
        Layout.fillWidth: true
        Layout.topMargin: 2
        spacing: 6

        StyledText {
            text: Translation.tr("Wi-Fi")
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: Appearance.colors.colSubtext
        }
        Item { Layout.fillWidth: true }
        StyledText {
            text: Network.wifiEnabled
                ? (Network.networkName || Translation.tr("On"))
                : Translation.tr("Off")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }

    ListView {
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.topMargin: Network.friendlyEthernetDevices.length > 0 ? -4 : -15
        Layout.bottomMargin: -16
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large

        clip: true
        spacing: 0

        model: ScriptModel {
            values: Network.friendlyWifiNetworks
        }
        delegate: WifiNetworkItem {
            required property WifiAccessPoint modelData
            wifiNetwork: modelData
            width: ListView.view.width
        }
    }
    WindowDialogSeparator {}
    WindowDialogButtonRow {
        DialogButton {
            buttonText: Translation.tr("Details")
            onClicked: {
                GlobalStates.sidebarRightOpen = false;
                root.dismiss();
                GlobalStates.openSettingsPage("connectivity", 0, Network.ethernet ? "internet" : "networks");
            }
        }

        Item {
            Layout.fillWidth: true
        }

        DialogButton {
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
}
