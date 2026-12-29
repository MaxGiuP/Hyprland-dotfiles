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

        Item {
            id: tabBusyBar
            visible: Boolean(UnifiedAgenda.loading || UnifiedAgenda.mutationBusy)
            anchors.left: rail.right
            anchors.leftMargin: 8
            anchors.top: parent.top
            anchors.right: parent.right
            height: 3
            z: 2
            clip: true
            property real phase: 0
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

            onAnimatingChanged: if (!animating) phase = 0

            NumberAnimation on phase {
                from: 0
                to: 1
                duration: Appearance.reduceMotion ? 0 : 1150
                loops: Animation.Infinite
                running: tabBusyBar.animating
                easing.type: Easing.InOutCubic
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
            }

            Rectangle {
                height: parent.height
                radius: height / 2
                color: Appearance.colors.colPrimary
                opacity: Appearance.reduceMotion ? 0.75 : 1.0
                width: Appearance.reduceMotion
                    ? parent.width * 0.45
                    : parent.width * (0.24 + 0.22 * Math.sin(tabBusyBar.phase * Math.PI))
                x: Appearance.reduceMotion
                    ? (parent.width - width) / 2
                    : -width + tabBusyBar.phase * (parent.width + width)
            }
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
