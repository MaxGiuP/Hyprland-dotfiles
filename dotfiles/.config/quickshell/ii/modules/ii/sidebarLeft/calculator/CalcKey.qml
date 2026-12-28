import QtQuick
import QtQuick.Controls
import QtQuick.Templates as T
import qs.modules.common
import qs.modules.common.widgets

T.AbstractButton {
    id: root
    property string label: ""
    property string symbol: ""
    property string hint: ""
    property string tone: "plain"
    property bool selected: false
    property int size: 16
    property int rounding: 14
    property bool compact: false
    readonly property color fill: selected || tone === "primary" ? Appearance.colors.colPrimary
        : tone === "operator" ? Appearance.colors.colSecondaryContainer
        : tone === "function" ? Appearance.colors.colTertiaryContainer
        : tone === "number" ? Appearance.colors.colLayer3Base
        : tone === "flat" ? "transparent" : Appearance.colors.colLayer2
    readonly property color ink: selected || tone === "primary" ? Appearance.colors.colOnPrimary
        : tone === "operator" ? Appearance.colors.colOnSecondaryContainer
        : tone === "function" ? Appearance.colors.colOnTertiaryContainer
        : tone === "clear" ? Appearance.colors.colError
        : tone === "flat" ? Appearance.m3colors.m3onSurfaceVariant : Appearance.m3colors.m3onSurface
    implicitHeight: 40
    implicitWidth: 45
    padding: compact ? 1 : 4
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.name: hint || label
    Accessible.selected: selected
    opacity: enabled ? 1 : 0.38
    HoverHandler { cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    ToolTip {
        id: calcToolTip
        objectName: "calcToolTip"
        visible: root.hovered && root.hint.length > 0 && root.hint !== root.label
        delay: 500
        padding: 0
        margins: 6
        x: Math.round((root.width - implicitWidth) / 2)
        y: -implicitHeight - 6
        implicitWidth: calcTipBg.implicitWidth
        implicitHeight: calcTipBg.implicitHeight
        background: Rectangle {
            id: calcTipBg
            implicitWidth: calcTipLabel.implicitWidth + 20
            implicitHeight: calcTipLabel.implicitHeight + 10
            radius: Appearance.rounding?.verysmall ?? 8
            color: {
                const c = Qt.color(Appearance.colors?.colTooltip ?? "#e2e2e9");
                return Qt.rgba(c.r, c.g, c.b, 1);
            }
        }
        contentItem: StyledText {
            id: calcTipLabel
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: root.hint
            font.pixelSize: Appearance.font?.pixelSize?.smaller ?? 12
            color: Appearance.colors?.colOnTooltip ?? "#2e3036"
        }
    }

    background: Rectangle {
        radius: Math.min(root.rounding, width / 2, height / 2)
        color: root.down || root.hovered ? Qt.tint(root.fill, Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.down ? 0.18 : 0.09)) : root.fill
        border.width: root.visualFocus ? 2 : 0
        border.color: root.selected || root.tone === "primary" ? root.ink : Appearance.colors.colPrimary
        Behavior on color {
            enabled: !Appearance.reduceMotion && !root.compact && !root.down
            ColorAnimation { duration: 95 }
        }
    }
    contentItem: Item {
        StyledText {
            anchors.fill: parent
            text: root.label
            textFormat: Text.PlainText
            font.weight: root.selected || root.tone === "primary" ? Font.DemiBold : Font.Medium
            font.pixelSize: root.size
            fontSizeMode: Text.Fit
            minimumPixelSize: 9
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: root.ink
            elide: Text.ElideRight
            visible: !root.symbol
        }
        Loader {
            active: root.symbol !== ""
            anchors.centerIn: parent
            sourceComponent: Component {
                MaterialSymbol { text: root.symbol; iconSize: root.size; color: root.ink }
            }
        }
    }
}
