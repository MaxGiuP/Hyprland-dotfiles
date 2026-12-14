pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import qs.modules.common

Singleton {
    id: root

    readonly property var adapters: Bluetooth.adapters.values
    // Keep an explicit choice when it is powered off or temporarily unplugged.
    property string selectedAdapterId: ""
    readonly property var activeAdapter: adapters.find(adapter => adapter.adapterId === selectedAdapterId)
        ?? adapters.find(adapter => adapter.devices.values.some(device => device.connected))
        ?? adapters.find(adapter => adapter.enabled)
        ?? adapters[0]
        ?? null
    readonly property var devices: activeAdapter?.devices?.values ?? []
    readonly property bool available: adapters.length > 0
    readonly property bool enabled: activeAdapter?.enabled ?? false
    readonly property BluetoothDevice firstActiveDevice: connectedDevices[0] ?? null
    readonly property int activeDeviceCount: connectedDevices.length
    readonly property bool connected: activeDeviceCount > 0

    function selectAdapter(adapterId: string): bool {
        if (!root.adapters.some(adapter => adapter.adapterId === adapterId))
            return false;
        root.selectedAdapterId = adapterId;
        return true;
    }

    function setEnabled(value: bool): void {
        const adapter = root.activeAdapter;
        if (!adapter)
            return;
        root.selectAdapter(adapter.adapterId);
        if (!value && adapter.discovering)
            adapter.discovering = false;
        adapter.enabled = value;
    }

    function toggleEnabled(): void {
        root.setEnabled(!root.enabled);
    }

    function setDiscovering(value: bool): void {
        const adapter = root.activeAdapter;
        if (!adapter || (value && !adapter.enabled) || (!value && !adapter.discovering))
            return;
        if (value)
            root.selectAdapter(adapter.adapterId);
        adapter.discovering = value;
    }

    function toggleDiscovering(): void {
        root.setDiscovering(!(root.activeAdapter?.discovering ?? false));
    }

    readonly property var autoDevices: Config.options.desktopExpansion?.bluetoothRetry ?? []
    readonly property bool settingsApp: Quickshell.env("II_SETTINGS_APP") === "1"
    signal cancelRetry(string key)
    function keyFor(device) {
        return device?.address && device?.adapter?.adapterId ? device.adapter.adapterId + "/" + device.address : "";
    }
    function autoEnabled(device) { return autoDevices.includes(keyFor(device)); }
    function setAuto(device, enable) {
        const key = keyFor(device);
        if (!key) return;
        const next = autoDevices.filter(item => item !== key);
        if (enable && device.paired && !device.blocked) next.push(key);
        Config.options.desktopExpansion = Object.assign({}, Config.options.desktopExpansion ?? {}, {bluetoothRetry: next});
    }
    function manualDisconnect(device, forget = false) {
        const key = keyFor(device);
        if (key && autoEnabled(device)) {
            cancelRetry(key);
            if (settingsApp)
                Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellPath("shell.qml"),
                    "call", "bluetooth", "suppressRetry", key]);
            if (forget) setAuto(device, false);
        }
        if (forget) device.forget();
        else device.disconnect();
    }

    // Only a stable link can arm recovery. Opening the shell, selecting an
    // adapter and turning on Bluetooth must never connect an idle device.
    Instantiator {
        model: ScriptModel {
            values: root.settingsApp || !root.enabled || !root.autoDevices.length ? []
                : root.devices.filter(device => device.paired && !device.blocked && root.autoEnabled(device))
        }
        delegate: QtObject {
            id: recovery
            required property BluetoothDevice modelData
            property bool armed: false
            property int attempts: 0
            readonly property int linkState: modelData?.state ?? -1
            readonly property var delays: [4000, 10000, 25000]
            function cancel() {
                stable.stop();
                retry.stop();
                armed = false;
            }
            function schedule() {
                if (!armed || attempts >= delays.length || linkState !== BluetoothDeviceState.Disconnected) return;
                retry.interval = delays[attempts];
                retry.restart();
            }
            onLinkStateChanged: {
                if (linkState === BluetoothDeviceState.Disconnecting) cancel();
                else if (linkState === BluetoothDeviceState.Disconnected) schedule();
            }
            property Connections suppression: Connections {
                target: root
                function onCancelRetry(key) {
                    if (root.keyFor(recovery.modelData) === key) recovery.cancel();
                }
            }
            property Timer stable: Timer {
                interval: 2500
                running: recovery.linkState === BluetoothDeviceState.Connected
                onTriggered: {
                    recovery.attempts = 0;
                    recovery.armed = true;
                }
            }
            property Timer retry: Timer {
                onTriggered: {
                    const device = recovery.modelData;
                    if (!device || !recovery.armed || !root.enabled || device.adapter !== root.activeAdapter
                            || device.blocked || !device.paired || !root.autoEnabled(device)
                            || recovery.linkState !== BluetoothDeviceState.Disconnected) return;
                    ++recovery.attempts;
                    try { device.connect(); } catch (error) { console.warn("Bluetooth retry was rejected"); }
                    // BlueZ can reject calls without changing the device state.
                    recovery.schedule();
                }
            }
        }
    }

    function sortFunction(a, b) {
        // Ones with meaningful names before MAC addresses
        const macRegex = /^([0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2}$/;
        const aIsMac = macRegex.test(a.name);
        const bIsMac = macRegex.test(b.name);
        if (aIsMac !== bIsMac)
            return aIsMac ? 1 : -1;

        // Alphabetical by name
        return a.name.localeCompare(b.name);
    }
    property list<var> connectedDevices: root.devices.filter(d => d.connected).sort(sortFunction)
    // Publish a single ordered snapshot. Combining independently updated
    // groups can insert the same device twice while its connection changes.
    readonly property list<var> friendlyDeviceList: root.devices.slice().sort((a, b) => {
        if (a.connected !== b.connected) return a.connected ? -1 : 1;
        if (!a.connected && a.paired !== b.paired) return a.paired ? -1 : 1;
        return root.sortFunction(a, b);
    })

    IpcHandler {
        target: "bluetooth"

        function suppressRetry(key: string): void { root.cancelRetry(key); }
        function activeAdapterId(): string {
            return root.activeAdapter?.adapterId ?? "";
        }

        function selectAdapter(adapterId: string): bool {
            return root.selectAdapter(adapterId);
        }
    }
}
