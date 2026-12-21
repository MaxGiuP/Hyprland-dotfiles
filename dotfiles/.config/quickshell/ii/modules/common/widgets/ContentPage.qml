import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

StyledFlickable {
    id: root
    property real baseWidth: 600
    property bool forceWidth: false
    property real horizontalContentPadding: width < 480 ? 12 : 24
    property real bottomContentPadding: 64

    override default property alias contentChildren: contentColumn.data

    clip: true
    contentWidth: width
    contentHeight: contentColumn.y + contentColumn.implicitHeight + root.bottomContentPadding
    implicitWidth: root.baseWidth
    
    // The keyboard can reach controls below the fold before the page scrolls.
    function revealFocus() {
        const item = root.Window.window?.activeFocusItem;
        if (!item || !item.visible || !root.visible || item.focusReason === Qt.MouseFocusReason) return;
        for (let node = item; node; node = node.parent) {
            if (node !== contentColumn) continue;
            const top = item.mapToItem(root.contentItem, 0, 0).y;
            const bottom = top + item.height;
            const margin = 12;
            const next = top < root.contentY + margin ? top - margin
                : bottom > root.contentY + root.height - margin ? bottom + margin - root.height : root.contentY;
            if (next !== root.contentY)
                root.contentY = Math.max(0, Math.min(next, root.contentHeight - root.height));
            return;
        }
    }
    Connections {
        target: root.visible ? root.Window.window : null
        function onActiveFocusItemChanged() {
            Qt.callLater(root.revealFocus)
        }
    }

    // Page changes have their own reveal. A local tab change gets lighter
    // feedback without moving the tab row or changing the scroll position.
    Connections {
        target: root
        ignoreUnknownSignals: true
        function onCurrentSubTabChanged() { root.revealSection() }
        function onCurrentTabChanged() { root.revealSection() }
        function onDashboardTabChanged() { root.revealSection() }
    }
    function revealSection() {
        if (visible && !Appearance.reduceMotion) sectionMotion.restart()
    }
    readonly property bool instantMotion: Appearance.reduceMotion
    onInstantMotionChanged: if (instantMotion && sectionMotion.running) sectionMotion.complete()
    NumberAnimation {
        id: sectionMotion
        target: contentColumn
        property: "opacity"
        from: 0.58
        to: 1
        duration: 145
        easing.type: Easing.OutQuad
    }
    ColumnLayout {
        id: contentColumn
        width: Math.max(1, Math.min(
            root.width - root.horizontalContentPadding * 2,
            root.forceWidth ? root.baseWidth : Math.max(root.baseWidth, implicitWidth)
        ))
        anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
            topMargin: root.width < 480 ? 12 : 24
        }
        spacing: 22
    }

}
