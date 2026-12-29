pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

Singleton {
    id: root

    readonly property bool standalone: Quickshell.env("II_STANDALONE_APP") === "1"
        || Quickshell.env("II_SETTINGS_APP") === "1"
    readonly property string scriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/system/ii_usage.py"))

    property bool active: false
    property bool flushInFlight: false
    property double lastTickAt: 0
    property double lastTransitionAt: 0
    property string lastTransitionId: ""
    property string lastAppId: ""
    property int lastWorkspaceId: -1
    property string lastLeftTab: ""
    property int lastRightTab: -1
    property string lastBarExposureKey: ""
    property var surfaceState: ({})
    property var surfaceStartAt: ({})
    property string activeLauncherSurface: ""

    property var pendingFeatures: ({})
    property var pendingTransitions: ({})
    property var pendingHourly: ({})
    property var pendingNotifications: ({})
    property var inFlightBatch: null

    readonly property var rightTabNames: ["calendar", "events", "todo", "timer"]
    readonly property var starterBarModules: [
        "sidebar", "media", "activeWindow", "resources", "workspaces",
        "utilities", "battery", "tray", "clock", "network"
    ]
    readonly property var surfaceSpecs: [
        { prop: "sidebarLeftOpen", id: "surface:sidebarLeft" },
        { prop: "sidebarRightOpen", id: "surface:sidebarRight" },
        { prop: "overlayOpen", id: "surface:overlay" },
        { prop: "overviewOpen", id: "surface:overview" },
        { prop: "drawerOpen", id: "surface:launchpad" },
        { prop: "mediaControlsOpen", id: "surface:mediaControls" },
        { prop: "cheatsheetOpen", id: "surface:cheatsheet" },
        { prop: "sessionOpen", id: "surface:session" },
        { prop: "wallpaperSelectorOpen", id: "surface:wallpaperSelector" },
        { prop: "regionSelectorOpen", id: "surface:regionSelector" },
        { prop: "oskOpen", id: "surface:osk" },
        { prop: "layoutSwitcherOpen", id: "surface:layoutSwitcher" },
        { prop: "liveCaptionsOpen", id: "surface:liveCaptions" },
        { prop: "crosshairOpen", id: "overlay:crosshair" }
    ]

    function load() {
        if (root.standalone || root.active)
            return;
        root.active = true;
        const now = Date.now();
        root.lastTickAt = now;
        root.lastTransitionAt = now;
        root.lastAppId = root.currentAppFeatureId();
        root.lastWorkspaceId = root.currentWorkspaceNumericId();
        root.lastLeftTab = String(Persistent.states?.sidebar?.leftTab ?? "");
        root.lastRightTab = Number(Persistent.states?.sidebar?.bottomGroup?.tab ?? 0);
        const stateCopy = {};
        const startCopy = {};
        for (const spec of root.surfaceSpecs) {
            const isOpen = !!GlobalStates[spec.prop];
            stateCopy[spec.id] = isOpen;
            if (isOpen)
                startCopy[spec.id] = now;
        }
        root.surfaceState = stateCopy;
        root.surfaceStartAt = startCopy;
        if (!statusInitProc.running)
            statusInitProc.running = true;
    }

    function dayAndHourFor(ms) {
        const dt = new Date(ms || Date.now());
        const y = dt.getFullYear();
        const m = String(dt.getMonth() + 1).padStart(2, "0");
        const d = String(dt.getDate()).padStart(2, "0");
        return { day: `${y}-${m}-${d}`, hour: dt.getHours(), tsSec: Math.floor(dt.getTime() / 1000) };
    }

    function normalizeAppClass(raw) {
        const cleaned = String(raw ?? "")
            .trim()
            .toLowerCase()
            .replace(/[\x00-\x1f\x7f-\x9f]+/g, "")
            .replace(/\.desktop$/i, "")
            .replace(/[^a-z0-9._:+/\- ]+/g, "")
            .trim()
            .slice(0, 80);
        return cleaned;
    }

    function currentAppFeatureId() {
        const addr = HyprlandData?.lastActiveWindowAddress ?? "";
        const win = addr ? HyprlandData?.windowByAddress?.[addr] : null;
        const raw = win?.class || ToplevelManager?.activeToplevel?.appId || "";
        const slug = root.normalizeAppClass(raw);
        return slug ? `app:${slug}` : "";
    }

    function currentWorkspaceNumericId() {
        const id = Number(HyprlandData?.activeWorkspace?.id ?? -1);
        return Number.isFinite(id) && id > 0 ? Math.round(id) : -1;
    }

    function addFeature(featureId, category, action = 0, exposure = 0, dwell = 0, keybind = 0, mouse = 0, nowMs = 0) {
        if (!root.active || !featureId)
            return;
        const info = root.dayAndHourFor(nowMs || Date.now());
        const key = `${info.day}|${featureId}`;
        const existing = root.pendingFeatures[key] ?? {
            day: info.day,
            feature_id: featureId,
            category: category || (featureId.indexOf(":") > 0 ? featureId.split(":")[0] : "other"),
            action: 0,
            exposure: 0,
            dwell: 0,
            keybind: 0,
            mouse: 0,
            last_ts: 0
        };
        existing.action += action;
        existing.exposure += exposure;
        existing.dwell += dwell;
        existing.keybind += keybind;
        existing.mouse += mouse;
        if (info.tsSec > existing.last_ts)
            existing.last_ts = info.tsSec;
        root.pendingFeatures[key] = existing;
    }

    function addTransition(srcId, dstId, kind = "focus", nowMs = 0) {
        if (!root.active || !srcId || !dstId || srcId === dstId)
            return;
        const info = root.dayAndHourFor(nowMs || Date.now());
        const key = `${info.day}|${srcId}|${dstId}|${kind}`;
        const existing = root.pendingTransitions[key] ?? {
            day: info.day,
            src: srcId,
            dst: dstId,
            kind: kind,
            count: 0
        };
        existing.count += 1;
        root.pendingTransitions[key] = existing;
    }

    function addHourly(activeSec = 0, actions = 0, nowMs = 0) {
        if (!root.active || (activeSec <= 0 && actions <= 0))
            return;
        const info = root.dayAndHourFor(nowMs || Date.now());
        const key = `${info.day}|${info.hour}`;
        const existing = root.pendingHourly[key] ?? {
            day: info.day,
            hour: info.hour,
            active_sec: 0,
            actions: 0
        };
        existing.active_sec += activeSec;
        existing.actions += actions;
        root.pendingHourly[key] = existing;
    }

    function addNotification(appName, outcome, nowMs = 0) {
        if (!root.active || !appName || !outcome)
            return;
        const cleaned = String(appName).replace(/[\x00-\x1f\x7f-\x9f]+/g, "").trim().slice(0, 80);
        if (!cleaned)
            return;
        const info = root.dayAndHourFor(nowMs || Date.now());
        const key = `${info.day}|${cleaned}`;
        const existing = root.pendingNotifications[key] ?? {
            day: info.day,
            app_name: cleaned,
            shown: 0,
            activated: 0,
            dismissed: 0,
            expired: 0
        };
        if (outcome === "shown" || outcome === "activated" || outcome === "dismissed" || outcome === "expired") {
            existing[outcome] += 1;
            root.pendingNotifications[key] = existing;
        }
    }

    function recordTransitionIfRecent(nextId, kind = "focus", nowMs = 0) {
        const ts = nowMs || Date.now();
        if (root.lastTransitionId && root.lastTransitionId !== nextId && (ts - root.lastTransitionAt) < 30000) {
            root.addTransition(root.lastTransitionId, nextId, kind, ts);
        }
        root.lastTransitionId = nextId;
        root.lastTransitionAt = ts;
    }

    function syncSurfaces() {
        if (!root.active)
            return;
        const now = Date.now();
        for (const spec of root.surfaceSpecs) {
            const isOpen = !!GlobalStates[spec.prop];
            const wasOpen = !!root.surfaceState[spec.id];
            if (isOpen === wasOpen)
                continue;
            root.surfaceState[spec.id] = isOpen;
            if (isOpen) {
                root.surfaceStartAt[spec.id] = now;
                const cat = spec.id.split(":")[0];
                root.addFeature(spec.id, cat, 1, 1, 0, 0, 0, now);
                root.addHourly(0, 1, now);
                if (spec.id === "surface:overview" || spec.id === "surface:launchpad")
                    root.activeLauncherSurface = spec.id;
                if (root.lastAppId)
                    root.addTransition(root.lastAppId, spec.id, "surface", now);
                root.recordTransitionIfRecent(spec.id, "surface", now);
                if (spec.id === "surface:sidebarLeft") {
                    root.recordLeftTabOpen(now);
                } else if (spec.id === "surface:sidebarRight") {
                    root.recordRightTabOpen(now);
                } else if (spec.id === "surface:overlay") {
                    root.recordOverlayWidgetsOpen(now);
                }
            } else {
                const start = Number(root.surfaceStartAt[spec.id] ?? 0);
                if (start > 0 && now > start) {
                    const sec = Math.min(3600, (now - start) / 1000.0);
                    const cat = spec.id.split(":")[0];
                    root.addFeature(spec.id, cat, 0, 0, sec, 0, 0, now);
                }
                delete root.surfaceStartAt[spec.id];
                if (root.activeLauncherSurface === spec.id)
                    root.activeLauncherSurface = "";
            }
        }
    }

    function recordLeftTabOpen(nowMs = 0) {
        const tab = String(Persistent.states?.sidebar?.leftTab ?? "agent").trim();
        if (!tab)
            return;
        const fid = `sidebar_left:${tab}`;
        root.addFeature(fid, "sidebar_left", 1, 1, 0, 0, 0, nowMs);
        root.addHourly(0, 1, nowMs);
        if (tab === "today") {
            const sw = Config.options?.desktopExpansion?.sidebarWidgets ?? {};
            for (const wid of ["weather", "news", "markets"]) {
                const raw = sw?.[wid]?.enabled;
                const enabled = typeof raw === "boolean" ? raw : wid !== "markets";
                if (enabled)
                    root.addFeature(`today_widget:${wid}`, "today_widget", 0, 1, 0, 0, 0, nowMs);
            }
        }
        root.recordTransitionIfRecent(fid, "tool", nowMs);
    }

    function recordRightTabOpen(nowMs = 0) {
        if (Persistent.states?.sidebar?.bottomGroup?.collapsed)
            return;
        const idx = Number(Persistent.states?.sidebar?.bottomGroup?.tab ?? 0);
        const tabName = root.rightTabNames[Math.max(0, Math.min(root.rightTabNames.length - 1, idx))];
        if (!tabName)
            return;
        root.addFeature(`sidebar_right:${tabName}`, "sidebar_right", 1, 1, 0, 0, 0, nowMs);
        root.addHourly(0, 1, nowMs);
    }

    function recordOverlayWidgetsOpen(nowMs = 0) {
        const openList = Array.from(Persistent.states?.overlay?.open ?? []);
        for (const wid of openList) {
            if (wid)
                root.addFeature(`overlay:${wid}`, "overlay", 1, 1, 0, 0, 0, nowMs);
        }
    }

    function syncActiveFocus() {
        if (!root.active || GlobalStates.screenLocked)
            return;
        const now = Date.now();
        const nextApp = root.currentAppFeatureId();
        if (nextApp && nextApp !== root.lastAppId) {
            if (root.lastAppId)
                root.addTransition(root.lastAppId, nextApp, "focus", now);
            root.lastAppId = nextApp;
            root.addFeature(nextApp, "app", 1, 0, 0, 0, 0, now);
            root.addHourly(0, 1, now);
            root.recordTransitionIfRecent(nextApp, "focus", now);
        }
        const nextWs = root.currentWorkspaceNumericId();
        if (nextWs > 0 && nextWs !== root.lastWorkspaceId) {
            if (root.lastWorkspaceId > 0)
                root.addTransition(`workspace:${root.lastWorkspaceId}`, `workspace:${nextWs}`, "workspace", now);
            root.lastWorkspaceId = nextWs;
            root.addFeature(`workspace:${nextWs}`, "workspace", 1, 0, 0, 0, 0, now);
        }
    }

    function recordBarExposures(nowMs = 0) {
        if (!GlobalStates.barOpen)
            return;
        const info = root.dayAndHourFor(nowMs || Date.now());
        const hourKey = `${info.day}|${info.hour}`;
        if (hourKey === root.lastBarExposureKey)
            return;
        root.lastBarExposureKey = hourKey;
        const globalLayout = Config.options?.desktopExpansion?.barLayouts?.global;
        let mods = root.starterBarModules;
        if (globalLayout && (Array.isArray(globalLayout.left) || Array.isArray(globalLayout.center) || Array.isArray(globalLayout.right))) {
            mods = []
                .concat(Array.from(globalLayout.left ?? []))
                .concat(Array.from(globalLayout.center ?? []))
                .concat(Array.from(globalLayout.right ?? []));
        }
        const seen = {};
        for (const m of mods) {
            const id = String(m ?? "").trim();
            if (!id || seen[id])
                continue;
            seen[id] = true;
            root.addFeature(`bar:${id}`, "bar", 0, 1, 0, 0, 0, nowMs);
        }
    }

    function heartbeat() {
        if (!root.active)
            return;
        const now = Date.now();
        const rawDelta = root.lastTickAt > 0 ? (now - root.lastTickAt) / 1000.0 : 0;
        root.lastTickAt = now;
        if (GlobalStates.screenLocked || rawDelta <= 0 || rawDelta > 45)
            return;

        root.syncActiveFocus();
        root.recordBarExposures(now);
        root.addHourly(rawDelta, 0, now);

        if (root.lastAppId)
            root.addFeature(root.lastAppId, "app", 0, 0, rawDelta, 0, 0, now);
        if (root.lastWorkspaceId > 0)
            root.addFeature(`workspace:${root.lastWorkspaceId}`, "workspace", 0, 0, rawDelta, 0, 0, now);
        if (GlobalStates.sidebarLeftOpen) {
            const tab = String(Persistent.states?.sidebar?.leftTab ?? "agent").trim();
            if (tab)
                root.addFeature(`sidebar_left:${tab}`, "sidebar_left", 0, 0, rawDelta, 0, 0, now);
        }
        if (GlobalStates.sidebarRightOpen && !Persistent.states?.sidebar?.bottomGroup?.collapsed) {
            const idx = Number(Persistent.states?.sidebar?.bottomGroup?.tab ?? 0);
            const tabName = root.rightTabNames[Math.max(0, Math.min(root.rightTabNames.length - 1, idx))];
            if (tabName)
                root.addFeature(`sidebar_right:${tabName}`, "sidebar_right", 0, 0, rawDelta, 0, 0, now);
        }
    }

    function hasPendingData() {
        return Object.keys(root.pendingFeatures).length > 0
            || Object.keys(root.pendingTransitions).length > 0
            || Object.keys(root.pendingHourly).length > 0
            || Object.keys(root.pendingNotifications).length > 0;
    }

    function remergeBatch(batch) {
        if (!batch)
            return;
        for (const item of batch.features ?? []) {
            root.addFeature(item.feature_id, item.category, item.action, item.exposure, item.dwell, item.keybind, item.mouse, (item.last_ts || 0) * 1000);
        }
        for (const item of batch.transitions ?? []) {
            const key = `${item.day}|${item.src}|${item.dst}|${item.kind}`;
            const cur = root.pendingTransitions[key] ?? { day: item.day, src: item.src, dst: item.dst, kind: item.kind, count: 0 };
            cur.count += item.count;
            root.pendingTransitions[key] = cur;
        }
        for (const item of batch.hourly ?? []) {
            const key = `${item.day}|${item.hour}`;
            const cur = root.pendingHourly[key] ?? { day: item.day, hour: item.hour, active_sec: 0, actions: 0 };
            cur.active_sec += item.active_sec;
            cur.actions += item.actions;
            root.pendingHourly[key] = cur;
        }
        for (const item of batch.notifications ?? []) {
            const key = `${item.day}|${item.app_name}`;
            const cur = root.pendingNotifications[key] ?? { day: item.day, app_name: item.app_name, shown: 0, activated: 0, dismissed: 0, expired: 0 };
            cur.shown += item.shown;
            cur.activated += item.activated;
            cur.dismissed += item.dismissed;
            cur.expired += item.expired;
            root.pendingNotifications[key] = cur;
        }
    }

    function flush() {
        if (!root.active || root.flushInFlight || !root.hasPendingData())
            return false;
        const batch = {
            ts: Math.floor(Date.now() / 1000),
            features: Object.values(root.pendingFeatures),
            transitions: Object.values(root.pendingTransitions),
            hourly: Object.values(root.pendingHourly),
            notifications: Object.values(root.pendingNotifications)
        };
        root.pendingFeatures = ({});
        root.pendingTransitions = ({});
        root.pendingHourly = ({});
        root.pendingNotifications = ({});
        root.inFlightBatch = batch;
        root.flushInFlight = true;
        ingestProc.command = ["python3", root.scriptPath, "ingest-json", JSON.stringify(batch)];
        ingestProc.running = true;
        return true;
    }

    Timer {
        id: heartbeatTimer
        interval: 15000
        repeat: true
        running: root.active && !GlobalStates.screenLocked
        onTriggered: root.heartbeat()
    }

    Timer {
        id: flushTimer
        interval: 60000
        repeat: true
        running: root.active
        onTriggered: root.flush()
    }

    Connections {
        target: root.active ? GlobalStates : null
        function onSidebarLeftOpenChanged() { root.syncSurfaces(); }
        function onSidebarRightOpenChanged() { root.syncSurfaces(); }
        function onOverlayOpenChanged() { root.syncSurfaces(); }
        function onOverviewOpenChanged() { root.syncSurfaces(); }
        function onDrawerOpenChanged() { root.syncSurfaces(); }
        function onMediaControlsOpenChanged() { root.syncSurfaces(); }
        function onCheatsheetOpenChanged() { root.syncSurfaces(); }
        function onSessionOpenChanged() { root.syncSurfaces(); }
        function onWallpaperSelectorOpenChanged() { root.syncSurfaces(); }
        function onRegionSelectorOpenChanged() { root.syncSurfaces(); }
        function onOskOpenChanged() { root.syncSurfaces(); }
        function onLayoutSwitcherOpenChanged() { root.syncSurfaces(); }
        function onLiveCaptionsOpenChanged() { root.syncSurfaces(); }
        function onCrosshairOpenChanged() { root.syncSurfaces(); }
        function onScreenLockedChanged() {
            root.lastTickAt = Date.now();
            if (GlobalStates.screenLocked)
                root.flush();
        }
    }

    Connections {
        target: root.active ? Persistent.states.sidebar : null
        function onLeftTabChanged() {
            const next = String(Persistent.states?.sidebar?.leftTab ?? "");
            if (GlobalStates.sidebarLeftOpen && next !== root.lastLeftTab)
                root.recordLeftTabOpen(Date.now());
            root.lastLeftTab = next;
        }
    }

    Connections {
        target: root.active ? Persistent.states.sidebar.bottomGroup : null
        function onTabChanged() {
            const next = Number(Persistent.states?.sidebar?.bottomGroup?.tab ?? 0);
            if (GlobalStates.sidebarRightOpen && next !== root.lastRightTab)
                root.recordRightTabOpen(Date.now());
            root.lastRightTab = next;
        }
    }

    Connections {
        target: root.active ? HyprlandData : null
        function onLastActiveWindowAddressChanged() { root.syncActiveFocus(); }
        function onActiveWorkspaceChanged() { root.syncActiveFocus(); }
    }

    Connections {
        target: root.active ? AppLaunch : null
        function onDesktopAppLaunched(appId) {
            const slug = root.normalizeAppClass(appId);
            if (!slug)
                return;
            const fid = `app:${slug}`;
            const now = Date.now();
            root.addFeature(fid, "app", 1, 0, 0, 0, 0, now);
            root.addHourly(0, 1, now);
            if (root.activeLauncherSurface)
                root.addTransition(root.activeLauncherSurface, fid, "launch", now);
        }
    }

    Connections {
        target: root.active ? Notifications : null
        function onOutcomeRecorded(appName, outcome) {
            root.addNotification(appName, outcome, Date.now());
        }
    }

    Process {
        id: statusInitProc
        command: ["python3", root.scriptPath, "status", "--json"]
    }

    Process {
        id: ingestProc
        onExited: (code, status) => {
            if (code !== 0 && root.inFlightBatch) {
                root.remergeBatch(root.inFlightBatch);
            }
            root.inFlightBatch = null;
            root.flushInFlight = false;
        }
    }

    IpcHandler {
        target: "usageTracker"

        function flush(): string {
            root.heartbeat();
            const started = root.flush();
            return JSON.stringify({ ok: true, flushed: started, inFlight: root.flushInFlight });
        }

        function status(): string {
            return JSON.stringify({
                ok: true,
                active: root.active,
                standalone: root.standalone,
                lastAppId: root.lastAppId,
                lastWorkspaceId: root.lastWorkspaceId,
                pendingFeatures: Object.keys(root.pendingFeatures).length,
                pendingTransitions: Object.keys(root.pendingTransitions).length,
                pendingNotifications: Object.keys(root.pendingNotifications).length
            });
        }
    }
}
