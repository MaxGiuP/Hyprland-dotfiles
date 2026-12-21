import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "weather"
Item {
    id: root
    required property var layout
    property var screen
    property var brightnessMonitor
    BarScrollControls { anchors.fill: parent; brightnessMonitor: root.brightnessMonitor }
    RowLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 10
        Repeater {
            model: ["left","center","right"]
            delegate: Item {
                id: lane
                required property string modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                readonly property real fit: Math.min(root.layout.fontScale, width / Math.max(1,modulesRow.implicitWidth), height / Math.max(1,modulesRow.implicitHeight))
                Item {
                    width: modulesRow.implicitWidth * lane.fit
                    height: modulesRow.implicitHeight * lane.fit
                    anchors.verticalCenter: parent.verticalCenter
                    x: lane.modelData === "right" ? lane.width-width : lane.modelData === "center" ? (lane.width-width)/2 : 0
                    RowLayout {
                        id: modulesRow
                        width: implicitWidth
                        height: implicitHeight
                        spacing: root.layout.spacing
                        transform: Scale { xScale: lane.fit; yScale: lane.fit }
                        Repeater {
                            model: root.layout[lane.modelData]
                            delegate: Loader {
                                id: moduleLoader
                                required property string modelData
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: item ? item.implicitWidth : 0
                                Layout.preferredHeight: item ? item.implicitHeight : 0
                                sourceComponent: {
                                    switch(modelData) {
                                    case "sidebar": return sidebar;
                                    case "media": return media;
                                    case "activeWindow": return activeWindow;
                                    case "resources": return resourcesComponent;
                                    case "workspaces": return workspaces;
                                    case "utilities": return utilities;
                                    case "battery": return battery;
                                    case "clock": return clock;
                                    case "weather": return weather;
                                    case "tray": return tray;
                                    case "network": return network;
                                    case "volume": return volume;
                                    case "notifications": return notifications;
                                    case "keyboard": return keyboard;
                                    }
                                    return null;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Component { id: sidebar; LeftSidebarButton { preferredScreen: root.screen?.name ?? "" } }
    Component { id: media; Media {} }
    Component { id: activeWindow; ActiveWindow { shellScreen: root.screen; implicitWidth: 220 } }
    Component { id: resourcesComponent; Resources { alwaysShowAllResources: true } }
    Component { id: workspaces; Workspaces {
        shellScreen: root.screen
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: GlobalStates.overviewOpen = !GlobalStates.overviewOpen }
    } }
    Component { id: utilities; UtilButtons {} }
    Component { id: battery; BatteryIndicator {} }
    Component { id: clock; ClockWidget {} }
    Component { id: weather; WeatherBar {} }
    Component { id: tray; SysTray { invertSide: Config.options.bar.bottom } }
    Component { id: keyboard; HyprlandXkbIndicator {} }
    Component { id: notifications; RippleButton {
        implicitWidth: 42; implicitHeight: Appearance.sizes.barHeight
        onClicked: GlobalStates.toggleSidebarRight(root.screen?.name ?? "")
        NotificationUnreadCount { anchors.centerIn: parent }
    } }
    Component { id: network; RippleButton {
        implicitWidth: 68; implicitHeight: Appearance.sizes.barHeight
        onClicked: GlobalStates.toggleSidebarRight(root.screen?.name ?? "")
        Row { anchors.centerIn: parent; spacing: 8
            MaterialSymbol { text: Network.materialSymbol; iconSize: Appearance.font.pixelSize.large }
            MaterialSymbol { visible: BluetoothStatus.available; text: BluetoothStatus.connected ? "bluetooth_connected" : "bluetooth"; iconSize: Appearance.font.pixelSize.large }
        }
    } }
    Component { id: volume; RippleButton {
        implicitWidth: 42; implicitHeight: Appearance.sizes.barHeight
        onClicked: Audio.toggleMute()
        MaterialSymbol { anchors.centerIn: parent; text: Audio.muted ? "volume_off" : "volume_up"; iconSize: Appearance.font.pixelSize.large }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; onWheel: wheel => { if(wheel.angleDelta.y>0) Audio.incrementVolume(); else Audio.decrementVolume(); } }
    } }
}
