import QtQuick
import QtQuick.Controls

Button {
    id: button
    implicitHeight: 52
    implicitWidth: label.implicitWidth + 36
    focusPolicy: Qt.NoFocus
    background: Rectangle {
        radius: 26
        color: button.down ? "#416054" : button.hovered ? "#334b42" : "#243b35"
        border.width: 1; border.color: "#466056"
    }
    contentItem: Text {
        id: label
        text: button.text; color: "#d9e8db"; font.pixelSize: 19
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
    }
}
