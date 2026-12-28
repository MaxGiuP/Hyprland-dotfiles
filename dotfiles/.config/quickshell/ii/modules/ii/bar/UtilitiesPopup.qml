pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

Loader {
    id: root
    required property Item anchorItem
    property var actions: []
    property bool expanded: false
    IpcHandler {
        target: `barUtilities-${root.anchorItem.QsWindow.window?.screen?.name ?? root.anchorItem.toString()}`
        function open(): void { root.expanded = true }
        function close(): void { root.expanded = false }
        function state(): string {
            return JSON.stringify({open: root.expanded, width: root.item?.width ?? 0,
                height: root.item?.height ?? 0, opacity: root.item?.surfaceOpacity ?? 0,
                actions: root.actions.map(action => action.label)})
        }
    }
    active: root.expanded || closeDelay.running
    onExpandedChanged: {
        if (expanded) closeDelay.stop()
        else closeDelay.restart()
    }
    Timer {
        id: closeDelay
        interval: Appearance.reduceMotion ? 0 : 120
        onTriggered: {}
    }
    sourceComponent: PopupWindow {
        id: popup
        visible: true
        color: "transparent"
        readonly property real surfaceOpacity: surface.opacity
        implicitWidth: 264
        implicitHeight: Math.min(actionColumn.implicitHeight + 24, Math.max(120, (screen?.height ?? 1080) - 100))
        anchor {
            item: root.anchorItem
            edges: Config.options.bar.bottom ? Edges.Top : Edges.Bottom
            gravity: Config.options.bar.bottom ? Edges.Top : Edges.Bottom
            adjustment: PopupAdjustment.SlideX | PopupAdjustment.SlideY
        }
        HyprlandFocusGrab {
            active: root.expanded
            windows: [popup]
            onCleared: root.expanded = false
        }
        Rectangle {
            id: surface
            anchors.fill: parent
            anchors.margins: 4
            radius: Appearance.rounding.windowRounding
            color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            opacity: 0
            Component.onCompleted: opacity = Qt.binding(() => root.expanded ? 1 : 0)
            Behavior on opacity { NumberAnimation { duration: Appearance.reduceMotion ? 0 : 120 } }
            StyledFlickable {
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                contentWidth: width
                contentHeight: actionColumn.implicitHeight
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Keys.onEscapePressed: root.expanded = false
                ColumnLayout {
                    id: actionColumn
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: root.actions
                        delegate: RippleButton {
                            id: actionButton
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: Math.max(42, label.implicitHeight + 16)
                            buttonRadius: Appearance.rounding.small
                            Accessible.name: modelData.label
                            onClicked: {
                                root.expanded = false
                                modelData.run()
                            }
                            contentItem: RowLayout {
                                spacing: 12
                                MaterialSymbol { text: actionButton.modelData.icon; iconSize: 22 }
                                StyledText {
                                    id: label
                                    Layout.fillWidth: true
                                    text: actionButton.modelData.label
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
