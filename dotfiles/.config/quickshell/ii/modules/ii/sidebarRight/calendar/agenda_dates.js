function value(item, camelName, snakeName) {
    if (!item) return undefined;
    return item[camelName] !== undefined ? item[camelName] : item[snakeName];
}

function timestamp(input) {
    if (input === undefined || input === null || input === "") return NaN;
    const instant = input instanceof Date ? input : new Date(input);
    return instant.getTime();
}

function startOfDay(value) {
    const instant = value instanceof Date ? value : new Date(value);
    if (isNaN(instant.getTime())) return NaN;
    return new Date(instant.getFullYear(), instant.getMonth(), instant.getDate()).getTime();
}

// Count local calendar days so the window still ends at midnight across DST.
function dayWindow(value, days) {
    const start = startOfDay(value);
    const end = new Date(start);
    end.setDate(end.getDate() + days);
    return { start: start, end: end.getTime() };
}

function taskIntersectsRange(task, from, to, includeUndated) {
    const due = Number(task.timestamp ?? task.dueAt ?? 0);
    if (!Number.isFinite(due)) return false;
    if (due <= 0) return includeUndated === true;
    if (task.dateOnly === true) {
        const day = utcCalendarDay(due);
        return day >= localCalendarDay(from) && day <= localCalendarDay(to - 1);
    }
    return due >= from && due < to;
}

function displayDate(value, dateOnly) {
    const date = new Date(value);
    if (!dateOnly) return date;
    return new Date(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate(), 12);
}

function sortTime(value, dateOnly) {
    const time = Number(value);
    if (!Number.isFinite(time) || time <= 0) return Number.MAX_SAFE_INTEGER;
    return dateOnly ? startOfDay(displayDate(time, true)) : time;
}

function utcCalendarDay(value) {
    const instant = value instanceof Date ? value : new Date(value);
    if (isNaN(instant.getTime())) return NaN;
    return Math.floor(Date.UTC(
        instant.getUTCFullYear(),
        instant.getUTCMonth(),
        instant.getUTCDate()
    ) / 86400000);
}

function localCalendarDay(value) {
    const instant = value instanceof Date ? value : new Date(value);
    if (isNaN(instant.getTime())) return NaN;
    return Math.floor(Date.UTC(
        instant.getFullYear(),
        instant.getMonth(),
        instant.getDate()
    ) / 86400000);
}

function isAllDayEvent(event) {
    return !!event && (event.allDay === true || event.all_day === true);
}

function eventStart(event) {
    // A task timestamp or deadline is not a calendar start. The bridge sends
    // startAt on raw appointments and UnifiedAgenda tags normalized events.
    if (!event || (event.kind && event.kind !== "event") || event.source === "quickmail-task"
            || /^(cancelled|canceled|deleted)$/i.test(event.status ?? "")) return NaN;
    const direct = value(event, "startAt", "start_at");
    const start = timestamp(direct ?? (event.kind === "event" ? event.timestamp : undefined));
    return start > 0 ? start : NaN;
}

function eventEnd(event) {
    return timestamp(value(event, "endAt", "end_at"));
}

function normalizedEventEnd(event, start) {
    let end = eventEnd(event);
    if (isNaN(end) || end <= start) end = start + 1;
    return end;
}

// Calendar providers encode all-day dates as UTC-midnight boundaries and the
// end date is exclusive. Comparing those values as local instants shifts days
// during DST and makes a one-day event appear on tomorrow as well.
function eventIntersectsDate(event, dateValue) {
    const start = eventStart(event);
    if (isNaN(start)) return false;

    if (isAllDayEvent(event)) {
        const day = localCalendarDay(dateValue);
        const startDay = utcCalendarDay(start);
        let endDay = utcCalendarDay(eventEnd(event));
        if (isNaN(day) || isNaN(startDay)) return false;
        if (isNaN(endDay) || endDay <= startDay) endDay = startDay + 1;
        return day >= startDay && day < endDay;
    }

    const dayStart = startOfDay(dateValue);
    if (isNaN(dayStart)) return false;
    const dayDate = new Date(dayStart);
    const nextDay = new Date(
        dayDate.getFullYear(),
        dayDate.getMonth(),
        dayDate.getDate() + 1
    ).getTime();
    return start < nextDay && normalizedEventEnd(event, start) > dayStart;
}

function eventIntersectsRange(event, rangeStart, rangeEnd) {
    const start = eventStart(event);
    const from = timestamp(rangeStart);
    const to = timestamp(rangeEnd);
    if (isNaN(start) || isNaN(from) || isNaN(to) || to <= from) return false;

    if (isAllDayEvent(event)) {
        const firstDay = localCalendarDay(from);
        const finalDay = localCalendarDay(new Date(to - 1)) + 1;
        const startDay = utcCalendarDay(start);
        let endDay = utcCalendarDay(eventEnd(event));
        if (isNaN(firstDay) || isNaN(finalDay) || isNaN(startDay)) return false;
        if (isNaN(endDay) || endDay <= startDay) endDay = startDay + 1;
        return startDay < finalDay && endDay > firstDay;
    }

    return start < to && normalizedEventEnd(event, start) > from;
}

function eventEndsAfterDate(event, dateValue) {
    const start = eventStart(event);
    if (isNaN(start)) return false;

    if (isAllDayEvent(event)) {
        const day = localCalendarDay(dateValue);
        const startDay = utcCalendarDay(start);
        let endDay = utcCalendarDay(eventEnd(event));
        if (isNaN(day) || isNaN(startDay)) return false;
        if (isNaN(endDay) || endDay <= startDay) endDay = startDay + 1;
        return endDay > day;
    }

    const dayStart = startOfDay(dateValue);
    return !isNaN(dayStart) && normalizedEventEnd(event, start) > dayStart;
}

function eventsInRange(items, from, to) {
    return items.filter(item => eventIntersectsRange(item, from, to))
        .sort((a, b) => sortTime(eventStart(a), isAllDayEvent(a)) - sortTime(eventStart(b), isAllDayEvent(b))
            || String(a.title ?? "").localeCompare(String(b.title ?? "")));
}

function upcomingEvents(items, now, days) {
    return eventsInRange(items, now, dayWindow(now, days).end);
}
