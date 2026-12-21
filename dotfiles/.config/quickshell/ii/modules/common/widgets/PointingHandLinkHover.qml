import QtQuick

MouseArea {
    anchors.fill: parent
    enabled: (parent?.hoveredLink ?? "") !== ""
    acceptedButtons: Qt.NoButton // Only for hover
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
}
