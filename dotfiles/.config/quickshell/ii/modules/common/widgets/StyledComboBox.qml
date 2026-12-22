pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: root

    override default property alias contentData: combo.data

    property string buttonIcon: ""
    property string buttonAppIcon: ""
    property real buttonRadius: combo.height / 2

    function itemAt(idx) {
        if (idx < 0 || !combo.model)
            return null;
        if (typeof combo.model.get === "function")
            return idx < combo.model.count ? combo.model.get(idx) : null;
        const len = combo.model.length ?? 0;
        return idx < len ? combo.model[idx] : null;
    }

    function resolveAppIcon(rawIcon) {
        const name = String(rawIcon ?? "").trim();
        if (name.length === 0)
            return "";
        if (name.startsWith("file://") || name.startsWith("qrc:/") || name.startsWith("image://"))
            return name;
        if (name.startsWith("/"))
            return "file://" + name;
        return Quickshell.iconPath(name, true) || "";
    }
    property color colBackground: Appearance.colors.colSecondaryContainer
    property color colBackgroundHover: Appearance.colors.colSecondaryContainerHover
    property color colBackgroundActive: Appearance.colors.colSecondaryContainerActive

    property alias model: combo.model
    property alias currentIndex: combo.currentIndex
    property alias textRole: combo.textRole
    property alias valueRole: combo.valueRole
    property alias editable: combo.editable
    property alias font: combo.font
    property alias popup: combo.popup
    readonly property alias currentText: combo.currentText
    readonly property alias displayText: combo.displayText
    readonly property alias down: combo.down
    readonly property alias hovered: combo.hovered

    signal activated(int index)

    implicitWidth: combo.implicitWidth
    implicitHeight: combo.implicitHeight
    Layout.fillWidth: true

    ComboBox {
        id: combo
        anchors.fill: parent

        enabled: root.enabled
        implicitHeight: 40
        Layout.fillWidth: true
        focusPolicy: Qt.StrongFocus
        wheelEnabled: false
        leftPadding: 16
        rightPadding: indicator.width + 24

        onActivated: index => root.activated(index)

        background: Rectangle {
            radius: root.buttonRadius
            border.width: combo.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
            color: (combo.down && !combo.popup.visible)
                ? root.colBackgroundActive
                : combo.hovered
                    ? root.colBackgroundHover
                    : root.colBackground

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                cursorShape: Qt.PointingHandCursor
            }
        }

        indicator: MaterialSymbol {
            x: combo.width - width - 16
            y: combo.height / 2 - height / 2
            text: "keyboard_arrow_down"
            iconSize: Appearance.font.pixelSize.larger
            color: Appearance.colors.colOnSecondaryContainer

            rotation: combo.popup.visible ? 180 : 0
            Behavior on rotation {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        contentItem: Item {
            id: closedContent
            readonly property var currentEntry: root.itemAt(combo.currentIndex)
            readonly property string currentAppIconSource: root.resolveAppIcon(
                (typeof currentEntry === "object" && currentEntry !== null)
                    ? (currentEntry.appIcon ?? root.buttonAppIcon)
                    : root.buttonAppIcon
            )
            readonly property string currentMaterialIcon: {
                if (typeof currentEntry === "object" && currentEntry !== null) {
                    if (currentEntry.icon && currentEntry.icon.length > 0)
                        return currentEntry.icon;
                    if (currentEntry.fallbackIcon && currentEntry.fallbackIcon.length > 0)
                        return currentEntry.fallbackIcon;
                }
                return root.buttonIcon;
            }
            implicitWidth: buttonLayout.implicitWidth
            implicitHeight: buttonLayout.implicitHeight

            RowLayout {
                id: buttonLayout
                anchors.fill: parent
                spacing: 8

                IconImage {
                    id: closedAppIcon
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    implicitSize: 20
                    asynchronous: true
                    visible: closedContent.currentAppIconSource.length > 0 && status !== Image.Error
                    source: closedContent.currentAppIconSource
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    visible: !closedAppIcon.visible && closedContent.currentMaterialIcon.length > 0
                    text: closedContent.currentMaterialIcon
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnSecondaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    color: Appearance.colors.colOnSecondaryContainer
                    text: combo.displayText
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        delegate: ItemDelegate {
            id: itemDelegate
            width: ListView.view ? ListView.view.width : combo.width
            implicitHeight: 40

            required property var model
            required property int index
            highlighted: combo.highlightedIndex === index
            property color color: {
                if (combo.currentIndex === itemDelegate.index) {
                    if (itemDelegate.down) return Appearance.colors.colSecondaryContainerActive;
                    if (itemDelegate.hovered) return Appearance.colors.colSecondaryContainerHover;
                    return Appearance.colors.colSecondaryContainer;
                } else {
                    if (itemDelegate.down) return Appearance.colors.colLayer3Active;
                    if (itemDelegate.hovered || itemDelegate.highlighted) return Appearance.colors.colLayer3Hover;
                    return ColorUtils.transparentize(Appearance.colors.colLayer3);
                }
            }
            property color colText: (combo.currentIndex === itemDelegate.index)
                ? Appearance.colors.colOnSecondaryContainer
                : Appearance.colors.colOnLayer3

            background: Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.small
                color: itemDelegate.color

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    cursorShape: Qt.PointingHandCursor
                }
            }

            contentItem: RowLayout {
                id: delegateRow
                readonly property var entryObj: {
                    const direct = root.itemAt(itemDelegate.index);
                    if (direct && typeof direct === "object")
                        return direct;
                    if (itemDelegate.model?.modelData && typeof itemDelegate.model.modelData === "object")
                        return itemDelegate.model.modelData;
                    return typeof itemDelegate.model === "object" ? itemDelegate.model : null;
                }
                readonly property string appIconSource: root.resolveAppIcon(entryObj?.appIcon ?? "")
                readonly property string materialIconName: String(entryObj?.icon || entryObj?.fallbackIcon || "")
                spacing: 10
                anchors.leftMargin: 12
                anchors.rightMargin: 12

                IconImage {
                    id: delegateAppIcon
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    implicitSize: 20
                    asynchronous: true
                    visible: delegateRow.appIconSource.length > 0 && status !== Image.Error
                    source: delegateRow.appIconSource
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: Appearance.font.pixelSize.larger
                    visible: !delegateAppIcon.visible && delegateRow.materialIconName.length > 0
                    text: delegateRow.materialIconName
                    iconSize: Appearance.font.pixelSize.larger
                    color: itemDelegate.colText
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Appearance.font.pixelSize.larger
                    color: itemDelegate.colText
                    text: combo.textAt(itemDelegate.index)
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        popup: Popup {
            y: combo.height + 4
            width: combo.width
            height: Math.min(listView.contentHeight + topPadding + bottomPadding,
                300, Math.max(40, (combo.Window.window?.height ?? 340) - 24))
            margins: 8
            padding: 8

            enter: Transition {
                PropertyAnimation {
                    properties: "opacity"
                    to: 1
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            exit: Transition {
                PropertyAnimation {
                    properties: "opacity"
                    to: 0
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            background: Item {
                StyledRectangularShadow {
                    target: popupBackground
                }

                Rectangle {
                    id: popupBackground
                    anchors.fill: parent
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                }
            }

            contentItem: ListView {
                id: listView
                clip: true
                implicitHeight: contentHeight
                spacing: 2
                model: combo.popup.visible ? combo.delegateModel : null
                currentIndex: combo.highlightedIndex
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0
                ScrollBar.vertical: StyledScrollBar {}
            }
        }
    }
}
