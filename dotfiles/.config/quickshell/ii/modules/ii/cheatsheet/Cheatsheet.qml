import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.synchronizer
import Qt5Compat.GraphicalEffects
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope { // Scope
    id: root
    property bool requested: false
    property bool hydrateContent: false

    onRequestedChanged: {
        GlobalStates.cheatsheetOpen = requested;
        if (requested) {
            if (Appearance.reduceMotion) {
                cheatsheetHydrateTimer.stop();
                root.hydrateContent = true;
            } else {
                cheatsheetHydrateTimer.restart();
            }
        } else {
            cheatsheetHydrateTimer.stop();
        }
    }

    Timer {
        id: cheatsheetHydrateTimer
        interval: 125
        repeat: false
        onTriggered: {
            if (root.requested)
                root.hydrateContent = true;
        }
    }

    PanelTransition {
        id: reveal
        open: root.requested
        enterDuration: 195
        exitDuration: 135
        onMappedChanged: {
            if (!mapped && !root.requested)
                root.hydrateContent = false;
        }
    }

    property var tabButtonList: [
        {
            "icon": "keyboard",
            "name": Translation.tr("Keybinds")
        },
        {
            "icon": "experiment",
            "name": Translation.tr("Elements")
        },
    ]

    Loader {
        id: cheatsheetLoader
        active: reveal.mapped

        sourceComponent: PanelWindow { // Window
            id: cheatsheetRoot
            visible: reveal.mapped
            // Choose the active display once. Focus can move while searching.
            property string targetOutput
            screen: Quickshell.screens.find(s => s.name === targetOutput) ?? Quickshell.screens[0] ?? null

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            function hide() {
                root.requested = false;
            }
            exclusiveZone: 0
            implicitWidth: cheatsheetBackground.width + Appearance.sizes.elevationMargin * 2
            implicitHeight: cheatsheetBackground.height + Appearance.sizes.elevationMargin * 2
            WlrLayershell.namespace: "quickshell:cheatsheet"
            // Keep typed searches inside the help panel while it is open.
            WlrLayershell.keyboardFocus: reveal.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"

            mask: Region {
                item: reveal.open ? cheatsheetBackground : null
            }

            Component.onCompleted: {
                targetOutput = Hyprland.focusedMonitor?.name ?? ""
                GlobalFocusGrab.addDismissable(cheatsheetRoot);
            }
            Component.onDestruction: {
                GlobalFocusGrab.removeDismissable(cheatsheetRoot);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    cheatsheetRoot.hide();
                }
            }

            PanelTransition {
                id: cheatsheetContentFade
                open: contentLoader.status === Loader.Ready && reveal.mapped
                enterDuration: 140
                exitDuration: 0
            }

            // Background
            StyledRectangularShadow {
                target: cheatsheetBackground
                opacity: reveal.progress
            }
            Rectangle {
                id: cheatsheetBackground
                anchors.centerIn: parent
                opacity: reveal.progress
                scale: 0.96 + 0.04 * reveal.progress
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                radius: Appearance.rounding.windowRounding
                property real padding: 20
                implicitWidth: contentLoader.status === Loader.Ready && contentLoader.item
                    ? (contentLoader.item.implicitWidth + padding * 2)
                    : Math.min(960, (cheatsheetRoot.screen?.width ?? 1280) - 96)
                implicitHeight: contentLoader.status === Loader.Ready && contentLoader.item
                    ? (contentLoader.item.implicitHeight + padding * 2)
                    : Math.min(640, (cheatsheetRoot.screen?.height ?? 720) - 160)
                clip: true

                PageLoadingSkeleton {
                    anchors.fill: parent
                    anchors.margins: 24
                    anchors.topMargin: 56
                    title: Translation.tr("Loading cheatsheet…")
                    cardCount: 3
                    visible: cheatsheetContentFade.progress < 1
                }

                Loader {
                    id: contentLoader
                    anchors.centerIn: parent
                    active: reveal.mapped && root.hydrateContent
                    asynchronous: true
                    opacity: cheatsheetContentFade.progress
                    visible: opacity > 0
                    sourceComponent: Item {
                        implicitWidth: cheatsheetColumnLayout.implicitWidth
                        implicitHeight: cheatsheetColumnLayout.implicitHeight

                        Keys.onPressed: event => { // Esc to close
                            if (event.key === Qt.Key_Escape) {
                                event.accepted = true;
                                if (swipeView.currentIndex !== 0 || !shortcuts.clearSearch())
                                    cheatsheetRoot.hide();
                                return;
                            }
                            if (event.modifiers === Qt.ControlModifier && event.key === Qt.Key_F) {
                                tabBar.setCurrentIndex(0);
                                shortcuts.focusSearch();
                                event.accepted = true;
                                return;
                            }
                            if (event.modifiers === Qt.ControlModifier ||
                                    (event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier) && event.key === Qt.Key_Backtab)) {
                                if (event.key === Qt.Key_PageDown) {
                                    tabBar.incrementCurrentIndex();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_PageUp) {
                                    tabBar.decrementCurrentIndex();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Tab) {
                                    tabBar.setCurrentIndex((tabBar.currentIndex + 1) % root.tabButtonList.length);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Backtab) {
                                    tabBar.setCurrentIndex((tabBar.currentIndex - 1 + root.tabButtonList.length) % root.tabButtonList.length);
                                    event.accepted = true;
                                }
                            }
                        }

                        RippleButton { // Close button
                            id: closeButton
                            Accessible.name: Translation.tr("Close")
                            focus: cheatsheetRoot.visible
                            implicitWidth: 40
                            implicitHeight: 40
                            buttonRadius: Appearance.rounding.full
                            anchors {
                                top: parent.top
                                right: parent.right
                            }

                            onClicked: {
                                cheatsheetRoot.hide();
                            }

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.title
                                text: "close"
                            }
                        }

                        ColumnLayout { // Real content
                            id: cheatsheetColumnLayout
                            anchors.centerIn: parent
                            spacing: 10

                            Toolbar {
                                Layout.alignment: Qt.AlignHCenter
                                enableShadow: false
                                ToolbarTabBar {
                                    id: tabBar
                                    tabButtonList: root.tabButtonList

                                    Synchronizer on currentIndex {
                                        property alias source: swipeView.currentIndex
                                    }
                                }
                            }

                            SwipeView { // Content pages
                                id: swipeView
                                Layout.topMargin: 5
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 10
                                currentIndex: Persistent.states.cheatsheet.tabIndex
                                onCurrentIndexChanged: {
                                    Persistent.states.cheatsheet.tabIndex = currentIndex;
                                }

                                // Keep the search field in place as results shrink and stay inside smaller screens.
                                implicitWidth: Math.min(Math.max(shortcuts.implicitWidth, elementsHost.implicitWidth),
                                                        Math.max(320, (cheatsheetRoot.screen?.width ?? 1280) - 96))
                                implicitHeight: Math.min(Math.max(shortcuts.implicitHeight, elementsHost.implicitHeight),
                                                         Math.max(160, (cheatsheetRoot.screen?.height ?? 720) - 180))

                                clip: true
                                layer.enabled: true
                                layer.effect: OpacityMask {
                                    maskSource: Rectangle {
                                        width: swipeView.width
                                        height: swipeView.height
                                        radius: Appearance.rounding.small
                                    }
                                }

                                CheatsheetKeybinds { id: shortcuts }
                                Item {
                                    id: elementsHost
                                    implicitWidth: elementsLoader.item?.implicitWidth ?? 760
                                    implicitHeight: elementsLoader.item?.implicitHeight ?? 420

                                    PageLoadingSkeleton {
                                        anchors.fill: parent
                                        title: Translation.tr("Loading periodic table…")
                                        visible: elementsLoader.status !== Loader.Ready
                                    }

                                    Loader {
                                        id: elementsLoader
                                        anchors.fill: parent
                                        active: swipeView.currentIndex === 1
                                        asynchronous: true
                                        sourceComponent: Flickable {
                                            id: tableViewport
                                            implicitWidth: elements.implicitWidth
                                            implicitHeight: elements.implicitHeight
                                            contentWidth: elements.implicitWidth
                                            contentHeight: elements.implicitHeight
                                            boundsBehavior: Flickable.StopAtBounds
                                            clip: true
                                            ScrollBar.vertical: StyledScrollBar {}
                                            ScrollBar.horizontal: StyledScrollBar {}
                                            CheatsheetPeriodicTable {
                                                id: elements
                                                x: Math.max(0, (tableViewport.width - width) / 2)
                                                y: Math.max(0, (tableViewport.height - height) / 2)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Component.onCompleted: {
                            if (swipeView.currentIndex === 0)
                                Qt.callLater(() => shortcuts.focusSearch());
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "cheatsheet"

        function toggle(): void {
            root.requested = !root.requested;
        }

        function close(): void {
            root.requested = false;
        }

        function open(): void {
            root.requested = true;
        }
    }

    GlobalShortcut {
        name: "cheatsheetToggle"
        description: Translation.tr("Toggles cheatsheet on press")

        onPressed: {
            root.requested = !root.requested;
        }
    }

    GlobalShortcut {
        name: "cheatsheetOpen"
        description: Translation.tr("Opens cheatsheet on press")

        onPressed: {
            root.requested = true;
        }
    }

    GlobalShortcut {
        name: "cheatsheetClose"
        description: Translation.tr("Closes cheatsheet on press")

        onPressed: {
            root.requested = false;
        }
    }
}
