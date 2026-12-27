import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "DesktopSettingsLists.js" as Lists

ColumnLayout {
    id: root
    property var value: []
    signal edited(var nextValue)
    property bool pickerOpen: false
    property string hint: Translation.tr("Choose apps below. Use the arrows to change their dock order.")
    readonly property var availableApps: AppSearch.list.filter(app => {
        const query = searchInput.text.trim().toLowerCase()
        return root.value.indexOf(app.id) < 0 && (!query
            || String(app.name).toLowerCase().includes(query)
            || String(app.id).toLowerCase().includes(query)
            || String(app.genericName ?? "").toLowerCase().includes(query))
    }).slice().sort((a, b) => String(a.name).localeCompare(String(b.name)))
    Layout.fillWidth: true
    spacing: 8

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Appearance.m3colors.m3onSurfaceVariant
        text: root.hint
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        StyledText {
            visible: root.value.length === 0
            text: Translation.tr("No pinned apps yet. Add an app to get started.")
            color: Appearance.m3colors.m3onSurfaceVariant
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Repeater {
            model: root.value
            delegate: Rectangle {
                id: pinnedRow
                required property string modelData
                required property int index
                readonly property var entry: DesktopEntries.byId(modelData)
                Layout.fillWidth: true
                implicitHeight: pinnedContent.implicitHeight + 16
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer2
                RowLayout {
                    id: pinnedContent
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10
                    DesktopSettingsAppIcon {
                        iconName: pinnedRow.entry?.icon ?? AppSearch.guessIcon(pinnedRow.modelData)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: pinnedRow.entry?.name ?? pinnedRow.modelData
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.m3colors.m3onSurfaceVariant
                            text: pinnedRow.entry ? pinnedRow.modelData : Translation.tr("Not installed · ") + pinnedRow.modelData
                        }
                    }
                    RippleButtonWithIcon {
                        mainText: ""
                        materialIcon: "arrow_upward"
                        Accessible.name: Translation.tr("Move earlier")
                        enabled: pinnedRow.index > 0
                        onClicked: root.edited(Lists.moveItem(root.value, pinnedRow.index, pinnedRow.index - 1))
                        StyledToolTip { text: Translation.tr("Move earlier") }
                    }
                    RippleButtonWithIcon {
                        mainText: ""
                        materialIcon: "arrow_downward"
                        Accessible.name: Translation.tr("Move later")
                        enabled: pinnedRow.index < root.value.length - 1
                        onClicked: root.edited(Lists.moveItem(root.value, pinnedRow.index, pinnedRow.index + 1))
                        StyledToolTip { text: Translation.tr("Move later") }
                    }
                    RippleButtonWithIcon {
                        mainText: ""
                        materialIcon: "close"
                        Accessible.name: Translation.tr("Unpin app")
                        onClicked: {
                            const next = root.value.slice()
                            next.splice(pinnedRow.index, 1)
                            root.edited(next)
                        }
                        StyledToolTip { text: Translation.tr("Unpin app") }
                    }
                }
            }
        }
        RippleButtonWithIcon {
            materialIcon: root.pickerOpen ? "expand_less" : "add"
            mainText: root.pickerOpen ? Translation.tr("Close app picker") : Translation.tr("Add app")
            onClicked: root.pickerOpen = !root.pickerOpen
        }
        MaterialTextField {
            id: searchInput
            Accessible.name: Translation.tr("Search installed apps")
            Layout.fillWidth: true
            visible: root.pickerOpen
            placeholderText: Translation.tr("Search installed apps by name or desktop ID")
            wrapMode: TextInput.NoWrap
            selectByMouse: true
        }
        StyledText {
            Layout.fillWidth: true
            visible: root.pickerOpen && root.availableApps.length === 0
            text: Translation.tr("No matching installed apps. Pin it by desktop ID below.")
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        ScrollView {
            visible: root.pickerOpen && root.availableApps.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(280, root.availableApps.length * 56)
            clip: true
            contentWidth: availableList.width
            ListView {
                id: availableList
                implicitWidth: parent.width
                model: root.pickerOpen ? root.availableApps : []
                boundsBehavior: Flickable.StopAtBounds
                delegate: RippleButton {
                    id: appButton
                    required property var modelData
                    Accessible.name: Translation.tr("Pin app") + ": " + modelData.name
                    width: ListView.view.width
                    implicitHeight: 56
                    buttonRadius: Appearance.rounding.small
                    onClicked: {
                        if (root.value.indexOf(modelData.id) < 0)
                            root.edited(root.value.concat([modelData.id]))
                    }
                    contentItem: RowLayout {
                        spacing: 12
                        DesktopSettingsAppIcon { iconName: appButton.modelData.icon }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: appButton.modelData.name
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.m3colors.m3onSurfaceVariant
                                text: appButton.modelData.id
                            }
                        }
                        MaterialSymbol { text: "add"; iconSize: 20 }
                    }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: root.pickerOpen
        spacing: 8
        MaterialTextField {
            id: customId
            Layout.fillWidth: true
            Accessible.name: Translation.tr("Custom desktop ID")
            placeholderText: Translation.tr("Custom desktop ID, e.g. org.kde.dolphin")
            wrapMode: TextInput.NoWrap
            selectByMouse: true
            readonly property string cleaned: text.trim().replace(/\.desktop$/, "")
            onAccepted: addCustom.clicked()
        }
        RippleButtonWithIcon {
            id: addCustom
            materialIcon: "add"
            mainText: Translation.tr("Pin")
            enabled: /^[A-Za-z0-9._-]+$/.test(customId.cleaned) && root.value.indexOf(customId.cleaned) < 0
            onClicked: {
                if (!enabled) return
                root.edited(root.value.concat([customId.cleaned]))
                customId.text = ""
            }
        }
    }
}
