import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls

/**
 * A button with ripple effect similar to in Material Design.
 */
Button {
    id: root
    property bool toggled
    property string buttonText
    property bool pointingHandCursor: true
    property bool cancelClickOnDrag: false
    property real clickDragThreshold: Qt.styleHints.startDragDistance
    property real buttonRadius: Appearance?.rounding?.small ?? 4
    property real buttonRadiusPressed: buttonRadius
    property real buttonEffectiveRadius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    property int rippleDuration: 205
    property bool rippleEnabled: !Appearance.reduceMotion
    readonly property bool inkEnabled: root.visible && root.enabled && root.rippleEnabled && !Appearance.reduceMotion
    onInkEnabledChanged: {
        if (!inkEnabled) {
            rippleAnim.stop()
            rippleFadeAnim.stop()
            ripple.opacity = 0
        }
    }
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: root.buttonText || root.text
    property var downAction // When left clicking (down)
    property var releaseAction // When left clicking (release)
    property var altAction // When right clicking
    property var middleClickAction // When middle clicking

    property color colBackground: ColorUtils.transparentize(Appearance?.colors.colLayer1Hover, 1) || "transparent"
    property color colBackgroundHover: Appearance?.colors.colLayer1Hover ?? "#E5DFED"
    property color colBackgroundToggled: Appearance?.colors.colPrimary ?? "#65558F"
    property color colBackgroundToggledHover: Appearance?.colors.colPrimaryHover ?? "#77699C"
    property color colRipple: Appearance?.colors.colLayer1Active ?? "#D6CEE2"
    property color colRippleToggled: Appearance?.colors.colPrimaryActive ?? "#D6CEE2"

    opacity: root.enabled ? 1 : 0.4
    property color buttonColor: ColorUtils.transparentize(root.toggled ? 
        (root.hovered ? colBackgroundToggledHover : 
            colBackgroundToggled) :
        (root.hovered ? colBackgroundHover : 
            colBackground), root.enabled ? 0 : 1)
    property color rippleColor: root.toggled ? colRippleToggled : colRipple
    readonly property color colForegroundToggled: ColorUtils.bestTextColor(root.buttonColor)

    function startRipple(x, y) {
        if (!root.inkEnabled) return
        rippleAnim.x = x - buttonBackground.x
        rippleAnim.y = y - buttonBackground.y
        const dx = Math.max(rippleAnim.x, buttonBackground.width - rippleAnim.x)
        const dy = Math.max(rippleAnim.y, buttonBackground.height - rippleAnim.y)
        rippleAnim.radius = Math.hypot(dx, dy)

        rippleFadeAnim.complete();
        rippleAnim.restart();
    }

    component RippleAnim: NumberAnimation {
        duration: Appearance.reduceMotion ? 0 : root.rippleDuration
        easing.type: Appearance?.animation.elementMoveEnter.type
        easing.bezierCurve: Appearance?.animationCurves.standardDecel
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: root.pointingHandCursor ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        property real pressX: 0
        property real pressY: 0
        property bool dragged: false
        onPressed: (event) => { 
            if(event.button === Qt.RightButton) {
                if (root.altAction) root.altAction(event);
                return;
            }
            if(event.button === Qt.MiddleButton) {
                if (root.middleClickAction) root.middleClickAction();
                return;
            }
            pressX = event.x
            pressY = event.y
            dragged = false
            root.forceActiveFocus(Qt.MouseFocusReason);
            root.down = true
            if (root.downAction) root.downAction();
            if (!root.inkEnabled) return;
            const {x,y} = event
            startRipple(x, y)
        }
        onPositionChanged: (event) => {
            if (root.cancelClickOnDrag && pressed && (event.buttons & Qt.LeftButton)
                && Math.hypot(event.x - pressX, event.y - pressY) >= root.clickDragThreshold) {
                dragged = true
            }
        }
        onReleased: (event) => {
            root.down = false
            if (event.button != Qt.LeftButton) return;
            if (root.releaseAction) root.releaseAction();
            if ((root.cancelClickOnDrag && dragged) || event.x < 0 || event.y < 0 || event.x >= width || event.y >= height) {
                if (root.inkEnabled) rippleFadeAnim.restart();
                return;
            }
            root.click() // Because the MouseArea already consumed the event
            if (!root.inkEnabled) return;
            rippleFadeAnim.restart();
        }
        onCanceled: (event) => {
            root.down = false
            if (!root.inkEnabled) return;
            rippleFadeAnim.restart();
        }
    }

    RippleAnim {
        id: rippleFadeAnim
        duration: Appearance.reduceMotion ? 0 : Math.round(root.rippleDuration * 0.90)
        target: ripple
        property: "opacity"
        to: 0
    }

    SequentialAnimation {
        id: rippleAnim

        property real x
        property real y
        property real radius

        PropertyAction {
            target: ripple
            property: "opacity"
            value: 0.45
        }
        ParallelAnimation {
            RippleAnim {
                target: ripple
                properties: "rippleWidth,rippleHeight"
                from: 0
                to: rippleAnim.radius * 2
            }
        }
    }

    background: Rectangle {
        id: buttonBackground
        radius: root.buttonEffectiveRadius
        implicitHeight: 30
        clip: true

        color: root.buttonColor
        Behavior on color {
            enabled: !Appearance.reduceMotion
            animation: Appearance?.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        // Pure rounded state-layer press highlight: avoids allocating/destroying
        // an OpacityMask OpenGL FBO on every click (which risks Qt 6.12
        // QOpenGLContext::resolveInterface crashes when popups/delegates close
        // mid-ripple) while staying strictly inside rounded/pill corners.
        Rectangle {
            id: ripple
            anchors.fill: parent
            radius: buttonBackground.radius
            color: root.rippleColor
            opacity: 0
            visible: opacity > 0 && root.inkEnabled

            property real rippleWidth: 0
            property real rippleHeight: 0
        }
    }

    // Outside the masked background: ripples cannot obscure keyboard focus.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        z: 100
        radius: root.buttonEffectiveRadius
        color: "transparent"
        border.width: root.visualFocus ? 2 : 0
        border.color: Appearance.colors.colPrimary
        visible: root.enabled && root.visualFocus
    }

    contentItem: StyledText {
        text: root.buttonText
    }
}
