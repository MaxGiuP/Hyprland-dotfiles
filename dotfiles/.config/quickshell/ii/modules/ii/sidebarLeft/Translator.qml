import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "translator"
import "translator/Translate.js" as Translate

Item {
    id: root
    objectName: "sidebarTranslator"
    signal savePhrase(string source, string translation, string sourceLang, string targetLang)
    signal openPractice()
    property string saveFeedback: ""
    property alias inputField: inputCanvas.field
    readonly property var preferences: Config.options.language.translator
    readonly property string sourceLanguage: preferences.sourceLanguage || "auto"
    readonly property string targetLanguage: preferences.targetLanguage || "auto"
    readonly property string engine: preferences.engine?.trim() || "auto"
    property bool offline: false
    readonly property bool localPair: sourceCode === "de" && targetCode === "en"
    readonly property bool blocked: offline && !localPair
    property var languages: Translate.catalog("")
    readonly property string sourceCode: Translate.language(languages, sourceLanguage).code
    readonly property string targetCode: {
        const code = Translate.language(languages, targetLanguage).code;
        if (code !== "auto") return code;
        const local = Translation.locale.name.split("_")[0];
        return local !== sourceCode ? local : sourceCode === "en" ? "de" : "en";
    }
    readonly property string sourceText: inputCanvas.field.text.trim()
    readonly property string requestKey: JSON.stringify([offline, engine, sourceCode, targetCode, sourceText])
    readonly property string effectiveSource: result?.detected ?? sourceCode
    readonly property string primaryTranslation: result?.primary ?? ""
    readonly property bool busy: debounce.running || worker.active || queued
    readonly property bool canSwap: effectiveSource !== "auto" && effectiveSource !== targetCode
    readonly property bool narrow: width < 370
    property var result: null
    property string errorText: ""
    property string notice: ""
    property bool ready: false
    property bool queued: false
    property bool showLanguageSelector: false
    property bool languageSelectorTarget: false
    property var recent: []
    property bool expanded: false
    property int generation: 0

    function label(code) {
        return code === "auto" ? Translation.tr("Auto-detect") : Translate.language(languages, code).name;
    }
    function snapshot() {
        return {text: inputField.text, key: requestKey, result, recent, offline};
    }
    function restore(saved) {
        if (!saved) return;
        offline = !!saved.offline;
        recent = saved.recent ?? [];
        inputField.text = saved.text ?? "";
        if (saved.key === requestKey && saved.result) {
            debounce.stop();
            result = saved.result;
        }
    }
    function focusActiveItem() {
        if (showLanguageSelector) filter.forceActiveFocus();
        else inputField.forceActiveFocus();
    }
    function pickLanguage(target) {
        languageSelectorTarget = target;
        filter.clear();
        showLanguageSelector = true;
        choices.currentIndex = 0;
        focusActiveItem();
    }
    function closePicker() {
        showLanguageSelector = false;
        focusActiveItem();
    }
    function choose(code) {
        if (canSwap && code === (languageSelectorTarget ? sourceCode : targetCode)) swapLanguages();
        else if (languageSelectorTarget) preferences.targetLanguage = code;
        else preferences.sourceLanguage = code;
        recent = [code, ...recent.filter(item => item !== code)].slice(0, 6);
        closePicker();
    }
    function swapLanguages() {
        if (!canSwap) return;
        const oldSource = effectiveSource;
        const translated = primaryTranslation;
        preferences.sourceLanguage = targetCode;
        preferences.targetLanguage = oldSource;
        if (translated) inputField.text = translated;
        focusActiveItem();
    }
    function announce(text) {
        notice = text;
        clearNotice.restart();
    }
    function saveCurrent() {
        if (!primaryTranslation) return;
        savePhrase(sourceText, primaryTranslation, effectiveSource, targetCode);
        announce(saveFeedback);
    }
    function copyResult() {
        if (!primaryTranslation) return;
        Quickshell.clipboardText = primaryTranslation;
        announce(Translation.tr("Copied"));
    }
    function speak(input) {
        if (speech.running) {
            speech.stopped = true;
            speech.running = false;
            return;
        }
        const code = input ? effectiveSource : targetCode;
        const text = input ? sourceText : primaryTranslation;
        if (code === "auto" || !text) return;
        speech.input = input;
        speech.phrase = text;
        speech.stopped = false;
        speech.command = ["timeout", "90s", "python3", "-B",
            Qt.resolvedUrl("../../../scripts/languages/speak.py").toString().replace(/^file:\/\//, ""), code];
        speech.stdinEnabled = true;
        speech.running = true;
    }
    function changed() {
        if (!ready) return;
        ++generation;
        debounce.stop();
        queued = false;
        result = null;
        expanded = false;
        notice = "";
        errorText = "";
        if (worker.active) worker.running = false;
        if (speech.running) {
            speech.stopped = true;
            speech.running = false;
        }
        if (sourceText && !blocked) debounce.restart();
    }
    function request() {
        debounce.stop();
        if (blocked || !sourceText || (worker.active && worker.generation === generation)) return;
        if (sourceCode === targetCode) {
            errorText = Translation.tr("Choose two different languages.");
            return;
        }
        errorText = "";
        queued = true;
        startNext();
    }
    function startNext() {
        if (!queued || worker.active) return;
        queued = false;
        worker.generation = generation;
        worker.engines = offline ? [] : engine === "auto" ? ["auto", "bing", "yandex"] : [engine];
        worker.startAttempt();
    }
    onRequestKeyChanged: changed()
    Component.onCompleted: ready = true
    Timer {
        id: debounce
        interval: Math.max(0, Config.options.sidebar.translator.delay ?? 300)
        onTriggered: root.request()
    }
    Timer { id: clearNotice; interval: 3000; onTriggered: root.notice = "" }
    Process {
        command: ["trans", "-no-init", "-no-bidi", "-list-all"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.languages = Translate.catalog(text)
        }
    }
    Process {
        id: speech
        property bool input
        property string phrase
        property bool stopped
        onStarted: {
            write(phrase);
            stdinEnabled = false;
        }
        onExited: code => {
            if (code !== 0 && !stopped) root.announce(Translation.tr("Speech unavailable"));
        }
    }
    Process {
        id: worker
        property bool active: false
        property string phrase
        property var engines: []
        property int generation
        stdout: StdioCollector { id: output }
        stderr: StdioCollector {}
        function startAttempt() {
            active = true;
            phrase = root.sourceText.replace(/[\r\n]+/g, " ");
            command = root.offline
                ? ["timeout", "15s", Directories.liveCaptionsPythonPath, "-B",
                    Qt.resolvedUrl("../../../scripts/live_captions/translate_phrase.py").toString().replace(/^file:\/\//, ""),
                    Directories.liveCaptionsModelCachePath]
                : ["timeout", "-k", "1s", "5s", "trans", "-no-init", "-e", engines.shift(),
                "-no-browser", "-no-ansi", "-no-warn", "-hl", "en", "-show-prompt-message", "n",
                "-show-original", "n", "-show-languages", "y", "-show-original-dictionary", "n",
                "-show-translation", "y", "-show-dictionary", "y", "-show-alternatives", "y",
                "-indent", "2", "-width", "4096", "-source", root.sourceCode, "-target", root.targetCode];
            stdinEnabled = true;
            running = true;
        }
        onStarted: {
            if (generation === root.generation) write(phrase + "\n");
            stdinEnabled = false;
        }
        onExited: code => {
            // Process.running settles after onExited. A replacement must not share its streams.
            const raw = output.text;
            Qt.callLater(() => {
                if (worker.generation === root.generation) {
                    const parsed = code !== 0 || !raw.trim() ? null : root.offline
                        ? {primary: raw.trim(), detected: "de", details: ""}
                        : Translate.parse(raw, root.languages, root.sourceCode, root.targetCode);
                    if (parsed) root.result = parsed;
                    else if (worker.engines.length) {
                        worker.startAttempt();
                        return;
                    } else root.errorText = root.offline ? Translation.tr("Offline translation unavailable.")
                        : Translation.tr("Translation unavailable. Try again.");
                }
                worker.active = false;
                root.startNext();
            });
        }
    }

    Keys.onShortcutOverride: event => {
        if (showLanguageSelector && event.key === Qt.Key_Escape) event.accepted = true;
    }
    Keys.onPressed: event => {
        if (showLanguageSelector) {
            if (event.key === Qt.Key_Escape) closePicker();
            else return;
        } else if (event.modifiers === Qt.ControlModifier) {
            if (event.key === Qt.Key_L) { focusActiveItem(); inputField.selectAll(); }
            else if (event.key === Qt.Key_S) saveCurrent();
            else if (event.key === Qt.Key_R) speak(effectiveSource === "de" || !primaryTranslation);
            else if ([Qt.Key_Return,Qt.Key_Enter].includes(event.key)) request();
            else return;
        } else if (event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) {
            if (event.key === Qt.Key_S) swapLanguages();
            else if (event.key === Qt.Key_C) copyResult();
            else return;
        } else return;
        event.accepted = true;
    }

    component IconAction: SidebarActionButton {
        actionStyle: "text"
        iconOnly: true
        implicitHeight: 36
        implicitWidth: 36
    }
    component ListenAction: IconAction {
        property bool input: false
        readonly property bool playing: speech.running && speech.input === input
        iconName: playing ? "stop" : "volume_up"
        buttonText: playing ? Translation.tr("Stop listening") : Translation.tr("Listen")
            + (input && root.primaryTranslation ? "" : "  Ctrl+R")
        enabled: input ? root.sourceText.length > 0 && root.effectiveSource !== "auto" : !!root.primaryTranslation
        onClicked: root.speak(input)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        visible: !root.showLanguageSelector
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            LanguageSelectorButton {
                objectName: "translatorFrom"
                caption: root.narrow ? Translation.tr("From") : Translation.tr("Source language")
                text: root.label(root.sourceCode)
                onClicked: root.pickLanguage(false)
            }
            IconAction {
                iconName: "swap_horiz"
                buttonText: Translation.tr("Swap languages") + "  Ctrl+Shift+S"
                enabled: root.canSwap
                onClicked: root.swapLanguages()
            }
            LanguageSelectorButton {
                objectName: "translatorTo"
                caption: root.narrow ? Translation.tr("To") : Translation.tr("Target language")
                text: root.label(root.targetCode)
                onClicked: root.pickLanguage(true)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            SidebarActionButton {
                objectName: "translatorOnline"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                toggled: !root.offline
                actionStyle: "text"
                iconName: "language"
                buttonText: Translation.tr("Online")
                onClicked: root.offline = false
            }
            SidebarActionButton {
                objectName: "translatorOffline"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                toggled: root.offline
                enabled: root.localPair
                actionStyle: "text"
                iconName: "cloud_off"
                buttonText: Translation.tr("Offline") + (root.narrow ? "" : "  DE → EN")
                onClicked: root.offline = true
            }
        }
        SidebarDetail {
            visible: root.blocked
            text: Translation.tr("Offline translation supports German to English only.")
        }
        ScrollView {
            id: content
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                width: content.availableWidth
                spacing: 10
                TextCanvas {
                    id: inputCanvas
                    field.objectName: "translateInput"
                    field.placeholderText: Translation.tr("Enter text to translate…")
                    maxHeight: Math.max(110, content.height * 0.35)
                    actions: [
                        ListenAction { input: true },
                        IconAction {
                            iconName: "content_paste"
                            buttonText: Translation.tr("Paste")
                            onClicked: {
                                root.inputField.text = Quickshell.clipboardText;
                                root.focusActiveItem();
                            }
                        },
                        IconAction {
                            iconName: "backspace"
                            buttonText: Translation.tr("Clear")
                            enabled: root.inputField.length > 0
                            onClicked: {
                                root.inputField.clear();
                                root.focusActiveItem();
                            }
                        },
                        Item { Layout.fillWidth: true },
                        SidebarActionButton {
                            objectName: "translateNow"
                            implicitHeight: 36
                            iconOnly: root.narrow
                            actionStyle: "filled"
                            iconName: root.busy ? "hourglass_top" : root.errorText ? "refresh" : "translate"
                            buttonText: root.errorText ? Translation.tr("Retry") : Translation.tr("Translate")
                            enabled: !root.blocked && !!root.sourceText && !worker.active
                            onClicked: root.request()
                        }
                    ]
                }
                TextCanvas {
                    id: outputCanvas
                    isInput: false
                    maxHeight: Math.max(110, content.height * 0.45)
                    field.objectName: "translateOutput"
                    field.text: root.primaryTranslation
                    field.placeholderText: root.errorText || (root.busy ? Translation.tr("Translating…") : Translation.tr("Translation"))
                    actions: [
                        ListenAction {},
                        IconAction {
                            iconName: "content_copy"
                            buttonText: Translation.tr("Copy translation") + "  Ctrl+Shift+C"
                            enabled: !!root.primaryTranslation
                            onClicked: root.copyResult()
                        },
                        IconAction {
                            iconName: "travel_explore"
                            visible: !root.offline
                            buttonText: Translation.tr("Search the web")
                            enabled: !!root.primaryTranslation
                            onClicked: {
                                const config = Config.options.search;
                                const query = [root.primaryTranslation, ...config.excludedSites.map(site => "-site:" + site)];
                                Qt.openUrlExternally(config.engineBaseUrl + encodeURIComponent(query.join(" ")));
                            }
                        },
                        Item { Layout.fillWidth: true },
                        SidebarActionButton {
                            objectName: "savePhraseButton"
                            implicitHeight: 36
                            actionStyle: "tonal"
                            iconName: "bookmark_add"
                            iconOnly: root.narrow
                            buttonText: Translation.tr("Save phrase")
                            enabled: !!root.primaryTranslation
                            onClicked: root.saveCurrent()
                        }
                    ]
                }
                SidebarDetail {
                    visible: !!root.notice || (!!root.errorText && !!root.primaryTranslation)
                    text: root.notice || root.errorText
                    color: Appearance.colors.colPrimary
                }
                RowLayout {
                    Layout.fillWidth: true
                    SidebarActionButton {
                        objectName: "openPracticeButton"
                        iconName: "school"
                        buttonText: Translation.tr("Practice")
                        onClicked: root.openPractice()
                    }
                    Item { Layout.fillWidth: true }
                    SidebarActionButton {
                        visible: !!root.result?.details
                        Layout.minimumWidth: 0
                        iconOnly: root.narrow
                        actionStyle: "text"
                        iconName: root.expanded ? "expand_less" : "expand_more"
                        buttonText: Translation.tr("More meanings")
                        onClicked: root.expanded = !root.expanded
                    }
                }
                SidebarDetail {
                    visible: root.expanded
                    text: root.result?.details ?? ""
                    font.pixelSize: 15
                }
                SidebarDetail {
                    visible: !root.expanded
                    text: "Ctrl+Enter  " + Translation.tr("Translate") + "    ·    Ctrl+S  " + Translation.tr("Save phrase")
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }
    ColumnLayout {
        visible: root.showLanguageSelector
        anchors.fill: parent
        anchors.margins: 12
        spacing: 7
        RowLayout {
            Layout.fillWidth: true
            IconAction {
                iconName: "arrow_back"
                buttonText: Translation.tr("Back")
                onClicked: root.closePicker()
            }
            SidebarSectionTitle {
                text: root.languageSelectorTarget ? Translation.tr("Target language") : Translation.tr("Source language")
            }
        }
        SidebarInput {
            id: filter
            objectName: "languageSearch"
            iconName: "search"
            placeholderText: Translation.tr("Search languages…")
            onTextChanged: choices.currentIndex = 0
            Keys.onDownPressed: choices.incrementCurrentIndex()
            Keys.onUpPressed: choices.decrementCurrentIndex()
            onAccepted: if (choices.currentIndex >= 0) root.choose(choices.model[choices.currentIndex].code)
        }
        SidebarDetail {
            visible: !choices.count
            text: Translation.tr("No matching languages")
        }
        ListView {
            id: choices
            objectName: "translationLanguages"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 3
            model: {
                const q = filter.text.trim().toLowerCase();
                const preferred = [root.languageSelectorTarget ? root.targetCode : root.sourceCode, ...root.recent,
                    root.sourceCode, root.targetCode, "de", "en"];
                const all = root.languages.slice();
                if (!root.languageSelectorTarget)
                    all.unshift({name:root.label("auto"), code:"auto", english:"Auto-detect"});
                const score = row => {
                    const pos = preferred.indexOf(row.code);
                    return q && row.code.toLowerCase() === q ? -1 : pos < 0 ? preferred.length : pos;
                };
                return all.filter(row => [row.name, row.english, row.code].join(" ").toLowerCase().includes(q))
                    .sort((a,b) => score(a) - score(b));
            }
            delegate: SidebarActionButton {
                required property var modelData
                width: ListView.view.width
                actionStyle: "row"
                toggled: ListView.isCurrentItem
                buttonText: modelData.name + (modelData.code === "auto" ? "" : "  ·  " + modelData.code)
                onClicked: root.choose(modelData.code)
            }
        }
    }
}
