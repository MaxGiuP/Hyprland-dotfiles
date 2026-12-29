pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var devices: []
    property string lastError: ""
    property bool loading: true
    readonly property string statePath: `${Quickshell.env("XDG_RUNTIME_DIR")}/linmax-desktop-bridge/kdeconnect.json`

    // Use only what the phone shared in this notification. Searching recent
    // SMS for a missing body could substitute an unrelated or expired code.
    // All phone notifications from available (connected) devices
    readonly property var phoneNotifications: {
        const result = [];
        for (const device of root.devices) {
            if (!device.available) continue;
            for (const notif of (device.notifications ?? [])) {
                result.push({
                    "deviceName": device.name,
                    "deviceId": device.id,
                    "appName": notif.appName ?? "",
                    "title": notif.title ?? "",
                    "text": notif.text ?? "",
                    "ticker": notif.ticker ?? "",
                    "iconPath": notif.iconPath ?? "",
                });
            }
        }
        return result;
    }

    // showPopup=false for notifications already present on startup, true for new arrivals
    signal newPhoneNotification(notif: var, showPopup: bool)
    property var _seenNotifKeys: ({})
    property bool _kdeConnectInitialized: false

    onPhoneNotificationsChanged: {
        const currentKeys = {};
        for (const notif of phoneNotifications) {
            const key = [
                notif.deviceId,
                notif.appName,
                notif.title,
                notif.text,
                notif.ticker,
            ].join("::");
            currentKeys[key] = true;
            if (!root._seenNotifKeys[key]) {
                root.newPhoneNotification(notif, root._kdeConnectInitialized);
            }
        }
        root._seenNotifKeys = currentKeys;
        root._kdeConnectInitialized = true;
    }

    function refresh() {
        root.loading = true;
        stateFile.reload();
        loadingFallback.restart();
    }

    function runAction(args) {
        actionProc.running = false;
        root.lastError = "";
        actionProc.command = [`${Quickshell.env("HOME")}/.local/bin/phonelinkctl`, "compat", ...args];
        actionProc.running = true;
    }

    Timer {
        id: loadingFallback
        interval: 750
        repeat: false
        onTriggered: root.loading = false
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const payload = JSON.parse(stateFile.text() || "{}");
                root.devices = payload.devices ?? [];
                root.lastError = payload.error ?? "";
            } catch (e) {
                root.lastError = `${e}`;
            }
            root.loading = false;
        }
        onLoadFailed: error => {
            if (error !== FileViewError.FileNotFound)
                root.lastError = `Could not load Phone Link state: ${error}`;
            root.loading = false;
        }
    }

    Process {
        id: actionProc
        stdout: StdioCollector {
            id: actionOut
            waitForEnd: true
        }

        stderr: StdioCollector {
            id: actionErr
            waitForEnd: true
        }

        onExited: exitCode => {
            if (exitCode !== 0) {
                root.lastError = actionErr.text.trim() || actionOut.text.trim() || `phonelinkctl failed with code ${exitCode}`;
            }
            root.refresh();
        }
    }
}
