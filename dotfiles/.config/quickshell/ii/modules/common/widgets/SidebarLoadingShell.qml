pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common

// Ultra-lightweight pure-QML sidebar skeleton rendered during the opening slide
// before heavy sidebar content hydrates asynchronously off the kinetic frames.
Item {
    id: root
    readonly property bool themeBoundary: true

    property string side: "left" // "left" | "right"
    property bool bottomCollapsed: false
    property real phase: 0
    property real pulseOpacity: 0.72

    readonly property bool animating: root.visible && !Appearance.reduceMotion

    onAnimatingChanged: {
        if (!animating)
            root.phase = 0;
    }

    NumberAnimation on phase {
        from: 0
        to: 1
        duration: Appearance.reduceMotion ? 0 : 1150
        loops: Animation.Infinite
        running: root.animating
        easing.type: Easing.InOutCubic
    }

    SequentialAnimation on pulseOpacity {
        running: root.animating
        loops: Animation.Infinite
        NumberAnimation {
            from: 0.48
            to: 0.86
            duration: Appearance.reduceMotion ? 0 : 850
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            from: 0.86
            to: 0.48
            duration: Appearance.reduceMotion ? 0 : 850
            easing.type: Easing.InOutSine
        }
    }

    // Top 3px Material 3 indeterminate progress bar
    Item {
        id: progressTrack
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 3
        clip: true

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
        }

        Rectangle {
            height: parent.height
            radius: height / 2
            color: Appearance.colors.colPrimary
            opacity: Appearance.reduceMotion ? 0.75 : 1.0
            width: Appearance.reduceMotion
                ? parent.width * 0.45
                : parent.width * (0.24 + 0.22 * Math.sin(root.phase * Math.PI))
            x: Appearance.reduceMotion
                ? (parent.width - width) / 2
                : -width + root.phase * (parent.width + width)
        }
    }

    // Left Sidebar skeleton: 64px nav rail + header + 3 cards
    RowLayout {
        visible: root.side === "left"
        anchors.fill: parent
        anchors.margins: 10
        anchors.topMargin: 13
        spacing: 10

        ColumnLayout {
            Layout.preferredWidth: 64
            Layout.fillHeight: true
            spacing: 8

            Repeater {
                model: 4
                delegate: Rectangle {
                    required property int index
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 48
                    radius: 16
                    color: index === 0
                        ? Qt.alpha(Appearance.colors.colSecondaryContainer, 0.7)
                        : Appearance.colors.colLayer1
                    opacity: root.animating ? root.pulseOpacity : 0.65
                }
            }

            Item { Layout.fillHeight: true }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                radius: 16
                color: Appearance.colors.colLayer1
                opacity: root.animating ? root.pulseOpacity * 0.92 : 0.6
            }

            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: index === 0 ? 132 : (index === 1 ? 116 : 96)
                    radius: 16
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 9

                        Rectangle {
                            Layout.preferredWidth: Math.max(80, parent.width * (index === 0 ? 0.44 : 0.34))
                            Layout.preferredHeight: 12
                            radius: 6
                            color: Appearance.colors.colLayer2
                            opacity: root.animating ? root.pulseOpacity : 0.65
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 10
                            radius: 5
                            color: Appearance.colors.colLayer2
                            opacity: root.animating ? root.pulseOpacity * 0.85 : 0.55
                        }

                        Rectangle {
                            visible: index !== 2
                            Layout.preferredWidth: Math.max(96, parent.width * (index === 0 ? 0.7 : 0.56))
                            Layout.preferredHeight: 10
                            radius: 5
                            color: Appearance.colors.colLayer2
                            opacity: root.animating ? root.pulseOpacity * 0.75 : 0.5
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }

    // Right Sidebar skeleton: header + sliders + 2x3 quick toggles + notifications + bottom card
    ColumnLayout {
        visible: root.side === "right"
        anchors.fill: parent
        anchors.margins: 10
        anchors.topMargin: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 110
                Layout.preferredHeight: 26
                radius: 13
                color: Appearance.colors.colLayer1
                opacity: root.animating ? root.pulseOpacity : 0.65
            }

            Item { Layout.fillWidth: true }

            Repeater {
                model: 3
                delegate: Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: Appearance.colors.colLayer1
                    opacity: root.animating ? root.pulseOpacity * 0.9 : 0.6
                }
            }
        }

        // Quick sliders card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 68
            radius: 16
            color: Appearance.colors.colLayer1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                Repeater {
                    model: 2
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 12
                        radius: 6
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? root.pulseOpacity : 0.62
                    }
                }
            }
        }

        // Quick toggles 2x3 grid
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            rowSpacing: 8
            columnSpacing: 8

            Repeater {
                model: 6
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 25
                    color: Appearance.colors.colLayer1
                    opacity: root.animating ? root.pulseOpacity * 0.92 : 0.6
                }
            }
        }

        // Center notifications card
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: Appearance.colors.colLayer1

            ColumnLayout {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 14
                spacing: 12

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46
                        radius: 12
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? root.pulseOpacity * 0.85 : 0.55
                    }
                }
            }
        }

        // Bottom Calendar/Hub card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.bottomCollapsed ? 46 : 220
            radius: 16
            color: Appearance.colors.colLayer1
            opacity: root.animating ? root.pulseOpacity * 0.9 : 0.6
        }
    }
}
