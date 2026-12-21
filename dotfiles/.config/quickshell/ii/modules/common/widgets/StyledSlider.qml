pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets

// Material slider with a display-only transition for keyboard and external changes.
Slider {
    id: root

    property list<real> stopIndicatorValues: [1]
    enum Configuration {
        Wavy = 4,
        XS = 12,
        S = 18,
        M = 30,
        L = 42,
        XL = 72
    }

    property var configuration: StyledSlider.Configuration.S

    property real handleDefaultWidth: 3
    property real handlePressedWidth: 1.5
    property color highlightColor: Appearance.colors.colPrimary
    property color trackColor: Appearance.colors.colSecondaryContainer
    property color handleColor: Appearance.colors.colPrimary
    property color dotColor: Appearance.m3colors.m3onSecondaryContainer
    property color dotColorHighlighted: Appearance.m3colors.m3onPrimary
    property real unsharpenRadius: Appearance.rounding.unsharpen
    property real trackWidth: configuration
    property real trackRadius: trackWidth >= StyledSlider.Configuration.XL ? 21
        : trackWidth >= StyledSlider.Configuration.L ? 12
        : trackWidth >= StyledSlider.Configuration.M ? 9
        : trackWidth >= StyledSlider.Configuration.S ? 6
        : height / 2
    property real handleHeight: (configuration === StyledSlider.Configuration.Wavy) ? 24 : Math.max(33, trackWidth + 9)
    property real handleWidth: root.pressed ? handlePressedWidth : handleDefaultWidth
    property real handleMargins: 4
    property real trackDotSize: 3
    property bool usePercentTooltip: true
    property string tooltipContent: usePercentTooltip ? `${Math.round(position * 100)}%` : `${Math.round(value)}`
    property bool wavy: configuration === StyledSlider.Configuration.Wavy // If true, the progress bar will have a wavy fill effect
    property bool animateWave: true
    property real waveAmplitudeMultiplier: wavy ? 0.5 : 0
    property real waveFrequency: 6
    property real waveFps: 30

    leftPadding: handleMargins
    rightPadding: handleMargins
    property real effectiveDraggingWidth: Math.max(0, width - leftPadding - rightPadding)

    Layout.fillWidth: true
    from: 0
    to: 1

    readonly property real displayedPosition: travel.value
    AnimatedValue {
        id: travel
        destination: Number.isFinite(root.visualPosition) ? root.visualPosition : 0
        enabled: root.visible && !root.pressed
        duration: 135
    }

    AnimatedValue {
        id: thickness
        destination: root.handleWidth
        enabled: root.visible
        duration: 95
    }

    component TrackDot: Rectangle {
        required property real value
        readonly property real normalizedValue: root.to !== root.from ? (value - root.from) / (root.to - root.from) : 0
        visible: normalizedValue >= 0 && normalizedValue <= 1
        anchors.verticalCenter: parent.verticalCenter
        x: root.handleMargins + (normalizedValue * root.effectiveDraggingWidth) - (root.trackDotSize / 2)
        width: root.trackDotSize
        height: root.trackDotSize
        radius: Appearance.rounding.full
        color: normalizedValue > root.displayedPosition ? root.dotColor : root.dotColorHighlighted
    }

    MouseArea {
        anchors.fill: parent
        onPressed: (mouse) => mouse.accepted = false
        cursorShape: root.pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor 
    }

    background: Item {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        implicitHeight: trackWidth
        
        // Fill left
        Rectangle {
            anchors {
                verticalCenter: parent.verticalCenter
                left: parent.left
            }
            width: Math.max(0, root.displayedPosition * root.effectiveDraggingWidth - thickness.value / 2)
            height: root.trackWidth
            visible: !root.wavy
            color: root.highlightColor
            topLeftRadius: root.trackRadius
            bottomLeftRadius: root.trackRadius
            topRightRadius: root.unsharpenRadius
            bottomRightRadius: root.unsharpenRadius
        }

        // Regular sliders never allocate a Canvas or a wave timer.
        Loader {
            active: root.wavy
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: WavyLine {
                frequency: root.waveFrequency
                fullLength: root.width
                color: root.highlightColor
                amplitudeMultiplier: root.waveAmplitudeMultiplier
                animate: root.animateWave
                fps: root.waveFps
                width: Math.max(0, root.displayedPosition * root.effectiveDraggingWidth - thickness.value / 2)
                height: root.trackWidth
            }
        }

        // Fill right
        Rectangle {
            anchors {
                verticalCenter: parent.verticalCenter
                right: parent.right
            }
            width: Math.max(0, (1 - root.displayedPosition) * root.effectiveDraggingWidth - thickness.value / 2)
            height: trackWidth
            color: root.trackColor
            topRightRadius: root.trackRadius
            bottomRightRadius: root.trackRadius
            topLeftRadius: root.unsharpenRadius
            bottomLeftRadius: root.unsharpenRadius
        }

        // Stop indicators
        Repeater {
            model: root.stopIndicatorValues
            TrackDot {
                required property real modelData
                value: modelData
                anchors.verticalCenter: parent?.verticalCenter
            }
        }
    }

    handle: Rectangle {
        id: handle

        implicitWidth: thickness.value
        implicitHeight: root.handleHeight
        x: root.handleMargins + root.displayedPosition * root.effectiveDraggingWidth - width / 2
        anchors.verticalCenter: parent.verticalCenter
        radius: Appearance.rounding.full
        color: root.handleColor

        StyledToolTip {
            extraVisibleCondition: root.pressed
            text: root.tooltipContent
            font {
                family: Appearance.font.family.numbers
                variableAxes: Appearance.disableVariableFonts ? ({}) : Appearance.font.variableAxes.numbers
            }
        }
    }
}
