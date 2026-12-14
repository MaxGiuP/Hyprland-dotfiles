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
    backgroundHeight: devices.count > 3 || scanning ? 600 : root.cards.length > 1 ? 416 : 392

    readonly property var activeCard: BluetoothStatus.activeAdapter
    readonly property bool scanning: activeCard?.discovering ?? false
    readonly property var cards: BluetoothStatus.adapters.slice()
        .sort((a, b) => a.adapterId.localeCompare(b.adapterId))
    function isLinked(device) {
        return device.connected && device.state === BluetoothDeviceState.Connected;
    }
    function sameLinks(a, b) {
        return a.length === b.length && a.every(device => b.includes(device));
    }
    readonly property var linked: BluetoothStatus.devices.filter(isLinked)
    property var confirmed: []

    // A controller may briefly report a link before authentication fails.
    // Keep the same delegates and their Retry state until the link settles.
    readonly property var orderedDevices: BluetoothStatus.enabled ? BluetoothStatus.devices.slice().sort((a, b) => {
        const aConnected = confirmed.includes(a);
        const bConnected = confirmed.includes(b);
        if (aConnected !== bConnected) return aConnected ? -1 : 1;
        if (!aConnected && a.paired !== b.paired) return a.paired ? -1 : 1;
        return BluetoothStatus.sortFunction(a, b);
    }) : []

    readonly property Timer settleLinks: Timer {
        interval: 1500
        property var pending: []
        onTriggered: if (!root.sameLinks(root.linked, root.confirmed)) root.confirmed = root.linked
    }
    onLinkedChanged: {
        // Discovering unrelated devices must not restart the confirmation delay.
        if (sameLinks(linked, settleLinks.pending)) return;
        settleLinks.pending = linked;
        settleLinks.restart();
    }
    onActiveCardChanged: confirmed = activeCard?.devices.values.filter(isLinked) ?? []
    onShowChanged: if (show) confirmed = linked
    Component.onCompleted: confirmed = linked

    function selectCard(adapterId) {
        if (adapterId === activeCard?.adapterId) return true;
        if (!cards.some(card => card.adapterId === adapterId)) return false;
        if (scanning) BluetoothStatus.setDiscovering(false);
        return BluetoothStatus.selectAdapter(adapterId);
    }

    // Match by address, never display name. If both cards have a bond, the
    // selected card wins. Pair and Forget always act on the selected card.
    function otherPairing(device) {
        if (!device?.address || device.connected || device.paired || device.bonded) return null;
        let paired = null;
        for (const card of cards) {
            if (card === activeCard) continue;
            const match = card.devices.values.find(d => d.address === device.address && (d.paired || d.bonded));
            if (match?.connected) return match;
            if (match && (!paired || (card.enabled && !paired.adapter?.enabled))) paired = match;
        }
        return paired;
    }

    function usePairing(target) {
        const card = target?.adapter;
        if (!card) return;
        const connect = card.enabled && !target.connected && target.state === BluetoothDeviceState.Disconnected;
        if (!selectCard(card.adapterId)) return;
        // The old row is gone. Let the new adapter's own row handle the request.
        afterSwitch.targetDevice = target;
        afterSwitch.shouldConnect = connect;
        afterSwitch.restart();
    }

    readonly property Timer afterSwitch: Timer {
        interval: 0
        property var targetDevice: null
        property bool shouldConnect: false
        onTriggered: {
            const target = targetDevice;
            targetDevice = null;
            if (!target || target.adapter !== root.activeCard || !root.show) return;
            for (let i = 0; i < devices.count; i++) {
                const row = devices.itemAt(i);
                if (row?.device !== target) continue;
                row.expanded = true;
                if (shouldConnect && !target.connected && (target.paired || target.bonded))
                    row.request("connect");
                break;
            }
        }
    }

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
    StyledComboBox {
        id: adapterPicker
        objectName: "bluetoothAdapter"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        visible: root.cards.length > 1
        Accessible.name: Translation.tr("Bluetooth adapter")
        buttonIcon: "settings_bluetooth"
        textRole: "displayName"
        model: root.cards.map(card => ({
            adapterId: card.adapterId,
            displayName: [card.adapterId, card.name, card.enabled ? "" : Translation.tr("Off")].filter(Boolean).join(" · ")
        }))
        currentIndex: adapterPicker.model.findIndex(card => card.adapterId === root.activeCard?.adapterId)
        onActivated: index => root.selectCard(model[index].adapterId)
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
                    values: root.orderedDevices
                }
                delegate: BluetoothDeviceItem {
                    required property BluetoothDevice modelData
                    device: modelData
                    linkConfirmed: root.confirmed.includes(modelData)
                    otherPairing: root.otherPairing(modelData)
                    onUsePairing: target => root.usePairing(target)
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
