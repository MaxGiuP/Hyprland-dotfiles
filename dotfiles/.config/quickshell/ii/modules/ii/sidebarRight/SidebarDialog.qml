import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions

// Sidebar-local shared dialog: its viewport, not its preferred size, owns fit.
Rectangle {
    id: root
    property bool show: false
    override default property alias contentChildren: contentColumn.children
    property real backgroundHeight: 600
    property real backgroundWidth: 350
    property real backgroundAnimationMovementDistance: 24
    readonly property real fittedHeight: Math.max(0, Math.min(backgroundHeight, height - 16))
    signal dismiss()

    function geometryState() {
        return { visible: visible, show: show, width: width, height: height,
            surface: { x: surface.x, y: surface.y, width: surface.width, height: surface.height },
            viewport: { height: viewport.height, contentHeight: viewport.contentHeight, contentY: viewport.contentY },
            fits: surface.x >= 0 && surface.y >= 0 && surface.x + surface.width <= width + 1 && surface.y + surface.height <= height + 1 };
    }

    function scrollToEnd() {
        viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height);
    }

    focus: show
    visible: show || surface.opacity > 0
    color: show ? Appearance.colors.colScrim : "transparent"
    radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
    Keys.onEscapePressed: event => { root.dismiss(); event.accepted = true; }
    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.dismiss()
    }
    Rectangle {
        id: surface
        objectName: "dialogSurface"
        width: Math.max(0, Math.min(root.backgroundWidth, root.width - 16))
        height: root.fittedHeight
        anchors.horizontalCenter: parent.horizontalCenter
        y: (root.height - height) / 2 + (root.show || Appearance.reduceMotion ? 0 : -root.backgroundAnimationMovementDistance)
        opacity: root.show ? 1 : 0
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh
        // One animation owner per property; no height-collapse plus slide double animation.
        Behavior on y { NumberAnimation { duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Appearance.animation.elementMoveFast.duration } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Flickable {
            id: viewport
            objectName: "dialogViewport"
            anchors.fill: parent
            anchors.margins: Math.min(surface.radius, surface.width / 4, surface.height / 4)
            clip: true
            contentWidth: width
            contentHeight: contentColumn.height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            ColumnLayout {
                id: contentColumn
                width: viewport.width
                height: Math.max(implicitHeight, viewport.height)
                spacing: 16
            }
        }
    }
}
