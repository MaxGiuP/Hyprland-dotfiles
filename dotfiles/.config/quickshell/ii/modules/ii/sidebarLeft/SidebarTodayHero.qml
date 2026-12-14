import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root
    objectName: "todayHero"
    property string dateText: ""
    property string weekday: ""
    readonly property string wallpaperPath: Config.options?.background?.wallpaperPath ?? ""
    readonly property alias imageStatus: wallpaper.status
    readonly property bool imageReady: wallpaper.status === Image.Ready
    readonly property bool compact: width < 350
    implicitHeight: Math.max(102, heading.implicitHeight + 30)
    radius: 18
    color: "#225269"
    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle { width: root.width; height: root.height; radius: root.radius }
    }

    Image {
        id: wallpaper
        objectName: "todayWallpaper"
        anchors.fill: parent
        source: root.wallpaperPath ? (root.wallpaperPath.startsWith("file:") ? root.wallpaperPath : "file://" + root.wallpaperPath) : ""
        asynchronous: true
        sourceSize: Qt.size(960, 520)
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignBottom
        visible: root.imageReady
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#de0e2134" }
            GradientStop { position: 0.46; color: "#a5112940" }
            GradientStop { position: 1; color: "#28102b43" }
        }
    }
    ColumnLayout {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: root.compact ? 13 : 18
        anchors.right: focusTimer.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        StyledText {
            Layout.fillWidth: true
            text: root.weekday
            font.pixelSize: 15
            font.weight: Font.Medium
            color: "#e2efff"
            elide: Text.ElideRight
        }
        StyledText {
            objectName: "todayHeroDate"
            Layout.fillWidth: true
            text: root.dateText
            font.pixelSize: root.compact ? 22 : 29
            font.weight: Font.DemiBold
            color: "white"
            wrapMode: Text.Wrap
        }
    }

    Rectangle {
        id: focusTimer
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        width: controls.implicitWidth + 6
        height: 44
        radius: 22
        color: "#cd102536"
        border.width: 1
        border.color: "#44ffffff"
        RowLayout {
            id: controls
            anchors.centerIn: parent
            spacing: 0
            SidebarActionButton {
                objectName: "todayTimer"
                actionStyle: "text"
                horizontalPadding: 8
                implicitHeight: 38
                colBackgroundHover: "#33ffffff"
                buttonText: TimerService.countdownRunning ? Translation.tr("Pause") : Translation.tr("Start")
                Accessible.name: buttonText + " " + remaining.text
                contentItem: RowLayout {
                    spacing: 4
                    MaterialSymbol {
                        iconSize: 22
                        text: TimerService.countdownRunning ? "pause" : "play_arrow"
                        color: "#b7efff"
                    }
                    StyledText {
                        id: remaining
                        text: Math.floor(TimerService.countdownSecondsLeft / 60) + ":" +
                            (TimerService.countdownSecondsLeft % 60).toString().padStart(2, "0")
                        color: "white"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                }
                onClicked: TimerService.toggleCountdown()
            }
            SidebarActionButton {
                actionStyle: "text"
                implicitHeight: 36
                implicitWidth: 34
                iconOnly: true
                colBackgroundHover: "#33ffffff"
                buttonText: Translation.tr("Reset")
                contentItem: MaterialSymbol {
                    iconSize: 18
                    text: "restart_alt"
                    color: "white"
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: TimerService.resetCountdown()
            }
        }
    }
}
