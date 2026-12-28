import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property bool hydrateContent: false

    Connections {
        target: GlobalStates
        function onWallpaperSelectorOpenChanged() {
            if (GlobalStates.wallpaperSelectorOpen) {
                if (Appearance.reduceMotion) {
                    wallHydrateTimer.stop();
                    root.hydrateContent = true;
                } else {
                    wallHydrateTimer.restart();
                }
            } else {
                wallHydrateTimer.stop();
            }
        }
    }

    Timer {
        id: wallHydrateTimer
        interval: 135
        repeat: false
        onTriggered: {
            if (GlobalStates.wallpaperSelectorOpen)
                root.hydrateContent = true;
        }
    }

    PanelTransition {
        id: reveal
        open: GlobalStates.wallpaperSelectorOpen
        enterDuration: 200
        exitDuration: 140
        onMappedChanged: {
            if (!mapped && !GlobalStates.wallpaperSelectorOpen)
                root.hydrateContent = false;
        }
    }

    Loader {
        id: wallpaperSelectorLoader
        active: reveal.mapped

        sourceComponent: PanelWindow {
            id: panelWindow
            visible: reveal.mapped
            readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
            property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)

            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:wallpaperSelector"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: reveal.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            color: "transparent"

            anchors.top: true
            margins {
                top: Config?.options.bar.vertical ? Appearance.sizes.hyprlandGapsOut : Appearance.sizes.barHeight + Appearance.sizes.hyprlandGapsOut
            }

            mask: Region {
                item: reveal.open ? slideContainer : null
            }

            implicitHeight: Appearance.sizes.wallpaperSelectorHeight
            implicitWidth: Appearance.sizes.wallpaperSelectorWidth

            Component.onCompleted: {
                GlobalFocusGrab.addDismissable(panelWindow);
            }
            Component.onDestruction: {
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    GlobalStates.wallpaperSelectorOpen = false;
                }
            }

            Item {
                id: slideContainer
                anchors.fill: parent
                opacity: reveal.progress
                transform: Translate { y: (reveal.progress - 1) * 14 }

                PanelTransition {
                    id: wallContentFade
                    open: contentLoader.status === Loader.Ready && reveal.mapped
                    enterDuration: 140
                    exitDuration: 0
                }

                StyledRectangularShadow {
                    target: wallLoadingCard
                    radius: wallLoadingCard.radius
                    visible: wallContentFade.progress < 1
                    opacity: 1 - wallContentFade.progress
                }

                Rectangle {
                    id: wallLoadingCard
                    anchors.fill: parent
                    anchors.margins: Appearance.sizes.elevationMargin
                    visible: wallContentFade.progress < 1
                    color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border
                    radius: Appearance.rounding.normal
                    clip: true

                    PageLoadingSkeleton {
                        anchors.fill: parent
                        title: Translation.tr("Loading wallpapers…")
                        cardCount: 3
                    }
                }

                Loader {
                    id: contentLoader
                    anchors.fill: parent
                    active: reveal.mapped && root.hydrateContent
                    asynchronous: true
                    opacity: wallContentFade.progress
                    visible: opacity > 0
                    sourceComponent: WallpaperSelectorContent {}
                    onLoaded: {
                        if (GlobalStates.wallpaperSelectorOpen)
                            Qt.callLater(() => item?.forceActiveFocus());
                    }
                }
            }
        }
    }

    function toggleWallpaperSelector() {
        if (Config.options.wallpaperSelector.useSystemFileDialog) {
            Wallpapers.openFallbackPicker(Appearance.m3colors.darkmode);
            return;
        }
        GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen
    }

    IpcHandler {
        target: "wallpaperSelector"

        function toggle(): void {
            root.toggleWallpaperSelector();
        }

        function open(): void {
            GlobalStates.wallpaperSelectorOpen = true;
        }

        function random(): void {
            Wallpapers.randomFromCurrentFolder();
        }
    }

    GlobalShortcut {
        name: "wallpaperSelectorToggle"
        description: Translation.tr("Toggle wallpaper selector")
        onPressed: {
            root.toggleWallpaperSelector();
        }
    }

    GlobalShortcut {
        name: "wallpaperSelectorRandom"
        description: Translation.tr("Select random wallpaper in current folder")
        onPressed: {
            Wallpapers.randomFromCurrentFolder();
        }
    }
}
