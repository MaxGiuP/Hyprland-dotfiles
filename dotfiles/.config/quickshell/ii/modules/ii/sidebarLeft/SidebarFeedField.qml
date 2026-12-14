import QtQuick
import qs.services
import qs.modules.common

SidebarInput {
    iconName: "link"
    placeholderText: Translation.tr("https://…/rss.xml")
    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText
    maximumLength: 2048
}
