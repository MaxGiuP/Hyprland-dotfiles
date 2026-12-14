import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

// Commit each row's geometry in one pass. Only paint inside the row animates,
// so the next device can never move through a partially expanded action strip.
RippleButton {
    id: root
    required property var device
    property bool expanded: false
    property bool showExpansionIndicator: true
    property bool linkConfirmed: true
    property var otherPairing: null
    signal usePairing(var target)
    readonly property string pairedCard: otherPairing?.adapter?.adapterId ?? ""
    readonly property bool connected: !!device?.connected && linkConfirmed
    readonly property bool paired: device?.paired ?? false
    readonly property string nativeAction: {
        if (!device || !BluetoothStatus.enabled) return "";
        if (device.pairing) return "pair";
        if (device.state === BluetoothDeviceState.Connecting) return "connect";
        if (device.state === BluetoothDeviceState.Disconnecting) return "disconnect";
        if (device.connected && !linkConfirmed) return "connect";
        return "";
    }
    property string pendingAction: ""
    property string failedAction: ""
    property bool transitionSeen: false
    property bool overdue: false
    readonly property string currentAction: nativeAction || pendingAction
    readonly property bool busy: currentAction !== ""
    readonly property string statusText: {
        switch (currentAction) {
        case "pair": return overdue ? Translation.tr("Still pairing…") : Translation.tr("Pairing…");
        case "connect": return overdue ? Translation.tr("Still connecting…") : Translation.tr("Connecting…");
        case "disconnect": return overdue ? Translation.tr("Still disconnecting…") : Translation.tr("Disconnecting…");
        case "forget": return Translation.tr("Forgetting…");
        }
        switch (failedAction) {
        case "pair": return Translation.tr("Couldn’t pair");
        case "connect": return Translation.tr("Couldn’t connect");
        case "disconnect": return Translation.tr("Couldn’t disconnect");
        case "forget": return Translation.tr("Couldn’t forget device");
        }
        if (pairedCard) return (otherPairing.connected ? Translation.tr("Connected via %1")
            : Translation.tr("Paired on %1")).arg(pairedCard);
        const label = connected ? Translation.tr("Connected") :
            paired ? Translation.tr("Paired") : Translation.tr("Available");
        return device?.batteryAvailable ? label + "  ·  " + Math.round(device.battery * 100) + "%" : label;
    }

    readonly property string advice: {
        if (!failedAction || busy) return "";
        if (device?.blocked) return Translation.tr("This device is blocked. Unblock it before trying again.");
        if (failedAction === "pair") return Translation.tr("Put the device in pairing mode and confirm the code on both devices.");
        if (failedAction === "connect") return paired
            ? Translation.tr("Wake the device, move it closer and check whether it is connected elsewhere.")
            : Translation.tr("Pair the device before connecting.");
        return Translation.tr("Check that the selected adapter is powered on, then retry.");
    }

    function finish(failed = false) {
        failedAction = failed ? pendingAction : "";
        pendingAction = "";
        transitionSeen = false;
        overdue = false;
    }

    function request(action) {
        if (!device || busy || !BluetoothStatus.enabled) return;
        failedAction = "";
        pendingAction = action;
        try {
            if (action === "connect") device.connect();
            else if (action === "disconnect") BluetoothStatus.manualDisconnect(device);
            else if (action === "pair") device.pair();
            else if (action === "forget") BluetoothStatus.manualDisconnect(device, true);
        } catch (error) {
            finish(true);
        }
    }

    // BlueZ can acknowledge the call after the click, or return directly to
    // the original state on failure. Allow all related signals to settle.
    function reconcile() {
        const action = pendingAction || failedAction;
        if (!device || nativeAction) return;
        if (!action) {
            overdue = false;
            return;
        }
        if ((action === "connect" && connected) || (action === "disconnect" && !connected)
                || (action === "pair" && paired) || (action === "forget" && !paired))
            finish();
        else if (pendingAction && (transitionSeen || overdue))
            finish(true);
    }

    onNativeActionChanged: {
        if (nativeAction) {
            failedAction = "";
            if (nativeAction === pendingAction) transitionSeen = true;
        }
        reconcileTimer.restart();
    }
    // This callback must die with the delegate on removal or adapter changes.
    Timer {
        id: reconcileTimer
        interval: 0
        onTriggered: root.reconcile()
    }
    onConnectedChanged: reconcileTimer.restart()
    onPairedChanged: reconcileTimer.restart()
    onDeviceChanged: finish()
    Connections {
        target: BluetoothStatus
        function onActiveAdapterChanged() { root.finish(); }
        function onEnabledChanged() { if (!BluetoothStatus.enabled) root.finish(); }
    }
    Timer {
        id: deadline
        objectName: "actionDeadline"
        interval: root.currentAction === "pair" ? 60000 : 25000
        running: root.busy && !root.overdue
        onTriggered: {
            // Stop animating long-running operations. A retry only becomes
            // available once BlueZ has released its native action.
            if (root.nativeAction) root.overdue = true;
            else root.finish(true);
        }
    }

    horizontalPadding: Math.min(18, width / 16)
    verticalPadding: 10
    implicitHeight: contentItem.implicitHeight + verticalPadding * 2
    clip: true
    buttonRadius: 14
    colBackground: root.expanded ? Appearance.colors.colLayer3Hover : "transparent"
    colBackgroundHover: Appearance.colors.colLayer3Hover
    colRipple: Appearance.colors.colLayer3Active
    Accessible.name: deviceName.text + ", " + root.statusText
    Accessible.expandable: true
    Accessible.expanded: root.expanded
    onClicked: expanded = !expanded
    altAction: () => expanded = !expanded

    contentItem: Item {
        implicitHeight: summary.implicitHeight + (root.expanded ? deviceActions.implicitHeight + 8 : 0)

        RowLayout {
            id: summary
            width: parent.width
            spacing: 10

            Rectangle {
                Layout.preferredWidth: Math.max(36, Appearance.font.pixelSize.larger + 12)
                Layout.preferredHeight: Layout.preferredWidth
                radius: width / 2
                color: root.connected || root.busy ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    id: indicator
                    objectName: "pendingIndicator"
                    anchors.centerIn: parent
                    iconSize: Appearance.font.pixelSize.larger
                    text: root.overdue ? "schedule" : root.busy ? "sync" : Icons.getBluetoothDeviceMaterialSymbol(root.device?.icon || "")
                    color: root.connected || root.busy ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
                    RotationAnimation on rotation {
                        running: root.busy && !root.overdue && indicator.visible && !Appearance.reduceMotion
                        from: 0
                        to: 360
                        duration: 1000
                        loops: Animation.Infinite
                        onStopped: indicator.rotation = 0
                    }
                }
            }

            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                StyledText {
                    id: deviceName
                    objectName: "deviceName"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    color: Appearance.colors.colOnSurface
                    font.weight: Font.Medium
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    text: root.device?.name || Translation.tr("Unknown device")
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: !root.busy && (root.failedAction || (root.device?.batteryAvailable && root.device.battery <= 0.2)) ? Appearance.colors.colError
                        : root.busy || root.connected ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                    elide: Text.ElideRight
                    text: root.statusText
                }
            }

            MaterialSymbol {
                visible: root.showExpansionIndicator
                text: "keyboard_arrow_down"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSurfaceVariant
                rotation: root.expanded ? 180 : 0
                Behavior on rotation {
                    NumberAnimation { duration: Appearance.animation.elementMoveFast.duration }
                }
            }
        }

        Loader {
            id: deviceActions
            y: summary.height + 8
            width: parent.width
            active: root.expanded
            opacity: root.expanded ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: Appearance.animation.elementMoveFast.duration }
            }

            sourceComponent: Flow {
                spacing: 6
                layoutDirection: Qt.RightToLeft

                DialogButton {
                    objectName: "connectionAction"
                    enabled: !!root.device && BluetoothStatus.enabled && !root.busy
                    clip: true
                    width: Math.min(implicitWidth, parent.width)
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colRipple: Appearance.colors.colPrimaryActive
                    colText: enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                    buttonText: {
                        if (root.pairedCard) {
                            const selectOnly = root.otherPairing.connected || !root.otherPairing.adapter.enabled;
                            return (selectOnly ? Translation.tr("Use %1") : Translation.tr("Connect via %1")).arg(root.pairedCard);
                        }
                        if (!root.busy && (root.failedAction === "connect" || root.failedAction === "disconnect"))
                            return Translation.tr("Retry");
                        return root.connected ? Translation.tr("Disconnect") : Translation.tr("Connect");
                    }
                    onClicked: {
                        if (root.pairedCard) root.usePairing(root.otherPairing);
                        else root.request(root.connected ? "disconnect" : "connect");
                    }
                }

                DialogButton {
                    visible: root.paired || !root.connected
                    enabled: !!root.device && BluetoothStatus.enabled && !root.busy
                    clip: true
                    width: Math.min(implicitWidth, parent.width)
                    colText: root.paired ? Appearance.colors.colError : Appearance.colors.colPrimary
                    buttonText: root.paired ? Translation.tr("Forget") : Translation.tr("Pair")
                    onClicked: root.request(root.paired ? "forget" : "pair")
                }
                DialogButton {
                    objectName: "autoReconnect"
                    visible: root.paired && !!root.device?.address && !!root.device?.adapter && !root.device?.blocked
                    enabled: !root.busy
                    clip: true
                    width: Math.min(implicitWidth, parent.width)
                    readonly property bool checkedRetry: BluetoothStatus.autoEnabled(root.device)
                    buttonText: (checkedRetry ? "✓  " : "") + Translation.tr("Reconnect on drop")
                    onClicked: BluetoothStatus.setAuto(root.device, !checkedRetry)
                }
                StyledText {
                    objectName: "failureAdvice"
                    width: parent.width
                    visible: text.length > 0
                    text: root.advice
                    wrapMode: Text.Wrap
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    Accessible.role: Accessible.AlertMessage
                }
            }
        }
    }
}
