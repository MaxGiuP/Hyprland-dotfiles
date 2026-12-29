import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    readonly property bool permanentlyPinned: Boolean(Config.options?.sidebar?.keepLeftSidebarPinned)
    property bool pin: false
    property bool detach: false
    property bool extend: false
    property bool releasingKeyboardFocus: false
    property real sidebarWidth: root.extend ? Appearance.sizes.sidebarWidthExtended : Appearance.sizes.sidebarWidth
    AnimatedValue {
        id: widthTransition
        destination: root.sidebarWidth
        enabled: root.sidebarContentRequired && !root.detach
        duration: Appearance.reduceMotion ? 0 : 210
        easing.type: Easing.OutCubic
    }
    readonly property real effectiveSidebarWidth: widthTransition.ready ? widthTransition.value : root.sidebarWidth
    readonly property bool widthAnimating: Math.abs(root.effectiveSidebarWidth - root.sidebarWidth) > 0.5
    property Item sidebarContent: null
    property var sidebarIncubator: null
    property string pendingSurfaceRequest: ""
    property var calculatorState: null
    // Match the right sidebar: keep the skeleton until the first page and the
    // telemetry strip have finished loading, then crossfade once. The reveal
    // stays latched for the content's lifetime so quick reopens never flash.
    property Item sidebarContentPageLoader: null
    property Item sidebarContentStripLoader: null
    property bool sidebarContentRevealed: false
    readonly property bool sidebarContentSettled: root.sidebarContent !== null
        && root.loaderSettled(root.sidebarContentPageLoader)
        && root.loaderSettled(root.sidebarContentStripLoader)
    onSidebarContentSettledChanged: if (sidebarContentSettled) root.sidebarContentRevealed = true
    PanelTransition {
        id: leftContentFade
        open: root.sidebarContent !== null && root.sidebarContentRevealed
        enterDuration: 150
        exitDuration: 0
    }
    // Keep unsent drafts in memory across idle content releases.
    property var sidebarDrafts: ({})
    // Read the window/screen scope of the reparented content, not the global
    // flyout flag or the delayed unmap/animation lifetime.
    readonly property bool panelActive: sidebarContent?.parent?.panelActive ?? false
    readonly property bool sidebarContentRequired: GlobalStates.sidebarLeftOpen || root.detach || root.pin
    property var panelWindowsByScreen: ({})
    property var pinnedWindowsByScreen: ({})
    property string pinnedScreenName: ""
    Binding {
        target: GlobalStates
        property: "pinnedSidebarLeftScreen"
        value: root.pin ? root.pinnedScreenName : ""
    }
    Binding {
        target: GlobalStates
        property: "sidebarLeftDetached"
        value: root.detach
    }
    property string delayedReservationClearScreenName: ""
    readonly property string targetScreenName: GlobalStates.resolvedSidebarLeftScreen()
    readonly property string attachedScreenName: root.pin
        ? (root.pinnedScreenName || root.targetScreenName)
        : root.targetScreenName
    readonly property var targetShellScreen: Quickshell.screens.find(screen => screen.name === root.targetScreenName) ?? Quickshell.screens[0] ?? null

    function registerPanelWindow(screenName, panelWindow) {
        if (!screenName)
            return;

        const nextMap = Object.assign({}, root.panelWindowsByScreen);
        nextMap[screenName] = panelWindow;
        root.panelWindowsByScreen = nextMap;
        root.relocateSidebarContent();
    }

    function unregisterPanelWindow(screenName, panelWindow) {
        if (!screenName)
            return;

        const nextMap = Object.assign({}, root.panelWindowsByScreen);
        if (nextMap[screenName] === panelWindow)
            delete nextMap[screenName];
        root.panelWindowsByScreen = nextMap;
    }

    function registerPinnedWindow(screenName, pinnedWindow) {
        if (!screenName)
            return;

        const nextMap = Object.assign({}, root.pinnedWindowsByScreen);
        nextMap[screenName] = pinnedWindow;
        root.pinnedWindowsByScreen = nextMap;
        root.relocateSidebarContent();
    }

    function unregisterPinnedWindow(screenName, pinnedWindow) {
        if (!screenName)
            return;

        const nextMap = Object.assign({}, root.pinnedWindowsByScreen);
        if (nextMap[screenName] === pinnedWindow)
            delete nextMap[screenName];
        root.pinnedWindowsByScreen = nextMap;
    }

    function pinnedContentParent() {
        return root.panelWindowsByScreen[root.pinnedScreenName]?.contentParent ?? null;
    }

    function attachedContentParent() {
        return root.pin
            ? root.pinnedContentParent()
            : (root.panelWindowsByScreen[root.attachedScreenName]?.contentParent ?? null);
    }

    function detachedContentParent() {
        return detachedSidebarWindow.contentParent ?? null;
    }

    function relocateSidebarContent() {
        if (!root.sidebarContent)
            return;

        const targetParent = root.detach
            ? root.detachedContentParent()
            : root.attachedContentParent();

        if (!targetParent)
            return;

        if (root.sidebarContent.parent !== targetParent)
            root.sidebarContent.parent = targetParent;
    }

    function loaderSettled(loader) {
        if (!loader)
            return true;
        if (loader.status === Loader.Loading)
            return false;
        return !(loader.item && loader.item.status === Loader.Loading);
    }

    function findChildByObjectName(item, name) {
        const kids = item?.children ?? [];
        for (let i = 0; i < kids.length; ++i) {
            const kid = kids[i];
            if (kid?.objectName === name)
                return kid;
            const found = root.findChildByObjectName(kid, name);
            if (found)
                return found;
        }
        return null;
    }

    function adoptSidebarContent(item) {
        root.sidebarContentRevealed = false;
        root.sidebarContentPageLoader = root.findChildByObjectName(item, "sidebarPageLoader");
        root.sidebarContentStripLoader = root.findChildByObjectName(item, "agentProcessBarLoader");
        item.opacity = Qt.binding(() => root.sidebarContentRequired ? leftContentFade.progress : 1);
        root.sidebarContent = item;
        if (Appearance.reduceMotion || root.sidebarContentSettled)
            root.sidebarContentRevealed = true;
        else
            sidebarRevealFallbackTimer.restart();
    }

    function finishSidebarIncubation(inc) {
        if (root.sidebarIncubator !== inc) {
            if (inc && inc.object)
                inc.object.destroy();
            return;
        }
        root.sidebarIncubator = null;
        if (inc.status !== Component.Ready || !inc.object)
            return;
        if (!root.sidebarContentRequired && !(typeof QuickAgent !== "undefined" && QuickAgent && QuickAgent.liveVoiceActive)) {
            inc.object.destroy();
            return;
        }
        const item = inc.object;
        root.adoptSidebarContent(item);
        root.relocateSidebarContent();
        if (root.pendingSurfaceRequest.length > 0) {
            const req = root.pendingSurfaceRequest;
            root.pendingSurfaceRequest = "";
            if (item.selectSurface)
                item.selectSurface(req);
        } else if (GlobalStates.sidebarLeftTabRequest === "events" || GlobalStates.sidebarLeftTabRequest === "activity") {
            if (item.selectSurface)
                item.selectSurface(GlobalStates.sidebarLeftTabRequest);
        }
        if (GlobalStates.sidebarLeftOpen)
            Qt.callLater(root.focusSidebarContent);
    }

    function ensureSidebarContent(immediate = false) {
        if (root.sidebarContent) {
            root.relocateSidebarContent();
            return;
        }
        if (immediate) {
            if (root.sidebarIncubator) {
                root.sidebarIncubator.forceCompletion();
                return;
            }
            const item = sidebarContentComponent.createObject(null, {
                "scopeRoot": root,
            });
            if (!item)
                return;
            root.adoptSidebarContent(item);
            root.relocateSidebarContent();
            return;
        }
        if (root.sidebarIncubator)
            return;
        const inc = sidebarContentComponent.incubateObject(null, {
            "scopeRoot": root,
        }, Qt.Asynchronous);
        if (!inc)
            return;
        root.sidebarIncubator = inc;
        if (inc.status === Component.Ready) {
            root.finishSidebarIncubation(inc);
        } else if (inc.status === Component.Error) {
            root.sidebarIncubator = null;
        } else {
            inc.onStatusChanged = function(status) {
                if (status === Component.Ready || status === Component.Error)
                    root.finishSidebarIncubation(inc);
            };
        }
    }

    function releaseSidebarContent() {
        if (root.sidebarContentRequired || !root.sidebarContent)
            return;
        if (typeof QuickAgent !== "undefined" && QuickAgent && QuickAgent.liveVoiceActive)
            return;
        const windows = Object.values(root.panelWindowsByScreen || {});
        if (windows.some(w => w && w.visible) || detachedSidebarWindow.visible) {
            sidebarContentReleaseTimer.restart();
            return;
        }

        const oldContent = root.sidebarContent;
        sidebarRevealFallbackTimer.stop();
        root.sidebarContentRevealed = false;
        root.sidebarContent = null;
        root.sidebarContentPageLoader = null;
        root.sidebarContentStripLoader = null;
        oldContent.destroy();
    }

    function syncSidebarContent() {
        if (root.sidebarContentRequired) {
            sidebarContentReleaseTimer.stop();
            if (root.sidebarContent) {
                root.relocateSidebarContent();
            } else if (Appearance.reduceMotion || root.detach || root.permanentlyPinned) {
                leftHydrateDelayTimer.stop();
                root.ensureSidebarContent(false);
            } else if (!leftHydrateDelayTimer.running && !root.sidebarIncubator) {
                leftHydrateDelayTimer.restart();
            }
        } else {
            leftHydrateDelayTimer.stop();
            leftHydrateSettleTimer.stop();
            root.pendingSurfaceRequest = "";
            if (root.sidebarIncubator) {
                root.sidebarIncubator = null;
            }
            sidebarContentReleaseTimer.restart();
        }
    }

    function focusSidebarContent() {
        if (root.sidebarContent?.focusActiveItem) {
            root.sidebarContent.focusActiveItem();
        } else if (root.sidebarContent?.forceActiveFocus) {
            root.sidebarContent.forceActiveFocus();
        }
    }

    function releaseFocus() {
        root.releasingKeyboardFocus = true;
        keyboardFocusReleaseTimer.restart();
        if (typeof QuickAgent !== "undefined" && QuickAgent)
            QuickAgent.liveInputRequested = false;
        const windows = Object.values(root.panelWindowsByScreen || {});
        for (let i = 0; i < windows.length; ++i) {
            if (windows[i])
                GlobalFocusGrab.removeDismissable(windows[i]);
        }
        if (root.sidebarContent)
            root.sidebarContent.focus = false;
    }

    function closeSidebar() {
        if (root.permanentlyPinned) {
            root.releaseFocus();
            root.syncPermanentPin();
            return;
        }
        root.schedulePinnedReservationClear(root.pinnedScreenName);
        root.pin = false;
        root.pinnedScreenName = "";
        GlobalStates.closeSidebarLeft();
    }

    function syncPermanentPin() {
        if (!root.permanentlyPinned)
            return;
        if (root.detach)
            root.detach = false;
        const targetScreen = root.pinnedScreenName
            || GlobalStates.sidebarLeftScreen
            || GlobalStates.resolvedSidebarLeftScreen();
        if (!targetScreen)
            return;
        if (!root.pin || root.pinnedScreenName !== targetScreen || !GlobalStates.sidebarLeftOpen)
            root.pinToScreen(targetScreen);
    }

    function unpinSidebar(keepOpen = true) {
        const screenName = root.pinnedScreenName || root.targetScreenName || GlobalStates.resolvedSidebarLeftScreen();
        if (Config.options?.sidebar?.keepLeftSidebarPinned)
            Config.options.sidebar.keepLeftSidebarPinned = false;
        if (!root.pin && !root.pinnedScreenName)
            return;
        root.schedulePinnedReservationClear(screenName);
        root.pin = false;
        root.pinnedScreenName = "";
        if (keepOpen && screenName)
            GlobalStates.openSidebarLeft(screenName);
    }

    function togglePin() {
        if (root.pin || root.permanentlyPinned) {
            root.unpinSidebar(true);
            return;
        }
        if (!root.detach && !GlobalStates.sidebarLeftOpen) {
            GlobalStates.resolveSidebarLeftTarget("", screen => root.pinToScreen(screen));
            return;
        }
        const screenName = root.targetScreenName || GlobalStates.resolvedSidebarLeftScreen();

        if (root.detach) {
            root.detach = false;
            GlobalStates.openSidebarLeft(screenName);
        }

        root.publishPinnedReservation(screenName);
        root.pinnedScreenName = screenName;
        root.pin = true;
        GlobalStates.openSidebarLeft(screenName);
    }

    function pinToScreen(screenName) {
        screenName = GlobalStates.resolvedSidebarLeftScreen(screenName);
        if (!screenName)
            return;

        if (root.detach)
            root.detach = false;

        root.publishPinnedReservation(screenName);
        root.pinnedScreenName = screenName;
        root.pin = true;
        GlobalStates.openSidebarLeft(screenName);
    }

    function restoreSidebarScreen() {
        if (!GlobalStates.sidebarLeftOpen)
            return;

        const previous = root.pin ? root.pinnedScreenName : GlobalStates.sidebarLeftScreen;
        const available = GlobalStates.resolvedSidebarLeftScreen(previous);
        if (!available || available === previous)
            return;

        if (root.pin)
            root.pinToScreen(available);
        else
            GlobalStates.openSidebarLeft(available);
    }

    function toggleDetach() {
        if (!root.detach && Config.options?.sidebar?.keepLeftSidebarPinned)
            Config.options.sidebar.keepLeftSidebarPinned = false;
        root.detach = !root.detach;
    }

    function toggleExtend() {
        root.extend = !root.extend;
    }

    function reservationWidth() {
        return root.sidebarWidth + Appearance.sizes.hyprlandGapsOut;
    }

    function publishPinnedReservation(screenName) {
        if (!screenName)
            return;

        if (reservationReleaseTimer.running && root.delayedReservationClearScreenName === screenName)
            reservationReleaseTimer.stop();
        root.delayedReservationClearScreenName = "";
        GlobalStates.setSidebarLeftPinnedReservation(screenName, root.reservationWidth());
    }

    function schedulePinnedReservationClear(screenName) {
        if (!screenName)
            return;

        root.delayedReservationClearScreenName = screenName;
        reservationReleaseTimer.restart();
    }

    function syncPinnedReservation() {
        const knownScreens = new Set([
            ...Object.keys(GlobalStates.sidebarLeftPinnedReservationByScreen ?? {}),
            root.pinnedScreenName,
            root.delayedReservationClearScreenName,
            root.targetScreenName,
        ].filter(Boolean));

        for (const screenName of knownScreens) {
            if (root.pin && GlobalStates.sidebarLeftOpen && screenName === root.pinnedScreenName) {
                root.publishPinnedReservation(screenName);
            } else if (reservationReleaseTimer.running && screenName === root.delayedReservationClearScreenName) {
                GlobalStates.setSidebarLeftPinnedReservation(screenName, root.reservationWidth());
            } else {
                GlobalStates.clearSidebarLeftPinnedReservation(screenName);
            }
        }
    }

    Timer {
        id: keyboardFocusReleaseTimer
        interval: 750
        repeat: false
        onTriggered: root.releasingKeyboardFocus = false
    }

    Timer {
        id: reservationReleaseTimer
        interval: Appearance.reduceMotion ? 0 : 140
        repeat: false
        onTriggered: {
            if (root.delayedReservationClearScreenName.length > 0) {
                GlobalStates.clearSidebarLeftPinnedReservation(root.delayedReservationClearScreenName);
                root.delayedReservationClearScreenName = "";
            }
        }
    }

    Timer {
        id: leftHydrateDelayTimer
        // Fallback only: normal hydration starts once the slide has settled
        // (see hydrateAfterSlide), so content creation never stalls the
        // final frames of the opening animation.
        interval: 420
        repeat: false
        onTriggered: {
            if (root.sidebarContentRequired)
                root.ensureSidebarContent(false);
        }
    }

    Timer {
        id: leftHydrateSettleTimer
        // Let the compositor present the final slide frame first.
        interval: 32
        repeat: false
        onTriggered: {
            leftHydrateDelayTimer.stop();
            if (root.sidebarContentRequired)
                root.ensureSidebarContent(false);
        }
    }

    function hydrateAfterSlide() {
        if (!root.sidebarContentRequired || root.sidebarContent || root.sidebarIncubator)
            return;
        if (!leftHydrateSettleTimer.running)
            leftHydrateSettleTimer.restart();
    }

    Timer {
        id: sidebarRevealFallbackTimer
        // Never hold the skeleton longer than this if a page stalls.
        interval: 650
        repeat: false
        onTriggered: {
            if (root.sidebarContent)
                root.sidebarContentRevealed = true;
        }
    }

    Timer {
        id: sidebarContentReleaseTimer
        // Unload cleanly shortly after the close slide finishes unmapping so
        // idle RAM stays low while avoiding mid-exit destruction.
        interval: Appearance.reduceMotion ? 50 : 320
        repeat: false
        onTriggered: root.releaseSidebarContent()
    }

    Connections {
        target: QuickAgent
        function onLiveVoiceActiveChanged() {
            if (!QuickAgent.liveVoiceActive && !root.sidebarContentRequired)
                sidebarContentReleaseTimer.restart();
        }
    }

    Component.onCompleted: {
        root.syncSidebarContent();
        root.syncPinnedReservation();
        Qt.callLater(root.syncPermanentPin);
    }

    onPermanentlyPinnedChanged: {
        if (root.permanentlyPinned)
            Qt.callLater(root.syncPermanentPin);
        else if (root.pin)
            Qt.callLater(() => {
                if (!root.permanentlyPinned && root.pin)
                    root.unpinSidebar(GlobalStates.sidebarLeftOpen);
            });
    }

    Component.onDestruction: {
        const knownScreens = Object.keys(GlobalStates.sidebarLeftPinnedReservationByScreen ?? {});
        for (const screenName of knownScreens)
            GlobalStates.clearSidebarLeftPinnedReservation(screenName);
    }

    onDetachChanged: {
        if (root.detach) {
            root.schedulePinnedReservationClear(root.pinnedScreenName);
            root.pin = false;
            root.pinnedScreenName = "";
        }

        root.syncSidebarContent();
        root.relocateSidebarContent();
        root.syncPinnedReservation();

        if (GlobalStates.sidebarLeftOpen)
            Qt.callLater(root.focusSidebarContent);
    }

    onPinChanged: {
        root.syncSidebarContent();
        root.relocateSidebarContent();
        root.syncPinnedReservation();
    }
    onSidebarContentRequiredChanged: root.syncSidebarContent()
    onTargetScreenNameChanged: root.relocateSidebarContent()
    onPinnedScreenNameChanged: {
        root.relocateSidebarContent();
        root.syncPinnedReservation();
    }
    onExtendChanged: root.syncPinnedReservation()
    onSidebarWidthChanged: root.syncPinnedReservation()

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready)
                Qt.callLater(root.syncPermanentPin);
        }
    }

    Connections {
        target: Quickshell
        function onScreensChanged() {
            Qt.callLater(() => {
                root.restoreSidebarScreen();
                root.syncPermanentPin();
            });
        }
    }

    Connections {
        target: GlobalStates
        function onSidebarLeftScreenChanged() {
            // An explicit click on another bar also moves the pinned reservation.
            if (root.pin && GlobalStates.sidebarLeftScreen)
                root.pinnedScreenName = GlobalStates.sidebarLeftScreen;
        }
        function onSidebarLeftOpenChanged() {
            // Keep the current scroll position and focused editor when pinning.
            if (GlobalStates.sidebarLeftOpen)
                Qt.callLater(root.focusSidebarContent);
            if (!GlobalStates.sidebarLeftOpen && root.pin) {
                if (root.permanentlyPinned) {
                    Qt.callLater(root.syncPermanentPin);
                } else {
                    root.schedulePinnedReservationClear(root.pinnedScreenName);
                    root.pin = false;
                    root.pinnedScreenName = "";
                }
            }
            root.syncPinnedReservation();
        }
    }

    Component {
        id: sidebarContentComponent
        SidebarLeftContent {
            scopeRoot: root
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: screenScope
            required property ShellScreen modelData
            readonly property string screenName: modelData.name
            readonly property real outerGap: Appearance.sizes.hyprlandGapsOut
            property bool pinnedOnThisScreen: !root.detach
                && root.pin
                && screenName === root.pinnedScreenName
            property bool flyoutOpen: !root.detach
                && !root.pin
                && GlobalStates.sidebarLeftOpen
                && screenName === GlobalStates.sidebarLeftScreen
            property bool pinnedWindowOpen: pinnedOnThisScreen
                && GlobalStates.sidebarLeftOpen
            PanelTransition {
                id: reveal
                // Pinning changes the reservation, never the open state.
                open: !root.detach && GlobalStates.sidebarLeftOpen
                    && screenScope.screenName === (root.pin ? root.pinnedScreenName : GlobalStates.sidebarLeftScreen)
                onProgressChanged: {
                    if (open && progress >= 1)
                        root.hydrateAfterSlide();
                }
            }

            PanelWindow {
                id: panelWindow
                screen: screenScope.modelData
                visible: reveal.mapped

                property var contentParent: sidebarLeftContentHost

                function hide() {
                    root.closeSidebar();
                }

                function syncFocusGrab() {
                    GlobalFocusGrab.removeDismissable(panelWindow);
                    GlobalFocusGrab.removePersistent(panelWindow);

                    if (root.detach)
                        return;

                    if (screenScope.pinnedWindowOpen) {
                        GlobalFocusGrab.addPersistent(panelWindow);
                        return;
                    }

                    if (screenScope.flyoutOpen && !QuickAgent.liveVoiceActive)
                        GlobalFocusGrab.addDismissable(panelWindow);
                }

                Component.onCompleted: {
                    root.registerPanelWindow(screenScope.screenName, panelWindow);
                    panelWindow.syncFocusGrab();
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removeDismissable(panelWindow);
                    GlobalFocusGrab.removePersistent(panelWindow);
                    root.unregisterPanelWindow(screenScope.screenName, panelWindow);
                }

                exclusionMode: ExclusionMode.Normal
                exclusiveZone: screenScope.pinnedWindowOpen ? Math.ceil(root.sidebarWidth + screenScope.outerGap) : 0
                implicitWidth: Math.ceil(Math.max(root.sidebarWidth, root.effectiveSidebarWidth) + screenScope.outerGap + Appearance.sizes.elevationMargin)
                implicitHeight: screen?.height ?? 2160
                WlrLayershell.namespace: "quickshell:sidebarLeft"
                WlrLayershell.layer: WlrLayer.Top
                WlrLayershell.keyboardFocus: (reveal.open && !root.releasingKeyboardFocus && (!QuickAgent.liveVoiceActive || Boolean(QuickAgent.liveInputRequested)))
                    ? WlrKeyboardFocus.OnDemand
                    : WlrKeyboardFocus.None
                color: "transparent"

                anchors {
                    top: true
                    left: true
                    bottom: true
                }

                mask: Region {
                    item: reveal.open ? sidebarLeftBackground : null
                }

                Connections {
                    target: screenScope
                    function onFlyoutOpenChanged() {
                        if (screenScope.flyoutOpen) {
                            root.relocateSidebarContent();
                            Qt.callLater(() => {
                                if (!screenScope.flyoutOpen)
                                    return;
                                panelWindow.syncFocusGrab();
                            });
                        } else
                            panelWindow.syncFocusGrab();
                    }
                    function onPinnedWindowOpenChanged() {
                        if (screenScope.pinnedWindowOpen) {
                            root.relocateSidebarContent();
                            Qt.callLater(() => {
                                if (!screenScope.pinnedWindowOpen)
                                    return;
                                panelWindow.syncFocusGrab();
                            });
                        } else
                            panelWindow.syncFocusGrab();
                    }
                }
                Connections {
                    target: QuickAgent
                    function onLiveVoiceActiveChanged() {
                        Qt.callLater(() => panelWindow.syncFocusGrab());
                    }
                }
                Connections {
                    target: root
                    function onPinChanged() {
                        Qt.callLater(() => panelWindow.syncFocusGrab());
                    }
                    function onDetachChanged() {
                        Qt.callLater(() => panelWindow.syncFocusGrab());
                    }
                }
                Connections {
                    target: GlobalFocusGrab
                    function onDismissed() {
                        if (!root.detach && !root.pin)
                            panelWindow.hide();
                    }
                }

                Shortcut {
                    sequence: "Ctrl+O"
                    context: Qt.WindowShortcut
                    enabled: screenScope.flyoutOpen || screenScope.pinnedWindowOpen
                    onActivated: root.toggleExtend()
                }

                Shortcut {
                    sequence: "Ctrl+P"
                    context: Qt.ApplicationShortcut
                    enabled: screenScope.flyoutOpen || screenScope.pinnedWindowOpen
                    onActivated: root.togglePin()
                }

                Shortcut {
                    sequence: "Ctrl+D"
                    context: Qt.WindowShortcut
                    enabled: screenScope.flyoutOpen || screenScope.pinnedWindowOpen
                    onActivated: root.toggleDetach()
                }

                StyledRectangularShadow {
                    target: sidebarLeftBackground
                    radius: sidebarLeftBackground.radius
                }

                Rectangle {
                    id: sidebarLeftBackground
                    readonly property bool panelActive: panelWindow.visible
                        && (screenScope.flyoutOpen || screenScope.pinnedWindowOpen)
                    focus: true
                    x: (width + screenScope.outerGap) * reveal.progress - width
                    // ExclusionMode.Normal already places us inside the bar's work area.
                    // Pinning only changes the left reservation, never the vertical inset.
                    y: screenScope.outerGap
                    width: root.effectiveSidebarWidth
                    height: Math.max(1, parent.height - 2 * screenScope.outerGap)
                    clip: root.widthAnimating
                    color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border
                    radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

                    TapHandler {
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        onPressedChanged: {
                            if (pressed)
                                sidebarLeftBackground.forceActiveFocus();
                        }
                    }

                    Keys.onPressed: (event) => {
                        if (event.key === Qt.Key_Escape) {
                            if (root.permanentlyPinned)
                                root.releaseFocus();
                            else
                                panelWindow.hide();
                        }
                    }

                    SidebarLoadingShell {
                        anchors.fill: parent
                        side: "left"
                        visible: root.sidebarContent === null || (root.sidebarContentRequired && leftContentFade.progress < 1)
                    }

                    // Inset by the border so the content's opaque surface never
                    // paints over the outline or the outer rounded corners.
                    Item {
                        id: sidebarLeftContentHost
                        readonly property bool panelActive: sidebarLeftBackground.panelActive
                        x: sidebarLeftBackground.border.width
                        y: sidebarLeftBackground.border.width
                        width: Math.max(
                            1,
                            (root.widthAnimating
                                ? Math.max(root.sidebarWidth, Appearance.sizes.sidebarWidthExtended)
                                : root.sidebarWidth) - sidebarLeftBackground.border.width * 2
                        )
                        height: Math.max(1, sidebarLeftBackground.height - sidebarLeftBackground.border.width * 2)
                    }
                }
            }

        }
    }

    ApplicationWindow {
        id: detachedSidebarWindow
        visible: root.detach && GlobalStates.sidebarLeftOpen
        flags: Qt.Window | Qt.FramelessWindowHint
        color: "transparent"
        width: root.sidebarWidth
        height: Math.max(600, (root.targetShellScreen?.height ?? 900) - Appearance.sizes.barHeight - Appearance.sizes.hyprlandGapsOut * 2)
        minimumWidth: Appearance.sizes.sidebarWidth
        minimumHeight: 500
        title: Translation.tr("Detached Sidebar")
        property var contentParent: detachedSidebarContentHost

        x: (root.targetShellScreen?.x ?? 0) + Math.round(((root.targetShellScreen?.width ?? width) - width) / 2)
        y: (root.targetShellScreen?.y ?? 0) + Math.round(((root.targetShellScreen?.height ?? height) - height) / 2)

        onVisibleChanged: {
            if (visible) {
                root.relocateSidebarContent();
                Qt.callLater(root.focusSidebarContent);
            }
        }

        Shortcut {
            sequence: "Ctrl+O"
            context: Qt.WindowShortcut
            enabled: detachedSidebarWindow.visible
            onActivated: root.toggleExtend()
        }

        Shortcut {
            sequence: "Ctrl+P"
            context: Qt.WindowShortcut
            enabled: detachedSidebarWindow.visible
            onActivated: root.togglePin()
        }

        Shortcut {
            sequence: "Ctrl+D"
            context: Qt.WindowShortcut
            enabled: detachedSidebarWindow.visible
            onActivated: root.toggleDetach()
        }

        Shortcut {
            sequence: "Escape"
            context: Qt.WindowShortcut
            enabled: detachedSidebarWindow.visible
            onActivated: GlobalStates.closeSidebarLeft()
        }

        Rectangle {
            id: detachedSidebarBackground
            readonly property bool panelActive: detachedSidebarWindow.visible
            anchors.fill: parent
            color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            radius: Appearance.rounding.normal

            StyledRectangularShadow {
                target: detachedSidebarBackground
                radius: detachedSidebarBackground.radius
            }

            SidebarLoadingShell {
                anchors.fill: parent
                side: "left"
                visible: root.sidebarContent === null || (root.sidebarContentRequired && leftContentFade.progress < 1)
            }

            Item {
                id: detachedSidebarContentHost
                readonly property bool panelActive: detachedSidebarBackground.panelActive
                anchors.fill: parent
                anchors.margins: detachedSidebarBackground.border.width
            }
        }
    }

    IpcHandler {
        target: "sidebarLeft"

        function toggle(): void {
            GlobalStates.toggleSidebarLeft();
        }

        function close(): void {
            GlobalStates.closeSidebarLeft();
        }

        function open(): void {
            GlobalStates.openSidebarLeft();
        }

        function releaseFocus(): void {
            root.releaseFocus();
        }

        function calculator(): void {
            GlobalStates.openCalculator();
        }

        function kdeConnect(): void {
            GlobalStates.openKdeConnect();
        }

        function openTab(tab: string): void {
            GlobalStates.openSidebarLeftTab(tab);
        }

        function togglePin(): void {
            root.togglePin();
        }

        function pin(): void {
            if (!root.pin)
                root.togglePin();
        }

        function unpin(): void {
            if (root.pin)
                root.togglePin();
        }

        function openOn(screenName: string): void {
            GlobalStates.openSidebarLeft(screenName);
        }

        function pinOn(screenName: string): void {
            root.pinToScreen(screenName);
        }

        function openTool(id: string): bool {
            if (!["practice", "translator"].includes(id)) return false;
            if (id === "translator" && !Config.options?.sidebar?.translator?.enable) return false;
            if (root.sidebarContent?.selectSurface) {
                if (!root.sidebarContent.selectSurface(id)) return false;
            } else {
                root.pendingSurfaceRequest = id;
                if (Persistent.ready)
                    Persistent.states.sidebar.leftTab = id;
            }
            GlobalStates.openSidebarLeft();
            return true;
        }

        function surface(name: string): bool {
            if (!["agent", "today", "tasks", "activity", "events", "tools", "assist", "practice", "translator"].includes(name)) return false;
            if (root.sidebarContent?.selectSurface)
                return root.sidebarContent.selectSurface(name);
            root.pendingSurfaceRequest = name;
            return true;
        }

        function state(): string {
            return JSON.stringify({
                pin: root.pin,
                permanentlyPinned: root.permanentlyPinned,
                detach: root.detach,
                extend: root.extend,
                pinnedScreenName: root.pinnedScreenName,
                targetScreenName: root.targetScreenName,
                attachedScreenName: root.attachedScreenName,
                sidebarLeftOpen: GlobalStates.sidebarLeftOpen,
                sidebarLeftScreen: GlobalStates.sidebarLeftScreen,
                surface: root.sidebarContent?.currentSurface ?? "",
                subpage: root.sidebarContent?.currentSubpage ?? "",
            });
        }
    }

    GlobalShortcut {
        name: "sidebarLeftToggle"
        description: Translation.tr("Toggles left sidebar on press")

        onPressed: {
            GlobalStates.toggleSidebarLeft();
        }
    }

    IpcHandler {
        target: "quickAgent"

        function toggle(): void {
            QuickAgent.toggleHomeSurface();
        }

        function open(): void {
            QuickAgent.openHomeSurface();
        }

        function close(): void {
            GlobalStates.closeSidebarLeft();
        }

        function voice(): void {
            QuickAgent.triggerVoiceCommand();
        }

        function live(): void {
            QuickAgent.toggleLiveVoice();
        }

        function toggleWakeWord(): void {
            QuickAgent.toggleWakeWord();
        }
    }

    GlobalShortcut {
        name: "quickAgentToggle"
        description: Translation.tr("Toggles the Left Sidebar Voice Agent home view")

        onPressed: {
            QuickAgent.toggleHomeSurface();
        }
    }

    GlobalShortcut {
        name: "quickAgentVoice"
        description: Translation.tr("Speak a voice command to Quick Agent")

        onPressed: {
            QuickAgent.triggerVoiceCommand();
        }
    }

    GlobalShortcut {
        name: "quickAgentLive"
        description: Translation.tr("Toggle hands-free Live Voice conversation in the left sidebar")

        onPressed: {
            QuickAgent.toggleLiveVoice();
        }
    }

    GlobalShortcut {
        name: "sidebarLeftOpen"
        description: Translation.tr("Opens left sidebar on press")

        onPressed: {
            GlobalStates.openSidebarLeft();
        }
    }

    GlobalShortcut {
        name: "sidebarLeftClose"
        description: Translation.tr("Closes left sidebar on press")

        onPressed: {
            GlobalStates.closeSidebarLeft();
        }
    }

    GlobalShortcut {
        name: "sidebarLeftToggleDetach"
        description: Translation.tr("Detach left sidebar into a window/Attach it back")

        onPressed: {
            root.toggleDetach();
        }
    }

    GlobalShortcut {
        name: "sidebarLeftToggleExtend"
        description: Translation.tr("Toggle the expanded left sidebar width")

        onPressed: {
            root.toggleExtend();
        }
    }

    GlobalShortcut {
        name: "sidebarLeftTogglePin"
        description: Translation.tr("Pin the left sidebar/return it to a flyout")

        onPressed: {
            root.togglePin();
        }
    }
}
