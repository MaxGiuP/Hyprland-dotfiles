pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

// Attach only to explicit prose editors, never to a generic TextField.
QtObject {
    id: root
    required property var editor
    readonly property string screenName: (editor as Item)?.QsWindow.window?.screen?.name ?? ""
    readonly property bool eligible: !!editor && editor.activeFocus && editor.visible && editor.enabled
        && !editor.readOnly && !(editor.inputMethodHints & (Qt.ImhHiddenText | Qt.ImhSensitiveData
            | Qt.ImhNoPredictiveText | Qt.ImhUrlCharactersOnly | Qt.ImhEmailCharactersOnly))
    property bool userEdited: false
    property bool applying: false
    property rect caretRect: Qt.rect(0, 0, 0, 0)
    readonly property real windowWidth: (editor as Item)?.QsWindow.window?.width ?? 0
    readonly property real windowHeight: (editor as Item)?.QsWindow.window?.height ?? 0

    function updateCaretRect() {
        const item = root.editor as Item;
        const cr = root.editor?.cursorRectangle;
        if (item && cr && item.QsWindow?.window) {
            const pt = item.mapToItem(null, cr.x, cr.y);
            root.caretRect = Qt.rect(pt.x, pt.y, Math.max(1, cr.width), Math.max(16, cr.height));
        } else {
            root.caretRect = Qt.rect(0, 0, 0, 0);
        }
    }

    function syncFocus() {
        userEdited = false;
        if (eligible) {
            updateCaretRect();
            TypingAssistant.attach(root);
        } else {
            caretRect = Qt.rect(0, 0, 0, 0);
            TypingAssistant.detach(root);
        }
    }
    onEligibleChanged: syncFocus()
    Component.onCompleted: syncFocus()
    Component.onDestruction: TypingAssistant.detach(root)

    function report() {
        if (!eligible || applying) return;
        updateCaretRect();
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
