import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "calendar_layout.js" as CalendarLayout
import "agenda_dates.js" as AgendaDates
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property int monthShift: 0
    readonly property real todayStart: AgendaDates.startOfDay(UnifiedAgenda.referenceTime)
    property var viewingDate: CalendarLayout.getDateInXMonthsTime(monthShift, new Date(todayStart))
    property var calendarLayout: CalendarLayout.getCalendarLayout(viewingDate, monthShift === 0)
    property date selectedDate: new Date(todayStart)
    property var remoteTasks: UnifiedAgenda.remoteTasks
    property var remoteEvents: UnifiedAgenda.remoteEvents
    property string lastError: UnifiedAgenda.lastError
    readonly property bool loading: UnifiedAgenda.loading

    onTodayStartChanged: if (root.monthShift === 0) root.selectedDate = new Date(root.todayStart)

    function startOfDay(dateObj) {
        const d = new Date(dateObj);
        d.setHours(0, 0, 0, 0);
        return d;
    }

    function endOfDay(dateObj) {
        const d = startOfDay(dateObj);
        d.setDate(d.getDate() + 1);
        return d;
    }

    function dateRangeForDay(dateObj) {
        return {
            "startMs": root.startOfDay(dateObj).getTime(),
            "endMs": root.endOfDay(dateObj).getTime(),
        };
    }

    function dayToDate(dayValue) {
        if (!dayValue || `${dayValue}`.trim().length === 0) return null;
        const d = new Date(viewingDate);
        d.setDate(parseInt(dayValue));
        d.setHours(0, 0, 0, 0);
        return d;
    }

    function dateMatches(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    function dateOnlyMatchesDay(timestamp, dayDate) {
        const utcDate = new Date(timestamp);
        return utcDate.getUTCFullYear() === dayDate.getFullYear()
            && utcDate.getUTCMonth() === dayDate.getMonth()
            && utcDate.getUTCDate() === dayDate.getDate();
    }

    function localTasksForDay(dayDate) {
        const start = startOfDay(dayDate).getTime();
        const end = endOfDay(dayDate).getTime();
        return Todo.list.filter(task => {
            if (task.done) return false;
            const dueAt = parseInt(task?.dueAt ?? 0) || 0;
            return dueAt >= start && dueAt < end;
        });
    }

    function allTasksForDay(dayDate) {
        const range = root.dateRangeForDay(dayDate);
        const imported = root.remoteTasks.filter(task => {
            if (task.done) return false;
            const due = parseInt(task?.dueAt ?? 0) || 0;
            if (due <= 0)
                return false;
            if (root.isDateOnlyTask(task))
                return root.dateOnlyMatchesDay(due, dayDate);
            return due >= range.startMs && due < range.endMs;
        });
        return [...localTasksForDay(dayDate), ...imported];
    }

    function eventsForDay(dayDate) {
        return root.remoteEvents
            .filter(event => AgendaDates.eventIntersectsDate(event, dayDate))
            .sort((a, b) => (a.startAt ?? 0) - (b.startAt ?? 0));
    }

    function capitalizeFirst(text) {
        if (!text || text.length === 0) return text;
        return text.charAt(0).toUpperCase() + text.slice(1);
    }

    function formatDateWithCapitalMonth(dateObj, format) {
        const dateValue = new Date(dateObj);
        const raw = dateValue.toLocaleDateString(Translation.locale, format);
        const monthLong = dateValue.toLocaleDateString(Translation.locale, "MMMM");
        const monthShort = dateValue.toLocaleDateString(Translation.locale, "MMM");
        const monthLongCap = root.capitalizeFirst(monthLong);
        const monthShortCap = root.capitalizeFirst(monthShort);
        let out = raw.replace(monthLong, monthLongCap);
        out = out.replace(monthShort, monthShortCap);
        return out;
    }

    function isDateOnlyTask(taskLike) {
        return taskLike?.dateOnly === true || (taskLike?.source === "quickmail-task"
            && /gmail|google/.test(`${taskLike?.provider ?? ""}`.toLowerCase()));
    }

    Keys.onPressed: (event) => {
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)
            && event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_PageDown) {
                monthShift++;
            } else if (event.key === Qt.Key_PageUp) {
                monthShift--;
            }
            event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        onWheel: (event) => {
            if (event.angleDelta.y > 0) {
                monthShift--;
            } else if (event.angleDelta.y < 0) {
                monthShift++;
            }
        }
    }

    ColumnLayout {
        id: calendarColumn
        anchors.fill: parent
        spacing: 1

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            Layout.minimumHeight: 42
            Layout.maximumHeight: 42
            spacing: 4
            CalendarHeaderButton {
                id: monthButton
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Accessible.name: buttonText
                contentItem: StyledText {
                    text: monthButton.buttonText
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer1
                }
                buttonText: `${monthShift != 0 ? "• " : ""}${root.formatDateWithCapitalMonth(viewingDate, "MMMM yyyy")}`
                tooltipText: (monthShift === 0) ? "" : Translation.tr("Jump to current month")
                onClicked: {
                    monthShift = 0;
                    selectedDate = new Date(root.todayStart);
                }
            }
            CalendarHeaderButton {
                forceCircle: true
                Accessible.name: tooltipText
                tooltipText: Translation.tr("Previous month")
                onClicked: monthShift--
                contentItem: MaterialSymbol {
                    text: "chevron_left"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
            CalendarHeaderButton {
                forceCircle: true
                Accessible.name: tooltipText
                tooltipText: Translation.tr("Next month")
                onClicked: monthShift++
                contentItem: MaterialSymbol {
                    text: "chevron_right"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
            CalendarHeaderButton {
                forceCircle: true
                Accessible.name: tooltipText
                tooltipText: Translation.tr("Open QuickMail calendar")
                onClicked: UnifiedAgenda.openCalendarApp()
                contentItem: MaterialSymbol {
                    text: "open_in_new"
                    iconSize: Appearance.font.pixelSize.large
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
            CalendarHeaderButton {
                forceCircle: true
                Accessible.name: tooltipText
                enabled: !root.loading
                tooltipText: root.lastError || Translation.tr("Refresh QuickMail agenda")
                onClicked: UnifiedAgenda.refresh()
                contentItem: MaterialSymbol {
                    text: root.loading ? "hourglass_top" : root.lastError ? "sync_problem" : "refresh"
                    iconSize: Appearance.font.pixelSize.large
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
        }

        RowLayout {
            id: weekDaysRow
            Layout.alignment: Qt.AlignHCenter
            spacing: 5
            Repeater {
                model: CalendarLayout.weekDays
                delegate: CalendarDayButton {
                    Layout.preferredHeight: 24
                    day: Translation.tr(modelData.day)
                    isToday: modelData.today
                    bold: true
                    enabled: false
                    opacity: 0.8
                }
            }
        }

        Repeater {
            id: calendarRows
            model: 6
            delegate: RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 5
                Repeater {
                    model: Array(7).fill(modelData)
                    delegate: CalendarDayButton {
                        property var dayData: calendarLayout[modelData][index]
                        property var parsedDate: dayData.today >= 0 ? root.dayToDate(dayData.day) : null
                        day: dayData.day
                        Accessible.name: parsedDate ? parsedDate.toLocaleDateString(Translation.locale, "dddd d MMMM yyyy") : ""
                        isToday: dayData.today
                        enabled: dayData.today >= 0
                        selected: parsedDate ? root.dateMatches(parsedDate, root.selectedDate) : false
                        eventCount: parsedDate ? root.eventsForDay(parsedDate).length : 0
                        taskCount: parsedDate ? root.allTasksForDay(parsedDate).length : 0
                        onDayClicked: {
                            if (parsedDate) {
                                root.selectedDate = parsedDate;
                                UnifiedAgenda.focusDay(parsedDate);
                                Persistent.states.sidebar.bottomGroup.tab = 1;
                            }
                        }
                    }
                }
            }
        }

        // Keep all six calendar weeks visible. The Hub owns the full agenda list.
        CalendarHeaderButton {
            id: weekButton
            objectName: "calendarWeek"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            buttonText: Translation.tr("Next 7 days") + "  ·  " + UnifiedAgenda.agendaItems.length
            Accessible.name: buttonText
            tooltipText: Translation.tr("Agenda")
            onClicked: {
                UnifiedAgenda.clearFocusedDay();
                Persistent.states.sidebar.bottomGroup.tab = 1;
            }
            contentItem: RowLayout {
                spacing: 6
                MaterialSymbol {
                    Layout.leftMargin: 8
                    iconSize: 18
                    text: "date_range"
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: weekButton.buttonText
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer1
                }
                MaterialSymbol {
                    Layout.rightMargin: 8
                    iconSize: 18
                    text: "arrow_forward"
                    color: Appearance.colors.colOnLayer1
                }
            }
        }
    }
}
