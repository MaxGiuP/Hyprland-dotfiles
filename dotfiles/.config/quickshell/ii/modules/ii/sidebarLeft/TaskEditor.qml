import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    spacing: 8
    property var original: null
    property bool unavailable: false
    property bool editing: false
    function focusTitle() { title.forceActiveFocus(); }
    readonly property real dueAt: parseDue(day.text.trim(), time.text.trim())
    signal closed(bool created)

    function begin(card, draft) {
        original = card;
        unavailable = false;
        title.text = card?.title ?? draft;
        notes.text = card?.description ?? "";
        day.text = card?.dueAt ? Qt.formatDate(new Date(card.dueAt), "yyyy-MM-dd") : "";
        time.text = card?.dueAt ? Qt.formatTime(new Date(card.dueAt), "HH:mm") : "";
        editing = true;
        title.forceActiveFocus();
    }

    function setDue(days) {
        const date = new Date();
        date.setDate(date.getDate() + days);
        day.text = Qt.formatDate(date, "yyyy-MM-dd");
        if (!time.text.trim()) time.text = "23:59";
    }

    function parseDue(dateText, timeText) {
        if (!dateText && !timeText) return 0;
        const date = /^(\d{4})-(\d{2})-(\d{2})$/.exec(dateText);
        const clock = /^(\d{1,2}):(\d{2})$/.exec(timeText || "23:59");
        if (!date || !clock) return -1;
        const local = new Date(+date[1], +date[2] - 1, +date[3], +clock[1], +clock[2]);
        // JS rolls invalid dates and skipped DST times forward.
        if (local.getFullYear() !== +date[1] || local.getMonth() !== +date[2] - 1
                || local.getDate() !== +date[3] || local.getHours() !== +clock[1]
                || local.getMinutes() !== +clock[2]) return -1;
        if (original?.dueAt) {
            const saved = new Date(original.dueAt);
            if (Qt.formatDate(saved, "yyyy-MM-dd") === dateText && Qt.formatTime(saved, "HH:mm") === timeText)
                return original.dueAt;
        }
        return local.getTime();
    }

    function save() {
        if (!saveButton.enabled) return;
        const ok = original ? Todo.updateTask(original.id, title.text, notes.text, dueAt)
                            : TaskBoard.addTask(title.text, notes.text, dueAt);
        if (ok) closed(!original);
        else unavailable = true;
    }

    component Field: ToolbarTextField {
        Layout.fillHeight: false
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 44
        color: Appearance.m3colors.m3onSurface
        placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
        Accessible.name: placeholderText
        background: Rectangle {
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            border.width: parent.activeFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
    }

    SidebarSectionTitle {
        text: root.original ? Translation.tr("Edit task") : Translation.tr("New task")
    }
    Field {
        id: title
        objectName: "editorTitle"
        placeholderText: Translation.tr("Task title")
        onAccepted: root.save()
    }
    TextArea {
        id: notes
        objectName: "editorNotes"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.minimumHeight: 66
        color: Appearance.m3colors.m3onSurface
        placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
        placeholderText: Translation.tr("Notes (optional)")
        Accessible.name: placeholderText
        wrapMode: TextEdit.Wrap
        textFormat: TextEdit.PlainText
        padding: 10
        background: Rectangle {
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            border.width: notes.activeFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
    }
    SidebarSectionTitle { text: Translation.tr("Due date") }
    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        SidebarActionButton {
            actionStyle: "tonal"
            buttonText: Translation.tr("Today")
            Layout.minimumWidth: 0
            onClicked: root.setDue(0)
        }
        SidebarActionButton {
            objectName: "dueTomorrow"
            actionStyle: "tonal"
            buttonText: Translation.tr("Tomorrow")
            Layout.minimumWidth: 0
            onClicked: root.setDue(1)
        }
        SidebarActionButton {
            actionStyle: "text"
            iconOnly: true
            iconName: "event_busy"
            buttonText: Translation.tr("Clear due date")
            enabled: !!day.text || !!time.text
            onClicked: { day.clear(); time.clear(); }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Field {
            id: day
            objectName: "editorDate"
            placeholderText: "YYYY-MM-DD"
            Accessible.name: Translation.tr("Due date")
            onAccepted: time.forceActiveFocus()
        }
        Field {
            id: time
            objectName: "editorTime"
            Layout.preferredWidth: 90
            Layout.maximumWidth: 104
            placeholderText: "23:59"
            Accessible.name: Translation.tr("Due time")
            onAccepted: root.save()
        }
    }
    SidebarDetail {
        visible: root.unavailable || root.dueAt < 0
        text: root.unavailable ? Translation.tr("This task is no longer available.")
            : Translation.tr("Enter a valid date (YYYY-MM-DD) and time (HH:mm).")
    }
    RowLayout {
        Layout.alignment: Qt.AlignRight
        SidebarActionButton {
            actionStyle: "text"
            buttonText: Translation.tr("Cancel")
            onClicked: root.closed(false)
        }
        SidebarActionButton {
            id: saveButton
            objectName: "saveTask"
            actionStyle: "filled"
            buttonText: Translation.tr("Save")
            enabled: !!title.text.trim() && root.dueAt >= 0
            onClicked: root.save()
        }
    }
}
