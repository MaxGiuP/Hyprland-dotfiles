import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Bluetooth
import Quickshell

SidebarDialog {
    id: root
    backgroundHeight: devices.count > 3 || scanning ? 600 : 392

    readonly property bool scanning: BluetoothStatus.activeAdapter?.discovering ?? false

    RowLayout {
        Layout.fillWidth: true
        WindowDialogTitle {
            Layout.fillWidth: true
            text: Translation.tr("Bluetooth")
        }
        DialogButton {
            visible: BluetoothStatus.enabled
            buttonText: root.scanning ? Translation.tr("Stop") : Translation.tr("Scan")
            onClicked: BluetoothStatus.toggleDiscovering()
        }
    }
    WindowDialogSeparator {
        visible: !root.scanning || Appearance.reduceMotion
    }
    StyledIndeterminateProgressBar {
        visible: root.scanning && !Appearance.reduceMotion
        indeterminate: visible
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
    }
    // A single positioner owns row placement, including across reorders.
    // Retain pending requests when scrolling a device out of the viewport.
    StyledFlickable {
        id: deviceViewport
        objectName: "bluetoothViewport"
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        contentWidth: width
        contentHeight: deviceColumn.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: deviceColumn
            width: deviceViewport.width
            spacing: 2

            Repeater {
                id: devices
                objectName: "bluetoothRows"
                model: ScriptModel {
                    values: BluetoothStatus.enabled ? BluetoothStatus.friendlyDeviceList : []
                }
                delegate: BluetoothDeviceItem {
                    required property BluetoothDevice modelData
                    device: modelData
                    width: deviceColumn.width
                }
            }
        }
        StyledText {
            visible: devices.count === 0
            y: 24
            width: deviceViewport.width
            horizontalAlignment: Text.AlignHCenter
            color: Appearance.colors.colOnSurfaceVariant
            wrapMode: Text.Wrap
            text: !BluetoothStatus.enabled ? Translation.tr("Bluetooth off")
                : root.scanning ? Translation.tr("Scanning…") : Translation.tr("No devices")
        }
    }
    WindowDialogSeparator {}
    WindowDialogButtonRow {
        Layout.margins: 0
        DialogButton {
            buttonText: Translation.tr("Details")
            onClicked: {
                const configDir = FileUtils.trimFileProtocol(Directories.config);
                Quickshell.execDetached([
                    `${configDir}/hypr/hyprland/scripts/launch_quickshell_settings.sh`,
                    "connectivity", "1", "devices"
                ]);
                GlobalStates.closeSidebarRight();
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
