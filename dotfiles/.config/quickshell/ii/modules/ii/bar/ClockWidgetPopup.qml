import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "../sidebarRight/calendar/agenda_dates.js" as AgendaDates
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root
    horizontalOffset: -20
    property real contentWidth: 340
    property string formattedDate: DateTime.formatDate("dddd, MMMM dd, yyyy")
    property string formattedTime: DateTime.time
    property string formattedUptime: DateTime.uptime
    property string upcomingSection: getUpcomingSummary()

    function getUpcomingSummary() {
        const upcomingItems = UnifiedAgenda.upcomingEvents;

        if (upcomingItems.length === 0) {
            return Translation.tr("No upcoming events");
        }

        const visibleItems = upcomingItems.slice(0, 8);
        let summary = visibleItems.map((item, index) => {
            const ts = item.timestamp;
            const dateOnly = !!item.allDay || !!item.dateOnly;
            const date = AgendaDates.displayDate(ts, dateOnly);
            const datePart = ts > 0 ? date.toLocaleDateString(Translation.locale, "dd MMM yyyy") : "";
            const timePart = dateOnly
                ? Translation.tr("All day")
                : ts > 0 ? date.toLocaleTimeString(Translation.locale, "HH:mm") : "";
            const when = [datePart, timePart].filter(part => part.length > 0).join(" ");
            return `  ${index + 1}. ${item.title}${when.length > 0 ? ` • ${when}` : ""}`;
        }).join("\n");

        if (upcomingItems.length > visibleItems.length) {
            summary += `\n  ${Translation.tr("... and %1 more").arg(upcomingItems.length - visibleItems.length)}`;
        }
        return summary;
    }

    ColumnLayout {
        id: columnLayout
        anchors.centerIn: parent
        spacing: 4

        StyledPopupHeaderRow {
            icon: "calendar_month"
            label: root.formattedDate
        }

        StyledPopupValueRow {
            icon: "timelapse"
            label: Translation.tr("System uptime:")
            value: root.formattedUptime
        }

        Column {
            spacing: 0
            Layout.fillWidth: true

            StyledPopupValueRow {
                icon: "event"
                label: Translation.tr("Upcoming events:")
                value: ""
            }

            StyledText {
                width: root.contentWidth
                horizontalAlignment: Text.AlignLeft
                wrapMode: Text.Wrap
                color: Appearance.colors.colOnSurfaceVariant
                text: root.upcomingSection
            }
        }
    }
}
