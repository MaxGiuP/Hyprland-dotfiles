pragma ComponentBehavior: Bound

import QtQuick
import qs.services

// Attach only to explicit prose editors, never to a generic TextField.
QtObject {
    id: root
    required property var editor
    readonly property bool eligible: !!editor && editor.activeFocus && editor.visible && editor.enabled
        && !editor.readOnly && !(editor.inputMethodHints & (Qt.ImhHiddenText | Qt.ImhSensitiveData
            | Qt.ImhNoPredictiveText | Qt.ImhUrlCharactersOnly | Qt.ImhEmailCharactersOnly))
    property bool userEdited: false
    property bool applying: false

    function syncFocus() {
        userEdited = false;
        if (eligible) TypingAssistant.attach(root);
        else TypingAssistant.detach(root);
    }
    onEligibleChanged: syncFocus()
    Component.onCompleted: syncFocus()
    Component.onDestruction: TypingAssistant.detach(root)

    function report() {
        if (!eligible || applying) return;
        if (userEdited && !editor.inputMethodComposing && editor.selectionStart === editor.selectionEnd) {
            const pos = editor.cursorPosition;
            TypingAssistant.input(root, pos, editor.length,
                editor.getText(Math.max(0, pos - 140), pos), editor.getText(pos, pos + 1));
        } else if (!userEdited) {
            TypingAssistant.invalidate(root);
        }
        userEdited = false;
    }

    property Connections events: Connections {
        target: root.editor
        enabled: root.eligible && TypingAssistant.enabled && !root.applying
        function onTextEdited() {
            root.userEdited = true;
            Qt.callLater(root.report);
        }
        function onCursorPositionChanged() { Qt.callLater(root.report); }
        function onSelectedTextChanged() { Qt.callLater(root.report); }
    }

    function replace(edit) {
        if (!eligible || editor.inputMethodComposing || editor.selectionStart !== editor.selectionEnd
                || editor.cursorPosition !== edit.pos || editor.length !== edit.size)
            return false;
        const start = edit.pos - edit.old.length;
        if (start < 0 || editor.getText(start, edit.pos) !== edit.old) return false;
        applying = true;
        try {
            editor.remove(start, edit.pos);
            editor.insert(start, edit.new);
            editor.cursorPosition = start + edit.new.length;
        } finally {
            applying = false;
        }
        return true;
    }
}
