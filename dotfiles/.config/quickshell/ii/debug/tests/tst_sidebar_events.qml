import QtQuick
import QtTest
import "../../modules/ii/sidebarRight/calendar/agenda_dates.js" as Dates

TestCase {
    name: "SidebarEvents"
    readonly property date now: new Date(2026, 6, 10, 12)
    readonly property double noon: now.getTime()
    readonly property double hour: 3600000

    function test_taskDatesDoNotMakeEvents() {
        const tasks = [
            {dueAt: noon},
            {kind: "task", timestamp: noon},
            {kind: "task", source: "calendar", startAt: noon, allDay: true},
            {source: "quickmail-task", startAt: noon},
            {kind: "mail", timestamp: noon}
        ];
        for (const task of tasks) {
            verify(!Dates.eventIntersectsDate(task, now));
            verify(!Dates.eventIntersectsRange(task, noon - hour, noon + hour));
        }
        verify(Dates.taskIntersectsRange(tasks[0], noon - hour, noon + hour, false));
    }

    function test_upcomingIncludesOngoingAndAllDayOnlyUntilEnd() {
        const items = [
            {kind: "task", title: "Deadline", timestamp: noon + hour},
            {kind: "event", title: "Later", timestamp: noon + hour},
            {kind: "event", title: "Ended", timestamp: noon - hour, endAt: noon},
            {kind: "event", title: "Ongoing", timestamp: noon - hour, endAt: noon + hour},
            {kind: "event", title: "Next week", timestamp: new Date(2026, 6, 17, 0).getTime()},
            {kind: "event", title: "All day", timestamp: Date.UTC(2026, 6, 10), allDay: true},
            {kind: "event", title: "Yesterday", timestamp: Date.UTC(2026, 6, 9), allDay: true},
            {kind: "event", title: "Cancelled", timestamp: noon + hour, status: "CANCELLED"}
        ];
        compare(Dates.upcomingEvents(items, now, 7).map(item => item.title), ["All day", "Ongoing", "Later"]);
        // Looking back at a specific date should still show its earlier appointments.
        const day = Dates.dayWindow(now, 1);
        compare(Dates.eventsInRange(items, day.start, day.end).map(item => item.title),
                ["All day", "Ended", "Ongoing", "Later"]);
        compare(items[0].title, "Deadline");
    }
}
