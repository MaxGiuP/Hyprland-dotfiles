import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

LazyLoader {
    id: root

    property Item hoverTarget
    default property Item contentItem
    property real popupBackgroundMargin: 0
    property real contentPadding: 10
    property real surfaceRadius: Appearance.rounding.small
    property color surfaceColor: Appearance.m3colors.m3surfaceContainer
    property color surfaceBorderColor: Appearance.colors.colLayer0Border
    property real horizontalOffset: 0
    property bool alignLeftToHoverTarget: false
    // Align the popup's right edge to the bar's screen edge.
    property bool alignRightToWindow: false
    property bool keepOpenOnPopupHover: false
    property bool popupHovered: false
    property bool hoverHeld: false
    property int hoverCloseDelay: 220

    function clamp(value, minValue, maxValue) {
        return Math.max(minValue, Math.min(maxValue, value));
    }

    // Keep the timer and handlers in the loader's lifetime. A window may
    // receive its final hover event while being unloaded.
    function setHover(source, inside) {
        if (source === "popup") root.popupHovered = inside;
        if (inside) {
            hoverCloseTimer.stop();
            root.hoverHeld = true;
        } else if (!root.popupHovered && !root.hoverTarget?.containsMouse) {
            hoverCloseTimer.restart();
        }
    }
    onKeepOpenOnPopupHoverChanged: if (!keepOpenOnPopupHover) {
        hoverCloseTimer.stop();
        popupHovered = false;
        hoverHeld = false;
    }

    active: hoverTarget && (hoverTarget.containsMouse || (keepOpenOnPopupHover && hoverHeld))

    Connections {
        target: root.hoverTarget
        enabled: root.keepOpenOnPopupHover && root.hoverTarget !== null

        function onContainsMouseChanged() {
            root.setHover("target", !!root.hoverTarget?.containsMouse);
        }
    }

    Timer {
        id: hoverCloseTimer
        interval: root.hoverCloseDelay
        repeat: false
        onTriggered: {
            if (!root.popupHovered && !(root.hoverTarget?.containsMouse ?? false))
                root.hoverHeld = false;
        }
    }

    component: PanelWindow {
        id: popupWindow
        screen: root.QsWindow?.window?.screen ?? Quickshell.screens[0] ?? null
        color: "transparent"

        anchors.left: !Config.options.bar.vertical || (Config.options.bar.vertical && !Config.options.bar.bottom)
        anchors.right: Config.options.bar.vertical && Config.options.bar.bottom
        anchors.top: Config.options.bar.vertical || (!Config.options.bar.vertical && !Config.options.bar.bottom)
        anchors.bottom: !Config.options.bar.vertical && Config.options.bar.bottom

        implicitWidth: popupBackground.implicitWidth + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin
        implicitHeight: popupBackground.implicitHeight + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin

        mask: Region {
            item: popupBackground
        }

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        margins {
            left: {
                if (!Config.options.bar.vertical) {
                    const mapped = root.QsWindow?.mapFromItem(
                    root.hoverTarget, 
                    root.alignLeftToHoverTarget
                        ? 0
                        : (root.hoverTarget.width - popupBackground.implicitWidth) / 2,
                    0
                );
                    const screenWidth = root.QsWindow?.window?.screen?.width ?? 0;
                    const rawLeft = root.alignRightToWindow
                        ? screenWidth - popupWindow.implicitWidth + root.horizontalOffset
                        : (mapped?.x ?? 0) + root.horizontalOffset;
                    if (screenWidth <= 0 || popupWindow.implicitWidth <= 0) return Math.max(0, rawLeft);
                    const maxLeft = Math.max(0, screenWidth - popupWindow.implicitWidth);
                    return root.clamp(rawLeft, 0, maxLeft);
                }
                return Appearance.sizes.verticalBarWidth
            }
            top: {
                if (!Config.options.bar.vertical) return Appearance.sizes.barHeight;
                const mapped = root.QsWindow?.mapFromItem(
                    root.hoverTarget, 
                    (root.hoverTarget.height - popupBackground.implicitHeight) / 2, 0
                );
                const rawTop = mapped?.y ?? 0;
                const screenHeight = root.QsWindow?.window?.screen?.height ?? 0;
                if (screenHeight <= 0 || popupWindow.implicitHeight <= 0) return Math.max(0, rawTop);
                const maxTop = Math.max(0, screenHeight - popupWindow.implicitHeight);
                return root.clamp(rawTop, 0, maxTop);
            }
            right: Appearance.sizes.verticalBarWidth
            bottom: Appearance.sizes.barHeight
        }
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay

        StyledRectangularShadow {
            target: popupBackground
        }

        Rectangle {
            id: popupBackground
            readonly property real margin: root.contentPadding
            anchors {
                fill: parent
                leftMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.left)
                rightMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.right)
                topMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.top)
                bottomMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.bottom)
            }
            implicitWidth: root.contentItem.implicitWidth + margin * 2
            implicitHeight: root.contentItem.implicitHeight + margin * 2
            color: root.surfaceColor
            radius: root.surfaceRadius
            children: [root.contentItem]

            border.width: 1
            border.color: root.surfaceBorderColor

            HoverHandler {
                enabled: root.keepOpenOnPopupHover
                onHoveredChanged: if (root?.keepOpenOnPopupHover) root.setHover("popup", hovered)
            }
        }
    }
}
