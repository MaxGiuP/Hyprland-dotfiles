pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    required property var host
    readonly property bool narrow: host.width < 940
    property bool expanded: true
    property bool flyout: false
    readonly property bool labels: narrow ? flyout : expanded
    readonly property int page: host.currentPage
    property Item selectedLine: null
    readonly property bool showMotion: visible && !Appearance.reduceMotion
    AnimatedValue {
        id: drawerReveal
        enabled: root.visible && root.narrow
        destination: root.flyout ? 1 : 0
        duration: 170
    }
    readonly property int fullWidth: Math.max(236, Math.min(280, host.width * 0.23))
    property int previous: -1
    property var backPages: []
    property var nextPages: []
    property bool restoring: false
    implicitWidth: narrow || !expanded ? 54 : fullWidth
    Layout.fillHeight: true
    z: 30
    onNarrowChanged: flyout = false
    Connections {
        target: root.flyout ? root.Window.window : null
        function onActiveFocusItemChanged() {
            for (let item = root.Window.window?.activeFocusItem; item; item = item.parent)
                if (item === root) return
            root.flyout = false
        }
    }

    function category(id) {
        switch (id) {
        case "connectivity": return Translation.tr("Devices")
        case "personalisation": return Translation.tr("Preferences")
        case "system": return Translation.tr("System & services")
        case "bar-layout": return Translation.tr("Desktop tools")
        default: return ""
        }
    }
    function changePage(index) {
        flyout = false
        host.applyNavigation(index)
    }
    function move(back) {
        const stack = back ? backPages : nextPages
        if (!stack.length) return
        const dest = stack[stack.length - 1]
        if (back) {
            backPages = backPages.slice(0,-1)
            nextPages = nextPages.concat([page])
        } else {
            nextPages = nextPages.slice(0,-1)
            backPages = backPages.concat([page])
        }
        restoring = true
        changePage(dest)
        restoring = false
    }
    function focusRow(index) {
        const item = rows.itemAt(Math.max(0,Math.min(rows.count - 1,index)))
        if (!item) return
        item.action.forceActiveFocus(Qt.TabFocusReason)
        reveal(item)
    }
    function reveal(item) {
        if (!item || !list.height) return
        const target = item.y + item.height
        if (item.y < list.contentY) list.contentY = item.y
        else if (target > list.contentY + list.height) list.contentY = target - list.height
    }
    function revealPage() { reveal(rows.itemAt(page)) }
    function selectionVisible() {
        const item = rows.itemAt(page)
        return item && item.y + 1 >= list.contentY && item.y + item.height <= list.contentY + list.height + 1
    }
    onPageChanged: {
        if (!restoring && previous >= 0 && previous !== page) {
            backPages = backPages.slice(-39).concat([previous])
            nextPages = []
        }
        previous = page
        Qt.callLater(revealPage)
    }
    Component.onCompleted: {
        previous = page
        Qt.callLater(revealPage)
    }
    Shortcut { sequence: "Alt+Left"; enabled: root.visible && root.backPages.length > 0; onActivated: root.move(true) }
    Shortcut { sequence: "Alt+Right"; enabled: root.visible && root.nextPages.length > 0; onActivated: root.move(false) }
    Shortcut {
        sequence: "F6"
        enabled: root.visible
        onActivated: {
            if (root.narrow) root.flyout = true
            root.focusRow(root.page)
        }
    }
    Shortcut { sequence: "Ctrl+Tab"; enabled: root.visible; onActivated: root.changePage((root.page + 1) % rows.count) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: root.visible; onActivated: root.changePage((root.page + rows.count - 1) % rows.count) }
    Shortcut { sequence: "Ctrl+PgDown"; enabled: root.visible && root.page + 1 < rows.count; onActivated: root.changePage(root.page + 1) }
    Shortcut { sequence: "Ctrl+PgUp"; enabled: root.visible && root.page > 0; onActivated: root.changePage(root.page - 1) }
    Shortcut { sequence: "Escape"; enabled: root.visible && root.flyout; onActivated: root.flyout = false }

    MouseArea {
        visible: root.flyout
        x: panel.width
        width: Math.max(0,root.host.width - panel.width)
        height: parent.height
        Rectangle {
            anchors.fill: parent
            color: "#17000000"
            opacity: drawerReveal.value
        }
        onPressed: root.flyout = false
        onWheel: event => event.accepted = true
    }
    Rectangle {
        id: panel
        // The flyout overlays the page. Animate its clip without reflowing
        // the settings controls or changing the width of individual labels.
        width: root.flyout ? root.width + Math.round((root.fullWidth - root.width) * drawerReveal.value) : root.width
        clip: root.flyout && drawerReveal.running
        height: root.height
        color: Appearance.m3colors.m3background
        radius: 16
        border.width: root.flyout ? 1 : 0
        border.color: Appearance.m3colors.m3outlineVariant ?? Appearance.m3colors.m3outline

        RowLayout {
            id: top
            anchors.left: parent.left
            width: (root.flyout ? root.fullWidth : panel.width) - 12
            anchors.leftMargin: 6
            height: 60
            spacing: 4
            component RailAction: AbstractButton {
                id: action
                required property string symbol
                implicitWidth: 40
                implicitHeight: 40
                focusPolicy: Qt.StrongFocus
                hoverEnabled: true
                opacity: enabled ? 1 : 0.45
                Accessible.name: text
                ToolTip.visible: hovered
                ToolTip.text: text
                ToolTip.delay: 450
                background: Rectangle {
                    radius: 12
                    color: action.hovered || action.down ? Appearance.m3colors.m3surfaceContainerHighest : "transparent"
                    border.width: action.visualFocus ? 2 : 0
                    border.color: Appearance.m3colors.m3primary
                }
                contentItem: MaterialSymbol {
                    text: action.symbol
                    iconSize: 22
                    color: Appearance.m3colors.m3onSurface
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
            RailAction {
                objectName: "toggleSettingsMenu"
                Layout.alignment: Qt.AlignHCenter
                symbol: root.labels ? "menu_open" : "menu"
                text: root.labels ? Translation.tr("Collapse navigation") : Translation.tr("Expand navigation")
                onClicked: {
                    if (root.narrow) root.flyout = !root.flyout
                    else root.expanded = !root.expanded
                    if (root.labels) root.focusRow(root.page)
                }
            }
            StyledText {
                visible: root.labels
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: Translation.tr("Settings")
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3onSurface
                elide: Text.ElideRight
            }
            RailAction {
                visible: root.labels
                enabled: root.backPages.length > 0
                symbol: "arrow_back"
                text: Translation.tr("Back") + "  Alt+←"
                onClicked: root.move(true)
            }
        }

        Flickable {
            id: list
            anchors.top: top.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: (root.flyout ? root.fullWidth : panel.width) - 6
            anchors.margins: 3
            contentWidth: width
            contentHeight: entries.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            clip: true
            onHeightChanged: Qt.callLater(root.revealPage)
            onContentHeightChanged: Qt.callLater(root.revealPage)
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: 5 }
            // Keep the highlight behind the destination. A slim accent
            // follows the selection independently of scrolling or focus.
            AnimatedValue {
                id: markerPosition
                destination: root.selectedLine ? root.selectedLine.y + root.selectedLine.action.y
                    + (root.selectedLine.action.height - marker.height) / 2 : 0
                enabled: root.showMotion && list.visible && !drawerReveal.running
                duration: 195
            }
            Rectangle {
                id: marker
                visible: !!root.selectedLine
                x: 2
                y: Math.round(markerPosition.value)
                z: 1
                width: 3
                height: 21
                radius: 2
                color: Appearance.m3colors.m3primary
            }
            Column {
                id: entries
                width: list.width - 4
                spacing: 2
                Repeater {
                    id: rows
                    model: root.host.pages
                    delegate: Column {
                        id: line
                        required property int index
                        required property var modelData
                        readonly property string heading: root.category(modelData.id)
                        readonly property bool selected: root.page === index
                        property alias action: control
                        Component.onCompleted: if (selected) root.selectedLine = line
                        onSelectedChanged: if (selected) root.selectedLine = line
                        width: entries.width
                        Item {
                            visible: !!line.heading
                            width: parent.width
                            height: root.labels ? 36 : 14
                            StyledText {
                                visible: root.labels
                                anchors.left: parent.left
                                anchors.leftMargin: 13
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                color: Appearance.m3colors.m3onSurfaceVariant
                                text: line.heading
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Rectangle {
                                visible: !root.labels
                                anchors.centerIn: parent
                                width: 23
                                height: 1
                                color: Appearance.m3colors.m3outlineVariant ?? Appearance.m3colors.m3outline
                            }
                        }
                        AbstractButton {
                            id: control
                            objectName: "settingsPage_" + line.modelData.id
                            text: line.modelData.displayName
                            width: parent.width
                            height: Math.max(41, root.labels ? label.implicitHeight + 14 : 42)
                            focusPolicy: Qt.StrongFocus
                            activeFocusOnTab: line.selected || activeFocus
                            hoverEnabled: true
                            Accessible.name: text
                            Accessible.role: Accessible.PageTab
                            Accessible.selected: line.selected
                            ToolTip.visible: hovered && (!root.labels || label.truncated)
                            ToolTip.text: text
                            ToolTip.delay: 350
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onActiveFocusChanged: if (activeFocus) root.reveal(line)
                            onClicked: root.changePage(line.index)
                            Keys.onDownPressed: root.focusRow(line.index + 1)
                            Keys.onUpPressed: root.focusRow(line.index - 1)
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Home) root.focusRow(0)
                                else if (event.key === Qt.Key_End) root.focusRow(rows.count - 1)
                                else return
                                event.accepted = true
                            }
                            Keys.onReturnPressed: root.changePage(line.index)
                            Keys.onEnterPressed: root.changePage(line.index)
                            background: Rectangle {
                                radius: 13
                                Behavior on color {
                                    enabled: root.showMotion
                                    ColorAnimation { duration: 100; easing.type: Easing.OutQuad }
                                }
                                border.width: control.visualFocus ? 2 : 0
                                border.color: Appearance.m3colors.m3primary
                                color: line.selected ? Appearance.colors.colSecondaryContainer :
                                    control.hovered || control.down ? Appearance.m3colors.m3surfaceContainerHighest : "transparent"
                            }
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.left: parent.left
                                    anchors.leftMargin: root.labels ? 12 : (parent.width - width) / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconSize: 20
                                    text: line.modelData.icon
                                    fill: line.selected ? 1 : 0
                                    color: line.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                                }
                                StyledText {
                                    id: label
                                    visible: root.labels
                                    x: 43
                                    width: Math.max(1, line.width - 52)
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: line.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurface
                                    text: control.text
                                    font.pixelSize: Appearance.font.pixelSize.small ?? 14
                                    font.weight: line.selected ? Font.DemiBold : Font.Normal
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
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
