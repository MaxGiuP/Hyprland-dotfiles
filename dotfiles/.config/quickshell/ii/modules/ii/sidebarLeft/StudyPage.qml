import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../services/StudyCards.js" as Cards

ScrollView {
    id: root
    objectName: "studyPage"
    clip: true
    contentWidth: availableWidth
    property bool library: false
    property bool dictation: false
    property bool reverse: false
    property bool revealed: false
    property var chosen: null
    property string removeId: ""
    property bool adding: false
    readonly property bool tight: availableWidth < 360
    readonly property var card: chosen ?? StudyDeck.pending[0] ?? null
    readonly property string prompt: dictation ? "" : (reverse ? card?.back : card?.front) ?? ""
    readonly property string solution: (dictation || reverse ? card?.front : card?.back) ?? ""
    readonly property string lang: (reverse ? card?.other : card?.lang) ?? ""
    readonly property string target: (dictation || reverse ? card?.lang : card?.other) ?? ""
    readonly property bool correct: Cards.matches(answer.text, solution, target)
    readonly property color surface: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
    readonly property var filtered: {
        if (!library) return [];
        const query = search.text.toLowerCase().trim();
        return query ? StudyDeck.cards.filter(c => [c.front, c.back, c.hint].join(" ").toLowerCase().includes(query)) : StudyDeck.cards;
    }
    signal openTranslator()

    function language(code) {
        if (code === "de") return "Deutsch";
        if (code === "en") return "English";
        return code.toUpperCase();
    }
    function focusActiveItem() {
        if (library) (adding ? german : search).forceActiveFocus();
        else if (!card) browse.forceActiveFocus(Qt.TabFocusReason);
        else if (revealed) rateGood.forceActiveFocus();
        else answer.forceActiveFocus();
    }
    function mode(listening) {
        library = false;
        if (dictation !== listening) {
            dictation = listening;
            resetInput();
        }
        focusActiveItem();
        if (dictation && card && !StudyDeck.speaking) StudyDeck.listen(card.front,card.lang);
    }
    function focusSearch() {
        library = true;
        adding = false;
        removeId = "";
        search.forceActiveFocus(Qt.ShortcutFocusReason);
        search.selectAll();
    }
    function resetInput() {
        revealed = false;
        answer.clear();
        contentItem.contentY = 0;
    }
    function showCard(item) {
        library = false;
        adding = false;
        removeId = "";
        chosen = item;
        resetInput();
        focusActiveItem();
    }
    function grade(remembered) {
        if (card && revealed && StudyDeck.grade(card.id, remembered)) showCard(null);
    }
    function reveal() {
        if (!card || revealed) return;
        chosen = card;
        revealed = true;
        rateGood.forceActiveFocus(Qt.TabFocusReason);
        Qt.callLater(() => {
            if (revealed) root.contentItem.contentY = Math.max(0, review.y + review.height - root.availableHeight + 12);
        });
    }
    function undo() {
        if (StudyDeck.undo()) showCard(null);
    }
    function addPair() {
        if (StudyDeck.savePhrase(german.text, english.text, "de", "en")) {
            german.clear();
            english.clear();
            showCard(null);
        }
    }

    onCardChanged: resetInput()
    onReverseChanged: resetInput()
    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape && (root.library || root.revealed || root.chosen)) event.accepted = true;
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape && (library || revealed || chosen)) {
            if (library) { library = false; adding = false; focusActiveItem(); }
            else showCard(null);
        } else if (event.key === Qt.Key_R && event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier) && !library) {
            if (!event.isAutoRepeat) mode(!dictation);
        } else if (event.key === Qt.Key_R && event.modifiers === Qt.ControlModifier && !library && card) {
            StudyDeck.listen(card.front, card.lang);
        } else if (!library && revealed && !(event.modifiers & ~Qt.KeypadModifier) && [Qt.Key_1, Qt.Key_2].includes(event.key)) {
            if (!event.isAutoRepeat) grade(event.key === Qt.Key_2);
        } else if (!library && !revealed && card && event.key === Qt.Key_Return) reveal();
        else return;
        event.accepted = true;
    }

    component IconButton: SidebarActionButton {
        iconOnly: true
        actionStyle: "text"
    }
    component Phrase: SidebarDetail {
        font.pixelSize: text.length > 100 ? 18 : root.tight ? 20 : 23
        font.weight: Font.Medium
        color: Appearance.m3colors.m3onSurface
    }
    ColumnLayout {
        width: Math.min(root.availableWidth, 680)
        x: Math.max(0, (root.availableWidth - width) / 2)
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.bottomMargin: 0
            spacing: 4
            SidebarActionButton {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                actionStyle: "text"
                toggled: !root.library && !root.dictation
                iconOnly: root.tight
                iconName: root.tight || root.availableWidth > 465 ? "school" : ""
                buttonText: Translation.tr("Review")
                onClicked: root.mode(false)
            }
            SidebarActionButton {
                objectName: "dictationMode"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                actionStyle: "text"
                toggled: !root.library && root.dictation
                iconOnly: root.tight
                iconName: root.tight || root.availableWidth > 465 ? "headphones" : ""
                buttonText: Translation.tr("Dictation")
                onClicked: root.mode(true)
            }
            SidebarActionButton {
                id: browse
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                actionStyle: "text"
                toggled: root.library
                iconOnly: root.tight
                iconName: root.tight || root.availableWidth > 465 ? "style" : ""
                buttonText: Translation.tr("Library")
                onClicked: root.focusSearch()
            }
            IconButton {
                visible: Config.options?.sidebar?.translator?.enable ?? false
                iconName: "translate"
                buttonText: Translation.tr("Translator") + " (Ctrl+T)"
                onClicked: root.openTranslator()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 12
            SidebarDetail {
                text: root.library ? Translation.tr("%1 phrases").arg(root.filtered.length)
                    : Translation.tr("%1 due · %2 reviewed today").arg(StudyDeck.dueCount).arg(StudyDeck.reviewedToday)
            }
            IconButton {
                visible: StudyDeck.canUndo
                buttonText: Translation.tr("Undo")
                iconName: "undo"
                onClicked: root.undo()
            }
            IconButton {
                visible: root.library
                iconName: root.adding ? "close" : "add"
                buttonText: root.adding ? Translation.tr("Cancel") : Translation.tr("Add a phrase")
                onClicked: { root.adding = !root.adding; root.focusActiveItem(); }
            }
        }
        SidebarDetail {
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            visible: !!text
            text: StudyDeck.error || StudyDeck.feedback
            color: StudyDeck.error ? Appearance.m3colors.m3onSurface : Appearance.colors.colPrimary
            Accessible.role: Accessible.AlertMessage
        }

        ColumnLayout {
            id: review
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            visible: !root.library && !!root.card
            spacing: 12
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: content.implicitHeight + 36
                color: root.surface
                radius: 20
                ColumnLayout {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 14
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !root.dictation
                        spacing: 4
                        SidebarSectionTitle {
                            color: Appearance.colors.colPrimary
                            text: root.language(root.lang)
                        }
                        IconButton {
                            iconName: "swap_horiz"
                            buttonText: Translation.tr("Swap languages")
                            onClicked: { root.reverse = !root.reverse; root.focusActiveItem(); }
                        }
                        IconButton {
                            iconName: StudyDeck.speaking ? "stop" : "volume_up"
                            buttonText: Translation.tr("Listen") + " (Ctrl+R)"
                            onClicked: if (root.card) StudyDeck.listen(root.card.front, root.card.lang)
                        }
                    }
                    Phrase { visible: !root.dictation; text: root.prompt }
                    SidebarActionButton {
                        visible: root.dictation
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: content.width
                        iconName: StudyDeck.speaking ? "stop" : "volume_up"
                        buttonText: StudyDeck.speaking ? Translation.tr("Stop listening") : Translation.tr("Play phrase") + "  Ctrl+R"
                        onClicked: {
                            StudyDeck.listen(root.card.front, root.card.lang);
                            root.focusActiveItem();
                        }
                    }
                    Rectangle {
                        implicitHeight: 1
                        Layout.fillWidth: true
                        color: Qt.alpha(Appearance.m3colors.m3outline,0.25)
                    }
                    SidebarSectionTitle {
                        color: Appearance.colors.colPrimary
                        text: root.language(root.target)
                    }
                    SidebarInput {
                        id: answer
                        objectName: "answer"
                        visible: !root.revealed
                        placeholderText: root.dictation ? Translation.tr("Type what you hear…") : Translation.tr("Type your answer…")
                        onTextEdited: if (text.length && !root.chosen) root.chosen = root.card
                        onAccepted: root.reveal()
                    }
                    SidebarDetail {
                        visible: root.revealed && !!answer.text.trim()
                        text: root.correct ? Translation.tr("Matches the answer") : Translation.tr("Your answer · %1").arg(answer.text)
                        color: Appearance.colors.colPrimary
                    }
                    Phrase { objectName: "writtenSolution"; visible: root.revealed; text: root.revealed ? root.solution : "" }
                    SidebarDetail {
                        visible: root.revealed && root.dictation
                        text: visible ? root.card?.back ?? "" : ""
                        font.pixelSize: 16
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.revealed && !!tip.text
                        implicitHeight: tip.implicitHeight + 24
                        color: Qt.alpha(Appearance.colors.colPrimary,0.09)
                        radius: 12
                        SidebarDetail {
                            id: tip
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 12
                            text: root.card?.hint ?? ""
                            font.pixelSize: 14
                        }
                    }
                    SidebarActionButton {
                        Layout.fillWidth: true
                        visible: !root.revealed
                        actionStyle: "filled"
                        buttonText: Translation.tr("Show answer") + "  ↵"
                        onClicked: root.reveal()
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.revealed
                        spacing: 8
                        SidebarActionButton {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            buttonText: "1  " + Translation.tr("Again")
                            onClicked: root.grade(false)
                        }
                        SidebarActionButton {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            actionStyle: "filled"
                            id: rateGood
                            buttonText: "2  " + Translation.tr("Got it")
                            onClicked: root.grade(true)
                        }
                    }
                }
            }
            SidebarDetail {
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                text: root.revealed ? Translation.tr("Compare your wording and choose when to review.")
                    : root.dictation ? Translation.tr("Press Enter to check your spelling. Use ae, oe, ue or ss if needed.")
                    : Translation.tr("Press Enter to reveal the answer. Ctrl+R plays the phrase.")
            }
        }
        ColumnLayout {
            visible: !root.library && !root.card && StudyDeck.ready
            Layout.fillWidth: true
            Layout.margins: 24
            spacing: 14
            MaterialSymbol { text: "task_alt"; iconSize: 38; color: Appearance.colors.colPrimary; Layout.alignment: Qt.AlignHCenter }
            SidebarSectionTitle { text: Translation.tr("You're all caught up"); horizontalAlignment: Text.AlignHCenter }
            SidebarDetail {
                text: Translation.tr("Five new phrases each day. Pick any card in your library to keep practising.")
                horizontalAlignment: Text.AlignHCenter
            }
            SidebarActionButton {
                Layout.alignment: Qt.AlignHCenter
                buttonText: Translation.tr("Browse phrases")
                onClicked: root.focusSearch()
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.topMargin: 0
            visible: root.library
            spacing: 8
            ColumnLayout {
                visible: root.adding
                Layout.fillWidth: true
                SidebarInput {
                    id: german
                    maximumLength: 2000
                    placeholderText: "Deutsch"
                    onAccepted: english.forceActiveFocus()
                }
                SidebarInput {
                    id: english
                    maximumLength: 2000
                    placeholderText: "English"
                    onAccepted: if (save.enabled) root.addPair()
                }
                SidebarActionButton {
                    id: save
                    Layout.fillWidth: true
                    enabled: !!german.text.trim() && !!english.text.trim()
                    actionStyle: "filled"
                    buttonText: Translation.tr("Save phrase")
                    onClicked: root.addPair()
                }
            }
            SidebarInput {
                id: search
                iconName: "search"
                objectName: "practiceSearch"
                placeholderText: Translation.tr("Find a phrase…")
                onTextChanged: {
                    root.removeId = "";
                    list.positionViewAtBeginning();
                }
                onAccepted: if (root.filtered.length) root.showCard(root.filtered[0])
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(210, root.availableHeight - (root.adding ? 362 : 194))
                model: root.filtered
                spacing: 6
                clip: true
                reuseItems: true
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    id: line
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: Math.max(66, labels.implicitHeight + 20)
                    color: pick.hovered || pick.visualFocus ? Appearance.colors.colLayer2Hover : root.surface
                    radius: 14
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 5
                        spacing: 2
                        AbstractButton {
                            id: pick
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.fillHeight: true
                            hoverEnabled: true
                            Accessible.name: line.modelData.front
                            onClicked: root.showCard(line.modelData)
                            contentItem: ColumnLayout {
                                id: labels
                                spacing: 3
                                SidebarSectionTitle { text: line.modelData.front; textFormat: Text.PlainText }
                                SidebarDetail { text: line.modelData.back; maximumLineCount: 2; elide: Text.ElideRight }
                            }
                        }
                        IconButton {
                            iconName: "volume_up"
                            buttonText: Translation.tr("Listen")
                            onClicked: StudyDeck.listen(line.modelData.front, line.modelData.lang)
                        }
                        IconButton {
                            readonly property bool confirm: root.removeId === line.modelData.id
                            iconName: confirm ? "check" : "remove_circle_outline"
                            buttonText: confirm ? Translation.tr("Confirm removal") : Translation.tr("Remove")
                            onClicked: {
                                if (confirm) {
                                    StudyDeck.remove(line.modelData.id);
                                    root.removeId = "";
                                } else root.removeId = line.modelData.id;
                            }
                        }
                    }
                }
            }
        }
    }
}
