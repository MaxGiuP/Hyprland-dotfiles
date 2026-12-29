import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property var contentsByScreen: ({})
    property string pendingDialog: ""
    property string pendingScreen: ""

    function registerContent(screenName, content) {
        const next = Object.assign({}, contentsByScreen);
        if (content) next[screenName] = content;
        else delete next[screenName];
        contentsByScreen = next;
        if (content && pendingScreen === screenName && pendingDialog) {
            content.showDialog(pendingDialog);
            pendingDialog = "";
        }
    }

    function requestDialog(screenName, kind) {
        pendingScreen = screenName;
        pendingDialog = kind;
        GlobalStates.openSidebarRight(screenName);
        const content = contentsByScreen[screenName];
        if (content) { content.showDialog(kind); pendingDialog = ""; }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: screenScope
            required property ShellScreen modelData
            property bool hydrateContent: false
            readonly property bool sidebarOpen: GlobalStates.sidebarRightOpen && modelData.name === GlobalStates.sidebarRightScreen

            onSidebarOpenChanged: {
                if (sidebarOpen) {
                    if (Appearance.reduceMotion
                        || sidebarContentLoader.status === Loader.Ready
                        || Config.options.sidebar.keepRightSidebarLoaded) {
                        rightHydrateDelayTimer.stop();
                        screenScope.hydrateContent = true;
                    } else {
                        rightHydrateDelayTimer.restart();
                    }
                } else {
                    rightHydrateDelayTimer.stop();
                    rightHydrateSettleTimer.stop();
                }
            }

            Timer {
                id: rightHydrateDelayTimer
                // Fallback only: hydration normally starts once the slide settles.
                interval: 420
                repeat: false
                onTriggered: {
                    if (screenScope.sidebarOpen)
                        screenScope.hydrateContent = true;
                }
            }

            Timer {
                id: rightHydrateSettleTimer
                interval: 32
                repeat: false
                onTriggered: {
                    rightHydrateDelayTimer.stop();
                    if (screenScope.sidebarOpen)
                        screenScope.hydrateContent = true;
                }
            }

            PanelTransition {
                id: reveal
                open: screenScope.sidebarOpen
                onMappedChanged: {
                    if (!mapped && !screenScope.sidebarOpen)
                        screenScope.hydrateContent = false;
                }
                onProgressChanged: {
                    if (open && progress >= 1 && !screenScope.hydrateContent && !rightHydrateSettleTimer.running)
                        rightHydrateSettleTimer.restart();
                }
            }

            PanelWindow {
                id: panelWindow
                screen: screenScope.modelData
                visible: reveal.mapped

                function hide() {
                    GlobalStates.closeSidebarRight();
                }

                exclusiveZone: 0
                exclusionMode: ExclusionMode.Normal
                implicitWidth: root.sidebarWidth
                WlrLayershell.namespace: "quickshell:sidebarRight"
                WlrLayershell.keyboardFocus: reveal.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                color: "transparent"
                mask: Region { item: reveal.open ? slideContainer : null }

                anchors {
                    top: true
                    bottom: true
                    right: true
                }

                Connections {
                    target: screenScope
                    function onSidebarOpenChanged() {
                        if (screenScope.sidebarOpen) {
                            Qt.callLater(() => {
                                if (!screenScope.sidebarOpen)
                                    return;
                                GlobalFocusGrab.addDismissable(panelWindow);
                                if (sidebarContentLoader.status === Loader.Ready) {
                                    sidebarContentLoader.forceActiveFocus();
                                    sidebarContentLoader.item?.forceActiveFocus();
                                }
                            });
                        } else {
                            GlobalFocusGrab.removeDismissable(panelWindow);
                        }
                    }
                }
                Connections {
                    target: GlobalFocusGrab
                    function onDismissed() {
                        panelWindow.hide();
                    }
                }

                Item {
                    id: slideContainer
                    x: root.sidebarWidth - (root.sidebarWidth - Appearance.sizes.elevationMargin) * reveal.progress
                    y: Appearance.sizes.hyprlandGapsOut
                    width: root.sidebarWidth - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin
                    height: Math.max(0, parent.height - 2 * Appearance.sizes.hyprlandGapsOut)

                    PanelTransition {
                        id: rightContentFade
                        open: sidebarContentLoader.status === Loader.Ready && reveal.mapped
                        enterDuration: 150
                        exitDuration: 0
                    }

                    StyledRectangularShadow {
                        target: rightLoadingCard
                        radius: rightLoadingCard.radius
                        visible: rightContentFade.progress < 1
                        opacity: 1 - rightContentFade.progress
                    }

                    Rectangle {
                        id: rightLoadingCard
                        anchors.fill: parent
                        visible: rightContentFade.progress < 1
                        color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border
                        radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
                        clip: true

                        SidebarLoadingShell {
                            anchors.fill: parent
                            side: "right"
                            bottomCollapsed: Persistent.states?.sidebar?.bottomGroup?.collapsed ?? false
                        }
                    }

                    Loader {
                        id: sidebarContentLoader
                        anchors.fill: parent
                        // Hydrate asynchronously only after the slide settles, and
                        // unload from RAM once closed unless explicitly kept loaded.
                        active: (reveal.mapped && screenScope.hydrateContent) || Config.options.sidebar.keepRightSidebarLoaded
                        asynchronous: true
                        opacity: rightContentFade.progress
                        visible: opacity > 0

                        focus: screenScope.sidebarOpen
                        activeFocusOnTab: true
                        TapHandler {
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onPressedChanged: {
                                if (pressed) {
                                    sidebarContentLoader.forceActiveFocus();
                                    sidebarContentLoader.item?.forceActiveFocus();
                                }
                            }
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                panelWindow.hide();
                            }
                        }

                        sourceComponent: SidebarRightContent {}
                        onLoaded: {
                            root.registerContent(screenScope.modelData.name, item);
                            if (screenScope.sidebarOpen) {
                                Qt.callLater(() => {
                                    if (!screenScope.sidebarOpen)
                                        return;
                                    sidebarContentLoader.forceActiveFocus();
                                    item?.forceActiveFocus();
                                });
                            }
                        }
                        onActiveChanged: if (!active) root.registerContent(screenScope.modelData.name, null)
                        Component.onDestruction: root.registerContent(screenScope.modelData.name, null)
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "sidebarRight"

        function openOn(screenName: string): void {
            GlobalStates.openSidebarRight(screenName);
        }

        function showDialogOn(screenName: string, kind: string): void {
            root.requestDialog(screenName, kind);
        }

        function scrollDialogToEnd(): void {
            root.contentsByScreen[GlobalStates.sidebarRightScreen]?.scrollDialogToEnd();
        }

        function state(): string {
            const content = root.contentsByScreen[GlobalStates.sidebarRightScreen];
            return JSON.stringify({ open: GlobalStates.sidebarRightOpen, screen: GlobalStates.sidebarRightScreen,
                content: content?.interactionState() ?? null });
        }

        function toggle(): void {
            GlobalStates.toggleSidebarRight();
        }

        function close(): void {
            GlobalStates.closeSidebarRight();
        }

        function open(): void {
            GlobalStates.openSidebarRight();
        }

        function timer(): void {
            GlobalStates.openTimer();
        }

        function calendar(): void {
            GlobalStates.openCalendar();
        }

        function agenda(): void {
            UnifiedAgenda.clearFocusedDay();
            Persistent.states.sidebar.bottomGroup.tab = 1;
            Persistent.states.sidebar.bottomGroup.collapsed = false;
            GlobalStates.openSidebarRight();
        }

        function todo(): void {
            GlobalStates.openTodo();
        }

        function newTask(): void {
            GlobalStates.openNewTask();
        }
    }

    GlobalShortcut {
        name: "sidebarRightToggle"
        description: Translation.tr("Toggles right sidebar on press")

        onPressed: {
            GlobalStates.toggleSidebarRight();
        }
    }
    GlobalShortcut {
        name: "sidebarRightOpen"
        description: Translation.tr("Opens right sidebar on press")

        onPressed: {
            GlobalStates.openSidebarRight();
        }
    }
    GlobalShortcut {
        name: "sidebarRightClose"
        description: Translation.tr("Closes right sidebar on press")

        onPressed: {
            GlobalStates.closeSidebarRight();
        }
    }
}
