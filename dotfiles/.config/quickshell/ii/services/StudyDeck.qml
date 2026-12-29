pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "StudyCards.js" as Cards

Singleton {
    id: root

    property var data: Cards.empty()
    property var previous: null
    property bool ready: false
    property string error: ""
    property string feedback: ""
    property double now: Date.now()
    readonly property var cards: Cards.cards(data)
    readonly property var pending: ready ? Cards.queue(data, now) : []
    readonly property int dueCount: pending.length
    readonly property int reviewedToday: Cards.reviewed(data, now)
    readonly property bool canUndo: previous !== null
    readonly property bool speaking: voice.running

    function notify(message) {
        feedback = message;
        dismiss.restart();
    }
    function apply(next, message, reversible = true) {
        if (!ready) {
            notify(error || Translation.tr("Loading…"));
            return false;
        }
        error = "";
        // Atomic and blocking, so closing the panel immediately cannot lose a save.
        storage.setText(JSON.stringify(next));
        if (error) return false;
        previous = reversible ? data : null;
        now = Date.now();
        data = next;
        notify(message);
        return true;
    }
    function savePhrase(source, translation, sourceLang, targetLang) {
        const item = Cards.phrase(source, translation, sourceLang, targetLang, Date.now());
        if (!item) {
            notify(Translation.tr("Choose two languages and a shorter phrase."));
            return false;
        }
        const next = Cards.insert(data, item);
        if (!next) {
            notify(Translation.tr("Already in your deck"));
            return false;
        }
        return apply(next, Translation.tr("Saved to practice"));
    }
    function grade(id, remembered) {
        if (!cards.some(c => c.id === id)) return false;
        const next = Cards.grade(data, id, remembered, Date.now());
        const days = next.reviews[id].days;
        return apply(next, !days ? Translation.tr("Back in 5 minutes")
            : days === 1 ? Translation.tr("Review tomorrow") : Translation.tr("Review in %1 days").arg(days));
    }
    function remove(id) {
        return cards.some(c => c.id === id) && apply(Cards.remove(data, id), Translation.tr("Removed from practice"));
    }
    function undo() {
        return !!previous && apply(previous, Translation.tr("Undone"), false);
    }
    function listen(text, language) {
        if (voice.running) { voice.running = false; return; }
        const code = Cards.language(language);
        if (code === "auto" || !text) { notify(Translation.tr("Speech unavailable")); return; }
        voice.line = text;
        voice.command = ["timeout", "90s", "python3", "-B",
            Qt.resolvedUrl("../scripts/languages/speak.py").toString().replace(/^file:\/\//, ""), code];
        voice.stdinEnabled = true;
        voice.running = true;
    }
    Process {
        id: voice
        property string line
        onStarted: {
            write(line + "\n");
            stdinEnabled = false;
        }
        onExited: code => {
            line = "";
            if (code !== 0 && code !== 15) root.notify(Translation.tr("Speech unavailable"));
        }
    }
    Timer { id: dismiss; interval: 3800; onTriggered: root.feedback = "" }
    Timer {
        interval: 60000
        running: root.ready && GlobalStates.sidebarLeftOpen
        repeat: true
        onTriggered: root.now = Date.now()
    }
    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() {
            if (GlobalStates.sidebarLeftOpen && root.ready)
                root.now = Date.now();
        }
    }
    FileView {
        id: storage
        path: Qt.resolvedUrl(Directories.state + "/user/study-deck.json")
        printErrors: false
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            try {
                root.data = Cards.decode(text());
                root.ready = true;
            } catch (e) {
                root.error = Translation.tr("Cannot read study data. Changes are paused.");
            }
        }
        onLoadFailed: reason => {
            if (reason === FileViewError.FileNotFound) root.ready = true;
            else root.error = Translation.tr("Cannot read study data. Changes are paused.");
        }
        onSaveFailed: {
            root.error = Translation.tr("Unable to save study progress");
            root.notify(root.error);
        }
    }
}
