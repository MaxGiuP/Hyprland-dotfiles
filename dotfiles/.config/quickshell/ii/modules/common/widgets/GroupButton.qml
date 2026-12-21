import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * Material 3 grouped button.
 * See https://m3.material.io/components/button-groups/overview
 */
Button {
    id: root
    property bool toggled
    property string buttonText
    property real buttonRadius: Appearance?.rounding?.small ?? 8
    property real buttonRadiusPressed: Appearance?.rounding?.small ?? 6
    property var downAction // When left clicking (down)
    property var releaseAction // When left clicking (release)
    property var altAction // When right clicking
    property var middleClickAction // When middle clicking
    property bool bounce: true
    property real baseWidth: contentItem.implicitWidth + horizontalPadding * 2
    property real baseHeight: contentItem.implicitHeight + verticalPadding * 2
    property bool enableImplicitWidthAnimation: true
    property bool enableImplicitHeightAnimation: true
    property real clickedWidth: baseWidth + (isAtSide ? 10 : 20)
    property real clickedHeight: baseHeight
    property var parentGroup: root.parent
    property int indexInParent: parentGroup?.children.indexOf(root) ?? -1
    property bool isAtSide: indexInParent === 0 || indexInParent === (parentGroup?.childrenCount - 1)

    // Feedback belongs to the background. Resizing a pressed control shifts
    // its neighbours under the pointer and can move a target during a hold.
    Layout.fillWidth: parentGroup?.clickIndex !== undefined
    Layout.fillHeight: parentGroup?.clickIndex !== undefined
    implicitWidth: baseWidth
    implicitHeight: baseHeight
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.name: root.buttonText || root.text

    AnimatedValue {
        id: compression
        destination: root.bounce && root.down ? 1 : 0
        enabled: root.visible
        duration: root.down ? 85 : 145
    }

    property color colBackground: ColorUtils.transparentize(colBackgroundHover, 1) || "transparent"
    property color colBackgroundHover: Appearance?.colors.colLayer1Hover ?? "#E5DFED"
    property color colBackgroundActive: Appearance?.colors.colLayer1Active ?? "#D6CEE2"
    property color colBackgroundToggled: Appearance?.colors.colPrimary ?? "#65558F"
    property color colBackgroundToggledHover: Appearance?.colors.colPrimaryHover ?? "#77699C"
    property color colBackgroundToggledActive: Appearance?.colors.colPrimaryActive ?? "#D6CEE2"
    readonly property color colForegroundToggled: ColorUtils.bestTextColor(root.color)

    property real radius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    property real leftRadius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    property real rightRadius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    property color color: root.enabled ? (root.toggled ? 
        (root.down ? colBackgroundToggledActive : 
            root.hovered ? colBackgroundToggledHover : 
            colBackgroundToggled) :
        (root.down ? colBackgroundActive : 
            root.hovered ? colBackgroundHover : 
            colBackground)) : colBackground

    Keys.onPressed: event => {
        if (typeof root.altAction !== "function") return
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
            event.accepted = true
            if (!event.isAutoRepeat) root.altAction()
        }
    }

    Behavior on leftRadius {
        enabled: !Appearance.reduceMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    Behavior on rightRadius {
        enabled: !Appearance.reduceMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    property alias mouseArea: buttonMouseArea
    MouseArea {
        id: buttonMouseArea
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: (event) => {
            if(event.button === Qt.RightButton) {
                if (typeof root.altAction === "function") root.altAction()
                return;
            }
            if(event.button === Qt.MiddleButton) {
                if (root.middleClickAction) root.middleClickAction();
                return;
            }
            root.forceActiveFocus(Qt.MouseFocusReason)
            root.down = true
            if (root.downAction) root.downAction();
        }
        onReleased: (event) => {
            root.down = false
            if (event.button != Qt.LeftButton) return;
            if (root.releaseAction) root.releaseAction();
        }
        onClicked: (event) => {
            if (event.button != Qt.LeftButton) return;
            root.click()
        }
        onCanceled: (event) => {
            root.down = false
        }

        onPressAndHold: event => {
            // Qt consumes an accepted hold. Leave an ordinary left click
            // available on release when this button has no secondary action.
            event.accepted = event.button === Qt.LeftButton && typeof root.altAction === "function"
            if (!event.accepted) return
            root.down = false
            root.altAction()
        }
    }

    readonly property bool tabbedTo: root.visualFocus
    background: Rectangle {
        id: buttonBackground
        topLeftRadius: root.leftRadius
        topRightRadius: root.rightRadius
        bottomLeftRadius: root.leftRadius
        bottomRightRadius: root.rightRadius
        implicitHeight: 50
        transform: Scale {
            origin.x: buttonBackground.width / 2
            origin.y: buttonBackground.height / 2
            xScale: root.enableImplicitWidthAnimation && !Appearance.reduceMotion
                ? 1 - compression.value * Math.min(0.06, Math.abs(root.clickedWidth - root.baseWidth) / 300) : 1
            yScale: root.enableImplicitHeightAnimation && !Appearance.reduceMotion
                ? 1 - compression.value * Math.min(0.06, Math.abs(root.clickedHeight - root.baseHeight) / 180) : 1
        }

        color: root.color
        Behavior on color {
            enabled: !Appearance.reduceMotion && !root.down
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        border.width: root.tabbedTo ? 2 : 0
        border.color: Appearance.colors.colSecondary
    }

    contentItem: StyledText {
        text: root.buttonText
    }
}
