import QtQuick
import QtQuick.Layouts
import qs.modules.common
import "../../../scripts/desktop_expansion/sidebar_widgets.js" as Widgets

ColumnLayout {
    id: root
    property bool panelActive: false
    signal showNews()
    readonly property var preferences: Config.options?.desktopExpansion?.sidebarWidgets ?? ({})
    readonly property var cardIds: Widgets.effectiveOrder(preferences).filter(id => Widgets.enabled(preferences, id))
    spacing: 10
    Repeater {
        model: root.cardIds
        delegate: Loader {
            required property string modelData
            objectName: "dashboardLoader_" + modelData
            Layout.fillWidth: true
            Layout.preferredHeight: item ? item.implicitHeight : 0
            active: root.panelActive
            source: ({weather:"SidebarWeatherCard.qml",news:"SidebarNewsCard.qml",markets:"SidebarMarketsCard.qml"})[modelData]
            onLoaded: {
                item.panelActive = Qt.binding(() => root.panelActive);
                if (modelData === "news") item.showAll.connect(root.showNews);
            }
        }
    }
}
