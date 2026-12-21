import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

TabButton {
    id: root
    property string buttonText
    property string buttonIcon
    property int rippleDuration: 120
    property int tabContentWidth: Math.max(0, availableWidth)
    property color colBackground: "transparent"
    property color colBackgroundHover: Appearance.colors.colLayer1Hover
    property color colRipple: Appearance.colors.colLayer1Active
    readonly property bool compact: root.tabContentWidth < 76 && !!root.buttonIcon
    readonly property color foreground: ColorUtils.mix(Appearance.colors.colPrimary, Appearance.colors.colOnLayer1, selection.value)
    AnimatedValue {
        id: selection
        destination: root.checked ? 1 : 0
        enabled: root.visible
        duration: 130
    }

    implicitHeight: Math.max(42, title.implicitHeight + 14)
    padding: 4
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.name: root.buttonText
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    // The native tab handles keyboard, press cancellation and drag-out. A
    // state layer needs no permanent per-tab render target or graphics mask.
    background: Rectangle {
        radius: Appearance.rounding.small
        color: root.down ? root.colRipple : ColorUtils.mix(root.colBackgroundHover,
            ColorUtils.mix(Qt.alpha(Appearance.colors.colPrimary, 0.09), root.colBackground, selection.value), hover.value)
        border.color: Appearance.colors.colPrimary
        border.width: root.visualFocus ? 2 : 0
        AnimatedValue {
            id: hover
            destination: root.hovered ? 1 : 0
            enabled: root.visible && !root.down
            duration: root.rippleDuration
        }
    }

    contentItem: Item {
        implicitWidth: title.implicitWidth + (root.buttonIcon ? 26 : 0)
        RowLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width, implicitWidth)
            spacing: 5
            MaterialSymbol {
                visible: !!root.buttonIcon
                    && (root.compact || Math.max(158, title.implicitWidth + 26) <= root.tabContentWidth)
                text: root.buttonIcon
                iconSize: 20
                fill: root.checked ? 1 : 0
                color: root.foreground
            }
            StyledText {
                id: title
                Layout.minimumWidth: 0
                Layout.fillWidth: true
                visible: !root.compact
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: root.foreground
                horizontalAlignment: Text.AlignHCenter
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                text: root.buttonText
            }
        }
    }
    ToolTip.visible: (hovered || visualFocus) && (compact || title.truncated) && buttonText.length > 0
    ToolTip.delay: visualFocus ? 0 : 350
    ToolTip.text: root.buttonText
}
