pragma Singleton

import QtQuick
import qs.modules.common
import qs.modules.common.functions
import Quickshell

Singleton {
    id: root

    readonly property string syncScriptPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/scripts/sync_idle_lock.sh`)

    function load() {
        if (Config.ready)
            syncTimer.restart();
    }

    function autoLockEnabled() {
        return Config.options?.lock?.autoLock ?? true;
    }

    function setAutoLockEnabled(enabled) {
        Config.options.lock.autoLock = !!enabled;
    }

    function lockTimeoutMinutes() {
        return Math.max(1, Math.min(240, parseInt(Config.options?.lock?.timeout) || 10));
    }

    function sleepWhenLockedEnabled() {
        return Config.options?.lock?.sleepWhenLocked ?? true;
    }

    function setSleepWhenLockedEnabled(enabled) {
        Config.options.lock.sleepWhenLocked = !!enabled;
    }

    function sleepAfterLockedMinutes() {
        return Math.max(1, Math.min(240, parseInt(Config.options?.lock?.sleepAfterLockedTimeout) || 15));
    }

    function setSleepAfterLockedTimeout(minutes) {
        const nextSleep = Math.max(1, Math.min(240, parseInt(minutes) || 15));
        Config.options.lock.sleepAfterLockedTimeout = nextSleep;
        Config.options.lock.suspendTimeout = Math.min(480, root.lockTimeoutMinutes() + nextSleep);
    }

    function displayOffWhenLockedEnabled() {
        return Config.options?.lock?.displayOffWhenLocked ?? true;
    }

    function setDisplayOffWhenLockedEnabled(enabled) {
        Config.options.lock.displayOffWhenLocked = !!enabled;
    }

    function displayOffLockedMinutes() {
        return Math.max(1, Math.min(60, parseInt(Config.options?.lock?.displayOffTimeout) || 1));
    }

    function setDisplayOffLockedTimeout(minutes) {
        Config.options.lock.displayOffTimeout = Math.max(1, Math.min(60, parseInt(minutes) || 1));
    }

    function suspendTimeoutMinutes() {
        return root.lockTimeoutMinutes() + root.sleepAfterLockedMinutes();
    }

    function setLockTimeout(minutes) {
        const nextLock = Math.max(1, Math.min(240, parseInt(minutes) || 1));
        Config.options.lock.timeout = nextLock;
        Config.options.lock.suspendTimeout = Math.min(480, nextLock + root.sleepAfterLockedMinutes());
    }

    function setSuspendTimeout(minutes) {
        root.setSleepAfterLockedTimeout(Math.max(1, (parseInt(minutes) || 25) - root.lockTimeoutMinutes()));
    }

    function apply() {
        if (!Config.ready)
            return;

        Quickshell.execDetached([
            "bash",
            root.syncScriptPath,
            `${root.lockTimeoutMinutes()}`,
            `${root.sleepAfterLockedMinutes()}`,
            root.autoLockEnabled() ? "1" : "0",
            root.sleepWhenLockedEnabled() ? "1" : "0",
            `${root.displayOffLockedMinutes()}`,
            root.displayOffWhenLockedEnabled() ? "1" : "0"
        ]);
    }

    Timer {
        id: syncTimer
        interval: 150
        repeat: false
        onTriggered: root.apply()
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready)
                syncTimer.restart();
        }
    }

    Connections {
        target: Config.options.lock
        function onAutoLockChanged() {
            syncTimer.restart();
        }
        function onTimeoutChanged() {
            syncTimer.restart();
        }
        function onSleepWhenLockedChanged() {
            syncTimer.restart();
        }
        function onSleepAfterLockedTimeoutChanged() {
            syncTimer.restart();
        }
        function onDisplayOffWhenLockedChanged() {
            syncTimer.restart();
        }
        function onDisplayOffTimeoutChanged() {
            syncTimer.restart();
        }
    }
}
