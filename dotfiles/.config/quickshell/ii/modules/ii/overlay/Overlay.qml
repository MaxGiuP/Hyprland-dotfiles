import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    // One overlay window per screen, following the same pattern as Bar.qml.
    Variants {
        model: Quickshell.screens

        Scope {
            id: screenScope
            required property ShellScreen modelData
            readonly property string screenName: modelData?.name ?? ""
            readonly property string targetOverlayScreen: GlobalStates.resolvedOverlayScreen()
            readonly property bool activeOnThisScreen: screenName === targetOverlayScreen

            Loader {
                id: overlayLoader
                active: screenScope.activeOnThisScreen && (GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets)

                sourceComponent: PanelWindow {
                    id: overlayWindow

                    screen: screenScope.modelData

                    exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.namespace: "quickshell:overlay"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: overlayInput.acceptsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                    visible: true
                    color: "transparent"

                    OverlayInput {
                        id: overlayInput
                        editorOpen: GlobalStates.overlayOpen
                        suppressPinnedInput: HyprlandData.monitorShouldSuppressShell(screenScope.screenName)
                        clickableWidgets: OverlayContext.clickableWidgets
                    }

                    mask: Region {
                        item: overlayInput.editorOpen ? overlayContent : null
                        regions: inputRegions.instances
                    }

                    Variants {
                        id: inputRegions
                        model: overlayInput.pinnedTargets
                        Region {
                            required property var modelData
                            item: modelData
                        }
                    }

                    anchors {
                        top: true
                        bottom: true
                        left: true
                        right: true
                    }

                    OverlayContent {
                        id: overlayContent
                        anchors.fill: parent
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "overlay"

        function toggle(): void {
            GlobalStates.toggleOverlay()
        }

        function openWidget(identifier: string): void {
            if (!OverlayContext.availableWidgets.some(entry => entry.identifier === identifier))
                return
            GlobalStates.openOverlayWidget(identifier)
        }

        function closeWidget(identifier: string): void {
            GlobalStates.closeOverlayWidget(identifier)
        }

        function pinWidget(identifier: string, pinned: bool): void {
            const widget = OverlayContext.availableWidgets.find(entry => entry.identifier === identifier)
            if (!widget || !Persistent.states.overlay[identifier])
                return

            if (pinned) {
                const openWidgets = Persistent.states.overlay.open ?? []
                if (!openWidgets.includes(identifier))
                    Persistent.states.overlay.open = openWidgets.concat([identifier])
                Persistent.states.overlay[identifier].pinned = true
                GlobalStates.rememberOverlayScreen()
            } else {
                Persistent.states.overlay[identifier].pinned = false
            }
        }

        function state(): string {
            return JSON.stringify({
                "open": Persistent.states.overlay.open ?? [],
                "pinned": OverlayContext.persistedPinnedWidgetIdentifiers,
                "hasPinnedWidgets": OverlayContext.hasPinnedWidgets,
                "overlayOpen": GlobalStates.overlayOpen,
                "screen": GlobalStates.resolvedOverlayScreen()
            })
        }
    }

    GlobalShortcut {
        name: "overlayToggle"
        description: Translation.tr("Toggles overlay on press")

        onPressed: {
            GlobalStates.toggleOverlay()
        }
    }
}
