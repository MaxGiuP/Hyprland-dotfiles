import qs.services
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

AndroidQuickToggleButton {
    id: root
    signal openIdleLockDialog()

    toggleModel: IdleInhibitorToggle {}
    Accessible.name: name
    Accessible.description: tooltipText
    Accessible.role: Accessible.CheckBox
    Accessible.checked: toggled
    Keys.onPressed: event => {
        if (!root.editMode && (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier))) {
            root.openIdleLockDialog()
            event.accepted = true
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        enabled: !parent.editMode
        onClicked: openIdleLockDialog()
    }
}
