"""Exercise the sidebar's real date-label functions in Qt, without desktop services."""

import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SIDEBAR = ROOT / "modules/ii/sidebarRight"


def label_component(path, names):
    source = path.read_text()
    functions = []
    for name in names:
        match = re.search(rf"^    function {name}\(.*?^    }}", source, re.M | re.S)
        if match is None:
            raise AssertionError(f"Missing date-label function: {path}:{name}")
        functions.append(match.group())
    return "import QtQuick\nimport AgendaTest 1.0\nItem {\n    id: root\n" + "\n".join(functions) + "\n}\n"


class SidebarAgendaYearTests(unittest.TestCase):
    def test_event_and_task_labels_include_their_actual_year(self):
        with tempfile.TemporaryDirectory(prefix="sidebar-agenda-year-") as temp:
            fixture = Path(temp)
            module = fixture / "AgendaTest"
            module.mkdir()
            (module / "qmldir").write_text(
                "module AgendaTest\nsingleton Translation 1.0 Translation.qml\n"
            )
            (module / "Translation.qml").write_text('''pragma Singleton
import QtQuick
QtObject {
    property var locale: Qt.locale("en_GB")
    function tr(text) { return text }
}
''')
            common = ["dateOnlyDisplayDate", "isDateOnlyTask", "isAllDayTask"]
            (fixture / "TaskLabels.qml").write_text(label_component(
                SIDEBAR / "todo/TaskList.qml", common + ["formatDueLabel"]
            ))
            (fixture / "CalendarLabels.qml").write_text(label_component(
                SIDEBAR / "calendar/CalendarWidget.qml",
                common + ["capitalizeFirst", "formatDateWithCapitalMonth",
                          "formatTaskDateTime", "formatUpcomingDateTime"],
            ))
            (fixture / "tst_labels.qml").write_text('''import QtQuick
import QtTest
TestCase {
    name: "SidebarAgendaYearLabels"
    TaskLabels { id: tasks }
    CalendarLabels { id: calendar }
    function test_labels_data() {
        const rows = [];
        for (const year of [2023, 2026, 2027]) {
            for (const kind of ["timed-event", "all-day-event", "date-only-task", "local-task", "mail"]) {
                rows.push({ tag: year + "-" + kind, year: year, kind: kind });
            }
        }
        return rows;
    }
    function test_labels(data) {
        const allDay = data.kind === "all-day-event";
        const dateOnly = data.kind === "date-only-task";
        const at = allDay || dateOnly ? Date.UTC(data.year, 9, 18)
            : new Date(data.year, 9, 18, 12, 30).getTime();
        const item = {
            kind: data.kind.endsWith("event") ? "event" : "task",
            source: data.kind === "local-task" ? "local"
                : data.kind === "mail" ? "mail" : "quickmail-task",
            dueAt: at, at: at, allDay: allDay, dateOnly: dateOnly,
        };
        const taskLabel = tasks.formatDueLabel(item);
        const calendarLabel = calendar.formatUpcomingDateTime(item);
        if (!/Today|Tomorrow/.test(taskLabel))
            verify(taskLabel.includes(String(data.year)), "Agenda label omits year: " + taskLabel);
        verify(calendarLabel.includes(String(data.year)), "Calendar label omits year: " + calendarLabel);
    }
}
''')
            result = subprocess.run(
                [os.environ.get("QMLTESTRUNNER", "/usr/lib/qt6/bin/qmltestrunner"),
                 "-import", str(fixture), "-input", str(fixture)],
                env={**os.environ, "QT_QPA_PLATFORM": "offscreen", "QSG_RHI_BACKEND": "software"},
                capture_output=True, text=True, timeout=20,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
