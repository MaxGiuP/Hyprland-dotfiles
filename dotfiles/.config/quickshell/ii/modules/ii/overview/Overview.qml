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
    property string savedSearchText: ""
    // Keep the launcher surface warm. Recreating the PanelWindow, app model and
    // icon delegates on every open made the drawer feel unresponsive.
    property bool panelLoaded: true
    property string targetScreenName: ""
    property bool targetScreenPrepared: false
    property var panelWindowsByScreen: ({})
    signal searchRequested(string text, bool focusFirst)

    function registerPanelWindow(name, win) {
        if (!name)
            return;
        const next = Object.assign({}, overviewScope.panelWindowsByScreen);
        next[name] = win;
        overviewScope.panelWindowsByScreen = next;
    }

    function unregisterPanelWindow(name, win) {
        if (!name || overviewScope.panelWindowsByScreen[name] !== win)
            return;
        const next = Object.assign({}, overviewScope.panelWindowsByScreen);
        delete next[name];
        overviewScope.panelWindowsByScreen = next;
    }

    function activePanelWindow() {
        return overviewScope.panelWindowsByScreen[GlobalStates.overviewScreen]
            ?? overviewScope.panelWindowsByScreen[overviewScope.targetScreenName]
            ?? null;
    }

    function requestSearch(text, focusFirst = true) {
        overviewScope.pendingSearchingText = text;
        overviewScope.pendingFocusFirstItem = focusFirst;
        overviewScope.savedSearchText = text;
        overviewScope.searchRequested(text, focusFirst);
    }

    function prepareTargetScreen(preferredScreen = "") {
        const resolvedName = GlobalStates.resolvedOverviewScreen(preferredScreen);
        overviewScope.targetScreenName = resolvedName;
        GlobalStates.overviewScreen = resolvedName;
        overviewScope.targetScreenPrepared = true;
    }

    readonly property string superSearchRuntimeDir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/hyprland-super-search`
    property string superSearchCmdPath: ""
    property string lastSuperSearchSeq: ""

    Process {
        id: overviewReadyMarkerProc
        running: true
        command: ["sh", "-c", "dir=\"${XDG_RUNTIME_DIR:-/tmp}/hyprland-super-search\" && mkdir -p \"$dir\" && : > \"$dir/cmd\" && printf '%s\\n' \"$PPID\" > \"$dir/qs-pid\""]
        onExited: exitCode => {
            if (exitCode === 0)
                overviewScope.superSearchCmdPath = `${overviewScope.superSearchRuntimeDir}/cmd`;
        }
    }

    FileView {
        id: superSearchCmdView
        path: overviewScope.superSearchCmdPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const raw = (superSearchCmdView.text() || "").trim();
            if (!raw)
                return;
            const parts = raw.split("\t");
            const seq = parts[0] || "";
            const op = parts[1] || "";
            const screenName = parts[2] || "";
            if (!seq || seq === overviewScope.lastSuperSearchSeq)
                return;
            overviewScope.lastSuperSearchSeq = seq;
            if (op === "prewarm") {
                if (!GlobalStates.overviewOpen && screenName.length > 0)
                    overviewScope.prepareTargetScreen(screenName);
            } else if (op === "toggle") {
                overviewScope.toggleNormalOverview(screenName);
            }
        }
    }

    Variants {
        id: overviewPanels
        model: overviewScope.panelLoaded ? Quickshell.screens : []

        PanelWindow {
            id: panelWindow
            required property ShellScreen modelData
            readonly property string screenName: modelData?.name ?? ""
            readonly property bool openOnThisScreen: GlobalStates.overviewOpen
                && GlobalStates.overviewScreen === panelWindow.screenName
            property bool layoutMotionArmed: false
            screen: modelData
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
                enterDuration: 85
                exitDuration: 90
            }
            visible: reveal.mapped

            WlrLayershell.namespace: "quickshell:overview"
            WlrLayershell.layer: WlrLayer.Top
            // The drawer is keyboard-first: it must receive the next arrow key
            // without requiring a pointer click or hover to claim the surface.
            WlrLayershell.keyboardFocus: panelWindow.openOnThisScreen
                ? WlrKeyboardFocus.Exclusive
                : WlrKeyboardFocus.None
            color: "transparent"

            mask: Region {
                item: !panelWindow.openOnThisScreen ? null
                    : GlobalStates.overviewDrawerMode ? overviewFullMask
                    : columnLayout
            }

            // Background click closes the overview/drawer
            MouseArea {
                anchors.fill: parent
                enabled: panelWindow.openOnThisScreen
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
                    if (panelWindow.openOnThisScreen) {
                        searchWidget.focusSearchInput();
                        panelWindow.syncFocusGrab();
                    }
                }
            }
            Timer {
                id: layoutMotionArmTimer
                interval: 60
                repeat: false
                onTriggered: {
                    if (panelWindow.openOnThisScreen)
                        panelWindow.layoutMotionArmed = true;
                }
            }
            Timer {
                id: startupPrewarmTimer
                interval: 350
                running: true
                repeat: false
                onTriggered: {
                    if (Config?.options.overview.enable ?? true) {
                        panelWindow.targetOverviewReady = true;
                        panelWindow.overviewContentReady = true;
                    }
                }
            }
            Timer {
                id: overviewHydrateTimer
                interval: 16
                repeat: false
                onTriggered: {
                    if (panelWindow.openOnThisScreen) {
                        panelWindow.overviewContentReady = panelWindow.targetOverviewReady;
                        panelWindow.drawerContentReady = panelWindow.targetDrawerReady;
                    }
                }
            }
            Timer {
                id: contentReleaseTimer
                interval: 60000
                repeat: false
                onTriggered: {
                    if (!panelWindow.openOnThisScreen) {
                        panelWindow.drawerContentReady = false;
                        panelWindow.targetDrawerReady = false;
                        if (!(Config?.options.overview.enable ?? true)) {
                            panelWindow.overviewContentReady = false;
                            panelWindow.targetOverviewReady = false;
                        }
                    }
                }
            }

            onOpenOnThisScreenChanged: {
                if (panelWindow.openOnThisScreen) {
                    overviewScope.targetScreenPrepared = false;
                    panelWindow.handleOverviewOpened();
                } else {
                    layoutMotionArmTimer.stop();
                    panelWindow.layoutMotionArmed = false;
                    if (panelWindow.entranceShown)
                        panelWindow.handleOverviewClosed();
                    else
                        GlobalFocusGrab.removeDismissable(panelWindow);
                }
            }

            Connections {
                target: GlobalStates
                function onOverviewDrawerModeChanged() {
                    if (!panelWindow.openOnThisScreen) {
                        panelWindow.syncFocusGrab();
                        return;
                    }
                    if (GlobalStates.overviewDrawerMode) {
                        panelWindow.drawerContentReady = true;
                        if (searchWidget.displayedText.length > 0)
                            searchWidget.setSearchingText("");
                    } else {
                        panelWindow.overviewContentReady = true;
                    }
                    panelWindow.syncFocusGrab();
                }
            }

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    if (panelWindow.openOnThisScreen)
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
                if (panelWindow.openOnThisScreen && !GlobalStates.overviewDrawerMode)
                    GlobalFocusGrab.addDismissable(panelWindow);
            }

            function routeDrawerKey(key) {
                if (!panelWindow.openOnThisScreen)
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
                layoutMotionArmTimer.stop();
                panelWindow.layoutMotionArmed = false;
                panelWindow.entranceShown = false;
                searchWidget.disableExpandAnimation();
                GlobalFocusGrab.removeDismissable(panelWindow);
                if (!GlobalStates.overviewOpen) {
                    overviewScope.dontAutoCancelSearch = false;
                    GlobalFocusGrab.dismiss();
                    GlobalStates.overviewDrawerMode = false;
                }
                contentReleaseTimer.restart();
            }

            function handleOverviewOpened() {
                contentReleaseTimer.stop();
                layoutMotionArmTimer.stop();
                panelWindow.layoutMotionArmed = false;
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
                if (overviewScope.pendingSearchingText.length > 0) {
                    panelWindow.setSearchingText(overviewScope.pendingSearchingText);
                    if (overviewScope.pendingFocusFirstItem)
                        searchWidget.focusFirstItem();
                    overviewScope.pendingSearchingText = "";
                    overviewScope.pendingFocusFirstItem = false;
                } else if (!overviewScope.dontAutoCancelSearch) {
                    if (overviewScope.savedSearchText.length > 0) {
                        searchWidget.setSearchingText(overviewScope.savedSearchText);
                        searchWidget.focusFirstItem();
                    } else {
                        searchWidget.cancelSearch();
                    }
                }
                panelWindow.entranceShown = true;
                searchWidget.focusSearchInput();
                focusGrabDelay.restart();
                layoutMotionArmTimer.restart();
            }

            Component.onCompleted: {
                overviewScope.registerPanelWindow(panelWindow.screenName, panelWindow);
                if (panelWindow.openOnThisScreen)
                    panelWindow.handleOverviewOpened();
            }

            Component.onDestruction: {
                GlobalFocusGrab.removeDismissable(panelWindow);
                overviewScope.unregisterPanelWindow(panelWindow.screenName, panelWindow);
            }

            Connections {
                target: overviewScope
                function onSearchRequested(text, focusFirst) {
                    if (!panelWindow.openOnThisScreen)
                        return;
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
                opacity: panelWindow.openOnThisScreen ? (0.55 + 0.45 * reveal.progress) : reveal.progress
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    top: parent.top
                }
                spacing: -8

                transform: Translate { y: Math.round((reveal.progress - 1) * 8) }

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
                    panelOpen: panelWindow.openOnThisScreen
                    animateLayout: panelWindow.layoutMotionArmed
                    availableHeight: panelWindow.height
                    anchors.horizontalCenter: parent.horizontalCenter
                    onDisplayedTextChanged: {
                        if (panelWindow.openOnThisScreen)
                            overviewScope.savedSearchText = searchWidget.displayedText;
                    }
                    Synchronizer on searchingText {
                        property alias source: panelWindow.searchingText
                    }
                }

                Item {
                    id: overviewContentSlot
                    readonly property bool shouldShow: (Config?.options.overview.enable ?? true)
                        && !drawerPanel.visible
                        && !GlobalStates.overviewDrawerMode
                        && searchWidget.displayedText === ""
                    visible: shouldShow
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: overviewLoader.status === Loader.Ready
                        ? (overviewLoader.item?.implicitWidth ?? 0)
                        : Math.min(panelWindow.width - 64, 720)
                    height: overviewLoader.status === Loader.Ready
                        ? (overviewLoader.item?.implicitHeight ?? 0)
                        : 240

                    PageLoadingSkeleton {
                        anchors.fill: parent
                        compact: true
                        cardCount: 2
                        visible: overviewContentSlot.shouldShow && overviewLoader.status !== Loader.Ready
                    }

                    Loader {
                        id: overviewLoader
                        anchors.centerIn: parent
                        width: item?.implicitWidth ?? 0
                        height: item?.implicitHeight ?? 0
                        asynchronous: true
                        active: panelWindow.overviewContentReady
                            && (Config?.options.overview.enable ?? true)
                        sourceComponent: OverviewWidget {
                            screen: panelWindow.screen
                            panelOpen: panelWindow.openOnThisScreen
                            motionArmed: panelWindow.layoutMotionArmed
                            windowQuery: overviewScope.windowFilterQuery
                            visible: overviewContentSlot.shouldShow
                        }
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

                readonly property bool drawerActive: panelWindow.openOnThisScreen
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

                PageLoadingSkeleton {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 48, 860)
                    height: Math.min(parent.height - 24, 340)
                    compact: true
                    cardCount: 3
                    visible: drawerPanel.drawerActive && drawerLoader.status !== Loader.Ready
                }

                Loader {
                    id: drawerLoader
                    anchors.fill: parent
                    asynchronous: true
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
        }
    }

    GlobalShortcut {
        name: "overviewDrawerLeft"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Left)
    }
    GlobalShortcut {
        name: "overviewDrawerRight"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Right)
    }
    GlobalShortcut {
        name: "overviewDrawerUp"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Up)
    }
    GlobalShortcut {
        name: "overviewDrawerDown"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Down)
    }
    GlobalShortcut {
        name: "overviewDrawerActivate"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Return)
    }
    GlobalShortcut {
        name: "overviewDrawerEscape"
        onPressed: overviewScope.activePanelWindow()?.routeDrawerKey(Qt.Key_Escape)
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
        overviewScope.prepareTargetScreen();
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
        overviewScope.prepareTargetScreen();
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
