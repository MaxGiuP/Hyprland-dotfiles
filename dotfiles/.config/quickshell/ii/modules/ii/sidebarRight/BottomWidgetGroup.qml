pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.sidebarRight.calendar
import qs.modules.ii.sidebarRight.todo
import qs.modules.ii.sidebarRight.pomodoro
import "../sidebarLeft"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65)
    clip: true
    implicitHeight: collapsed ? collapsedBottomWidgetGroupRow.implicitHeight : 350
    readonly property int selectedTab: Math.max(0, Math.min(Persistent.states.sidebar.bottomGroup.tab, tabs.length - 1))
    readonly property bool collapsed: Persistent.states.sidebar.bottomGroup.collapsed
    property var tabs: [
        {
            "type": "calendar",
            "name": Translation.tr("Calendar"),
            "icon": "calendar_month",
            "widget": "calendar/CalendarWidget.qml"
        },
        {
            "type": "events",
            "name": Translation.tr("Hub"),
            "icon": "dashboard",
            "widget": "todo/EventsTasksWidget.qml"
        },
        {
            "type": "todo",
            "name": Translation.tr("To Do"),
            "icon": "done_outline",
            "widget": "todo/TodoWidget.qml"
        },
        {
            "type": "timer",
            "name": Translation.tr("Timer"),
            "icon": "schedule",
            "widget": "pomodoro/PomodoroWidget.qml"
        },
    ]

    Behavior on implicitHeight {
        NumberAnimation {
            duration: Appearance.reduceMotion ? 0 : Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        }
    }

    function selectTab(index) {
        Persistent.states.sidebar.bottomGroup.tab = Math.max(0, Math.min(index, tabs.length - 1));
    }

    function openTab(index) {
        Persistent.states.sidebar.bottomGroup.collapsed = false;
        selectTab(index);
    }

    function stepTab(delta) {
        Persistent.states.sidebar.bottomGroup.collapsed = false;
        const count = tabs.length;
        selectTab((selectedTab + delta + count) % count);
    }

    Keys.onPressed: event => {
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) && event.modifiers === Qt.ControlModifier) {
            root.stepTab(event.key === Qt.Key_PageDown ? 1 : -1);
            event.accepted = true;
        }
    }

    RowLayout {
        id: collapsedBottomWidgetGroupRow
        anchors.left: parent.left
        anchors.right: parent.right
        visible: root.collapsed
        spacing: 8

        CalendarHeaderButton {
            Layout.margins: 10
            forceCircle: true
            tooltipText: Translation.tr("Expand (Ctrl+B)")
            Accessible.name: tooltipText
            onClicked: Persistent.states.sidebar.bottomGroup.collapsed = false
            contentItem: MaterialSymbol {
                text: "keyboard_arrow_up"
                iconSize: Appearance.font.pixelSize.larger
                horizontalAlignment: Text.AlignHCenter
                color: Appearance.colors.colOnLayer1
            }
        }

        StyledText {
            readonly property int remainingTasks: UnifiedAgenda.openLocalTaskCount + UnifiedAgenda.openRemoteTaskCount
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.rightMargin: 10
            text: Translation.tr("%1   •   %2 tasks   •   %3 unread").arg(DateTime.collapsedCalendarFormat).arg(remainingTasks).arg(UnifiedAgenda.unreadCount)
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }
    }

    // Size both columns independently of page content and translated titles.
    Item {
        anchors.fill: parent
        anchors.margins: 8
        visible: !root.collapsed

        Column {
            id: rail
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 72
            spacing: 4

            CalendarHeaderButton {
                anchors.horizontalCenter: parent.horizontalCenter
                forceCircle: true
                tooltipText: Translation.tr("Collapse (Ctrl+B)")
                Accessible.name: tooltipText
                onClicked: Persistent.states.sidebar.bottomGroup.collapsed = true
                contentItem: MaterialSymbol {
                    text: "keyboard_arrow_down"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }

            Repeater {
                id: destinations
                model: root.tabs
                delegate: SidebarRailDestination {
                    required property int index
                    required property var modelData
                    objectName: "rightTab_" + modelData.type
                    width: rail.width
                    buttonText: modelData.name
                    iconName: modelData.icon
                    selected: root.selectedTab === index
                    StyledToolTip {
                        text: modelData.name + "  ·  Ctrl+" + (index + 1)
                    }
                    onClicked: root.selectTab(index)
                    onStepRequested: delta => {
                        root.selectTab(index + delta);
                        destinations.itemAt(root.selectedTab)?.forceActiveFocus(Qt.TabFocusReason);
                    }
                }
            }
        }

        PageLoadingSkeleton {
            anchors.left: rail.right
            anchors.leftMargin: 8
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            compact: true
            visible: tabStack.status === Loader.Loading
        }

        Loader {
            id: tabStack
            readonly property bool animatePage: !Appearance.reduceMotion && visible
            onAnimatePageChanged: if (!animatePage && pageFade.running) pageFade.complete()
            anchors.left: rail.right
            anchors.leftMargin: 8
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            asynchronous: true
            source: root.tabs[root.selectedTab].widget
            onLoaded: if (animatePage) pageFade.restart()
            NumberAnimation {
                id: pageFade
                target: tabStack
                property: "opacity"
                from: 0.35
                to: 1
                duration: 145
                easing.type: Easing.OutCubic
            }
        }
    }
}
