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

    readonly property bool animating: root.visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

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

    // Left Sidebar skeleton. Mirrors SidebarLeftContent's real geometry
    // (header row, destination rail, bordered content card; compact below
    // 560px) so the crossfade lands on matching shapes instead of jumping.
    readonly property bool leftCompact: root.width < 560 || root.height < 370
    readonly property int leftSelectedIndex: {
        const saved = String(Persistent.states?.sidebar?.leftTab ?? "agent");
        if (["calculator", "translator", "practice", "kde-connect", "finance", "recall", "tools"].includes(saved)) return 3;
        if (saved === "today" || saved === "news") return 1;
        if (saved === "tasks" || saved === "events" || saved === "activity") return 2;
        return 0;
    }

    GridLayout {
        visible: root.side === "left"
        anchors.fill: parent
        // 1px border inset + SidebarLeftContent's 8px grid margin.
        anchors.margins: 9
        columns: root.leftCompact ? 1 : 2
        columnSpacing: 8
        rowSpacing: 6

        // Destination rail (horizontal tabs when compact, vertical rail when wide)
        GridLayout {
            Layout.column: 0
            Layout.row: root.leftCompact ? 1 : 0
            Layout.rowSpan: root.leftCompact ? 1 : 2
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: root.leftCompact
            Layout.preferredWidth: root.leftCompact ? -1 : 68
            columns: root.leftCompact ? 4 : 1
            uniformCellWidths: true
            rowSpacing: 4
            columnSpacing: 2

            Repeater {
                model: 4
                delegate: Item {
                    id: railCell
                    required property int index
                    readonly property bool selected: index === root.leftSelectedIndex
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: root.leftCompact ? 54 : 64

                    Rectangle {
                        anchors.fill: parent
                        visible: root.leftCompact && railCell.selected
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colSecondaryContainer
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: root.leftCompact ? 5 : 6

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: root.leftCompact ? 22 : 56
                            implicitHeight: root.leftCompact ? 22 : 32
                            radius: root.leftCompact ? 11 : 16
                            color: (!root.leftCompact && railCell.selected)
                                ? Appearance.colors.colSecondaryContainer
                                : (railCell.selected ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.35) : Appearance.colors.colLayer2)
                            opacity: railCell.selected ? 1 : (root.animating ? root.pulseOpacity : 0.65)
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 38
                            implicitHeight: 8
                            radius: 4
                            color: railCell.selected
                                ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.35)
                                : Appearance.colors.colLayer2
                            opacity: railCell.selected ? 1 : (root.animating ? root.pulseOpacity * 0.85 : 0.55)
                        }
                    }
                }
            }
        }

        // Header row: title + action buttons
        RowLayout {
            Layout.column: root.leftCompact ? 0 : 1
            Layout.row: 0
            Layout.fillWidth: true
            Layout.preferredHeight: 39
            Layout.leftMargin: 10
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 118
                Layout.preferredHeight: 20
                radius: 10
                color: Appearance.colors.colLayer2
                opacity: root.animating ? root.pulseOpacity : 0.65
            }

            Item { Layout.fillWidth: true }

            Repeater {
                model: 4
                delegate: Rectangle {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    Layout.rightMargin: 6
                    radius: 12
                    color: Appearance.colors.colLayer2
                    opacity: root.animating ? root.pulseOpacity * 0.9 : 0.6
                }
            }
        }

        // Bordered content card
        Rectangle {
            Layout.column: root.leftCompact ? 0 : 1
            Layout.row: root.leftCompact ? 2 : 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            Layout.minimumHeight: 0
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
            clip: true

            ColumnLayout {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 12
                anchors.topMargin: 10
                spacing: 10

                // Agent/process telemetry strip
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    spacing: 8
                    Rectangle {
                        Layout.preferredWidth: 92
                        Layout.preferredHeight: 22
                        radius: 11
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? root.pulseOpacity : 0.65
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 10
                        radius: 5
                        color: Appearance.colors.colLayer2
                        opacity: root.animating ? root.pulseOpacity * 0.8 : 0.5
                    }
                }

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: index === 0 ? 110 : (index === 1 ? 86 : 70)
                        radius: 16
                        color: Appearance.colors.colLayer2

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 9

                            Rectangle {
                                Layout.preferredWidth: Math.max(80, parent.width * (index === 0 ? 0.44 : 0.34))
                                Layout.preferredHeight: 12
                                radius: 6
                                color: Appearance.colors.colLayer3
                                opacity: root.animating ? root.pulseOpacity : 0.65
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 10
                                radius: 5
                                color: Appearance.colors.colLayer3
                                opacity: root.animating ? root.pulseOpacity * 0.85 : 0.55
                            }
                            Rectangle {
                                visible: index !== 2
                                Layout.preferredWidth: Math.max(96, parent.width * (index === 0 ? 0.7 : 0.56))
                                Layout.preferredHeight: 10
                                radius: 5
                                color: Appearance.colors.colLayer3
                                opacity: root.animating ? root.pulseOpacity * 0.75 : 0.5
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }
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
