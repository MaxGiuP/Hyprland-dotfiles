import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import Qt.labs.synchronizer
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false
    property string windowFilterQuery: ""
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() { if (!GlobalStates.overviewOpen) overviewScope.windowFilterQuery = ""; }
    }
    property string pendingSearchingText: ""
    property bool pendingFocusFirstItem: false
    // Keep the launcher surface warm. Recreating the PanelWindow, app model and
    // icon delegates on every open made the drawer feel unresponsive.
    property bool panelLoaded: true
    property string targetScreenName: ""
    property bool targetScreenPrepared: false
    // Keep the prewarmed, hidden surface on a stable output. Following the
    // focused monitor here migrates the PanelWindow on every pointer crossing
    // and briefly exposes the drawer transition on the newly focused output.
    readonly property var targetScreenObject: Quickshell.screens.find(screen => screen.name === targetScreenName)
                                               ?? Quickshell.screens[0]
                                               ?? null
    signal searchRequested(string text, bool focusFirst)

    function requestSearch(text, focusFirst = true) {
        overviewScope.pendingSearchingText = text;
        overviewScope.pendingFocusFirstItem = focusFirst;
        overviewScope.searchRequested(text, focusFirst);
    }

    function prepareTargetScreen(preferredScreen = "") {
        const preferred = Quickshell.screens.find(screen => screen.name === preferredScreen);
        const focusedName = HyprlandData.monitors.find(monitor => monitor.focused)?.name
                            ?? Hyprland.focusedMonitor?.name
                            ?? "";
        const focused = Quickshell.screens.find(screen => screen.name === focusedName);
        const resolved = preferred ?? focused ?? Quickshell.screens[0] ?? null;
        overviewScope.targetScreenName = resolved?.name ?? "";
        GlobalStates.overviewScreen = overviewScope.targetScreenName;
        overviewScope.targetScreenPrepared = true;
    }

    LazyLoader {
        id: overviewPanelLoader
        active: overviewScope.panelLoaded

    PanelWindow {
        id: panelWindow
        screen: overviewScope.targetScreenObject
        property string searchingText: ""
        property bool overviewContentReady: false
        property bool drawerContentReady: false
        property bool targetOverviewReady: false
        property bool targetDrawerReady: false
        property bool entranceShown: false
        readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
        property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
        PanelTransition {
            id: reveal
            open: panelWindow.entranceShown
            enterDuration: 160
            exitDuration: 125
        }
        visible: reveal.mapped

        WlrLayershell.namespace: "quickshell:overview"
        WlrLayershell.layer: WlrLayer.Top
        // The drawer is keyboard-first: it must receive the next arrow key
        // without requiring a pointer click or hover to claim the surface.
        WlrLayershell.keyboardFocus: GlobalStates.overviewOpen
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: !GlobalStates.overviewOpen ? null
                : GlobalStates.overviewDrawerMode ? overviewFullMask
                : columnLayout
        }

        // Background click closes the overview/drawer
        MouseArea {
            anchors.fill: parent
            enabled: GlobalStates.overviewOpen
            onClicked: GlobalStates.overviewOpen = false
        }

        Item {
            id: overviewFullMask
            x: 0; y: 0
            width: panelWindow.width
            height: panelWindow.height
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Timer {
            id: focusGrabDelay
            interval: 1
            repeat: false
            onTriggered: {
                searchWidget.focusSearchInput();
                panelWindow.syncFocusGrab();
            }
        }
        Timer {
            id: overviewHydrateTimer
            interval: 105
            repeat: false
            onTriggered: {
                if (GlobalStates.overviewOpen) {
                    panelWindow.overviewContentReady = panelWindow.targetOverviewReady;
                    panelWindow.drawerContentReady = panelWindow.targetDrawerReady;
                }
            }
        }
        Timer {
            id: contentReleaseTimer
            interval: 1200
            repeat: false
            onTriggered: {
                if (!GlobalStates.overviewOpen) {
                    panelWindow.overviewContentReady = false;
                    panelWindow.drawerContentReady = false;
                    panelWindow.targetOverviewReady = false;
                    panelWindow.targetDrawerReady = false;
                }
            }
        }
        Connections {
            target: GlobalStates
            function onOverviewOpenChanged() {
                if (!GlobalStates.overviewOpen) {
                    overviewScope.targetScreenPrepared = false;
                    panelWindow.handleOverviewClosed();
                } else {
                    if (!overviewScope.targetScreenPrepared)
                        overviewScope.prepareTargetScreen(GlobalStates.overviewScreen);
                    overviewScope.targetScreenPrepared = false;
                    panelWindow.handleOverviewOpened();
                }
            }
            function onOverviewDrawerModeChanged() {
                if (GlobalStates.overviewDrawerMode) {
                    panelWindow.drawerContentReady = true;
                    if (searchWidget.displayedText.length > 0)
                        searchWidget.setSearchingText("");
                } else if (GlobalStates.overviewOpen) {
                    panelWindow.overviewContentReady = true;
                }
                panelWindow.syncFocusGrab();
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalStates.overviewOpen = false;
            }
        }
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight

        function setSearchingText(text) {
            searchWidget.setSearchingText(text);
            searchWidget.focusFirstItem();
        }

        function syncFocusGrab() {
            GlobalFocusGrab.removeDismissable(panelWindow);
            if (GlobalStates.overviewOpen && !GlobalStates.overviewDrawerMode)
                GlobalFocusGrab.addDismissable(panelWindow);
        }

        function routeDrawerKey(key) {
            if (!GlobalStates.overviewOpen)
                return;

            if (!GlobalStates.overviewDrawerMode) {
                if (key === Qt.Key_Down && searchWidget.displayedText.length === 0) {
                    GlobalStates.overviewDrawerMode = true;
                    drawerLoader.item?.activateFirstApp();
                }
                return;
            }

            // An entered query hides the grid without clearing drawer mode.
            // Its non-consuming compositor shortcut must not also launch a
            // stale app while the focused field accepts a search result.
            if (drawerPanel.drawerActive)
                drawerLoader.item?.handleKey(key);
        }

        function handleOverviewClosed() {
            overviewHydrateTimer.stop();
            focusGrabDelay.stop();
            panelWindow.entranceShown = false;
            searchWidget.disableExpandAnimation();
            overviewScope.dontAutoCancelSearch = false;
            GlobalFocusGrab.dismiss();
            GlobalStates.overviewDrawerMode = false;
            contentReleaseTimer.restart();
        }

        function handleOverviewOpened() {
            contentReleaseTimer.stop();
            const drawerMode = GlobalStates.overviewDrawerMode;
            panelWindow.targetOverviewReady = !drawerMode;
            panelWindow.targetDrawerReady = drawerMode;
            const alreadyReady = drawerMode
                ? (drawerLoader.status === Loader.Ready)
                : (overviewLoader.status === Loader.Ready);
            if (Appearance.reduceMotion || alreadyReady) {
                overviewHydrateTimer.stop();
                panelWindow.overviewContentReady = panelWindow.targetOverviewReady;
                panelWindow.drawerContentReady = panelWindow.targetDrawerReady;
            } else {
                overviewHydrateTimer.restart();
            }
            panelWindow.entranceShown = true;
            if (!overviewScope.dontAutoCancelSearch) {
                if (searchWidget.displayedText.length > 0) {
                    searchWidget.setSearchingText(searchWidget.displayedText);
                    searchWidget.focusFirstItem();
                } else {
                    searchWidget.cancelSearch();
                }
            }
            focusGrabDelay.restart();
        }

        Component.onCompleted: {
            if (GlobalStates.overviewOpen) {
                panelWindow.handleOverviewOpened();
                if (overviewScope.pendingSearchingText.length > 0)
                    overviewScope.searchRequested(overviewScope.pendingSearchingText, overviewScope.pendingFocusFirstItem);
            }
        }

        Connections {
            target: overviewScope
            function onSearchRequested(text, focusFirst) {
                panelWindow.setSearchingText(text);
                if (focusFirst)
                    searchWidget.focusFirstItem();
                overviewScope.pendingSearchingText = "";
                overviewScope.pendingFocusFirstItem = false;
            }
        }

        Column {
            id: columnLayout
            visible: true
            opacity: reveal.progress
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
            }
            spacing: -8

            transform: Translate { y: (reveal.progress - 1) * 14 }

            Keys.onPressed: event => {
                // Drawer keys are handled by the compositor shortcuts below.
                // Do not also treat Left/Right as workspace navigation when the
                // same non-consuming event reaches the focused search field.
                if (GlobalStates.overviewDrawerMode) {
                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                            || event.key === Qt.Key_Up || event.key === Qt.Key_Down
                            || event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                            || event.key === Qt.Key_Escape)
                        event.accepted = true;
                    return;
                }

                if (event.key === Qt.Key_Escape) {
                    GlobalStates.overviewOpen = false;
                } else if (event.key === Qt.Key_Left) {
                    if (!panelWindow.searchingText)
                        HyprlandDispatch.dispatch("workspace r-1");
                } else if (event.key === Qt.Key_Right) {
                    if (!panelWindow.searchingText)
                        HyprlandDispatch.dispatch("workspace r+1");
                }
            }

            SearchWidget {
                id: searchWidget
                availableHeight: panelWindow.height
                anchors.horizontalCenter: parent.horizontalCenter
                Synchronizer on searchingText {
                    property alias source: panelWindow.searchingText
                }
            }

            PanelTransition {
                id: overviewContentFade
                open: overviewLoader.status === Loader.Ready && GlobalStates.overviewOpen
                enterDuration: 135
                exitDuration: 0
            }

            PageLoadingSkeleton {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(panelWindow.width - 64, 720)
                height: 240
                compact: true
                cardCount: 2
                visible: GlobalStates.overviewOpen
                    && (Config?.options.overview.enable ?? true)
                    && !drawerPanel.visible
                    && !GlobalStates.overviewDrawerMode
                    && searchWidget.displayedText === ""
                    && (!panelWindow.overviewContentReady || overviewContentFade.progress < 1)
            }

            Loader {
                id: overviewLoader
                anchors.horizontalCenter: parent.horizontalCenter
                width: item?.implicitWidth ?? 0
                height: item?.implicitHeight ?? 0
                asynchronous: true
                opacity: GlobalStates.overviewOpen ? overviewContentFade.progress : 1
                active: panelWindow.overviewContentReady
                    && (Config?.options.overview.enable ?? true)
                sourceComponent: OverviewWidget {
                    screen: panelWindow.screen
                    windowQuery: overviewScope.windowFilterQuery
                    visible: reveal.mapped && !drawerPanel.visible && searchWidget.displayedText == ""
                }
            }
        }

        // ── Drawer app list (slides up below search bar when drawer mode is on) ─────
        Item {
            id: drawerPanel
            // The search results own input and visibility as soon as typing begins.
            visible: panelWindow.visible && drawerReveal.mapped && searchWidget.displayedText === ""
            enabled: drawerActive
            opacity: drawerReveal.progress

            anchors {
                top: columnLayout.bottom
                topMargin: 8
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }

            readonly property bool drawerActive: GlobalStates.overviewOpen
                                                 && GlobalStates.overviewDrawerMode
                                                 && searchWidget.displayedText == ""

            PanelTransition {
                id: drawerReveal
                open: drawerPanel.drawerActive
                enterDuration: reveal.enterDuration
                exitDuration: reveal.exitDuration
            }
            transform: Translate { y: (1 - drawerReveal.progress) * 18 }

            onDrawerActiveChanged: {
                if (!drawerActive) return
                panelWindow.drawerContentReady = true
                Qt.callLater(() => {
                    if (drawerPanel.drawerActive) drawerLoader.item?.activateFirstApp()
                })
            }

            PanelTransition {
                id: drawerContentFade
                open: drawerLoader.status === Loader.Ready && drawerPanel.drawerActive
                enterDuration: 135
                exitDuration: 0
            }

            PageLoadingSkeleton {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 48, 860)
                height: Math.min(parent.height - 24, 340)
                compact: true
                cardCount: 3
                visible: drawerPanel.drawerActive
                    && (!panelWindow.drawerContentReady || drawerContentFade.progress < 1)
            }

            Loader {
                id: drawerLoader
                anchors.fill: parent
                asynchronous: true
                opacity: drawerPanel.drawerActive ? drawerContentFade.progress : 1
                active: panelWindow.drawerContentReady
                onLoaded: {
                    if (drawerPanel.drawerActive)
                        item?.activateFirstApp()
                }
                sourceComponent: DrawerAppList {
                    onAppLaunched: GlobalStates.overviewOpen = false
                    closeAction: () => GlobalStates.overviewOpen = false
                    returnToSearchAction: () => {
                        GlobalStates.overviewDrawerMode = false
                        Qt.callLater(() => searchWidget.focusSearchInput())
                    }
                }
            }
        }

        GlobalShortcut {
            name: "overviewDrawerLeft"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Left)
        }
        GlobalShortcut {
            name: "overviewDrawerRight"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Right)
        }
        GlobalShortcut {
            name: "overviewDrawerUp"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Up)
        }
        GlobalShortcut {
            name: "overviewDrawerDown"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Down)
        }
        GlobalShortcut {
            name: "overviewDrawerActivate"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Return)
        }
        GlobalShortcut {
            name: "overviewDrawerEscape"
            onPressed: panelWindow.routeDrawerKey(Qt.Key_Escape)
        }
    }
    }

    // The overview surface only exists on its target output. Give every other
    // output a transparent click catcher while the drawer is open so an
    // outside click dismisses it without making pointer focus changes do so.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: outsideDismissWindow
            required property ShellScreen modelData
            readonly property string screenName: modelData?.name ?? ""
            readonly property bool dismissActive: GlobalStates.overviewOpen
                && GlobalStates.overviewDrawerMode
                && screenName !== GlobalStates.overviewScreen

            screen: modelData
            visible: dismissActive
            exclusiveZone: 0
            color: "transparent"

            WlrLayershell.namespace: "quickshell:overviewDismiss"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Rectangle {
                id: outsideInputSurface
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.001)

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    onClicked: {
                        GlobalStates.overviewOpen = false;
                    }
                }
            }
        }
    }

    function toggleNormalOverview(preferredScreen = "") {
        if (GlobalStates.overviewOpen) {
            GlobalStates.overviewOpen = false;
            return;
        }

        GlobalStates.overviewDrawerMode = false;
        overviewScope.prepareTargetScreen(preferredScreen);
        GlobalStates.overviewOpen = true;
    }

    function openNormalOverview(preferredScreen = "") {
        GlobalStates.overviewDrawerMode = false;
        overviewScope.prepareTargetScreen(preferredScreen);
        GlobalStates.overviewOpen = true;
    }

    function toggleClipboard() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        GlobalStates.overviewDrawerMode = false;
        overviewScope.dontAutoCancelSearch = true;
        overviewScope.requestSearch(Config.options.search.prefix.clipboard);
        GlobalStates.overviewOpen = true;
    }

    function toggleEmojis() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        GlobalStates.overviewDrawerMode = false;
        overviewScope.dontAutoCancelSearch = true;
        overviewScope.requestSearch(Config.options.search.prefix.emojis);
        GlobalStates.overviewOpen = true;
    }

    function toggleSearchAfterSuperRelease() {
        if (!GlobalStates.superReleaseMightTrigger) {
            GlobalStates.superReleaseMightTrigger = true;
            return;
        }
        overviewScope.toggleNormalOverview();
    }

    IpcHandler {
        target: "search"

        function toggle() {
            overviewScope.toggleNormalOverview();
        }
        function query(text: string) {
            overviewScope.dontAutoCancelSearch = true;
            overviewScope.requestSearch(text);
            overviewScope.openNormalOverview();
        }
        function windowsQuery(text: string) {
            overviewScope.windowFilterQuery = text;
            overviewScope.requestSearch("");
            overviewScope.openNormalOverview();
        }
        function windowMatches(): string {
            return JSON.stringify(HyprlandData.windowList.map(w => ({address:w.address, title:w.title, class:w.class, workspace:w.workspace.id})));
        }
        function toggleOnScreen(screenName: string) {
            overviewScope.toggleNormalOverview(screenName);
        }
        function workspacesToggle() {
            overviewScope.toggleNormalOverview();
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            overviewScope.openNormalOverview();
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: Translation.tr("Toggles search on press")

        onPressed: overviewScope.toggleNormalOverview()
    }
    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: Translation.tr("Closes overview on press")

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: Translation.tr("Toggles overview on press")

        onPressed: overviewScope.toggleNormalOverview()
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: Translation.tr("Toggles search on release")

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            overviewScope.toggleSearchAfterSuperRelease();
        }
    }
    GlobalShortcut {
        name: "searchToggleIfTap"
        description: Translation.tr("Toggles search when a Super release was not interrupted")

        onPressed: {
            overviewScope.toggleSearchAfterSuperRelease();
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: Translation.tr("Interrupts possibility of search being toggled on release. ") + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: Translation.tr("Toggle clipboard query on overview widget")

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: Translation.tr("Toggle emoji query on overview widget")

        onPressed: {
            overviewScope.toggleEmojis();
        }
    }
}
