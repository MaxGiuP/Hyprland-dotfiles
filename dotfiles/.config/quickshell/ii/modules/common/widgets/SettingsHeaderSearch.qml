import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

FocusScope {
    id: root
    property string query: ""
    property var pages: []
    property int maxResults: 8
    signal queryEdited(string value)
    signal resultSelected(var result)
    Layout.minimumWidth: 156
    Layout.preferredWidth: 270
    Layout.maximumWidth: 340
    Layout.preferredHeight: 40
    implicitHeight: 40
    z: 100

    function normalize(text) {
        return String(text ?? "").toLowerCase().replace(/ß/g,"ss")
            .replace(/[äöü]/g, c => ({"ä":"a","ö":"o","ü":"u"})[c])
            .replace(/[\s\-_./&:]+/g," ").trim()
    }
    function keys(text) {
        const raw = String(text ?? "").toLowerCase()
        const ascii = normalize(raw)
        return ascii + " " + ascii.replace(/ /g, "") + " " +
            normalize(raw.replace(/ä/g,"ae").replace(/ö/g,"oe").replace(/ü/g,"ue"))
    }
    // Rebuild only when the catalogue or language changes.
    readonly property var indexRows: {
        const list = []
        if (!root.pages.length) return list
        for (const [i,p] of root.pages.entries()) {
            list.push({icon:p.icon,label:p.displayName,pageName:p.description,pageIndex:i,
                subTab:-1,sectionId:"", prefix:normalize(p.displayName), tokens:keys([p.displayName,p.id,p.description].join(" "))})
        }
        for (const entry of SettingsSearchIndex.entries) {
            const page = root.pages[entry.page]
            if (!page) continue
            const label = Translation.tr(entry.label)
            list.push({icon:entry.icon,label,pageName:page.displayName,pageIndex:entry.page,
                subTab:entry.subTab ?? -1,sectionId:entry.sectionId ?? "",prefix:normalize(label),
                tokens:keys([label,entry.label,page.displayName,entry.keywords ?? ""].join(" "))})
        }
        return list
    }
    readonly property var recommendations: {
        const query = normalize(root.query)
        if (!query) return []
        const terms = query.split(" ")
        const score = row => row.prefix === query ? 0 : row.prefix.startsWith(query) ? 1
            : row.prefix.includes(query) ? 2 : row.tokens.includes(query) ? 3 : 4
        return indexRows.filter(row => terms.every(t => row.tokens.includes(t)))
            .sort((a,b) => score(a)-score(b) || a.label.localeCompare(b.label)).slice(0, maxResults)
    }
    function focusSearch() {
        searchField.forceActiveFocus(Qt.ShortcutFocusReason)
        searchField.selectAll()
        if (query.trim()) dropdown.open()
    }
    function clearQuery(keepFocus = true) {
        searchField.clear()
        root.queryEdited("")
        dropdown.close()
        if (keepFocus) searchField.forceActiveFocus()
    }
    function selectResult(result) {
        if (!result) return
        clearQuery(false)
        root.resultSelected(result)
        root.focus = false
    }
    function step(delta) {
        if (!recommendations.length) return
        if (!dropdown.opened) dropdown.open()
        recommendationList.currentIndex = Math.max(0, Math.min(recommendations.length-1, recommendationList.currentIndex+delta))
        recommendationList.positionViewAtIndex(recommendationList.currentIndex, ListView.Contain)
    }
    Shortcut {
        sequences: ["Ctrl+F", "Ctrl+K"]
        context: Qt.WindowShortcut
        enabled: root.visible && root.enabled
        autoRepeat: false
        onActivated: root.focusSearch()
    }
    onQueryChanged: {
        if (searchField.text !== query) searchField.text = query
        if (query.trim() && searchField.activeFocus) dropdown.open()
        else dropdown.close()
    }
    onRecommendationsChanged: {
        recommendationList.currentIndex = recommendations.length ? 0 : -1
        recommendationList.positionViewAtBeginning()
    }

    Basic.TextField {
        id: searchField
        objectName: "settingsSearchField"
        anchors.fill: parent
        leftPadding: 39
        rightPadding: clearButton.visible ? 39 : keyHint.visible ? keyHint.width + 17 : 12
        placeholderText: Translation.tr("Search")
        Accessible.name: Translation.tr("Search settings")
        selectByMouse: true
        hoverEnabled: true
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.m3colors.m3onSurface
        placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
        selectionColor: Appearance.colors.colSecondaryContainer
        selectedTextColor: Appearance.colors.colOnSecondaryContainer
        verticalAlignment: TextInput.AlignVCenter
        background: Rectangle {
            radius: 13
            color: Appearance.m3colors.m3surface
            border.width: searchField.activeFocus ? 2 : 1
            Behavior on border.color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 100 } }
            border.color: searchField.activeFocus ? Appearance.m3colors.m3primary :
                Qt.alpha(Appearance.m3colors.m3outline,searchField.hovered ? 0.68 : 0.35)
        }
        onTextEdited: root.queryEdited(text)
        onActiveFocusChanged: {
            if (activeFocus && root.query.trim()) dropdown.open()
            else if (!activeFocus) dropdown.close()
        }
        Keys.onDownPressed: root.step(1)
        Keys.onUpPressed: root.step(-1)
        Keys.onReturnPressed: root.selectResult(root.recommendations[recommendationList.currentIndex])
        Keys.onEnterPressed: root.selectResult(root.recommendations[recommendationList.currentIndex])
        Keys.onShortcutOverride: event => { if (event.key === Qt.Key_Escape) event.accepted = true }
        Keys.onEscapePressed: {
            if (text) root.clearQuery()
            else root.focus = false
        }
    }
    MaterialSymbol {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "search"
        iconSize: 20
        color: searchField.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurfaceVariant
    }
    Rectangle {
        id: keyHint
        visible: !searchField.text && !searchField.activeFocus && root.width > 196
        anchors.right: parent.right
        anchors.rightMargin: 9
        anchors.verticalCenter: parent.verticalCenter
        width: hint.implicitWidth + 12
        height: 23
        radius: 6
        color: Appearance.m3colors.m3surfaceContainer
        StyledText {
            id: hint
            anchors.centerIn: parent
            text: "Ctrl+F"
            color: Appearance.m3colors.m3onSurfaceVariant
            font.pixelSize: 12
        }
    }
    AbstractButton {
        id: clearButton
        visible: searchField.text.length > 0
        anchors.right: parent.right
        anchors.rightMargin: 3
        anchors.verticalCenter: parent.verticalCenter
        width: 34; height: 34
        hoverEnabled: true
        Accessible.name: Translation.tr("Clear")
        onClicked: root.clearQuery()
        background: Rectangle {
            radius: 12
            color: clearButton.hovered || clearButton.visualFocus ? Appearance.m3colors.m3surfaceContainerHighest : "transparent"
        }
        contentItem: MaterialSymbol {
            iconSize: 18
            text: "close"
            color: Appearance.m3colors.m3onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Basic.Popup {
        id: dropdown
        // Close synchronously on Enter or Escape. Only the reveal is eased.
        enter: Transition {
            enabled: !Appearance.reduceMotion
            NumberAnimation { property: "opacity"; from: 0.45; to: 1; duration: 105; easing.type: Easing.OutQuad }
        }
        x: root.width - width
        y: root.height + 7
        width: Math.min(Math.max(root.width,410), (root.Window.window?.width ?? 430) - 20)
        height: Math.min(Math.max(100,(root.Window.window?.height ?? 600)-125),
            root.recommendations.length ? Math.min(439,recommendationList.contentHeight + 14) : 64)
        margins: 8
        padding: 6
        modal: false
        focus: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        background: Rectangle {
            radius: 16
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant
        }
        contentItem: Item {
            ListView {
                id: recommendationList
                visible: root.recommendations.length > 0
                anchors.fill: parent
                clip: true
                spacing: 2
                model: root.recommendations
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                delegate: AbstractButton {
                    id: pick
                    required property var modelData
                    required property int index
                    width: recommendationList.width
                    height: Math.max(52, contentItem.implicitHeight + 12)
                    readonly property bool chosen: index === recommendationList.currentIndex
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    Accessible.name: modelData.label + ", " + modelData.pageName
                    onClicked: root.selectResult(modelData)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 11
                        color: pick.chosen ? Appearance.colors.colSecondaryContainer :
                            pick.hovered ? Appearance.m3colors.m3surfaceContainerHighest : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: 11
                        MaterialSymbol {
                            Layout.leftMargin: 12
                            text: pick.modelData.icon
                            iconSize: 20
                            color: pick.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3primary
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: pick.modelData.label
                                color: pick.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurface
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: pick.modelData.pageName
                                color: pick.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                elide: Text.ElideRight
                            }
                        }
                        MaterialSymbol {
                            Layout.rightMargin: 10
                            text: pick.chosen ? "keyboard_return" : "chevron_right"
                            iconSize: 17
                            color: pick.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                        }
                    }
                }
            }
            StyledText {
                visible: !root.recommendations.length
                anchors.centerIn: parent
                text: Translation.tr("No matching settings")
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
    }
}
