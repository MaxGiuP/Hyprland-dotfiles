pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// Cohesive Material You loading page & tonal skeleton placeholder.
Item {
    id: root
    readonly property bool themeBoundary: true

    property string title: ""
    property bool compact: false
    property int cardCount: compact ? 2 : 3
    property real pulseOpacity: 0.72

    implicitWidth: 260
    implicitHeight: contentCol.implicitHeight + (compact ? 24 : 36)
    clip: true

    readonly property bool animating: root.visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

    SequentialAnimation on pulseOpacity {
        running: root.animating
        loops: Animation.Infinite
        NumberAnimation {
            from: 0.45
            to: 0.85
            duration: 900
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            from: 0.85
            to: 0.45
            duration: 900
            easing.type: Easing.InOutSine
        }
    }

    StyledIndeterminateProgressBar {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 3
        running: root.animating
    }

    ColumnLayout {
        id: contentCol
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.compact ? 12 : 20
        anchors.topMargin: root.compact ? 16 : 24
        spacing: root.compact ? 10 : 14

        RowLayout {
            Layout.fillWidth: true
            spacing: root.compact ? 10 : 12
            visible: root.title.length > 0

            MaterialLoadingIndicator {
                implicitSize: root.compact ? 28 : 38
                loading: root.animating
            }

            StyledText {
                Layout.fillWidth: true
                text: root.title
                elide: Text.ElideRight
                font.pixelSize: root.compact
                    ? (Appearance.font?.pixelSize?.small ?? 13)
                    : (Appearance.font?.pixelSize?.normal ?? 14)
                font.weight: Font.Medium
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }

        Repeater {
            model: root.cardCount

            delegate: Rectangle {
                required property int index
                Layout.fillWidth: true
                implicitHeight: cardCol.implicitHeight + (root.compact ? 20 : 28)
                radius: Appearance.rounding?.normal ?? 14
                color: Appearance.colors.colLayer1

                ColumnLayout {
                    id: cardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: root.compact ? 12 : 16
                    spacing: root.compact ? 8 : 10

                    Rectangle {
                        Layout.preferredWidth: Math.max(80, parent.width * (index === 0 ? 0.42 : 0.34))
                        Layout.preferredHeight: root.compact ? 12 : 14
                        radius: height / 2
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? root.pulseOpacity : 0.65
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.compact ? 9 : 10
                        radius: height / 2
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? (root.pulseOpacity * 0.85) : 0.55
                    }

                    Rectangle {
                        visible: !root.compact || index === 0
                        Layout.preferredWidth: Math.max(100, parent.width * (index % 2 === 0 ? 0.72 : 0.58))
                        Layout.preferredHeight: root.compact ? 9 : 10
                        radius: height / 2
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? (root.pulseOpacity * 0.75) : 0.5
                    }
                }
            }
        }
    }
}
