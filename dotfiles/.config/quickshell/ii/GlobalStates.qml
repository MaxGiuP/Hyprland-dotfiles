import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property bool barOpen: true
    property bool crosshairOpen: false
    property bool sidebarLeftOpen: false
    property bool sidebarRightOpen: false
    property bool newTaskRequested: false
    property bool mediaControlsOpen: false
    property bool cheatsheetOpen: false
    property bool liveCaptionsOpen: false
    property bool osdBrightnessOpen: false
    property bool osdVolumeOpen: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool drawerOpen: false
    property string drawerScreen: ""
    property string overlayScreen: ""
    property string sidebarRightScreen: ""
    property string sidebarLeftScreen: ""
    property string pinnedSidebarLeftScreen: ""
    property bool sidebarLeftDetached: false
    property string liveCaptionsScreen: ""
    property bool overviewDrawerMode: false
    property bool overviewOpen: false
    property bool layoutSwitcherOpen: false
    property string overviewScreen: ""
    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool screenLocked: false
    property real screenLockBlurProgress: 0
    property bool screenLockHideBar: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool sessionOpen: false
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool desktopDragActive: false
    property var desktopDragUrls: []
    property string desktopDragScreen: ""
    property real desktopDragPointerX: -1
    property real desktopDragPointerY: -1
    property real desktopDragHotspotX: 0
    property real desktopDragHotspotY: 0
    property var desktopDragVisual: null
    property var desktopTrashRects: ({})
    property bool wallpaperSelectorOpen: false
    property bool workspaceShowNumbers: false
    // One-shot destination consumed by the in-shell Settings widget. Keeping
    // this in the shell singleton lets every surface route to our own settings
    // UI without spawning a desktop-environment control centre.
    property int settingsPageRequest: 0
    property int settingsSubTabRequest: -1
    property string settingsSectionRequest: ""
    property int settingsNavigationSerial: 0
    property string sidebarLeftTabRequest: ""
    property int sidebarLeftNavigationSerial: 0
    property var kdeConnectFocusRequest: null
    property int kdeConnectNavigationSerial: 0
    property var barTopClearanceByScreen: ({})
    property var sidebarLeftPinnedReservationByScreen: ({})

    function setSidebarLeftPinnedReservation(screenName, width) {
        if (!screenName)
            return

        const nextMap = Object.assign({}, root.sidebarLeftPinnedReservationByScreen)
        nextMap[screenName] = width
        root.sidebarLeftPinnedReservationByScreen = nextMap
    }

    function clearSidebarLeftPinnedReservation(screenName) {
        if (!screenName)
            return

        const nextMap = Object.assign({}, root.sidebarLeftPinnedReservationByScreen)
        delete nextMap[screenName]
        root.sidebarLeftPinnedReservationByScreen = nextMap
    }

    function setBarTopClearance(screenName, clearance) {
        if (!screenName)
            return

        const nextMap = Object.assign({}, root.barTopClearanceByScreen)
        nextMap[screenName] = clearance
        root.barTopClearanceByScreen = nextMap
    }

    function clearBarTopClearance(screenName) {
        if (!screenName)
            return

        const nextMap = Object.assign({}, root.barTopClearanceByScreen)
        delete nextMap[screenName]
        root.barTopClearanceByScreen = nextMap
    }

    function openOverlayWidget(identifier, pin = false) {
        if (!identifier)
            return

        const currentOpen = [...(Persistent.states.overlay.open ?? [])]
        if (!currentOpen.includes(identifier))
            Persistent.states.overlay.open = currentOpen.concat([identifier])

        if (pin && Persistent.states.overlay[identifier])
            Persistent.states.overlay[identifier].pinned = true

        root.openOverlay()
    }

    function openSettings(page = 0, subTab = -1, sectionId = "", pin = false) {
        const clamped = Math.max(0, Math.min(page, SettingsCatalog.pages.length - 1))
        const pageId = SettingsCatalog.pages[clamped]?.id ?? "home"
        root.openSettingsPage(pageId, subTab, sectionId, pin)
    }

    function openSettingsPage(pageId, subTab = -1, sectionId = "", pin = false) {
        const idx = SettingsCatalog.indexOf(pageId)
        root.settingsPageRequest = idx
        root.settingsSubTabRequest = subTab
        root.settingsSectionRequest = sectionId
        root.settingsNavigationSerial += 1

        // If already running inside the standalone desktop Settings app,
        // navigating via settingsNavigationSerial updates this window in place.
        if (Quickshell.env("II_SETTINGS_APP") === "1")
            return

        // Never open Settings in the overlay — always launch/focus the desktop Settings window.
        root.closeOverlayWidget("settingsMenu")
        Quickshell.execDetached([
            "bash",
            Quickshell.shellPath("helpers/expansion_launcher_settings.sh"),
            Quickshell.shellPath("settings.qml"),
            String(pageId || "home"),
            String(Number.isFinite(subTab) ? Math.trunc(subTab) : -1),
            String(sectionId || "")
        ])
    }

    function closeOverlayWidget(identifier) {
        if (!identifier)
            return

        Persistent.states.overlay.open = (Persistent.states.overlay.open ?? []).filter(id => id !== identifier)
    }

    function toggleOverlayWidget(identifier, pin = false) {
        if (!identifier)
            return

        const currentOpen = Persistent.states.overlay.open ?? []
        if (currentOpen.includes(identifier)) {
            root.closeOverlayWidget(identifier)
            return
        }

        root.openOverlayWidget(identifier, pin)
    }

    function hasPinnedOverlayWidgets() {
        if (!Persistent.ready)
            return false
        const openWidgets = Persistent.states.overlay.open ?? []
        return openWidgets.some(identifier => Persistent.states.overlay[identifier]?.pinned ?? false)
    }

    function validOverlayScreen(screenName) {
        return screenName.length > 0 && Quickshell.screens.some(screen => screen.name === screenName)
    }

    function rememberOverlayScreen(preferredScreen = "") {
        const targetScreen = root.validOverlayScreen(preferredScreen)
            ? preferredScreen
            : HyprlandData.monitors.find(m => m.focused)?.name
                || Hyprland.focusedMonitor?.name
                || Quickshell.screens[0]?.name
                || ""
        if (targetScreen.length === 0)
            return ""
        root.overlayScreen = targetScreen
        if (Persistent.ready)
            Persistent.states.overlay.screen = targetScreen
        return targetScreen
    }

    function resolvedOverlayScreen(preferredScreen = "") {
        if (root.validOverlayScreen(preferredScreen))
            return preferredScreen

        const rememberedScreen = root.overlayScreen
            || (Persistent.ready ? (Persistent.states.overlay.screen ?? "") : "")
        if ((root.overlayOpen || root.hasPinnedOverlayWidgets()) && root.validOverlayScreen(rememberedScreen))
            return rememberedScreen

        return HyprlandData.monitors.find(m => m.focused)?.name
            || Hyprland.focusedMonitor?.name
            || (root.validOverlayScreen(rememberedScreen) ? rememberedScreen : "")
            || Quickshell.screens[0]?.name
            || ""
    }

    function openOverlay(preferredScreen = "") {
        root.overlayScreen = root.resolvedOverlayScreen(preferredScreen)
        root.rememberOverlayScreen(root.overlayScreen)
        root.overlayOpen = true
    }

    function closeOverlay() {
        root.overlayOpen = false
    }

    function toggleOverlay(preferredScreen = "") {
        const targetScreen = root.resolvedOverlayScreen(preferredScreen)
        if (root.overlayOpen && root.overlayScreen === targetScreen) {
            root.closeOverlay()
            return
        }

        root.overlayScreen = targetScreen
        root.rememberOverlayScreen(root.overlayScreen)
        root.overlayOpen = true
    }

    function beginDesktopDrag(screenName, urls, hotspotX, hotspotY, visual) {
        root.desktopDragActive = true
        root.desktopDragUrls = Array.isArray(urls) ? urls.slice() : []
        root.desktopDragScreen = screenName || ""
        root.desktopDragHotspotX = Number(hotspotX ?? 0)
        root.desktopDragHotspotY = Number(hotspotY ?? 0)
        root.desktopDragVisual = visual ?? null
    }

    function monitorForGlobalPoint(globalX, globalY) {
        const gx = Number(globalX ?? -1)
        const gy = Number(globalY ?? -1)
        return HyprlandData.monitors.find(m => {
            const mx = Number(m?.x ?? 0)
            const my = Number(m?.y ?? 0)
            const mw = Number(m?.width ?? 0)
            const mh = Number(m?.height ?? 0)
            return gx >= mx && gx < mx + mw && gy >= my && gy < my + mh
        }) ?? null
    }

    function screenNameForGlobalPoint(globalX, globalY) {
        return root.monitorForGlobalPoint(globalX, globalY)?.name ?? ""
    }

    function updateDesktopDragPointerGlobal(globalX, globalY) {
        root.desktopDragPointerX = Number(globalX ?? -1)
        root.desktopDragPointerY = Number(globalY ?? -1)
        const pointerScreen = root.screenNameForGlobalPoint(globalX, globalY)
        if (pointerScreen.length > 0)
            root.desktopDragScreen = pointerScreen
    }

    function updateDesktopDragPointer(screenName, localX, localY) {
        const monitor = HyprlandData.monitors.find(m => m.name === screenName)
        const monitorX = Number(monitor?.x ?? 0)
        const monitorY = Number(monitor?.y ?? 0)
        if (screenName)
            root.desktopDragScreen = screenName
        root.updateDesktopDragPointerGlobal(
            monitorX + Number(localX ?? -1),
            monitorY + Number(localY ?? -1)
        )
    }

    function clearDesktopDragState() {
        root.desktopDragActive = false
        root.desktopDragUrls = []
        root.desktopDragScreen = ""
        root.desktopDragPointerX = -1
        root.desktopDragPointerY = -1
        root.desktopDragHotspotX = 0
        root.desktopDragHotspotY = 0
        root.desktopDragVisual = null
    }

    Timer {
        id: desktopDragCursorPollTimer
        // MouseArea motion supplies normal drag updates. This only bridges
        // layer-shell/monitor boundaries, where 50 hyprctl forks per second is
        // both unnecessary and capable of exhausting the service's task cap.
        interval: 125
        repeat: true
        running: root.desktopDragActive
        onTriggered: {
            if (!desktopDragCursorProcess.running)
                desktopDragCursorProcess.running = true
        }
    }

    Process {
        id: desktopDragCursorProcess
        command: ["hyprctl", "cursorpos", "-j"]
        stdout: StdioCollector {
            id: desktopDragCursorCollector
            onStreamFinished: {
                if (!root.desktopDragActive)
                    return

                try {
                    const cursor = JSON.parse(desktopDragCursorCollector.text)
                    root.updateDesktopDragPointerGlobal(cursor?.x, cursor?.y)
                } catch (e) {
                }
            }
        }
    }

    function resolvedDrawerScreen(preferredScreen = "") {
        return preferredScreen
            || root.drawerScreen
            || HyprlandData.monitors.find(m => m.focused)?.name
            || Hyprland.focusedMonitor?.name
            || Quickshell.screens[0]?.name
            || ""
    }

    function openDrawer(preferredScreen = "") {
        root.drawerScreen = root.resolvedDrawerScreen(preferredScreen)
        root.drawerOpen = true
    }

    function closeDrawer() {
        root.drawerOpen = false
        root.drawerScreen = ""
    }

    function toggleDrawer(preferredScreen = "") {
        const targetScreen = root.resolvedDrawerScreen(preferredScreen)
        if (root.drawerOpen && root.drawerScreen === targetScreen) {
            root.closeDrawer()
            return
        }

        root.drawerScreen = targetScreen
        root.drawerOpen = true
    }

    function resolvedLiveCaptionsScreen(preferredScreen = "") {
        return preferredScreen
            || root.liveCaptionsScreen
            || HyprlandData.monitors.find(m => m.focused)?.name
            || Hyprland.focusedMonitor?.name
            || Quickshell.screens[0]?.name
            || ""
    }

    function openLiveCaptions(preferredScreen = "") {
        root.liveCaptionsScreen = root.resolvedLiveCaptionsScreen(preferredScreen)
        root.liveCaptionsOpen = true
    }

    function closeLiveCaptions() {
        root.liveCaptionsOpen = false
        root.liveCaptionsScreen = ""
    }

    function toggleLiveCaptions(preferredScreen = "") {
        const targetScreen = root.resolvedLiveCaptionsScreen(preferredScreen)
        if (root.liveCaptionsOpen && root.liveCaptionsScreen === targetScreen) {
            root.closeLiveCaptions()
            return
        }

        root.liveCaptionsScreen = targetScreen
        root.liveCaptionsOpen = true
    }

    SidebarTarget {
        id: leftTarget
        screens: Quickshell.screens
        fallbackScreen: root.sidebarScreen()
    }
    SidebarTarget {
        id: rightTarget
        screens: Quickshell.screens
        fallbackScreen: root.sidebarScreen()
    }

    function sidebarScreen(preferredScreen = "", currentScreen = "") {
        const screens = Quickshell.screens
        const candidates = [preferredScreen, currentScreen, Hyprland.focusedMonitor?.name,
            HyprlandData.monitors.find(m => m.focused)?.name]
        return candidates.find(name => screens.some(screen => screen.name === name))
            ?? screens[0]?.name ?? ""
    }

    function resolvedSidebarLeftScreen(preferredScreen = "") {
        return root.sidebarScreen(preferredScreen, root.sidebarLeftScreen)
    }

    function resolveSidebarLeftTarget(preferredScreen, apply) {
        leftTarget.resolve(preferredScreen || root.pinnedSidebarLeftScreen, apply)
    }

    function openSidebarLeft(preferredScreen = "", toggle = false) {
        root.resolveSidebarLeftTarget(preferredScreen, screen => {
            if (toggle && root.sidebarLeftOpen && root.sidebarLeftScreen === screen) {
                root.closeSidebarLeft()
                return
            }
            root.sidebarLeftScreen = screen
            root.sidebarLeftOpen = true
        })
    }

    function closeSidebarLeft() {
        if (Config.options?.sidebar?.keepLeftSidebarPinned) {
            leftTarget.cancel()
            if (!root.sidebarLeftOpen)
                root.openSidebarLeft(root.pinnedSidebarLeftScreen)
            return
        }
        leftTarget.cancel()
        root.sidebarLeftOpen = false
        root.sidebarLeftScreen = ""
    }

    function toggleSidebarLeft(preferredScreen = "") {
        if (leftTarget.pending && !preferredScreen)
            root.closeSidebarLeft()
        else
            root.openSidebarLeft(preferredScreen, true)
    }

    function openCalculator(preferredScreen = "") {
        root.openSidebarLeftTab("calculator", preferredScreen)
    }

    function openSidebarLeftTab(tab, preferredScreen = "") {
        if (tab) {
            root.sidebarLeftTabRequest = tab
            if (Persistent.ready)
                Persistent.states.sidebar.leftTab = tab
            root.sidebarLeftNavigationSerial += 1
        }
        root.openSidebarLeft(preferredScreen)
    }

    function openKdeConnect(preferredScreen = "", focusContext = null) {
        if (focusContext !== null && focusContext !== undefined) {
            root.kdeConnectFocusRequest = focusContext
            root.kdeConnectNavigationSerial += 1
        }
        root.openSidebarLeftTab("kde-connect", preferredScreen)
    }

    function resolvedSidebarRightScreen(preferredScreen = "") {
        return root.sidebarScreen(preferredScreen, root.sidebarRightScreen)
    }

    function openSidebarRight(preferredScreen = "", toggle = false) {
        rightTarget.resolve(preferredScreen, screen => {
            if (toggle && root.sidebarRightOpen && root.sidebarRightScreen === screen) {
                root.closeSidebarRight()
                return
            }
            root.sidebarRightScreen = screen
            root.sidebarRightOpen = true
        })
    }

    function closeSidebarRight() {
        rightTarget.cancel()
        root.sidebarRightOpen = false
        root.sidebarRightScreen = ""
    }

    function toggleSidebarRight(preferredScreen = "") {
        if (rightTarget.pending && !preferredScreen)
            root.closeSidebarRight()
        else
            root.openSidebarRight(preferredScreen, true)
    }

    function openTimer(preferredScreen = "") {
        if (Persistent.ready) {
            Persistent.states.sidebar.bottomGroup.tab = 3
            Persistent.states.sidebar.bottomGroup.collapsed = false
        }
        root.openSidebarRight(preferredScreen)
    }

    function openCalendar(preferredScreen = "") {
        if (Persistent.ready) {
            Persistent.states.sidebar.bottomGroup.tab = 0
            Persistent.states.sidebar.bottomGroup.collapsed = false
        }
        root.openSidebarRight(preferredScreen)
    }

    function openTodo(preferredScreen = "") {
        if (Persistent.ready) {
            Persistent.states.sidebar.bottomGroup.tab = 2
            Persistent.states.sidebar.bottomGroup.collapsed = false
        }
        root.openSidebarRight(preferredScreen)
    }

    function openNewTask(preferredScreen = "") {
        root.newTaskRequested = true
        root.openTodo(preferredScreen)
    }

    function resolvedOverviewScreen(preferredScreen = "") {
        const screens = Quickshell.screens
        const candidates = [
            preferredScreen,
            HyprlandData.focusedMonitorName,
            HyprlandData.monitors.find(m => m.focused)?.name,
            Hyprland.focusedMonitor?.name
        ]
        return candidates.find(name => name && screens.some(screen => screen.name === name))
            ?? screens[0]?.name
            ?? ""
    }

    function toggleOverviewDrawer(preferredScreen = "") {
        if (root.overviewOpen && root.overviewDrawerMode) {
            root.overviewOpen = false
        } else {
            root.overviewScreen = root.resolvedOverviewScreen(preferredScreen)
            root.overviewDrawerMode = true
            root.overviewOpen = true
        }
    }

    onOverviewOpenChanged: {
        if (overviewOpen) {
            if (!overviewScreen || !Quickshell.screens.some(screen => screen.name === overviewScreen))
                overviewScreen = resolvedOverviewScreen()
        } else {
            overviewDrawerMode = false
            overviewScreen = ""
        }
    }

    onSidebarRightOpenChanged: {
        if (sidebarRightOpen) {
            if (!sidebarRightScreen)
                sidebarRightScreen = resolvedSidebarRightScreen()
            Notifications.timeoutAll();
            Notifications.markAllRead();
        } else {
            sidebarRightScreen = ""
        }
    }

    onSidebarLeftOpenChanged: {
        if (sidebarLeftOpen) {
            if (!sidebarLeftScreen)
                sidebarLeftScreen = resolvedSidebarLeftScreen()
        } else if (Config.options?.sidebar?.keepLeftSidebarPinned) {
            Qt.callLater(() => {
                if (Config.options?.sidebar?.keepLeftSidebarPinned && !root.sidebarLeftOpen)
                    root.openSidebarLeft(root.pinnedSidebarLeftScreen)
            })
        } else {
            sidebarLeftScreen = ""
        }
    }

    property real screenZoom: 1
    onScreenZoomChanged: {
        Quickshell.execDetached(["hyprctl", "keyword", "cursor:zoom_factor", root.screenZoom.toString()]);
    }
    Behavior on screenZoom {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    GlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"

        onPressed: {
            root.superDown = true
        }
        onReleased: {
            root.superDown = false
        }
    }

    signal workspacePreviewRequested(int workspaceId)

    function requestWorkspacePreview(workspaceId) {
        root.workspacePreviewRequested(workspaceId)
    }

    GlobalShortcut {
        name: "workspacePreview1"
        description: "Preview workspace 1 in the bar"
        onPressed: root.requestWorkspacePreview(1)
    }

    GlobalShortcut {
        name: "workspacePreview2"
        description: "Preview workspace 2 in the bar"
        onPressed: root.requestWorkspacePreview(2)
    }

    GlobalShortcut {
        name: "workspacePreview3"
        description: "Preview workspace 3 in the bar"
        onPressed: root.requestWorkspacePreview(3)
    }

    GlobalShortcut {
        name: "workspacePreview4"
        description: "Preview workspace 4 in the bar"
        onPressed: root.requestWorkspacePreview(4)
    }

    GlobalShortcut {
        name: "workspacePreview5"
        description: "Preview workspace 5 in the bar"
        onPressed: root.requestWorkspacePreview(5)
    }

    GlobalShortcut {
        name: "workspacePreview6"
        description: "Preview workspace 6 in the bar"
        onPressed: root.requestWorkspacePreview(6)
    }

    GlobalShortcut {
        name: "workspacePreview7"
        description: "Preview workspace 7 in the bar"
        onPressed: root.requestWorkspacePreview(7)
    }

    GlobalShortcut {
        name: "workspacePreview8"
        description: "Preview workspace 8 in the bar"
        onPressed: root.requestWorkspacePreview(8)
    }

    GlobalShortcut {
        name: "workspacePreview9"
        description: "Preview workspace 9 in the bar"
        onPressed: root.requestWorkspacePreview(9)
    }

    GlobalShortcut {
        name: "workspacePreview10"
        description: "Preview workspace 10 in the bar"
        onPressed: root.requestWorkspacePreview(10)
    }

    IpcHandler {
		target: "zoom"

		function zoomIn() {
            screenZoom = Math.min(screenZoom + 0.4, 3.0)
        }

        function zoomOut() {
            screenZoom = Math.max(screenZoom - 0.4, 1)
        } 
	}

    IpcHandler {
        target: "liveCaptionsWindow"

        function open() {
            root.openLiveCaptions()
        }

        function close() {
            root.closeLiveCaptions()
        }

        function toggle() {
            root.toggleLiveCaptions()
        }
    }
}
