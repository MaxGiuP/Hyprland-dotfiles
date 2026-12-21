import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "DesktopSettingsLists.js" as Lists

ColumnLayout {
    id: root
    property var value: []
    property bool regexes: false
    property bool editing: false
    signal applied(var nextValue)
    Layout.fillWidth: true
    spacing: 8

    RippleButtonWithIcon {
        visible: !root.editing
        materialIcon: "data_object"
        mainText: Translation.tr("Advanced JSON…")
        onClicked: root.editing = true
    }
    // Recreate a private draft on every edit session. Config never follows typing.
    Loader {
        Layout.fillWidth: true
        active: root.editing
        visible: active
        sourceComponent: ColumnLayout {
            spacing: 8
            MaterialTextArea {
                id: jsonInput
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(100, implicitHeight)
                Component.onCompleted: text = JSON.stringify(root.value, null, 2)
                Accessible.name: Translation.tr("Advanced JSON draft")
                font.family: Appearance.font.family.monospace
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                readonly property var result: Lists.parseList(text, root.regexes)
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: jsonInput.result.ok ? Appearance.m3colors.m3onSurfaceVariant : Appearance.colors.colError
                text: jsonInput.result.ok ? Translation.tr("Changes are saved only when you apply.") : jsonInput.result.error
            }
            RowLayout {
                Item { Layout.fillWidth: true }
                RippleButtonWithIcon {
                    materialIcon: "close"
                    mainText: Translation.tr("Cancel")
                    onClicked: root.editing = false
                }
                RippleButtonWithIcon {
                    materialIcon: "check"
                    mainText: Translation.tr("Apply")
                    enabled: jsonInput.result.ok
                    onClicked: {
                        root.applied(jsonInput.result.value)
                        root.editing = false
                    }
                }
            }
        }
    }
}
