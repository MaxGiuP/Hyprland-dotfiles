import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Ordered keyboard layout list. The first entry is the default layout.
ColumnLayout {
    id: root
    required property var page
    property string value: ""
    signal edited(string next)
    readonly property var codes: value.length ? value.split(",") : []
    property bool pickerOpen: false
    readonly property var matches: (page.xkbLayouts ?? []).filter(layout => {
        const q = search.text.trim().toLowerCase()
        return root.codes.indexOf(layout.code) < 0
            && (!q || layout.code.toLowerCase().includes(q) || layout.name.toLowerCase().includes(q))
    })
    spacing: 6

    function layoutName(code) {
        const hit = (page.xkbLayouts ?? []).find(layout => layout.code === code)
        return hit ? hit.name : code
    }
    function move(from, to) {
        const next = codes.slice()
        next.splice(to, 0, next.splice(from, 1)[0])
        edited(next.join(","))
    }

    RowLayout {
        spacing: 8
        Layout.leftMargin: 4
        MaterialSymbol { text: "language"; iconSize: 19; color: Appearance.colors.colOnLayer1 }
        StyledText { text: Translation.tr("Keyboard layouts"); color: Appearance.colors.colOnLayer1 }
    }
    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.m3colors.m3onSurfaceVariant
        text: Translation.tr("The first layout is used at login. Switch between them with the shortcut chosen below.")
    }

    Repeater {
        model: root.codes
        delegate: Rectangle {
            id: layoutRow
            required property string modelData
            required property int index
            Layout.fillWidth: true
            implicitHeight: 48
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 4 }
                spacing: 8
                StyledText {
                    text: layoutRow.modelData.toUpperCase()
                    font.family: Appearance.font.family.monospace
                    color: Appearance.colors.colPrimary
                    Layout.preferredWidth: 36
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.layoutName(layoutRow.modelData) + (layoutRow.index === 0 ? Translation.tr(" · default") : "")
                    color: Appearance.colors.colOnLayer2
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "arrow_upward"
                    enabled: layoutRow.index > 0
                    Accessible.name: Translation.tr("Move earlier")
                    onClicked: root.move(layoutRow.index, layoutRow.index - 1)
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "arrow_downward"
                    enabled: layoutRow.index < root.codes.length - 1
                    Accessible.name: Translation.tr("Move later")
                    onClicked: root.move(layoutRow.index, layoutRow.index + 1)
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "close"
                    enabled: root.codes.length > 1
                    Accessible.name: Translation.tr("Remove layout")
                    onClicked: {
                        const next = root.codes.slice()
                        next.splice(layoutRow.index, 1)
                        root.edited(next.join(","))
                    }
                    StyledToolTip { text: Translation.tr("Remove layout") }
                }
            }
        }
    }

    RippleButtonWithIcon {
        materialIcon: root.pickerOpen ? "expand_less" : "add"
        mainText: root.pickerOpen ? Translation.tr("Close") : Translation.tr("Add layout")
        onClicked: root.pickerOpen = !root.pickerOpen
    }
    MaterialTextField {
        id: search
        visible: root.pickerOpen
        Layout.fillWidth: true
        placeholderText: Translation.tr("Search layouts, e.g. German or us")
    }
    ScrollView {
        visible: root.pickerOpen
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(240, root.matches.length * 40)
        clip: true
        ListView {
            model: root.matches
            delegate: RippleButton {
                id: pick
                required property var modelData
                width: ListView.view.width
                implicitHeight: 40
                buttonRadius: Appearance.rounding.small
                onClicked: {
                    root.edited(root.codes.concat([pick.modelData.code]).join(","))
                    search.text = ""
                    root.pickerOpen = false
                }
                contentItem: RowLayout {
                    spacing: 12
                    StyledText {
                        Layout.leftMargin: 12
                        Layout.preferredWidth: 48
                        text: pick.modelData.code
                        font.family: Appearance.font.family.monospace
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                    StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: pick.modelData.name }
                }
            }
        }
    }
}
