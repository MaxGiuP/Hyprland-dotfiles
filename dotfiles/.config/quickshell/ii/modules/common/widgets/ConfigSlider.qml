import qs.modules.common.widgets
import qs.modules.common
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services

GridLayout {
    id: root
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    // Cap the label so large fonts can use spare space without crowding the track.
    readonly property real labelWidth: Math.max(root.textWidth, Math.min(290, row.implicitWidth))
    readonly property bool stacked: width < root.labelWidth + 172
    columns: root.stacked ? 1 : 2
    columnSpacing: 12
    rowSpacing: 3
    Layout.leftMargin: 4
    Layout.rightMargin: 4

    property string text: ""
    property string buttonIcon: ""
    property alias value: slider.value
    property alias stepSize: slider.stepSize
    property alias stopIndicatorValues: slider.stopIndicatorValues
    property bool usePercentTooltip: true
    property int tooltipDecimals: 0
    property real from: 0
    property real to: 1
    property real textWidth: 120

    RowLayout {
        id: row
        Layout.fillWidth: root.stacked
        Layout.preferredWidth: root.labelWidth
        Layout.maximumWidth: root.stacked ? Infinity : root.labelWidth
        Layout.minimumWidth: 0
        spacing: 8

        OptionalMaterialSymbol {
            id: iconWidget
            icon: root.buttonIcon
            iconSize: 19
        }
        StyledText {
            id: labelWidget
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.text
            color: Appearance.colors.colOnLayer1
            wrapMode: Text.Wrap
        }
    }
    
    StyledSlider {
        id: slider
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.minimumHeight: 36
        Accessible.name: root.text
        focusPolicy: Qt.StrongFocus
        configuration: StyledSlider.Configuration.XS
        usePercentTooltip: root.usePercentTooltip
        snapMode: root.stepSize > 0 ? Slider.SnapAlways : Slider.NoSnap
        tooltipContent: root.usePercentTooltip
            ? `${Math.round(position * 100)}%`
            : Number(value).toFixed(root.tooltipDecimals)
        from: root.from
        to: root.to

        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            color: "transparent"
            radius: Appearance.rounding.small
            border.width: 2
            border.color: Appearance.colors.colPrimary
            visible: slider.visualFocus
        }
    }
}
