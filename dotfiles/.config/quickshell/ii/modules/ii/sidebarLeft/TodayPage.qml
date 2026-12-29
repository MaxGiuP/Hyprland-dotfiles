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
    property alias quickDraft: capture.text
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
    readonly property var customLinks: {
        const raw = Config.options?.desktopExpansion?.sidebar?.customLinks;
        if (!raw || typeof raw.length !== "number") return [];
        const items = [];
        for (let i = 0; i < raw.length; ++i) {
            const entry = raw[i];
            if (entry && entry.id && entry.title && entry.url) {
                items.push({
                    id: String(entry.id),
                    title: String(entry.title),
                    url: String(entry.url),
                    icon: String(entry.icon || "open_in_new"),
                    keywords: String(entry.keywords || ""),
                    external: true
                });
            }
        }
        return items;
    }
    readonly property var pinChoices: [
        {id:"calculator", title:Translation.tr("Calculator"), icon:"calculate", inline:true},
        {id:"finance", title:Translation.tr("Finance & IBKR"), icon:"currency_exchange", inline:true},
        {id:"recall", title:Translation.tr("Screen recall"), icon:"history_edu", inline:true},
        {id:"kde-connect", title:Translation.tr("Phone Link"), icon:"phonelink", inline:true},
        {id:"clipboard", title:Translation.tr("Clipboard"), icon:"content_paste"},
        {id:"audio-scenes", title:Translation.tr("Audio scenes"), icon:"speaker_group"},
        {id:"presets", title:Translation.tr("Desktop presets"), icon:"palette"},
        {id:"settings", title:Translation.tr("Settings"), icon:"settings"}
    ].filter(tool => tool.inline || tool.id === "settings" || SettingsCatalog.pages.some(page => page.id === tool.id))
        .concat(customLinks)
    readonly property var pinnedActions: {
        const raw = Config.options?.desktopExpansion?.sidebar?.todayActions;
        if (!raw || typeof raw.length !== "number") return [];
        const list = [];
        for (let i = 0; i < raw.length; ++i) list.push(String(raw[i]));
        return list.filter(id => pinChoices.some(tool => tool.id === id)).slice(0, 3);
    }
    property date now: new Date()
    // Keep the full backlog on the board. Today shows work in progress,
    // new local captures, and deadlines from the past week to the next seven days.
    readonly property var openTasks: {
        const day = AgendaDates.startOfDay(now);
        const recent = new Date(day);
        recent.setDate(recent.getDate() - 7);
        const end = AgendaDates.dayWindow(now, 7).end;
        return TaskBoard.cards.filter(card => {
            if (card.done) return false;
            if (TaskBoard.lane(card) === "doing") return true;
            if (card.dueAt) return AgendaDates.taskIntersectsRange(card, recent.getTime(), end, false);
            return !card.remote && (card.updatedAt || card.createdAt || 0) >= day;
        }).sort((a, b) => AgendaDates.sortTime(a.dueAt, a.dateOnly) - AgendaDates.sortTime(b.dueAt, b.dateOnly)
            || (b.updatedAt || b.createdAt || 0) - (a.updatedAt || a.createdAt || 0));
    }
    readonly property var nextEvents: AgendaDates.upcomingEvents(UnifiedAgenda.eventItems, now, 7).slice(0, 3)
    function eventDateLabel(item) {
        const date = AgendaDates.displayDate(item.timestamp, item.allDay);
        return date.toLocaleString(Translation.locale, item.allDay ? "ddd d MMM" : "ddd d MMM · HH:mm")
            + (item.allDay ? " · " + Translation.tr("All day") : "");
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


    readonly property color cardColor: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")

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

        DashboardWidgets {
            objectName: "todayFeatured"
            featured: true
            panelActive: root.dashboardActive
            visible: cardIds.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            columns: root.wide ? 2 : 1
            uniformCellWidths: true
            columnSpacing: 10
            rowSpacing: 10

            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignTop
                implicitHeight: tasks.implicitHeight + 18
                color: root.cardColor
                radius: 18
                ColumnLayout {
                    id: tasks
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 6
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        spacing: 6
                        MaterialSymbol { text: "task_alt"; iconSize: 20; color: Appearance.colors.colPrimary }
                        SidebarSectionTitle {
                            objectName: "todayTaskCount"
                            font.pixelSize: 17
                            text: Translation.tr("Tasks")
                        }
                        SidebarActionButton {
                            objectName: "todayTasks"
                            actionStyle: "text"
                            iconName: "arrow_forward"
                            iconOnly: tasks.width < 280
                            buttonText: Translation.tr("All tasks")
                            onClicked: root.openTool("tasks")
                        }
                        SidebarActionButton {
                            readonly property alias menu: pinMenu
                            actionStyle: "text"
                            iconName: root.pinnedActions.length ? "bookmarks" : "bookmark_add"
                            objectName: "pinEdit"
                            iconOnly: true
                            buttonText: Translation.tr("Pinned actions")
                            onClicked: pinMenu.open()
                            Menu {
                                id: pinMenu
                                objectName: "pinMenu"
                                width: Math.min(280, root.width - 24)
                                x: parent.width - width
                                y: parent.height
                                padding: 6
                                Material.theme: root.Material.theme
                                Material.background: Appearance.m3colors.m3surfaceContainerHigh
                                Material.foreground: Appearance.m3colors.m3onSurface
                                Material.accent: Appearance.colors.colPrimary
                                background: Rectangle {
                                    radius: Appearance.rounding?.small ?? 12
                                    color: Appearance.m3colors.m3surfaceContainerHigh
                                    border.width: 1
                                    border.color: Appearance.colors?.colLayer0Border ?? Appearance.m3colors.m3outline
                                }
                                Repeater {
                                    model: root.pinChoices
                                    delegate: MenuItem {
                                        id: pinMenuItem
                                        required property var modelData
                                        width: pinMenu.width - pinMenu.leftPadding - pinMenu.rightPadding
                                        implicitHeight: 38
                                        hoverEnabled: true
                                        text: modelData.title
                                        checkable: true
                                        checked: root.pinnedActions.includes(modelData.id)
                                        enabled: checked || root.pinnedActions.length < 3
                                        onTriggered: root.togglePin(modelData.id)
                                        background: Rectangle {
                                            radius: Appearance.rounding?.verysmall ?? 8
                                            color: pinMenuItem.highlighted || pinMenuItem.hovered
                                                ? (Appearance.colors?.colLayer2Hover ?? Appearance.m3colors.m3surfaceContainerHighest)
                                                : "transparent"
                                        }
                                        contentItem: RowLayout {
                                            spacing: 10
                                            MaterialSymbol {
                                                text: pinMenuItem.checked ? "check_box" : "check_box_outline_blank"
                                                iconSize: 18
                                                color: pinMenuItem.checked ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: pinMenuItem.text
                                                color: Appearance.m3colors.m3onSurface
                                                opacity: pinMenuItem.enabled ? 1 : 0.45
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        SidebarInput {
                            id: capture
                            objectName: "todayCapture"
                            iconName: "add_task"
                            placeholderText: Translation.tr("Quick task…")
                            onAccepted: if (add.enabled) add.clicked()
                        }
                        SidebarActionButton {
                            id: add
                            objectName: "todayAdd"
                            actionStyle: "filled"
                            iconName: "add"
                            iconOnly: true
                            enabled: capture.text.trim().length > 0
                            buttonText: Translation.tr("Add")
                            onClicked: if (enabled && TaskBoard.addTask(capture.text)) capture.clear()
                        }
                        SidebarActionButton {
                            objectName: "todayNotes"
                            actionStyle: "tonal"
                            iconName: "edit_note"
                            iconOnly: true
                            buttonText: Translation.tr("Note")
                            onClicked: GlobalStates.openOverlayWidget("notes")
                        }
                    }
                    SidebarDetail {
                        text: Translation.tr(TaskBoard.error || UnifiedAgenda.mutationError)
                        visible: !!text
                        color: Appearance.colors.colError ?? Appearance.colors.colPrimary
                    }
                    Repeater {
                        model: root.openTasks.slice(0, 4)
                        delegate: RowLayout {
                            id: task
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 4
                            SidebarActionButton {
                                actionStyle: "row"
                                iconOnly: true
                                iconName: enabled ? "radio_button_unchecked" : "lock"
                                buttonText: enabled ? Translation.tr("Complete %1").arg(task.modelData.title)
                                    : Translation.tr("This task is read only")
                                enabled: !task.modelData.remote || (!!task.modelData.writable && !task.modelData.readOnly && !UnifiedAgenda.mutationBusy)
                                onClicked: TaskBoard.move(task.modelData.key, "done")
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 1
                                SidebarSectionTitle {
                                    text: task.modelData.title
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    font.weight: Font.Medium
                                }
                                SidebarDetail {
                                    visible: !!text
                                    text: root.taskDateLabel(task.modelData)
                                    font.pixelSize: 12
                                    color: visible && root.overdue(task.modelData)
                                        ? (Appearance.colors.colError ?? Appearance.colors.colPrimary) : Appearance.m3colors.m3onSurfaceVariant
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
                implicitHeight: agenda.implicitHeight + 16
                color: root.cardColor
                radius: 18
                ColumnLayout {
                    id: agenda
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    anchors.topMargin: 6
                    spacing: 3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialSymbol { text: "event"; iconSize: 20; color: Appearance.colors.colPrimary }
                        SidebarSectionTitle { text: Translation.tr("Up next"); font.pixelSize: 17 }
                        SidebarActionButton {
                            objectName: "todayEvents"
                            actionStyle: "text"
                            iconName: "arrow_forward"
                            iconOnly: agenda.width < 314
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
                        Layout.bottomMargin: 5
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
                            implicitHeight: Math.max(54, eventLabels.implicitHeight + 14)
                            horizontalPadding: 2
                            actionStyle: "row"
                            buttonText: root.eventDateLabel(modelData) + " · " + modelData.title
                            onClicked: root.openEvents(modelData)
                            contentItem: RowLayout {
                                id: eventLabels
                                spacing: 12
                                Rectangle {
                                    implicitHeight: 36
                                    implicitWidth: 4
                                    radius: 2
                                    color: Appearance.colors.colPrimary
                                }
                                ColumnLayout {
                                    spacing: 2
                                    SidebarSectionTitle {
                                        text: eventButton.modelData.title
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        font.weight: Font.Medium
                                    }
                                    SidebarDetail {
                                        text: root.eventDateLabel(eventButton.modelData)
                                    }
                                }
                                MaterialSymbol {
                                    text: "chevron_right"
                                    iconSize: 19
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }
                            }
                        }
                    }
                }
            }
        }
        SidebarActionButton {
            id: practice
            objectName: "todayStudy"
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.minimumWidth: 0
            actionStyle: "row"
            colBackground: root.cardColor
            implicitHeight: 64
            buttonText: Translation.tr("German practice")
            onClicked: root.openTool("practice")
            contentItem: RowLayout {
                spacing: 10
                Rectangle {
                    implicitWidth: 38
                    implicitHeight: 38
                    radius: 12
                    color: Appearance.colors.colSecondaryContainer
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "school"
                        iconSize: 22
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
                ColumnLayout {
                    spacing: 2
                    SidebarSectionTitle { text: practice.buttonText }
                    SidebarDetail {
                        text: Translation.tr("%1 due · %2 reviewed today").arg(StudyDeck.dueCount).arg(StudyDeck.reviewedToday)
                        maximumLineCount: 1
                        elide: Text.ElideRight
                    }
                }
                SidebarDetail { visible: !root.narrow; Layout.fillWidth: false; text: "Ctrl+G" }
                MaterialSymbol { text: "chevron_right"; iconSize: 20; color: Appearance.colors.colPrimary }
            }
        }
        GridLayout {
            visible: root.pinnedActions.length > 0
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: Math.max(1, root.pinnedActions.length)
            uniformCellWidths: true
            columnSpacing: 5
            Repeater {
                model: root.pinnedActions
                delegate: SidebarActionButton {
                    required property string modelData
                    readonly property var tool: root.pinChoices.find(choice => choice.id === modelData)
                    objectName: "pin_" + modelData
                    actionStyle: "tonal"
                    iconName: tool?.icon ?? ""
                    iconOnly: (root.availableWidth - 72) / root.pinnedActions.length < 142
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
