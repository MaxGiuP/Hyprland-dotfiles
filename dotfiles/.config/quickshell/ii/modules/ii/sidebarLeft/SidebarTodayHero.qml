import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    objectName: "todayHero"
    property string dateText: ""
    property string weekday: ""
    readonly property string wallpaperPath: Config.options?.background?.wallpaperPath ?? ""
    readonly property alias imageStatus: wallpaper.status
    readonly property bool imageReady: wallpaper.status === Image.Ready
    readonly property color textColor: Appearance.m3colors.m3onSurface
    readonly property color scrimColor: Appearance.m3colors.m3surfaceContainerHighest
    implicitHeight: Math.max(78, heading.implicitHeight + 26)
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer2
    layer.enabled: root.imageReady
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            radius: root.radius
        }
    }
    Image {
        id: wallpaper
        objectName: "todayWallpaper"
        anchors.fill: parent
        source: root.wallpaperPath ? (root.wallpaperPath.startsWith("file:") ? root.wallpaperPath : "file://" + root.wallpaperPath) : ""
        asynchronous: true
        cache: true
        sourceSize: Qt.size(640, 240)
        fillMode: Image.PreserveAspectCrop
        visible: root.imageReady
    }
    Rectangle {
        anchors.fill: parent
        visible: root.imageReady
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: root.scrimColor }
            GradientStop { position: 0.40; color: root.scrimColor }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    MaterialSymbol {
        visible: !root.imageReady
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        iconSize: 42
        text: "calendar_today"
        color: Appearance.colors.colPrimary
    }
    ColumnLayout {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.67 - 16
        spacing: 2
        StyledText {
            visible: root.weekday.length > 0
            Layout.fillWidth: true
            text: root.weekday
            font.pixelSize: 14
            font.weight: Font.Medium
            color: Appearance.colors.colPrimary
            elide: Text.ElideRight
        }
        StyledText {
            objectName: "todayHeroDate"
            Layout.fillWidth: true
            text: root.dateText
            font.pixelSize: root.width < 340 ? 22 : 25
            font.weight: Font.DemiBold
            color: root.textColor
            wrapMode: Text.Wrap
        }
    }
}
