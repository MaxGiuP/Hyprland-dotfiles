import QtQuick
import QtQuick.Controls
import QtQuick.Templates as T
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// State layers give instant feedback without a separate masked texture per button.
T.AbstractButton {
    id: root
    property string actionStyle: "tonal"
    property string buttonText: ""
    property string iconName: ""
    property bool iconOnly: false
    property bool toggled: false
    property color colBackground: actionStyle === "filled" ? Appearance.colors.colPrimary :
        actionStyle === "tonal" ? Appearance.colors.colSecondaryContainer : "transparent"
    property color colBackgroundHover: actionStyle === "filled" ? Appearance.colors.colPrimaryHover :
        actionStyle === "tonal" ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
    property color colBackgroundToggled: Appearance.colors.colPrimary
    property color colRipple: actionStyle === "filled" || toggled ? Appearance.colors.colPrimaryActive : colBackgroundHover
    readonly property color foreground: !enabled ? Appearance.m3colors.m3onSurfaceVariant :
        toggled || actionStyle === "filled" ? Appearance.colors.colOnPrimary :
        actionStyle === "tonal" ? Appearance.colors.colOnSecondaryContainer :
        actionStyle === "text" ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurface

    implicitHeight: 40
    implicitWidth: iconOnly ? 40 : contentItem.implicitWidth + horizontalPadding * 2
    horizontalPadding: iconOnly ? 8 : 12
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.name: buttonText
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    ToolTip {
        id: actionToolTip
        objectName: "actionToolTip"
        visible: root.hovered && root.iconOnly && root.buttonText.length > 0
        delay: 350
        padding: 0
        margins: 6
        x: Math.round((root.width - implicitWidth) / 2)
        y: root.height + 6
        implicitWidth: tipBg.implicitWidth
        implicitHeight: tipBg.implicitHeight
        background: Rectangle {
            id: tipBg
            implicitWidth: tipLabel.implicitWidth + 20
            implicitHeight: tipLabel.implicitHeight + 10
            radius: Appearance.rounding?.verysmall ?? 8
            color: {
                const c = Qt.color(Appearance.colors?.colTooltip ?? "#e2e2e9");
                return Qt.rgba(c.r, c.g, c.b, 1);
            }
        }
        contentItem: StyledText {
            id: tipLabel
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: root.buttonText
            font.pixelSize: Appearance.font?.pixelSize?.smaller ?? 12
            color: Appearance.colors?.colOnTooltip ?? "#2e3036"
        }
    }

    background: Rectangle {
        radius: root.actionStyle === "row" ? 12 : Math.min(width, height) / 2
        color: !root.enabled ? "transparent" : root.down ? root.colRipple :
            root.toggled ? root.colBackgroundToggled : root.hovered ? root.colBackgroundHover : root.colBackground
        border.width: root.visualFocus ? 2 : root.actionStyle === "outlined" ? 1 : 0
        border.color: root.visualFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
        Behavior on color { ColorAnimation { duration: Appearance.reduceMotion || root.down ? 0 : 110 } }
    }
    contentItem: Item {
        implicitWidth: body.implicitWidth
        implicitHeight: body.implicitHeight
        RowLayout {
            id: body
            anchors.centerIn: parent
            width: Math.min(parent.width, implicitWidth)
            spacing: 6
            MaterialSymbol {
                visible: root.iconName !== ""
                text: root.iconName
                iconSize: 20
                color: root.foreground
            }
            StyledText {
                visible: !root.iconOnly
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.buttonText
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.foreground
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
