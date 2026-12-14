import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs
import qs.services
import "../sidebarRight/calendar/agenda_dates.js" as AgendaDates
import qs.modules.common
import qs.modules.common.widgets

ScrollView {
    id: root
    objectName: "todayPage"
    property bool panelActive: false
    readonly property bool dashboardActive: panelActive && visible
    readonly property bool narrow: availableWidth < 350
    readonly property bool wide: availableWidth >= 560
    clip: true
    Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
    Material.accent: Appearance.colors.colPrimary
    Material.background: Appearance.colors.colLayer0
    Material.foreground: Appearance.m3colors.m3onSurface
    signal openTool(string id)
    signal openNews()
    signal openEvents(var eventItem)
    contentWidth: availableWidth
    readonly property var pinChoices: [
        {id:"calculator", title:Translation.tr("Calculator"), icon:"calculate", inline:true},
        {id:"kde-connect", title:Translation.tr("KDE Connect"), icon:"devices", inline:true},
        {id:"clipboard", title:Translation.tr("Clipboard"), icon:"content_paste"},
        {id:"audio-scenes", title:Translation.tr("Audio scenes"), icon:"speaker_group"},
        {id:"presets", title:Translation.tr("Desktop presets"), icon:"palette"},
        {id:"settings", title:Translation.tr("Settings"), icon:"settings"}
    ].filter(tool => tool.inline || tool.id === "settings" || SettingsCatalog.pages.some(page => page.id === tool.id))
    readonly property var pinnedActions: (Config.options?.desktopExpansion?.sidebar?.todayActions ?? [])
        .filter(id => pinChoices.some(tool => tool.id === id)).slice(0, 3)
    property date now: new Date()
    readonly property var openTasks: {
        // Include older unfinished work in the same time ordering as upcoming tasks.
        const end = AgendaDates.dayWindow(root.now, UnifiedAgenda.upcomingDays ?? 7).end;
        return TaskBoard.cards.filter(card => !card.done && (!card.dueAt ||
            AgendaDates.sortTime(card.dueAt, card.dateOnly) < end))
            .sort((a, b) => AgendaDates.sortTime(a.dueAt, a.dateOnly) - AgendaDates.sortTime(b.dueAt, b.dateOnly));
    }
    readonly property var nextEvents: UnifiedAgenda.agendaItems
        .filter(item => item.kind === "event")
        .sort((a, b) => AgendaDates.sortTime(a.timestamp, a.allDay) - AgendaDates.sortTime(b.timestamp, b.allDay))
        .slice(0, 3)
    function eventDateLabel(item) {
        const date = AgendaDates.displayDate(item.timestamp, item.allDay);
        return date.toLocaleString(Translation.locale, item.allDay ? "ddd d MMM" : "ddd d MMM HH:mm");
    }
    function overdue(item) {
        return item.dateOnly ? AgendaDates.utcCalendarDay(item.dueAt) < AgendaDates.localCalendarDay(root.now)
                             : item.dueAt < root.now.getTime();
    }
    function taskDateLabel(item) {
        if (!item.dueAt) return "";
        const date = AgendaDates.displayDate(item.dueAt, item.dateOnly);
        const label = overdue(item) ? Translation.tr("Overdue: %1") : Translation.tr("Due: %1");
        return label.arg(date.toLocaleString(Translation.locale, item.dateOnly ? "ddd d MMM" : "ddd d MMM HH:mm"));
    }
    function focusActiveItem() { capture.forceActiveFocus(); }
    function togglePin(id) {
        if (!pinChoices.some(tool => tool.id === id)) return;
        const next = pinnedActions.filter(value => value !== id);
        if (next.length === pinnedActions.length) {
            if (next.length >= 3) return;
            next.push(id);
        }
        const expansion = Config.options.desktopExpansion ?? {};
        Config.options.desktopExpansion = Object.assign({}, expansion, {sidebar: Object.assign({}, expansion.sidebar ?? {}, {todayActions: next})});
    }
    onDashboardActiveChanged: if (dashboardActive) root.now = new Date()
    Timer { interval: 60000; running: root.dashboardActive; repeat: true; onTriggered: root.now = new Date() }


    ColumnLayout {
        width: root.availableWidth
        spacing: 10
        SidebarTodayHero {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.bottomMargin: 0
            weekday: root.now.toLocaleDateString(Translation.locale, "dddd")
            dateText: root.now.toLocaleDateString(Translation.locale, Translation.locale.name.startsWith("de") ? "d. MMMM" : "d MMMM")
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 6
            ToolbarTextField {
                id: capture
                objectName: "todayCapture"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: false
                implicitHeight: 44
                Material.containerStyle: Material.Filled
                padding: 10
                color: Appearance.m3colors.m3onSurface
                placeholderText: Translation.tr("Quick task…")
                placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                selectionColor: Appearance.colors.colPrimary
                selectedTextColor: Appearance.colors.colOnPrimary
                background: Rectangle {
                    color: Appearance.m3colors.m3surfaceContainerHighest
                    radius: Appearance.rounding.small
                    border.width: capture.activeFocus ? 2 : 0
                    border.color: Appearance.colors.colPrimary
                }
                onAccepted: add.clicked()
            }
            SidebarActionButton {
                id: add
                objectName: "todayAdd"
                actionStyle: "filled"
                iconName: "add"
                iconOnly: root.availableWidth < 496
                enabled: capture.text.trim().length > 0
                buttonText: Translation.tr("Add")
                onClicked: if (TaskBoard.addTask(capture.text)) capture.clear()
            }
            SidebarActionButton {
                objectName: "todayNotes"
                actionStyle: "tonal"
                iconName: "edit_note"
                iconOnly: !root.wide
                buttonText: Translation.tr("Note")
                onClicked: GlobalStates.openOverlayWidget("notes")
            }
        }
        SidebarDetail {
            text: Translation.tr(TaskBoard.error || UnifiedAgenda.mutationError)
            visible: text.length > 0
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            color: Appearance.colors.colPrimary
        }
        GridLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            columns: root.wide ? 2 : 1
            uniformCellWidths: true
            columnSpacing: 8
            rowSpacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignTop
                implicitHeight: agenda.implicitHeight + 18
                color: Appearance.colors.colLayer2
                radius: Appearance.rounding.normal
                ColumnLayout {
                    id: agenda
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 8
                    spacing: 2
                    RowLayout {
                        Layout.fillWidth: true
                        MaterialSymbol {
                            Layout.leftMargin: 6
                            text: "event_upcoming"
                            iconSize: 19
                            color: Appearance.colors.colPrimary
                        }
                        SidebarSectionTitle { text: Translation.tr("Up next") }
                        SidebarActionButton {
                            objectName: "todayEvents"
                            actionStyle: "text"
                            iconName: "arrow_forward"
                            iconOnly: root.narrow || root.wide
                            buttonText: Translation.tr("Events")
                            onClicked: root.openEvents(null)
                        }
                        SidebarActionButton {
                            objectName: "todayCalendar"
                            actionStyle: "text"
                            iconName: "calendar_month"
                            iconOnly: true
                            buttonText: Translation.tr("Calendar")
                            onClicked: UnifiedAgenda.openSidebarCalendar()
                        }
                    }
                    SidebarDetail {
                        visible: root.nextEvents.length === 0
                        Layout.leftMargin: 6
                        Layout.bottomMargin: 6
                        text: UnifiedAgenda.loading ? Translation.tr("Loading events…")
                            : UnifiedAgenda.lastError ? Translation.tr("Calendar sync failed")
                            : Translation.tr("No upcoming events this week.")
                    }
                    Repeater {
                        model: root.nextEvents
                        delegate: SidebarActionButton {
                            id: eventButton
                            required property var modelData
                            required property int index
                            objectName: "todayEvent_" + index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: eventLabels.implicitHeight + 14
                            horizontalPadding: 6
                            actionStyle: "row"
                            buttonText: root.eventDateLabel(modelData) + " · " + modelData.title
                            onClicked: root.openEvents(modelData)
                            contentItem: ColumnLayout {
                                id: eventLabels
                                spacing: 3
                                SidebarDetail {
                                    text: root.eventDateLabel(eventButton.modelData)
                                    color: Appearance.colors.colPrimary
                                    font.weight: Font.Medium
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    color: Appearance.m3colors.m3onSurface
                                    text: eventButton.modelData.title
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignTop
                implicitHeight: tasks.implicitHeight + 18
                color: Appearance.colors.colLayer2
                radius: Appearance.rounding.normal
                ColumnLayout {
                    id: tasks
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 8
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        MaterialSymbol {
                            Layout.leftMargin: 6
                            iconSize: 19
                            text: "checklist"
                            color: Appearance.colors.colPrimary
                        }
                        SidebarSectionTitle {
                            objectName: "todayTaskCount"
                            text: Translation.tr("Open tasks") + "  " + root.openTasks.length
                        }
                        SidebarActionButton {
                            objectName: "todayTasks"
                            actionStyle: "text"
                            iconName: "arrow_forward"
                            iconOnly: root.narrow || root.wide
                            buttonText: Translation.tr("All tasks") + " (" + (UnifiedAgenda.openLocalTaskCount + UnifiedAgenda.openRemoteTaskCount) + ")"
                            onClicked: root.openTool("tasks")
                        }
                    }
                    SidebarDetail {
                        visible: root.openTasks.length === 0
                        Layout.leftMargin: 6
                        Layout.bottomMargin: 6
                        text: Translation.tr("No tasks due this week")
                    }
                    Repeater {
                        model: root.openTasks.slice(0, 5)
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 6
                            SidebarActionButton {
                                Layout.preferredWidth: 40
                                actionStyle: "text"
                                iconOnly: true
                                iconName: enabled ? "radio_button_unchecked" : "lock"
                                buttonText: enabled ? Translation.tr("Complete %1").arg(modelData.title)
                                    : Translation.tr("This task is read only")
                                enabled: !modelData.remote || (!!modelData.writable && !modelData.readOnly)
                                onClicked: TaskBoard.move(modelData.key, "done")
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                StyledText {
                                    text: modelData.title
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    color: Appearance.m3colors.m3onSurface
                                }
                                SidebarDetail {
                                    visible: !!modelData.dueAt
                                    text: root.taskDateLabel(modelData)
                                    color: visible && root.overdue(modelData) ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
                                }
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 12
            spacing: 6
            MaterialSymbol { iconSize: 21; text: "timer"; color: Appearance.colors.colPrimary }
            SidebarSectionTitle {
                text: Math.floor(TimerService.countdownSecondsLeft / 60) + ":" + (TimerService.countdownSecondsLeft % 60).toString().padStart(2, "0")
                font.pixelSize: 19
            }
            SidebarActionButton {
                actionStyle: "tonal"
                iconName: TimerService.countdownRunning ? "pause" : "play_arrow"
                iconOnly: root.narrow
                objectName: "todayTimer"
                buttonText: TimerService.countdownRunning ? Translation.tr("Pause") : Translation.tr("Start")
                onClicked: TimerService.toggleCountdown()
            }
            SidebarActionButton {
                actionStyle: "text"
                iconName: "restart_alt"
                iconOnly: true
                buttonText: Translation.tr("Reset")
                onClicked: TimerService.resetCountdown()
            }
            Rectangle {
                Layout.preferredWidth: 1
                Layout.preferredHeight: 20
                color: Appearance.m3colors.m3outline
                opacity: 0.35
            }
            SidebarActionButton {
                readonly property alias menu: pinMenu
                actionStyle: "text"
                iconName: "bookmarks"
                objectName: "pinEdit"
                iconOnly: root.availableWidth < 530
                buttonText: Translation.tr("Pinned actions")
                onClicked: pinMenu.open()
                Menu {
                    id: pinMenu
                    objectName: "pinMenu"
                    width: Math.min(280, root.width - 24)
                    x: parent.width - width
                    y: parent.height
                    Material.theme: root.Material.theme
                    Material.background: Appearance.m3colors.m3surfaceContainerHigh
                    Material.foreground: Appearance.m3colors.m3onSurface
                    Material.accent: Appearance.colors.colPrimary
                    Repeater {
                        model: root.pinChoices
                        delegate: MenuItem {
                            required property var modelData
                            width: pinMenu.width
                            text: modelData.title
                            checkable: true
                            checked: root.pinnedActions.includes(modelData.id)
                            enabled: checked || root.pinnedActions.length < 3
                            onTriggered: root.togglePin(modelData.id)
                        }
                    }
                }
            }
        }
        GridLayout {
            visible: root.pinnedActions.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            columns: root.wide ? 3 : root.narrow ? 1 : 2
            uniformCellWidths: true
            columnSpacing: 6
            rowSpacing: 6
            Repeater {
                model: root.pinnedActions
                delegate: SidebarActionButton {
                    required property string modelData
                    readonly property var tool: root.pinChoices.find(choice => choice.id === modelData)
                    objectName: "pin_" + modelData
                    actionStyle: "tonal"
                    iconName: tool?.icon ?? ""
                    buttonText: tool?.title ?? ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    onClicked: root.openTool(modelData)
                }
            }
        }
        DashboardWidgets {
            id: dashboard
            objectName: "todayDashboard"
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 12
            panelActive: root.dashboardActive
            onShowNews: root.openNews()
        }
    }
}
