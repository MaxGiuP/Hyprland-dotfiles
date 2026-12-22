import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: root
    property var settingsHost: null
    property bool panelActive: false
    property int currentSubTab: 0
    function applySubTab(index, sectionId) { currentSubTab = 0; }
    forceWidth: true
    baseWidth: 760

    Control {
        id: nativePalette
        visible: false
        palette.window: Appearance.colors.colLayer0
        palette.windowText: Appearance.colors.colOnLayer0
        palette.base: Appearance.colors.colLayer1
        palette.alternateBase: Appearance.colors.colLayer0
        palette.text: Appearance.colors.colOnLayer1
        palette.button: Appearance.colors.colLayer1
        palette.buttonText: Appearance.colors.colOnLayer1
        palette.highlight: Appearance.colors.colPrimary
        palette.highlightedText: Appearance.colors.colOnPrimary
        palette.toolTipBase: Appearance.colors.colLayer1
        palette.toolTipText: Appearance.colors.colOnLayer1
        palette.light: Appearance.colors.colLayer1
        palette.midlight: Appearance.colors.colLayer1
        palette.mid: Appearance.colors.colOutline ?? Appearance.colors.colOutlineVariant
        palette.dark: Appearance.colors.colOutline ?? Appearance.colors.colOutlineVariant
        palette.shadow: Appearance.colors.colOutline ?? Appearance.colors.colOutlineVariant
        palette.placeholderText: Appearance.m3colors.m3onSurfaceVariant
    }

    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0

    property string targetScreen: ""
    property var draft: BarLayouts.starter()
    property string selectedModule: "clock"
    readonly property var laneLabels: ({
        left: Translation.tr("Left"), center: Translation.tr("Center"), right: Translation.tr("Right")
    })
    readonly property var laneIcons: ({
        left: "align_horizontal_left", center: "align_horizontal_center", right: "align_horizontal_right"
    })
    readonly property var moduleLabels: ({
        sidebar: Translation.tr("Sidebar"), media: Translation.tr("Media"),
        activeWindow: Translation.tr("Active window"), resources: Translation.tr("Resources"),
        workspaces: Translation.tr("Workspaces"), utilities: Translation.tr("Utilities"),
        battery: Translation.tr("Battery"), clock: Translation.tr("Clock"), weather: Translation.tr("Weather"),
        tray: Translation.tr("System tray"), network: Translation.tr("Network"), volume: Translation.tr("Volume"),
        notifications: Translation.tr("Notifications"), keyboard: Translation.tr("Keyboard")
    })

    function reload() { draft = BarLayouts.effective(targetScreen) || BarLayouts.starter(); }
    function move(id, lane, index) {
        try { draft = BarLayouts.move(draft, id, lane, index); } catch (e) { BarLayouts.error = String(e); }
    }
    Component.onCompleted: reload()

    component ChipIconBtn: RippleButton {
        id: chipBtn
        required property string iconName
        required property string tipText
        implicitWidth: 26
        implicitHeight: 26
        buttonRadius: 13
        colBackground: "transparent"
        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.86)
        colRipple: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.74)
        Accessible.name: tipText
        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: chipBtn.iconName
            iconSize: 16
            color: Appearance.colors.colOnSecondaryContainer
        }
        StyledToolTip { text: chipBtn.tipText }
    }

    component ActionPill: RippleButton {
        id: actionPill
        property string iconName: ""
        property string labelText: ""
        property bool primary: false
        implicitHeight: 40
        implicitWidth: pillRow.implicitWidth + 28
        buttonRadius: 20
        colBackground: primary
            ? Appearance.colors.colPrimary
            : (Appearance.colors.colLayer2 ?? Appearance.colors.colLayer1)
        colBackgroundHover: primary
            ? (Appearance.colors.colPrimaryHover ?? Appearance.colors.colPrimary)
            : (Appearance.colors.colLayer2Hover ?? Appearance.colors.colLayer1Hover ?? Appearance.colors.colLayer1)
        colRipple: primary
            ? (Appearance.colors.colPrimaryActive ?? Appearance.colors.colPrimary)
            : (Appearance.colors.colLayer2Active ?? Appearance.colors.colLayer1Active ?? Appearance.colors.colLayer1)
        Accessible.name: labelText

        Rectangle {
            visible: !actionPill.enabled
            anchors.fill: parent
            radius: 20
            z: -1
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutline ?? Appearance.colors.colOutlineVariant, 0.35)
        }

        contentItem: Item {
            implicitWidth: pillRow.implicitWidth
            implicitHeight: pillRow.implicitHeight
            RowLayout {
                id: pillRow
                anchors.centerIn: parent
                spacing: 7

                MaterialSymbol {
                    visible: actionPill.iconName.length > 0
                    text: actionPill.iconName
                    iconSize: 18
                    color: actionPill.primary
                        ? Appearance.colors.colOnPrimary
                        : (Appearance.colors.colOnLayer2 ?? Appearance.colors.colOnLayer1)
                }

                StyledText {
                    text: actionPill.labelText
                    font.weight: actionPill.primary ? Font.DemiBold : Font.Medium
                    color: actionPill.primary
                        ? Appearance.colors.colOnPrimary
                        : (Appearance.colors.colOnLayer2 ?? Appearance.colors.colOnLayer1)
                }
            }
        }
    }

    ContentSection {
        icon: "view_quilt"
        title: Translation.tr("Visual bar layout")

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("Drag modules between three lanes or use the arrows. Changes apply only when saved. Reset restores the untouched rich legacy bar; monitor reset inherits the global layout. Horizontal bars only.")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Target monitor")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colSubtext
            }

            StyledComboBox {
                id: screenSelector
                Layout.fillWidth: true
                buttonIcon: "desktop_windows"
                model: [{ displayName: Translation.tr("Global / all monitors"), value: "" }].concat(
                    Quickshell.screens.map(s => ({ displayName: s.name, value: s.name }))
                )
                textRole: "displayName"
                onActivated: index => {
                    root.targetScreen = screenSelector.model[index].value;
                    root.reload();
                }
            }
        }

        Repeater {
            model: ["left", "center", "right"]
            delegate: Rectangle {
                id: lane
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: laneContent.implicitHeight + 24
                radius: Appearance.rounding.normal ?? 14
                color: laneDrop.containsDrag
                    ? ColorUtils.transparentize(Appearance.colors.colPrimaryContainer ?? Appearance.colors.colSecondaryContainer, 0.45)
                    : Appearance.colors.colLayer1
                border.color: laneDrop.containsDrag
                    ? Appearance.colors.colPrimary
                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant ?? Appearance.colors.colOutline, 0.45)
                border.width: laneDrop.containsDrag ? 2 : 1

                DropArea {
                    id: laneDrop
                    anchors.fill: parent
                    keys: ["bar-module"]
                    onDropped: drop => {
                        root.move(drop.source.moduleId, lane.modelData, root.draft[lane.modelData].length);
                        drop.acceptProposedAction();
                    }
                }

                ColumnLayout {
                    id: laneContent
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 12
                    }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            text: root.laneIcons[lane.modelData] ?? "view_column"
                            iconSize: 18
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            text: root.laneLabels[lane.modelData]
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }

                        Rectangle {
                            implicitHeight: 20
                            implicitWidth: countBadge.implicitWidth + 12
                            radius: 10
                            color: Appearance.colors.colLayer2 ?? Appearance.colors.colSecondaryContainer

                            StyledText {
                                id: countBadge
                                anchors.centerIn: parent
                                text: String((root.draft[lane.modelData] ?? []).length)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: root.draft[lane.modelData]
                            delegate: Rectangle {
                                id: chip
                                required property string modelData
                                required property int index
                                property string moduleId: modelData
                                readonly property string moduleLabel: root.moduleLabels[moduleId] ?? moduleId
                                width: chipRow.implicitWidth + 16
                                height: 38
                                radius: 12
                                color: Appearance.colors.colSecondaryContainer
                                border.width: 1
                                border.color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.86)

                                // Drag a root-level proxy, not a Flow child: moving
                                // the child changes Flow height and shifts drop lanes.
                                Rectangle {
                                    id: dragProxy
                                    parent: root
                                    z: 1000
                                    width: chip.width
                                    height: chip.height
                                    radius: chip.radius
                                    color: Appearance.colors.colPrimaryContainer ?? chip.color
                                    opacity: 0.9
                                    visible: dragMouse.drag.active
                                    Drag.active: dragMouse.drag.active
                                    Drag.source: chip
                                    Drag.keys: ["bar-module"]
                                    Drag.hotSpot.x: 12
                                    Drag.hotSpot.y: height / 2

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: chip.moduleLabel
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnPrimaryContainer ?? Appearance.colors.colOnSecondaryContainer
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    keys: ["bar-module"]
                                    onEntered: drag => { if (drag.source === chip) drag.accepted = false; }
                                    onDropped: drop => {
                                        root.move(drop.source.moduleId, lane.modelData, chip.index);
                                        drop.acceptProposedAction();
                                    }
                                }

                                RowLayout {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: 2

                                    MaterialSymbol {
                                        text: "drag_indicator"
                                        iconSize: 16
                                        color: ColorUtils.transparentize(Appearance.colors.colOnSecondaryContainer, 0.28)
                                    }

                                    StyledText {
                                        Layout.rightMargin: 4
                                        text: chip.moduleLabel
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }

                                    ChipIconBtn {
                                        iconName: "chevron_left"
                                        tipText: Translation.tr("Move earlier")
                                        onClicked: root.move(chip.moduleId, lane.modelData, Math.max(0, chip.index - 1))
                                    }

                                    ChipIconBtn {
                                        iconName: "chevron_right"
                                        tipText: Translation.tr("Move later")
                                        onClicked: root.move(chip.moduleId, lane.modelData, chip.index + 1)
                                    }

                                    ChipIconBtn {
                                        iconName: "close"
                                        tipText: Translation.tr("Remove module")
                                        onClicked: root.draft = BarLayouts.remove(root.draft, chip.moduleId)
                                    }
                                }

                                MouseArea {
                                    id: dragMouse
                                    width: Math.max(24, chip.width - 92)
                                    height: parent.height
                                    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                    preventStealing: true
                                    drag.target: dragProxy
                                    onPressed: {
                                        const p = chip.mapToItem(root, 0, 0);
                                        dragProxy.x = p.x;
                                        dragProxy.y = p.y;
                                        dragProxy.Drag.hotSpot.x = mouseX;
                                        dragProxy.Drag.hotSpot.y = mouseY;
                                    }
                                    onReleased: dragProxy.Drag.drop()
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledComboBox {
                            id: modulePicker
                            Layout.fillWidth: true
                            buttonIcon: "widgets"
                            colBackground: Appearance.colors.colLayer2 ?? Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colLayer2Hover ?? Appearance.colors.colSecondaryContainerHover
                            colBackgroundActive: Appearance.colors.colLayer2Active ?? Appearance.colors.colSecondaryContainerActive
                            model: BarLayouts.availableModules.map(id => ({ id, displayName: root.moduleLabels[id] ?? id }))
                            textRole: "displayName"
                            valueRole: "id"
                        }

                        ActionPill {
                            iconName: "add"
                            labelText: Translation.tr("Add here")
                            onClicked: {
                                const picked = modulePicker.model[modulePicker.currentIndex]?.id ?? BarLayouts.availableModules[0];
                                if (picked)
                                    root.move(picked, lane.modelData, root.draft[lane.modelData].length);
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: tuningCol.implicitHeight + 24
            radius: Appearance.rounding.normal ?? 14
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant ?? Appearance.colors.colOutline, 0.45)

            ColumnLayout {
                id: tuningCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 12
                }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    MaterialSymbol {
                        text: "format_size"
                        iconSize: 20
                        color: Appearance.colors.colSubtext
                    }

                    StyledText {
                        text: Translation.tr("Font / module scale")
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledSlider {
                        Layout.fillWidth: true
                        configuration: StyledSlider.Configuration.S
                        stopIndicatorValues: []
                        from: 0.75
                        to: 1.35
                        stepSize: 0.05
                        value: root.draft.fontScale
                        tooltipContent: `${Math.round(value * 100)}%`
                        onMoved: {
                            const snapped = Math.round(value * 20) / 20;
                            let d = JSON.parse(JSON.stringify(root.draft));
                            d.fontScale = snapped;
                            root.draft = d;
                        }
                    }

                    Rectangle {
                        implicitHeight: 28
                        implicitWidth: scaleValueText.implicitWidth + 16
                        radius: 14
                        color: Appearance.colors.colSecondaryContainer

                        StyledText {
                            id: scaleValueText
                            anchors.centerIn: parent
                            text: `${root.draft.fontScale.toFixed(2)}×`
                            font.family: Appearance.font.family.numbers
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    MaterialSymbol {
                        text: "space_bar"
                        iconSize: 20
                        color: Appearance.colors.colSubtext
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Module spacing")
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledSpinBox {
                        from: 0
                        to: 24
                        value: root.draft.spacing
                        onValueModified: {
                            let d = JSON.parse(JSON.stringify(root.draft));
                            d.spacing = value;
                            root.draft = d;
                        }
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 10

            ActionPill {
                primary: true
                iconName: "save"
                labelText: Translation.tr("Save layout")
                onClicked: BarLayouts.save(root.targetScreen, root.draft)
            }

            ActionPill {
                iconName: "undo"
                labelText: Translation.tr("Discard draft")
                onClicked: root.reload()
            }

            ActionPill {
                iconName: "restart_alt"
                labelText: Translation.tr("Reset / inherit")
                onClicked: {
                    BarLayouts.reset(root.targetScreen);
                    root.reload();
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            visible: text.length > 0
            text: BarLayouts.error
            color: Appearance.m3colors.m3error
        }
    }
}
