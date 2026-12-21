import QtQuick
import QtTest
import "../../modules/ii/sidebarRight/calendar/agenda_dates.js" as AgendaDates

TestCase {
    name: "SidebarAgendaDates"

    function localDate(year, month, day, hour) {
        return new Date(year, month, day, hour === undefined ? 12 : hour, 0, 0, 0);
    }

    function test_allDayUsesUtcCalendarDateAndExclusiveEnd() {
        const event = {
            startAt: Date.UTC(2026, 6, 10),
            endAt: Date.UTC(2026, 6, 11),
            allDay: true,
        };

        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 10)));
        verify(!AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 11)));
    }

    function test_allDayRemainsStableAcrossLondonDstBoundary() {
        const event = {
            startAt: Date.UTC(2026, 2, 29),
            endAt: Date.UTC(2026, 2, 30),
            allDay: true,
        };

        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 2, 29)));
        verify(!AgendaDates.eventIntersectsDate(event, localDate(2026, 2, 30)));
    }

    function test_timedEventEndingAtMidnightDoesNotLeakIntoNextDay() {
        const event = {
            startAt: localDate(2026, 6, 10, 22).getTime(),
            endAt: localDate(2026, 6, 11, 0).getTime(),
            allDay: false,
        };

        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 10)));
        verify(!AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 11)));
    }

    function test_overnightTimedEventAppearsOnBothIntersectedDays() {
        const event = {
            startAt: localDate(2026, 6, 10, 23).getTime(),
            endAt: localDate(2026, 6, 11, 2).getTime(),
            allDay: false,
        };

        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 10)));
        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 11)));
        verify(!AgendaDates.eventIntersectsDate(event, localDate(2026, 6, 12)));
    }

    function test_focusedRangeIncludesAnAlreadyRunningEvent() {
        const event = {
            startAt: localDate(2026, 6, 9, 20).getTime(),
            endAt: localDate(2026, 6, 11, 8).getTime(),
            allDay: false,
        };
        const rangeStart = localDate(2026, 6, 10, 0).getTime();
        const rangeEnd = localDate(2026, 6, 11, 0).getTime();

        verify(AgendaDates.eventIntersectsRange(event, rangeStart, rangeEnd));
    }

    function test_sameDayAndMonthInAnotherYear_data() {
        return [
            { tag: "timed-2023", year: 2023, allDay: false },
            { tag: "all-day-2023", year: 2023, allDay: true },
            { tag: "timed-2026", year: 2026, allDay: false },
            { tag: "all-day-2026", year: 2026, allDay: true },
            { tag: "timed-2027", year: 2027, allDay: false },
            { tag: "all-day-2027", year: 2027, allDay: true },
        ];
    }

    function test_sameDayAndMonthInAnotherYear(data) {
        const event = {
            startAt: data.allDay ? Date.UTC(data.year, 9, 18)
                : localDate(data.year, 9, 18, 12).getTime(),
            endAt: data.allDay ? Date.UTC(data.year, 9, 19)
                : localDate(data.year, 9, 18, 13).getTime(),
            allDay: data.allDay,
        };
        const selectedDay = localDate(2026, 9, 18);
        compare(AgendaDates.eventIntersectsDate(event, selectedDay), data.year === 2026);
        compare(AgendaDates.eventIntersectsRange(event,
            localDate(2026, 9, 18, 0), localDate(2026, 9, 19, 0)), data.year === 2026);
        compare(AgendaDates.eventEndsAfterDate(event, selectedDay), data.year >= 2026);
    }

    function test_eventSpanningNewYearRemainsVisibleUntilItsEnd() {
        const event = {
            startAt: Date.UTC(2025, 11, 31),
            endAt: Date.UTC(2026, 0, 2),
            allDay: true,
        };
        verify(AgendaDates.eventIntersectsDate(event, localDate(2026, 0, 1)));
        verify(AgendaDates.eventEndsAfterDate(event, localDate(2026, 0, 1)));
        verify(!AgendaDates.eventEndsAfterDate(event, localDate(2026, 0, 2)));
    }

    function test_weekWindowCrossesNewYearWithoutMatchingOtherYears() {
        const window = AgendaDates.dayWindow(localDate(2026, 11, 31), 7);
        compare(window.start, localDate(2026, 11, 31, 0).getTime());
        compare(window.end, localDate(2027, 0, 7, 0).getTime());
        verify(!AgendaDates.eventIntersectsRange({ startAt: Date.UTC(2025, 11, 31), allDay: true }, window.start, window.end));
        verify(AgendaDates.eventIntersectsRange({ startAt: Date.UTC(2027, 0, 1), allDay: true }, window.start, window.end));
        verify(!AgendaDates.eventIntersectsRange({ startAt: Date.UTC(2027, 11, 31), allDay: true }, window.start, window.end));
        verify(!AgendaDates.taskIntersectsRange({ dueAt: Date.UTC(2025, 11, 31), dateOnly: true }, window.start, window.end, true));
        verify(AgendaDates.taskIntersectsRange({ dueAt: Date.UTC(2027, 0, 1), dateOnly: true }, window.start, window.end, true));
        verify(!AgendaDates.taskIntersectsRange({ dueAt: Date.UTC(2027, 0, 7), dateOnly: true }, window.start, window.end, true));
        verify(AgendaDates.taskIntersectsRange({ dueAt: 0 }, window.start, window.end, true));
        verify(!AgendaDates.taskIntersectsRange({ dueAt: 0 }, window.start, window.end, false));
    }

    function test_weekWindowEndsAtLocalMidnightAcrossDaylightSaving() {
        const window = AgendaDates.dayWindow(localDate(2026, 2, 28), 7);
        compare(window.start, localDate(2026, 2, 28, 0).getTime());
        compare(window.end, localDate(2026, 3, 4, 0).getTime());
    }
}
