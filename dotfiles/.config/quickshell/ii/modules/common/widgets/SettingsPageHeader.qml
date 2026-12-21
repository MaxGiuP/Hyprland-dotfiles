import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    required property var host
    readonly property var page: host.pages[host.currentPage]
    readonly property bool compact: width < 600
    property alias search: field
    // Reserve two lines for descriptions to keep controls stationary.
    implicitHeight: Math.max(80, titles.implicitHeight + 16)
    property real reveal: 1
    readonly property bool instant: Appearance.reduceMotion
    onPageChanged: if (visible && !instant) titleMotion.restart()
    onInstantChanged: if (instant) {
        titleMotion.stop()
        reveal = 1
    }
    NumberAnimation {
        id: titleMotion
        target: root
        property: "reveal"
        from: 0
        to: 1
        duration: 190
        easing.type: Easing.OutCubic
    }
    z: 10
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.compact ? 14 : 20
        anchors.rightMargin: 11
        spacing: root.compact ? 8 : 12
        Rectangle {
            visible: !root.compact
            implicitWidth: 38
            implicitHeight: 38
            radius: 13
            scale: 0.84 + 0.16 * root.reveal
            color: Appearance.colors.colSecondaryContainer
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.page?.icon ?? "settings"
                iconSize: 21
                fill: 1
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
        ColumnLayout {
            id: titles
            opacity: 0.42 + 0.58 * root.reveal
            transform: Translate { x: Math.round(7 * (1 - root.reveal)) }
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 3
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.page?.displayName ?? ""
                color: Appearance.m3colors.m3onSurface
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.page?.description ?? ""
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.smaller
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        SettingsHeaderSearch {
            id: field
            Layout.preferredWidth: Math.max(165,Math.min(326,root.width * 0.33))
            query: root.host.searchQuery
            pages: root.host.pages
            onQueryEdited: value => root.host.updateSearchQuery(value)
            onResultSelected: result => root.host.applyNavigation(result.pageIndex,result.subTab,result.sectionId)
        }
        IconToolbarButton {
            Layout.preferredWidth: 38
            Layout.preferredHeight: 38
            text: root.host.configPathCopied ? "check" : "code"
            Accessible.name: Translation.tr("Open config file")
            downAction: () => root.host.openConfigFile()
            altAction: () => root.host.copyConfigPath()
            StyledToolTip { text: Translation.tr("Open config file\nRight-click to copy path") }
        }
    }
}
