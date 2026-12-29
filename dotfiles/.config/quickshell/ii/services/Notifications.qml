pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../modules/common/functions/NotificationCode.js" as NotificationCode
import "../modules/common/functions/NotificationRouting.js" as NotificationRouting
import Quickshell.Services.Notifications
import Linmax.NotificationActivation 1.0

/**
 * Provides extra features not in Quickshell.Services.Notifications:
 *  - Persistent storage
 *  - Popup notifications, with timeout
 *  - Notification groups by app
 */
Singleton {
	id: root
    signal outcomeRecorded(string appName, string outcome)

    function emitOutcome(notif, outcome, terminal = true) {
        if (!notif)
            return;
        if (terminal && notif.outcomeLogged)
            return;
        const label = String(notif.appName || notif.desktopEntry || "unknown").trim();
        if (!label)
            return;
        if (terminal)
            notif.outcomeLogged = true;
        root.outcomeRecorded(label, outcome);
    }

    component Notif: QtObject {
        id: wrapper
        required property int notificationId // Could just be `id` but it conflicts with the default prop in QtObject
        property Notification notification
        // The freedesktop "default" action belongs to the notification card
        // itself. It must not be rendered as a separate (often blank) button.
        property list<var> actions: notification?.actions
            .filter((action) => action.identifier !== "default")
            .map((action) => ({
                "identifier": action.identifier,
                "text": action.text,
            })) ?? []
        property bool popup: false
        property bool isTransient: notification?.transient ?? false
        property bool unread: false
        readonly property string verificationCode: NotificationCode.extract(summary, body)
        readonly property string codeSender: verificationCode && !/\d/.test(summary)
            && summary.length < 80 ? NotificationCode.plain(summary) : ""
        readonly property int transferProgress: {
            const value = notification?.hints?.value;
            return typeof value === "number" && value >= 0 && value <= 100 ? Math.round(value) : -1;
        }
        // Replacements update the underlying notification in place. Re-evaluate
        // storage after the sender has updated both summary and body.
        onVerificationCodeChanged: {
            if (root.historyLoaded)
                Qt.callLater(root.persistNotifications);
            if (codeExpiry) {
                if (verificationCode.length) codeExpiry.restart();
                else codeExpiry.stop();
            }
        }
        property Timer codeExpiry: Timer {
            interval: 10 * 60 * 1000
            running: !!wrapper.verificationCode
            onTriggered: if (wrapper.verificationCode) root.discardNotification(wrapper.notificationId, true)
        }
        property string desktopEntry: notification?.desktopEntry
            ?? notification?.hints?.desktopEntry
            ?? ((notification && notification.hints) ? (notification.hints["desktop-entry"] ?? "") : "")
        property string appIcon: notification?.appIcon ?? ""
        property string appName: notification?.appName ?? ""
        property string body: notification?.body ?? ""
        property string image: notification?.image ?? ""
        property string summary: notification?.summary ?? ""
        property double time
        property string urgency: notification?.urgency.toString() ?? "normal"
        property Timer timer
        property int timeoutDurationMs: 0
        property real timeoutRemainingMs: 0
        property double timeoutStartedAt: 0
        property bool timeoutPaused: false
        property real timeoutProgress: {
            if (!popup || timeoutDurationMs <= 0)
                return 0;

            const liveRemaining = timeoutPaused
                ? timeoutRemainingMs
                : Math.max(0, timeoutRemainingMs - (root.timeoutNow - timeoutStartedAt));
            return Math.max(0, Math.min(1, liveRemaining / timeoutDurationMs));
        }
        property bool isPhoneNotif: false
        property string deviceId: ""
        property string deviceName: ""
        property bool outcomeLogged: false

        onNotificationChanged: {
            if (notification === null && root.getNotificationById(notificationId) === wrapper) {
                root.discardNotification(notificationId);
            }
        }
    }

    function notifToJSON(notif) {
        return {
            "notificationId": notif.notificationId,
            "actions": notif.actions,
            "desktopEntry": notif.desktopEntry ?? "",
            "appIcon": notif.appIcon,
            "appName": notif.appName,
            "body": notif.body,
            "image": persistedImage(notif.image),
            "summary": notif.summary,
            "time": notif.time,
            "urgency": notif.urgency,
        }
    }
    function notifToString(notif) {
        return JSON.stringify(notifToJSON(notif), null, 2);
    }

    function phoneNotifSummary(notif) {
        const title = String(notif?.title ?? "").trim();
        const ticker = String(notif?.ticker ?? "").trim();
        if (title.length > 0)
            return title;
        return ticker;
    }

    function phoneNotifBody(notif) {
        const text = String(notif?.text ?? "").trim();
        if (text.length > 0)
            return text;

        const ticker = String(notif?.ticker ?? "").trim();
        if (ticker.length === 0)
            return "";

        const summary = root.phoneNotifSummary(notif);
        if (summary.length === 0 || ticker === summary)
            return "";

        const summaryPrefixes = [
            `${summary}: `,
            `${summary} - `,
            `${summary}\n`,
        ];
        for (const prefix of summaryPrefixes) {
            if (ticker.startsWith(prefix))
                return ticker.slice(prefix.length).trim();
        }

        return ticker;
    }

    component NotifTimer: Timer {
        required property int notificationId
        interval: 12000
        running: true
        onTriggered: () => {
            root.handleTimerElapsed(notificationId);
            destroy()
        }
    }

    function persistedImage(image) {
        const value = String(image ?? "");
        return value.startsWith("image://qsimage/") ? "" : value;
    }

    function maxHistory() {
        const configured = Number(Config?.options.notifications.maxHistory ?? 40);
        return isFinite(configured) ? Math.max(0, Math.floor(configured)) : 40;
    }

    function disposeNotificationWrapper(notif) {
        if (!notif)
            return;

        if (notif.timer != null) {
            notif.timer.stop();
            notif.timer.destroy();
            notif.timer = null;
        }
        notif.destroy();
    }

    function trimListToHistory(items) {
        const max = root.maxHistory();
        if (items.length <= max)
            return items;

        const popupItems = items.filter(notif => notif?.popup);
        const nonPopupItems = items.filter(notif => !(notif?.popup));
        const retainedNonPopup = nonPopupItems.slice(Math.max(0, nonPopupItems.length - Math.max(0, max - popupItems.length)));
        const retainedSet = new Set(popupItems.concat(retainedNonPopup));
        const dropped = items.filter(notif => !retainedSet.has(notif));
        for (const notif of dropped) {
            // The trimmed wrapper no longer owns any live sender actions.
            // Wait until list assignment to avoid re-entering mutation.
            const tracked = notif.notification;
            root.disposeNotificationWrapper(notif);
            if (tracked) Qt.callLater(() => {
                if (tracked?.tracked) tracked.expire();
            });
        }
        return items.filter(notif => retainedSet.has(notif));
    }

    function persistableListFor(items) {
        const max = root.maxHistory();
        const filtered = items.filter(notif => !notif.isPhoneNotif && !notif.isTransient && !notif.verificationCode);
        return max <= 0 ? [] : filtered.slice(Math.max(0, filtered.length - max));
    }

    function persistNotifications() {
        // A persistent sender can replay notifications as soon as the server
        // owns the D-Bus name. Do not let those arrivals replace the history
        // file before its asynchronous load has completed.
        if (!root.historyLoaded)
            return;
        notifFileView.setText(stringifyList(root.list));
    }

    property bool silent: Config.options?.notifications?.doNotDisturb ?? false
    readonly property bool effectiveSilent: silent || DndController.quiet
    onSilentChanged: {
        if (Config.ready) {
            DndController.manualChanged();
            if (Config.options.notifications.doNotDisturb !== root.silent)
                Config.options.notifications.doNotDisturb = root.silent;
        }
    }
    readonly property int unread: list.filter(notif => notif.unread).length
    property double timeoutNow: Date.now()
    property var filePath: Directories.notificationsPath
    property list<Notif> list: []
    property var popupList: list.filter((notif) => notif.popup);
    // Never create a fresh interactive layer over a fullscreen client.
    // Hyprland reports true fullscreen separately from a maximised tile.
    readonly property string focusedScreen: Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? ""
    readonly property bool suppressGamePopups: {
        const active = ToplevelManager.activeToplevel;
        return (active?.appId === "steam_app_22330" && active.title === "Oblivion")
            || active?.fullscreen === true
            || HyprlandData.monitorShouldSuppressShell(root.focusedScreen);
    }
    readonly property bool popupInhibited: GlobalStates.sidebarRightOpen || GlobalStates.screenLocked
        || root.effectiveSilent || root.suppressGamePopups
        || HyprlandData.monitorShowsTvModeWorkspace(root.focusedScreen)
    // Keep a stack on its original screen when the pointer moves.
    property string popupScreen: ""
    readonly property bool popupScreenBlocked: !!popupScreen && (
        !Quickshell.screens.some(s => s.name === popupScreen)
        || HyprlandData.monitorShouldSuppressShell(popupScreen)
        || HyprlandData.monitorShowsTvModeWorkspace(popupScreen))
    onPopupInhibitedChanged: { if (popupInhibited) root.timeoutAll(); }
    onPopupScreenBlockedChanged: { if (popupScreenBlocked) root.timeoutAll(); }

    function present(notif, requested, interval) {
        notif.unread = requested && !GlobalStates.sidebarRightOpen;
        if (requested && !root.popupInhibited) {
            if (!root.popupList.length)
                root.popupScreen = root.focusedScreen;
            notif.popup = true;
            // Let bursts settle in the notification centre instead of
            // covering the entire screen. Keep at most three banners.
            for (const older of root.popupList.slice(0, -2))
                root.timeoutNotification(older.notificationId);
        }
        // Transient messages still need to expire when suppressed.
        if (notif.popup)
            root.emitOutcome(notif, "shown", false);
        if (notif.popup || notif.isTransient)
            root.configurePopupTimeout(notif, interval);
        root.list = root.trimListToHistory([...root.list, notif]);
        if (root.list.includes(notif))
            root.notify(notif);
        root.persistNotifications();
    }

    property int _phoneNotifId: 0
    property var phoneNotifList: list.filter((notif) => notif.isPhoneNotif)
    property var phoneNotifGroupsByAppName: groupsForList(root.phoneNotifList)
    property var phoneNotifAppNameList: appNameListForGroups(root.phoneNotifGroupsByAppName)
    Component {
        id: notifComponent
        Notif {}
    }
    Component {
        id: notifTimerComponent
        NotifTimer {}
    }

    Timer {
        id: timeoutProgressTicker
        interval: Math.max(200, Config?.options.notifications.progressUpdateInterval ?? 200)
        repeat: true
        running: root.popupList.some((notif) => notif.timeoutDurationMs > 0 && !notif.timeoutPaused)

        onTriggered: {
            root.timeoutNow = Date.now();
        }
    }

    function stringifyList(list) {
        return JSON.stringify(root.persistableListFor(list).map((notif) => notifToJSON(notif)), null, 2);
    }

    function effectiveTimeoutInterval(expireTimeout) {
        if (expireTimeout === 0)
            return 0;

        return expireTimeout < 0
            ? (Config?.options.notifications.timeout ?? 12000)
            : expireTimeout;
    }

    function configurePopupTimeout(notif, interval) {
        if (!notif || interval <= 0)
            return;

        notif.timeoutDurationMs = interval;
        notif.timeoutRemainingMs = interval;
        notif.timeoutStartedAt = Date.now();
        notif.timeoutPaused = false;
        root.timeoutNow = notif.timeoutStartedAt;
        notif.timer = notifTimerComponent.createObject(root, {
            "notificationId": notif.notificationId,
            "interval": interval,
        });
    }

    function currentRemainingTimeoutMs(notif) {
        if (!notif || notif.timeoutDurationMs <= 0)
            return 0;

        if (notif.timeoutPaused || !(notif.timer?.running ?? false))
            return Math.max(0, notif.timeoutRemainingMs);

        return Math.max(0, notif.timeoutRemainingMs - (Date.now() - notif.timeoutStartedAt));
    }

    function pauseTimeoutForNotif(notif) {
        if (!notif || !(notif.timer?.running ?? false))
            return;

        notif.timeoutRemainingMs = currentRemainingTimeoutMs(notif);
        notif.timeoutPaused = true;
        notif.timer.stop();
        root.timeoutNow = Date.now();
    }

    function resumeTimeoutForNotif(notif) {
        if (!notif || !notif.popup || !notif.timeoutPaused || notif.timeoutDurationMs <= 0 || notif.timer == null)
            return;

        notif.timeoutStartedAt = Date.now();
        notif.timeoutPaused = false;
        notif.timer.interval = Math.max(1, Math.round(notif.timeoutRemainingMs));
        notif.timer.start();
        root.timeoutNow = notif.timeoutStartedAt;
    }

    function handleTimerElapsed(notificationId) {
        const notifObject = root.getNotificationById(notificationId);
        if (!notifObject)
            return;

        notifObject.timeoutRemainingMs = 0;
        notifObject.timeoutPaused = true;
        notifObject.timer = null;

        if (notifObject.isTransient) {
            root.emitOutcome(notifObject, "expired", true);
            root.discardNotification(notificationId, true);
        } else {
            root.emitOutcome(notifObject, "expired", true);
            root.timeoutNotification(notificationId, false);
        }
    }
    
    function appNameListForGroups(groups) {
        return Object.keys(groups).sort((a, b) => {
            // Sort by time, descending
            return groups[b].time - groups[a].time;
        });
    }

    function groupsForList(list) {
        const groups = Object.create(null);
        list.forEach((notif) => {
            if (!groups[notif.appName]) {
                groups[notif.appName] = {
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    notifications: [],
                    time: 0
                };
            }
            groups[notif.appName].notifications.push(notif);
            // Always set to the latest time in the group
            groups[notif.appName].time = Math.max(groups[notif.appName].time, notif.time);
        });
        return groups;
    }

    property var groupsByAppName: groupsForList(root.list)
    property var popupGroupsByAppName: groupsForList(root.popupList)
    property list<string> appNameList: appNameListForGroups(root.groupsByAppName)
    property list<string> popupAppNameList: appNameListForGroups(root.popupGroupsByAppName)

    // Quickshell's notification IDs starts at 1 on each run, while saved notifications
    // can already contain higher IDs. This is for avoiding id collisions
    property int idOffset
    property bool historyLoaded: false
    signal initDone();
    signal notify(notification: var);
    signal discard(id: int);
    signal discardAll();
    signal timeout(id: var);

	NotificationServer {
        id: notifServer
        // actionIconsSupported: true
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        bodySupported: true
        imageSupported: true
        keepOnReload: true
        persistenceSupported: true

        onNotification: (notification) => {
            notification.tracked = true
            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": notification.id + root.idOffset,
                "notification": notification,
                "time": Date.now(),
            });
            root.present(newNotifObject, true, root.effectiveTimeoutInterval(notification.expireTimeout));
        }
    }

    Connections {
        target: KdeConnectService
        function onNewPhoneNotification(notif, showPopup) {
            root._phoneNotifId--;
            const id = root._phoneNotifId;
            const appName = (notif.appName ?? "").length > 0 ? notif.appName : notif.deviceName;
            const summary = root.phoneNotifSummary(notif);
            const body = root.phoneNotifBody(notif);
            const iconPath = notif.iconPath ?? "";
            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": id,
                "appName": appName,
                "summary": summary,
                "body": body,
                "appIcon": iconPath.length > 0 ? iconPath : "material:smartphone",
                "time": Date.now(),
                "isPhoneNotif": true,
                "deviceId": notif.deviceId,
                "deviceName": notif.deviceName,
            });
            root.present(newNotifObject, showPopup, Config?.options.notifications.timeout ?? 12000);
        }
    }

    // Feed only the selected code through stdin. wl-copy owns this selection
    // until replaced or timed out, so expiry never clears a later copy.
    signal codeCopyResult(int id, bool ok)
    signal codeInsertResult(int id, bool ok)
    property string defaultMailDesktopId: "io.github.MaxGiuP.QuickMail.desktop"
    readonly property int _desktopEntriesWarmup: DesktopEntries.applications.values.length
    property string stableActiveClientAddress: ""
    readonly property bool anyPopupHovered: root.popupList.some(notif => notif?.timeoutPaused && (notif?.timeoutRemainingMs ?? 0) > 0)
    readonly property string currentHyprlandActiveAddress: {
        const raw = String(HyprlandData?.lastActiveWindowAddress ?? "").trim().replace(/^0x/i, "");
        return /^[0-9a-f]+$/i.test(raw) ? ("0x" + raw.toLowerCase()) : "";
    }

    onCurrentHyprlandActiveAddressChanged: {
        if (!root.currentHyprlandActiveAddress)
            return;
        if (!root.stableActiveClientAddress) {
            root.stableActiveClientAddress = root.currentHyprlandActiveAddress;
            return;
        }
        if (!GlobalStates.sidebarRightOpen && !GlobalStates.overlayOpen && !root.anyPopupHovered)
            stableClientFocusTimer.restart();
    }

    onAnyPopupHoveredChanged: {
        if (root.anyPopupHovered)
            stableClientFocusTimer.stop();
    }

    Timer {
        id: stableClientFocusTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (root.currentHyprlandActiveAddress
                && !GlobalStates.sidebarRightOpen
                && !GlobalStates.overlayOpen
                && !root.anyPopupHovered) {
                root.stableActiveClientAddress = root.currentHyprlandActiveAddress;
            }
        }
    }

    Process {
        id: defaultMailQueryProcess
        command: ["xdg-mime", "query", "default", "x-scheme-handler/mailto"]
        running: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                const trimmed = String(line ?? "").trim();
                if (trimmed.endsWith(".desktop"))
                    root.defaultMailDesktopId = trimmed;
            }
        }
    }

    Component {
        id: copyProcess
        Process {
            id: job
            required property int sourceId
            required property string payload
            command: ["timeout", "60s", "wl-copy", "--foreground", "--sensitive", "--type", "text/plain"]
            stdinEnabled: true
            onStarted: {
                job.write(job.payload);
                job.payload = "";
                job.stdinEnabled = false;
                confirmCopy.start();
            }
            property Timer confirmCopy: Timer {
                interval: 150
                onTriggered: root.codeCopyResult(job.sourceId, true)
            }
            onExited: (code, status) => {
                if (confirmCopy.running || job.payload.length)
                    root.codeCopyResult(job.sourceId, code === 0);
                job.destroy();
            }
        }
    }

    Component {
        id: otpInsertProcess
        Process {
            id: typeJob
            required property int sourceId
            required property string payload
            required property int delayMs
            // Read the OTP from stdin ("-") so the secret never appears in argv / /proc.
            command: ["wtype", "-s", String(typeJob.delayMs), "-d", "12", "-"]
            stdinEnabled: true
            onStarted: {
                typeJob.write(typeJob.payload);
                typeJob.payload = "";
                typeJob.stdinEnabled = false;
            }
            onExited: (code, status) => {
                root.codeInsertResult(typeJob.sourceId, code === 0);
                typeJob.destroy();
            }
        }
    }

    function copyCode(id) {
        const notif = root.getNotificationById(id);
        const code = notif?.verificationCode;
        if (!code || GlobalStates.screenLocked)
            return;
        root.emitOutcome(notif, "activated", true);
        const job = copyProcess.createObject(root, {sourceId: id, payload: code});
        job.running = true;
    }

    function insertCodeWithText(code, sourceId = 0, popupNotif = null) {
        const cleanCode = String(code ?? "").trim();
        if (!cleanCode || GlobalStates.screenLocked)
            return false;

        const hadPanelSurface = !root.isStandaloneSettingsApp
            && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen
                || (GlobalStates.sidebarLeftOpen && GlobalStates.sidebarLeftTabRequest === "kde-connect"));
        if (!root.isStandaloneSettingsApp) {
            root.dismissNotificationSurfaces(false);
            if (GlobalStates.sidebarLeftOpen && GlobalStates.sidebarLeftTabRequest === "kde-connect")
                GlobalStates.closeSidebarLeft();
        }
        if (popupNotif?.popup)
            root.timeoutNotification(popupNotif.notificationId);

        const copyJob = copyProcess.createObject(root, {sourceId: sourceId, payload: cleanCode});
        copyJob.running = true;

        if (root.isStandaloneSettingsApp)
            return true;

        // Under input:follow_mouse=1, moving across a right-hand tiled window to
        // click a top-right OTP popup shifts active focus away from the login
        // window. Restore focus to the user's stable working window on the
        // current workspace before typing.
        let refocusedTarget = false;
        const targetAddr = root.stableActiveClientAddress;
        if (targetAddr && targetAddr !== root.currentHyprlandActiveAddress) {
            const winList = HyprlandData?.windowList ?? [];
            const targetWin = winList.find(w => String(w?.address ?? "").toLowerCase() === targetAddr);
            const currentWin = winList.find(w => String(w?.address ?? "").toLowerCase() === root.currentHyprlandActiveAddress);
            const sameWorkspace = targetWin && (!currentWin || targetWin.workspace?.id === currentWin.workspace?.id);
            if (targetWin && (hadPanelSurface || sameWorkspace)) {
                refocusedTarget = root.focusWindowAddress(targetWin.address, hadPanelSurface);
            }
        }

        const delayMs = (hadPanelSurface || refocusedTarget) ? 195 : 55;
        const typer = otpInsertProcess.createObject(root, {
            sourceId: sourceId,
            payload: cleanCode,
            delayMs: delayMs
        });
        typer.running = true;
        return true;
    }

    function insertCode(id) {
        const notif = root.getNotificationById(id);
        const code = notif?.verificationCode ?? "";
        if (!code)
            return false;
        root.emitOutcome(notif, "activated", true);
        return root.insertCodeWithText(code, id, notif);
    }

    function markAllRead() {
        root.list.forEach(notif => { notif.unread = false; });
    }

    function discardNotification(id, expired = false) {
        console.log("[Notifications] Discarding notification with ID: " + id);
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        const tracked = root.trackedNotificationById(id);
        if (index !== -1) {
            const removedNotif = root.list[index];
            if (!expired)
                root.emitOutcome(removedNotif, "dismissed", true);
            root.list.splice(index, 1);
            root.disposeNotificationWrapper(removedNotif);
            root.persistNotifications();
            triggerListChange()
        }
        if (tracked) {
            if (expired) tracked.expire();
            else tracked.dismiss();
        }
        root.discard(id); // Emit signal
    }

    function discardAllNotifications() {
        root.list.forEach(notif => {
            root.emitOutcome(notif, "dismissed", true);
            root.disposeNotificationWrapper(notif);
        });
        root.list = []
        triggerListChange()
        root.persistNotifications();
        notifServer.trackedNotifications.values.slice().forEach((notif) => {
            notif.dismiss()
        })
        root.discardAll();
    }

    function cancelTimeout(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            pauseTimeoutForNotif(root.list[index]);
    }

    function resumeTimeout(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            resumeTimeoutForNotif(root.list[index]);
    }

    function timeoutNotification(id, destroyTimer = true) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null) {
            if (destroyTimer && root.list[index].timer != null) {
                root.list[index].timer.stop();
                root.list[index].timer.destroy();
                root.list[index].timer = null;
            }
            root.list[index].timeoutRemainingMs = 0;
            root.list[index].timeoutPaused = true;
            root.list[index].popup = false;
            if (root.list[index].isTransient) {
                root.discardNotification(id, true);
            } else if (root.list.length > root.maxHistory()) {
                root.list = root.trimListToHistory(root.list);
                root.persistNotifications();
            }
            root.timeoutNow = Date.now();
        }
        root.timeout(id);
    }

    function timeoutAll() {
        // Take a snapshot. Removing a popup updates the live filtered list.
        for (const notif of root.popupList.slice())
            root.timeoutNotification(notif.notificationId);
    }

    function trackedNotificationById(id) {
        // The wrapper is the authoritative association. Reconstructing the ID
        // with the current persistence offset can race the asynchronous history
        // load or a shell generation change.
        const wrapper = root.getNotificationById(id);
        const notification = wrapper?.notification ?? null;
        return (notification?.tracked ?? false) ? notification : null;
    }

    function liveActionForNotification(id, identifier) {
        const notification = root.trackedNotificationById(id);
        if (!notification)
            return null;

        return notification.actions.find((action) => action.identifier === identifier) ?? null;
    }

    function defersPopupDismissalOnActivate(id, skipCodeInsert = false) {
        const notif = root.getNotificationById(id);
        if (!notif)
            return false;
        if (!skipCodeInsert && !!notif.verificationCode)
            return false;
        if (NotificationRouting.isKdeConnectNotification(notif))
            return false;
        return root.liveActionForNotification(id, "default") !== null;
    }

    readonly property bool isStandaloneSettingsApp: Quickshell.env("II_SETTINGS_APP") === "1"
    property var pendingSurfaceDismissals: ({})

    Component {
        id: actionFallbackTimerComponent
        Timer {
            id: fbTimer
            property string grantToken: ""
            property var notifSnapshot: null
            property var entrySnapshot: null
            property string initialAddress: ""
            interval: 140
            repeat: false
            running: true
            onTriggered: {
                root.applyActionWindowFallback(grantToken, notifSnapshot, entrySnapshot, initialAddress);
                fbTimer.destroy();
            }
        }
    }

    Component {
        id: postPanelUnmapFocusTimerComponent
        Timer {
            id: unmapFocusTimer
            property string targetAddress: ""
            interval: 185
            repeat: false
            running: true
            onTriggered: {
                if (targetAddress.length > 0
                    && !WindowActions.dryRun
                    && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
                    && NotificationActivator?.focusHyprlandWindow) {
                    NotificationActivator.focusHyprlandWindow(targetAddress);
                }
                unmapFocusTimer.destroy();
            }
        }
    }

    Component {
        id: surfaceDismissSafetyTimerComponent
        Timer {
            id: safetyTimer
            property int rawNotificationId: 0
            property bool keepOverlay: false
            interval: 60
            repeat: false
            running: true
            onTriggered: {
                root.consumePendingSurfaceDismissal(rawNotificationId, keepOverlay);
                safetyTimer.destroy();
            }
        }
    }

    Connections {
        target: NotificationActivator
        function onActionDispatched(rawNotificationId) {
            root.consumePendingSurfaceDismissal(rawNotificationId, false);
        }
    }

    function dismissNotificationSurfaces(keepOverlay = false) {
        GlobalStates.closeSidebarRight();
        if (!keepOverlay && GlobalStates.overlayOpen)
            GlobalStates.closeOverlay();
    }

    function scheduleSurfaceDismissalOnDispatch(rawNotificationId, keepOverlay = false, popupIds = []) {
        const next = Object.assign({}, root.pendingSurfaceDismissals);
        next[rawNotificationId] = {
            keepOverlay: keepOverlay,
            popupIds: Array.isArray(popupIds) ? popupIds.slice() : []
        };
        root.pendingSurfaceDismissals = next;
        surfaceDismissSafetyTimerComponent.createObject(root, {
            "rawNotificationId": rawNotificationId,
            "keepOverlay": keepOverlay,
        });
    }

    function consumePendingSurfaceDismissal(rawNotificationId, fallbackKeepOverlay = false) {
        const pending = root.pendingSurfaceDismissals?.[rawNotificationId];
        if (!pending)
            return;
        const next = Object.assign({}, root.pendingSurfaceDismissals);
        delete next[rawNotificationId];
        root.pendingSurfaceDismissals = next;
        root.dismissNotificationSurfaces(pending.keepOverlay ?? fallbackKeepOverlay);
        const popupIds = pending.popupIds ?? [];
        for (let i = 0; i < popupIds.length; i++) {
            root.timeoutNotification(popupIds[i]);
        }
    }

    function snapshotNotification(notif) {
        if (!notif) return null;
        return {
            "notificationId": notif.notificationId,
            "desktopEntry": String(notif.desktopEntry ?? ""),
            "appIcon": String(notif.appIcon ?? ""),
            "appName": String(notif.appName ?? ""),
            "summary": String(notif.summary ?? ""),
            "body": String(notif.body ?? ""),
            "isPhoneNotif": Boolean(notif.isPhoneNotif),
            "deviceId": String(notif.deviceId ?? ""),
            "deviceName": String(notif.deviceName ?? "")
        };
    }

    function appIdHintForNotif(notif, entry = null) {
        const resolved = entry ?? root.resolveDesktopEntryForNotif(notif);
        const candidates = [
            resolved?.startupClass,
            resolved?.id,
            notif?.desktopEntry,
            notif?.appName
        ];
        for (let i = 0; i < candidates.length; i++) {
            const raw = String(candidates[i] ?? "").trim().replace(/\.desktop$/i, "");
            if (raw.length > 0 && raw.toLowerCase() !== "notify-send" && raw.toLowerCase() !== "shell")
                return raw;
        }
        return "";
    }

    function isDismissOnlyAction(notifIdentifier, actionText) {
        const combined = (String(notifIdentifier ?? "") + " " + String(actionText ?? "")).trim().toLowerCase();
        return /\b(dismiss|close|delete|remove|elimina|löschen|ignora|ignore|cancel|abbrechen|annulla|mute|snooze|mark[_ -]?read)\b/.test(combined);
    }

    function applyActionWindowFallback(grantToken, notifSnapshot, entrySnapshot, initialAddress) {
        if (!notifSnapshot)
            return;
        const freshMatch = NotificationRouting.findMatchingWindow(
            notifSnapshot,
            entrySnapshot,
            HyprlandData.windowList ?? []
        );
        const targetAddress = String(freshMatch?.address ?? initialAddress ?? "").trim();
        if (!targetAddress)
            return;

        if (!WindowActions.dryRun
            && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            && NotificationActivator.focusHyprlandWindowFallback(grantToken, targetAddress)) {
            return;
        }
        if (!grantToken)
            WindowActions.focus(targetAddress);
    }

    function scheduleActionWindowFallback(grantToken, notif, hadPanelSurface = false) {
        if (!notif || NotificationRouting.isKdeConnectNotification(notif))
            return;
        const notifSnapshot = root.snapshotNotification(notif);
        const entrySnapshot = root.resolveDesktopEntryForNotif(notif);
        const initialWin = NotificationRouting.findMatchingWindow(
            notifSnapshot,
            entrySnapshot,
            HyprlandData.windowList ?? []
        );
        if (HyprlandData?.updateWindowList)
            Qt.callLater(HyprlandData.updateWindowList);
        actionFallbackTimerComponent.createObject(root, {
            "grantToken": String(grantToken ?? ""),
            "notifSnapshot": notifSnapshot,
            "entrySnapshot": entrySnapshot,
            "initialAddress": String(initialWin?.address ?? ""),
            "interval": hadPanelSurface ? 195 : 140
        });
    }

    function notifyActivationIntent(seconds = 3) {
        if (!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            return "";
        const duration = Math.max(1, Math.min(10, Math.ceil(Number(seconds) || 3)));
        if (NotificationActivator?.grantHyprlandActivation) {
            const token = NotificationActivator.grantHyprlandActivation(duration);
            if (token && token.length > 0)
                return token;
        }
        Quickshell.execDetached([
            "hyprctl",
            "eval",
            `if _G.notification_activation_grant then _G.notification_activation_grant(${duration}) end`
        ]);
        return "";
    }

    function attemptInvokeAction(id, notifIdentifier, activationSource = null) {
        const notif = root.getNotificationById(id);
        const notification = root.trackedNotificationById(id);
        const action = notification?.actions.find((candidate) => candidate.identifier === notifIdentifier) ?? null;
        if (!action) {
            console.log("[Notifications] Action " + notifIdentifier + " is no longer available for notification " + id);
            return false;
        }

        console.log("[Notifications] Invoking action " + notifIdentifier + " for notification " + id);
        const dismissOnly = root.isDismissOnlyAction(notifIdentifier, action.text);
        const hadPanelSurface = !root.isStandaloneSettingsApp
            && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen);
        const grantToken = dismissOnly ? "" : root.notifyActivationIntent(3);
        const entry = root.resolveDesktopEntryForNotif(notif);
        const appIdHint = root.appIdHintForNotif(notif, entry);
        if (!dismissOnly) {
            root.scheduleSurfaceDismissalOnDispatch(notification.id, false, notif?.popup ? [id] : []);
        }
        if (!NotificationActivator.invokeAction(notification.id, action, activationSource, appIdHint)) {
            if (!dismissOnly)
                root.consumePendingSurfaceDismissal(notification.id, false);
            return false;
        }
        if (!dismissOnly) {
            root.emitOutcome(notif, "activated", true);
            root.scheduleActionWindowFallback(grantToken, notif, hadPanelSurface);
        }
        return true;
    }

    function getNotificationById(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        return index !== -1 ? root.list[index] : null;
    }

    function resolveDesktopEntryForNotif(notif) {
        if (!notif) return null;
        if (NotificationRouting.isKdeConnectNotification(notif))
            return null;

        const candidates = [];
        const desktopEntry = (notif.desktopEntry || "").trim();
        const appName = (notif.appName || "").trim();
        const appIcon = (notif.appIcon || "").trim();

        if (desktopEntry.length > 0) {
            candidates.push(desktopEntry);
            candidates.push(desktopEntry.replace(/\.desktop$/i, ""));
        }
        if (appName.length > 0 && appName.toLowerCase() !== "notify-send" && appName.toLowerCase() !== "shell") {
            candidates.push(appName);
        }
        if (appIcon.length > 0 && !appIcon.startsWith("/") && !appIcon.startsWith("image://") && !appIcon.startsWith("material:")) {
            candidates.push(appIcon);
        }

        for (let i = 0; i < candidates.length; i++) {
            const id = candidates[i];
            if (!id || id.length === 0) continue;

            const resolved = TaskbarApps?.resolveDesktopEntry
                ? TaskbarApps.resolveDesktopEntry(id)
                : (DesktopEntries.byId(id) ?? DesktopEntries.heuristicLookup(id));
            if (resolved) {
                const execCmd = String(resolved.command ?? resolved.execString ?? "").toLowerCase();
                if (resolved.noDisplay === true || execCmd.includes("kdeconnectd"))
                    continue;
                return resolved;
            }
        }

        return null;
    }

    function matchingWindowForNotif(notif) {
        if (!notif) return null;
        const entry = root.resolveDesktopEntryForNotif(notif);
        return NotificationRouting.findMatchingWindow(notif, entry, HyprlandData.windowList ?? []);
    }

    function focusWindowAddress(address, reassertAfterPanelUnmap = false) {
        const cleanAddress = String(address ?? "").trim();
        if (!cleanAddress)
            return false;
        let focused = false;
        if (!WindowActions.dryRun
            && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            && NotificationActivator?.focusHyprlandWindow
            && NotificationActivator.focusHyprlandWindow(cleanAddress)) {
            WindowActions.lastCommand = ["hyprctl", "dispatch", `hl.dsp.focus({ window = "address:${cleanAddress}" })`];
            WindowActions.dispatched(WindowActions.lastCommand);
            focused = true;
        } else {
            focused = WindowActions.focus(cleanAddress);
        }
        if (focused && reassertAfterPanelUnmap) {
            postPanelUnmapFocusTimerComponent.createObject(root, {
                "targetAddress": cleanAddress
            });
        }
        return focused;
    }

    function focusNotificationWindow(id, reassertAfterPanelUnmap = false) {
        const notif = root.getNotificationById(id);
        const win = root.matchingWindowForNotif(notif);
        if (!win?.address)
            return false;

        console.log("[Notifications] Focusing existing window " + win.address + " (" + (win.class ?? "") + ") for notification " + id);
        return root.focusWindowAddress(win.address, reassertAfterPanelUnmap);
    }

    function resolveDesktopEntryCandidates(candidates) {
        if (!Array.isArray(candidates))
            return null;
        for (let i = 0; i < candidates.length; i++) {
            const rawId = String(candidates[i] ?? "").trim();
            if (!rawId) continue;
            const cleanId = rawId.replace(/\.desktop$/i, "");
            const resolved = TaskbarApps?.resolveDesktopEntry
                ? (TaskbarApps.resolveDesktopEntry(cleanId) ?? TaskbarApps.resolveDesktopEntry(rawId))
                : (DesktopEntries.byId(cleanId) ?? DesktopEntries.byId(rawId) ?? DesktopEntries.heuristicLookup(cleanId));
            if (resolved) {
                const execCmd = String(resolved.command ?? resolved.execString ?? "").toLowerCase();
                if (resolved.noDisplay === true || execCmd.includes("kdeconnectd"))
                    continue;
                return resolved;
            }
        }
        return null;
    }

    function openEmailDestination(destination) {
        const hadPanelSurface = !root.isStandaloneSettingsApp
            && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen);
        const existingWin = NotificationRouting.findMatchingEmailWindow(
            destination,
            root.defaultMailDesktopId,
            HyprlandData.windowList ?? []
        );
        if (existingWin?.address) {
            root.dismissNotificationSurfaces(false);
            return root.focusWindowAddress(existingWin.address, hadPanelSurface);
        }

        const mailCandidates = [root.defaultMailDesktopId].concat(NotificationRouting.MAIL_CLIENT_DESKTOP_IDS || []);
        const mailEntry = root.resolveDesktopEntryCandidates(mailCandidates);
        if (mailEntry) {
            root.dismissNotificationSurfaces(false);
            root.notifyActivationIntent(4);
            return AppLaunch.launchDesktopEntry(mailEntry);
        }

        if (root.defaultMailDesktopId.toLowerCase().includes("quickmail") && UnifiedAgenda?.openMail) {
            root.dismissNotificationSurfaces(false);
            root.notifyActivationIntent(4);
            UnifiedAgenda.openMail();
            return true;
        }

        const fallbackWebmail = NotificationRouting.webmailUrlForProvider(destination?.provider ?? "");
        if (fallbackWebmail.length > 0) {
            return root.openContentDestination({ kind: "url", target: fallbackWebmail });
        }
        return false;
    }

    function openBridgedAppDestination(destination, rawNotif = null) {
        const hadPanelSurface = !root.isStandaloneSettingsApp
            && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen);
        const virtualNotif = {
            "appName": String(destination?.appName ?? ""),
            "desktopEntry": String((destination?.desktopCandidates?.[0] ?? "")),
            "appIcon": "",
            "summary": String(destination?.summary ?? ""),
            "body": String(destination?.body ?? ""),
            "isPhoneNotif": false
        };
        const entry = root.resolveDesktopEntryCandidates(destination?.desktopCandidates ?? [])
            ?? root.resolveDesktopEntryForNotif(virtualNotif);

        const nativeWin = NotificationRouting.findMatchingWindow(
            virtualNotif,
            entry,
            HyprlandData.windowList ?? []
        );
        if (nativeWin?.address) {
            root.dismissNotificationSurfaces(false);
            return root.focusWindowAddress(nativeWin.address, hadPanelSurface);
        }

        const browserWin = NotificationRouting.findMatchingBrowserWindowForApp(
            destination?.appName ?? "",
            virtualNotif,
            HyprlandData.windowList ?? []
        );
        if (browserWin?.address) {
            root.dismissNotificationSurfaces(false);
            return root.focusWindowAddress(browserWin.address, hadPanelSurface);
        }

        if (entry) {
            root.dismissNotificationSurfaces(false);
            root.notifyActivationIntent(4);
            return AppLaunch.launchDesktopEntry(entry);
        }

        const contentDest = rawNotif ? NotificationRouting.resolveContentDestination(rawNotif) : null;
        if (contentDest?.kind === "url") {
            return root.openContentDestination(contentDest);
        }

        const webUrl = NotificationRouting.bridgedWebUrlFor(
            destination?.appName ?? "",
            destination?.summary ?? "",
            destination?.body ?? ""
        );
        if (webUrl.length > 0) {
            return root.openContentDestination({ kind: "url", target: webUrl });
        }

        if (destination?.fallback)
            return root.openSpecialDestination(destination.fallback, rawNotif);
        return false;
    }

    function activatePhoneNotificationPayload(payload, activationSource = null) {
        if (!payload || GlobalStates.screenLocked)
            return false;

        const appName = String(payload.appName ?? "").trim();
        const summary = root.phoneNotifSummary(payload);
        const body = root.phoneNotifBody(payload);

        const existing = root.phoneNotifList.find(n =>
            String(n.appName ?? "") === appName
            && String(n.summary ?? "") === summary
            && String(n.body ?? "") === body
        );

        const otpCode = existing?.verificationCode || NotificationCode.extract(summary, body);
        if (otpCode) {
            return root.insertCodeWithText(otpCode, existing?.notificationId ?? 0, existing ?? null);
        }

        const synthNotif = existing ?? {
            "isPhoneNotif": true,
            "deviceId": String(payload.deviceId ?? ""),
            "deviceName": String(payload.deviceName ?? ""),
            "appName": appName,
            "summary": summary,
            "body": body,
            "desktopEntry": "",
            "appIcon": ""
        };

        const destination = NotificationRouting.resolveSpecialDestination(synthNotif);
        if (!destination)
            return false;

        // When already viewing the KDE Connect panel, clicking an SMS / phone-only
        // card should toggle its inline expansion rather than re-opening the same panel.
        if (destination.kind === "kde_connect" && GlobalStates.sidebarLeftOpen) {
            return false;
        }
        if (destination.kind === "bridged_app") {
            const virtualNotif = {
                "appName": String(destination.appName ?? ""),
                "desktopEntry": String(destination.desktopCandidates?.[0] ?? ""),
                "appIcon": "",
                "summary": String(destination.summary ?? ""),
                "body": String(destination.body ?? ""),
                "isPhoneNotif": false
            };
            const entry = root.resolveDesktopEntryCandidates(destination.desktopCandidates ?? [])
                ?? root.resolveDesktopEntryForNotif(virtualNotif);
            const hasDesktopTarget = entry !== null
                || NotificationRouting.findMatchingWindow(virtualNotif, entry, HyprlandData.windowList ?? []) !== null
                || NotificationRouting.findMatchingBrowserWindowForApp(destination.appName ?? "", virtualNotif, HyprlandData.windowList ?? []) !== null
                || NotificationRouting.resolveContentDestination(synthNotif)?.kind === "url"
                || NotificationRouting.bridgedWebUrlFor(destination.appName ?? "", destination.summary ?? "", destination.body ?? "").length > 0;
            if (!hasDesktopTarget && GlobalStates.sidebarLeftOpen)
                return false;
        }

        if (GlobalStates.sidebarLeftOpen)
            GlobalStates.closeSidebarLeft();
        return root.openSpecialDestination(destination, synthNotif);
    }

    function recordingsFolderPath() {
        const customPath = String(Config.options?.screenRecord?.savePath ?? "").trim();
        if (customPath.length > 0)
            return FileUtils.trimFileProtocol(customPath);
        return FileUtils.trimFileProtocol(Directories.videos);
    }

    function expandHomePath(rawPath) {
        const homeDir = FileUtils.trimFileProtocol(Directories.home).replace(/\/+$/, "");
        const trimmed = String(rawPath ?? "").trim();
        if (trimmed === "~")
            return homeDir;
        if (trimmed.startsWith("~/"))
            return homeDir + "/" + trimmed.slice(2);
        return trimmed;
    }

    function forwardShellIpc(target, method, args = []) {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", target, method, ...args]);
        return true;
    }

    function openSpecialDestination(destination, rawNotif = null) {
        if (!destination?.kind)
            return false;

        switch (destination.kind) {
        case "email":
            return root.openEmailDestination(destination);
        case "quickmail_calendar":
            root.dismissNotificationSurfaces(false);
            root.notifyActivationIntent(4);
            if (UnifiedAgenda?.openCalendarApp) {
                UnifiedAgenda.openCalendarApp();
                return true;
            }
            GlobalStates.openCalendar();
            return true;
        case "bridged_app":
            return root.openBridgedAppDestination(destination, rawNotif);
        case "kde_connect":
            root.dismissNotificationSurfaces(false);
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarLeft", "kdeConnect");
            GlobalStates.openKdeConnect("", destination);
            return true;
        case "timer":
            if (!root.isStandaloneSettingsApp && GlobalStates.overlayOpen)
                GlobalStates.closeOverlay();
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarRight", "timer");
            GlobalStates.openTimer();
            return true;
        case "calendar":
            if (!root.isStandaloneSettingsApp && GlobalStates.overlayOpen)
                GlobalStates.closeOverlay();
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarRight", "calendar");
            GlobalStates.openCalendar();
            return true;
        case "todo":
            if (!root.isStandaloneSettingsApp && GlobalStates.overlayOpen)
                GlobalStates.closeOverlay();
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarRight", "todo");
            GlobalStates.openTodo();
            return true;
        case "sidebar_today":
            root.dismissNotificationSurfaces(false);
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarLeft", "openTab", ["today"]);
            GlobalStates.openSidebarLeftTab("today");
            return true;
        case "sidebar_left_tab": {
            const tab = destination.tab || "today";
            root.dismissNotificationSurfaces(false);
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("sidebarLeft", "openTab", [tab]);
            GlobalStates.openSidebarLeftTab(tab);
            return true;
        }
        case "settings":
            GlobalStates.closeSidebarRight();
            GlobalStates.openSettingsPage(
                destination.pageId || "home",
                destination.subTab ?? -1,
                destination.sectionId ?? ""
            );
            return true;
        case "wallpaper_selector":
            root.dismissNotificationSurfaces(false);
            if (root.isStandaloneSettingsApp)
                return root.forwardShellIpc("wallpaperSelector", "open");
            GlobalStates.wallpaperSelectorOpen = true;
            return true;
        case "recordings_dir": {
            const dir = root.recordingsFolderPath();
            if (!dir) return false;
            root.dismissNotificationSurfaces(false);
            Qt.openUrlExternally("file://" + dir);
            return true;
        }
        case "path":
            return root.openContentDestination(destination);
        default:
            return false;
        }
    }

    function openContentDestination(destination) {
        if (!destination?.kind || !destination?.target)
            return false;

        root.notifyActivationIntent(3);
        root.dismissNotificationSurfaces(false);
        if (destination.kind === "url") {
            Qt.openUrlExternally(destination.target);
            return true;
        }
        if (destination.kind === "path") {
            const expanded = root.expandHomePath(destination.target);
            Quickshell.execDetached(["xdg-open", expanded]);
            return true;
        }
        return false;
    }

    function canOpenNotificationSourceApp(id) {
        const notif = getNotificationById(id);
        return root.matchingWindowForNotif(notif) !== null
            || resolveDesktopEntryForNotif(notif) !== null;
    }

    function openNotificationSourceApp(id, reassertAfterPanelUnmap = false) {
        if (root.focusNotificationWindow(id, reassertAfterPanelUnmap))
            return true;

        const notif = getNotificationById(id);
        const entry = resolveDesktopEntryForNotif(notif);
        if (!entry) return false;
        root.notifyActivationIntent(4);
        return AppLaunch.launchDesktopEntry(entry);
    }

    function canActivateNotification(id, skipCodeInsert = false) {
        const notif = root.getNotificationById(id);
        if (!notif)
            return false;
        if (!skipCodeInsert && !!notif.verificationCode)
            return true;
        return root.liveActionForNotification(id, "default") !== null
            || NotificationRouting.resolveSpecialDestination(notif) !== null
            || root.canOpenNotificationSourceApp(id)
            || NotificationRouting.resolveContentDestination(notif) !== null;
    }

    function activateNotification(id, activationSource = null, skipCodeInsert = false, popupGroupIds = null) {
        if (GlobalStates.screenLocked)
            return false;

        const notif = root.getNotificationById(id);
        if (!notif)
            return false;

        // 1. Verification codes / OTPs autoinsert directly into the currently
        //    focused input field (and copy to sensitive 60s clipboard) without
        //    stealing focus away from the login form. The expanded "Open App"
        //    button passes skipCodeInsert=true as an explicit escape hatch.
        if (!skipCodeInsert && notif.verificationCode) {
            console.log("[Notifications] Autoinserting verification code for notification " + id);
            return root.insertCode(id);
        }

        // 2. KDE Connect & phone notifications route intelligently to the
        //    corresponding desktop portion (email app, matching open app or
        //    browser tab, installed desktop app, weather/calendar/timer, or
        //    the KDE Connect panel for SMS and phone-only alerts) instead of
        //    triggering kdeconnectd's phone-only default intent.
        if (NotificationRouting.isKdeConnectNotification(notif)) {
            const kdeDestination = NotificationRouting.resolveSpecialDestination(notif);
            if (kdeDestination && root.openSpecialDestination(kdeDestination, notif)) {
                root.emitOutcome(notif, "activated", true);
                return true;
            }
        }

        // 3. Live sender default action: restores the exact conversation,
        //    document, browser tab, or terminal split via xdg-activation-v1,
        //    with a deterministic Hyprland window-focus fallback for apps
        //    (e.g. Electron/GTK/XWayland) that handle ActionInvoked internally
        //    without emitting a compositor activation token.
        const notification = root.trackedNotificationById(id);
        const defaultAction = notification?.actions.find((action) => action.identifier === "default") ?? null;
        if (defaultAction) {
            console.log("[Notifications] Invoking default action for notification " + id);
            const hadPanelSurface = !root.isStandaloneSettingsApp
                && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen);
            const grantToken = root.notifyActivationIntent(3);
            const entry = root.resolveDesktopEntryForNotif(notif);
            const appIdHint = root.appIdHintForNotif(notif, entry);
            const popupsToDismiss = Array.isArray(popupGroupIds) && popupGroupIds.length > 0
                ? popupGroupIds
                : (notif.popup ? [id] : []);
            // Keep the click surface (Popup or SidebarRight) mapped until the
            // compositor issues the xdg_activation_token_v1, then release it.
            root.scheduleSurfaceDismissalOnDispatch(notification.id, false, popupsToDismiss);
            if (!NotificationActivator.invokeAction(notification.id, defaultAction, activationSource, appIdHint)) {
                root.consumePendingSurfaceDismissal(notification.id, false);
                return false;
            }
            root.emitOutcome(notif, "activated", true);
            root.scheduleActionWindowFallback(grantToken, notif, hadPanelSurface);
            return true;
        }

        // 4. Shell, email, and system feature notifications: jump directly to
        //    the relevant email client, settings page + sub-tab, sidebar panel,
        //    timer, or folder.
        const specialDestination = NotificationRouting.resolveSpecialDestination(notif);
        if (specialDestination && root.openSpecialDestination(specialDestination, notif)) {
            root.emitOutcome(notif, "activated", true);
            return true;
        }

        // 5. Open or persisted desktop app notifications: focus an existing
        //    Hyprland window first (preferring a matching window title), or
        //    launch the desktop entry if the app is closed.
        if (root.canOpenNotificationSourceApp(id)) {
            const hadPanelSurface = !root.isStandaloneSettingsApp
                && (GlobalStates.sidebarRightOpen || GlobalStates.overlayOpen);
            root.dismissNotificationSurfaces(false);
            const opened = root.openNotificationSourceApp(id, hadPanelSurface);
            if (opened)
                root.emitOutcome(notif, "activated", true);
            return opened;
        }

        // 6. Fallback to embedded URLs or local file paths in the notification.
        const contentDestination = NotificationRouting.resolveContentDestination(notif);
        if (contentDestination && root.openContentDestination(contentDestination)) {
            root.emitOutcome(notif, "activated", true);
            return true;
        }

        return false;
    }

    function triggerListChange() {
        root.list = root.list.slice(0)
    }

    function refresh() {
        notifFileView.reload()
    }

    function finishHistoryLoad() {
        root.historyLoaded = true;
        root.persistNotifications();
        root.initDone();
    }

    Component.onCompleted: {
        refresh()
    }

    FileView {
        id: historyBackupView
        onSaved: root.finishHistoryLoad()
        onSaveFailed: (error) => {
            console.warn("[Notifications] Could not back up damaged history: " + error);
        }
    }

    FileView {
        id: notifFileView
        path: Qt.resolvedUrl(filePath)
        onLoaded: {
            const fileContents = notifFileView.text()
            let storedNotifications = [];
            let historyDamaged = false;
            try {
                const stored = JSON.parse(fileContents || "[]");
                if (!Array.isArray(stored))
                    throw new Error("Expected a notification array");
                storedNotifications = stored.filter(notif => Number.isInteger(notif?.notificationId)
                    && notif.notificationId > 0 && notif.notificationId < 2147483647);
                historyDamaged = storedNotifications.length !== stored.length;
            } catch (error) {
                historyDamaged = true;
                console.warn("[Notifications] Could not read notification history: " + error.message);
            }
            // Notifications can arrive while FileView is loading. Keep those
            // live wrappers and move their public IDs above the saved range.
            const arrivedNotifications = root.list.slice()
            let maxId = 0
            const loadedNotifications = storedNotifications.filter(notif =>
                !NotificationCode.extract(notif.summary, notif.body)).map((notif) => {
                maxId = Math.max(maxId, notif.notificationId)
                return notifComponent.createObject(root, {
                    "notificationId": notif.notificationId,
                    "actions": [], // Notification actions are meaningless if they're not tracked by the server or the sender is dead
                    "desktopEntry": notif.desktopEntry ?? "",
                    "appIcon": notif.appIcon ?? "",
                    "appName": notif.appName ?? "",
                    "body": notif.body ?? "",
                    "image": root.persistedImage(notif.image),
                    "summary": notif.summary ?? "",
                    "time": Number.isFinite(notif.time) ? notif.time : 0,
                    "urgency": notif.urgency ?? "normal",
                });
            });

            root.idOffset = maxId
            arrivedNotifications.forEach((notif) => {
                if (notif?.notification == null)
                    return;

                notif.notificationId = notif.notification.id + root.idOffset;
                if (notif.timer != null)
                    notif.timer.notificationId = notif.notificationId;
            });
            root.list = root.trimListToHistory(loadedNotifications.concat(arrivedNotifications))
            if (historyDamaged) {
                root.historyLoaded = false;
                historyBackupView.path = Qt.resolvedUrl(root.filePath + ".corrupt-" + Date.now());
                historyBackupView.setText(fileContents);
            } else {
                root.finishHistoryLoad();
                console.log("[Notifications] File loaded");
            }
        }
        onLoadFailed: (error) => {
            if(error == FileViewError.FileNotFound) {
                console.log("[Notifications] File not found, creating new file.")
                root.idOffset = 0
                root.historyLoaded = true
                root.list = root.trimListToHistory(root.list)
                notifFileView.setText(stringifyList(root.list));
            } else {
                console.log("[Notifications] Error loading file: " + error)
            }
        }
    }
}
