import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    property bool isInput: true
    property alias field: area
    property alias actions: toolbar.data
    property real maxHeight: 260
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: column.implicitHeight + 18
    radius: 18
    color: !isInput ? Qt.tint(Appearance.colors.colLayer0, Qt.alpha(Appearance.colors.colPrimary, 0.095))
        : Appearance.m3colors.darkmode ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")
    border.width: area.activeFocus ? 1 : 0
    border.color: Appearance.colors.colPrimary

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: 9
        spacing: 6
        Basic.ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: Math.max(94, Math.min(root.maxHeight, area.implicitHeight))
            contentWidth: availableWidth
            clip: true
            Basic.ScrollBar.horizontal.policy: Basic.ScrollBar.AlwaysOff
            Basic.TextArea {
                id: area
                WritingField { editor: area }
                readOnly: !root.isInput
                selectByMouse: true
                Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                Keys.onBacktabPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                font.family: Appearance.font?.family?.main ?? Qt.application.font.family
                font.pixelSize: root.isInput ? 18 : 20
                font.weight: root.isInput ? Font.Normal : Font.Medium
                padding: 7
                color: Appearance.m3colors.m3onSurface
                placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                selectionColor: Appearance.colors.colPrimary
                selectedTextColor: Appearance.colors.colOnPrimary
                Accessible.name: placeholderText
                background: null
            }
        }
        RowLayout {
            id: toolbar
            Layout.fillWidth: true
            spacing: 3
        }
    }
}
