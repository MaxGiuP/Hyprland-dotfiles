import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Keep the live stream running. Only the current reader's view is paused.
Item {
    id: root
    objectName: "captionReview"
    required property bool interactive
    property var snapshot: []
    property string fromLanguage
    property string toLanguage
    property int position: 0
    property string feedback
    property bool saved: false
    readonly property var current: snapshot[position] ?? null
    readonly property bool reviewing: current !== null
    readonly property bool available: interactive && LiveCaptions.translating
        && LiveCaptions.synchronizedSegments.some(item => !item.pending && item.source && item.translated)
    readonly property real inset: openButton.visible ? openButton.width + 6 : 0
    visible: interactive && (reviewing || available)
    onInteractiveChanged: if (!interactive) resume()

    function pause() {
        if (!available || reviewing) return
        snapshot = CaptionSegments.reviewPairs(LiveCaptions.synchronizedSegments)
        if (!snapshot.length) return
        fromLanguage = LiveCaptions.sourceLanguage
        toLanguage = LiveCaptions.targetLanguage
        choose(snapshot.length - 1)
    }

    function choose(index) {
        if (index < 0 || index >= snapshot.length) return
        position = index
        feedback = ""
        saved = false
        viewport.contentY = 0
        root.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    function resume() {
        snapshot = []
        feedback = ""
        saved = false
        if (openButton.visible) openButton.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    function save() {
        if (!reviewing || saved) return
        saved = StudyDeck.savePhrase(current.source, current.translated, fromLanguage, toLanguage)
        feedback = StudyDeck.feedback
        root.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    Shortcut {
        sequence: "Ctrl+Shift+L"
        context: Qt.WindowShortcut
        enabled: root.visible
        onActivated: root.reviewing ? root.resume() : root.pause()
    }
    Keys.onPressed: event => {
        if (!reviewing) return
        if (event.matches(StandardKey.Save)) save()
        else if (event.key === Qt.Key_Escape) resume()
        else if (event.key === Qt.Key_Left) choose(position - 1)
        else if (event.key === Qt.Key_Right) choose(position + 1)
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            const offset = (event.key === Qt.Key_Up ? -1 : 1) * CaptionAppearance.mainTextPixelSize * 1.2
            viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height, viewport.contentY + offset))
        } else return
        event.accepted = true
    }

    component Action: Button {
        id: control
        required property string symbol
        property bool accent: false
        implicitWidth: 32
        implicitHeight: 32
        padding: 0
        focusPolicy: Qt.StrongFocus
        opacity: enabled ? 1 : 0.45
        ToolTip.visible: hovered || visualFocus
        ToolTip.text: text
        ToolTip.delay: 350
        background: Rectangle {
            radius: height / 2
            color: control.accent ? Appearance.colors.colPrimary
                : Qt.alpha(Appearance.colors.colOnSurface, control.hovered || control.down ? 0.17 : 0.07)
            border.width: control.visualFocus ? 2 : 0
            border.color: Appearance.colors.colOnSurface
        }
        contentItem: MaterialSymbol {
            text: control.symbol
            iconSize: 19
            color: control.accent ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    Action {
        id: openButton
        objectName: "reviewCaptions"
        visible: !root.reviewing && root.available
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        symbol: "history_edu"
        text: Translation.tr("Review captions") + "  ·  Ctrl+Shift+L"
        onClicked: root.pause()
    }

    GridLayout {
        id: actions
        visible: root.reviewing
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        columns: 3
        columnSpacing: 3
        rowSpacing: 4
        Action {
            objectName: "previousCaption"
            symbol: "chevron_left"
            text: Translation.tr("Previous sentence") + "  ·  ←"
            enabled: root.position > 0
            onClicked: root.choose(root.position - 1)
        }
        Text {
            Layout.preferredWidth: 36
            text: (root.position + 1) + "/" + root.snapshot.length
            font.family: Appearance.font.family.main
            font.pixelSize: 12
            color: Appearance.colors.colOnSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
        }
        Action {
            objectName: "nextCaption"
            symbol: "chevron_right"
            text: Translation.tr("Next sentence") + "  ·  →"
            enabled: root.position < root.snapshot.length - 1
            onClicked: root.choose(root.position + 1)
        }
        Action {
            objectName: "resumeCaptions"
            symbol: "play_arrow"
            text: Translation.tr("Resume live captions") + "  ·  Esc"
            onClicked: root.resume()
        }
        Action {
            objectName: "saveCaption"
            Layout.columnSpan: 2
            Layout.fillWidth: true
            accent: true
            symbol: root.saved ? "done" : "bookmark_add"
            text: Translation.tr("Save phrase") + "  ·  Ctrl+S"
            onClicked: root.save()
        }
    }

    Flickable {
        id: viewport
        objectName: "reviewViewport"
        visible: root.reviewing
        anchors.left: parent.left
        anchors.right: actions.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 6
        anchors.leftMargin: 12
        anchors.bottomMargin: result.visible ? result.implicitHeight + 6 : 6
        contentHeight: sentences.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        Column {
            id: sentences
            width: viewport.width - 8
            y: Math.max(0, (viewport.height - height) / 2)
            spacing: 3
            Text {
                width: parent.width
                text: root.current?.source ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.family: Appearance.font.family.main
                font.pixelSize: CaptionAppearance.mainTextPixelSize
                color: Appearance.colors.colOnSurface
            }
            Text {
                width: parent.width
                text: root.current?.translated ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.family: Appearance.font.family.main
                font.pixelSize: CaptionAppearance.mainTextPixelSize
                color: root.current && CaptionAppearance.sentenceHighlighting
                    ? CaptionSegments.colorForId(root.current.id) : Appearance.colors.colPrimary
            }
        }
    }
    Text {
        id: result
        visible: root.feedback.length > 0
        anchors.left: viewport.left
        anchors.right: viewport.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        text: root.feedback
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: Appearance.font.family.main
        font.pixelSize: 12
        color: Appearance.colors.colPrimary
    }
}
