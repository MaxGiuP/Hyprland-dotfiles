import qs
import qs.modules.common
import qs.services
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications

Item { // Notification item area
    id: root
    readonly property var emptyNotificationObject: ({
        notificationId: 0,
        popup: false,
        summary: "",
        body: "",
        appName: "",
        image: "",
        urgency: NotificationUrgency.Normal,
        actions: [],
    })
    property var notificationObject: root.emptyNotificationObject
    // Notification services can clear a model entry one binding turn before
    // ListView destroys its delegate. Preserve a harmless empty value during
    // that turn instead of evaluating every visual binding against null.
    onNotificationObjectChanged: {
        if (!notificationObject)
            notificationObject = root.emptyNotificationObject;
    }
    property bool expanded: false
    readonly property bool hasCode: !!notificationObject?.verificationCode
    property bool onlyNotification: false
    property real fontSize: Appearance.font.pixelSize.small
    property real padding: onlyNotification ? 0 : 8
    property real summaryElideRatio: 0.85
    readonly property real contentWidth: Math.max(0, root.width - (root.expanded ? root.padding * 2 : 0))

    property real dragConfirmThreshold: 70 // Drag further to discard notification
    property real dismissOvershoot: notificationIcon.implicitWidth + 20 // Account for gaps and bouncy animations
    property var qmlParent: root?.parent?.parent // There's something between this and the parent ListView
    property var parentDragIndex: qmlParent?.dragIndex ?? -1
    property var parentDragDistance: qmlParent?.dragDistance ?? 0
    property var dragIndexDiff: Math.abs(parentDragIndex - index)
    property real xOffset: dragIndexDiff == 0 ? parentDragDistance : 
        Math.abs(parentDragDistance) > dragConfirmThreshold ? 0 :
        dragIndexDiff == 1 ? (parentDragDistance * 0.3) :
        dragIndexDiff == 2 ? (parentDragDistance * 0.1) : 0
    implicitHeight: background.implicitHeight

    function handleLeftClick() {
        const notificationId = notificationObject.notificationId;
        const wasPopup = notificationObject.popup;
        const deferDismiss = Notifications.defersPopupDismissalOnActivate(notificationId, false);
        if (!Notifications.activateNotification(notificationId, root)) return;

        if (wasPopup && !deferDismiss)
            Notifications.timeoutNotification(notificationId);
    }

    function destroyWithAnimation(left = false) {
        root.qmlParent.resetDrag()
        background.anchors.leftMargin = background.anchors.leftMargin; // Break binding
        destroyAnimation.left = left;
        destroyAnimation.running = true;
    }

    TextMetrics {
        id: summaryTextMetrics
        font.pixelSize: root.fontSize
        text: root.notificationObject.summary || ""
    }

    SequentialAnimation { // Drag finish animation
        id: destroyAnimation
        property bool left: true
        running: false

        NumberAnimation {
            target: background.anchors
            property: "leftMargin"
            to: (root.width + root.dismissOvershoot) * (destroyAnimation.left ? -1 : 1)
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        }
        onFinished: () => {
            Notifications.discardNotification(notificationObject.notificationId);
        }
    }

    DragManager { // Drag manager
        id: dragManager
        anchors.fill: root
        anchors.leftMargin: root.expanded ? -notificationIcon.implicitWidth : 0
        interactive: expanded
        automaticallyReset: false
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: dragging
            ? Qt.ClosedHandCursor
            : (Notifications.canActivateNotification(notificationObject.notificationId)
                ? Qt.PointingHandCursor
                : Qt.ArrowCursor)

        onClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton) {
                if (dragManager.wasDragged)
                    return;
                root.handleLeftClick();
            }
            if (mouse.button === Qt.MiddleButton) {
                root.destroyWithAnimation();
            }
        }

        onDraggingChanged: () => {
            if (dragging) {
                root.qmlParent.dragIndex = root.index ?? root.parent.children.indexOf(root);
            }
        }

        onDragDiffXChanged: () => {
            root.qmlParent.dragDistance = dragDiffX;
        }

        onDragReleased: (diffX, diffY) => {
            if (Math.abs(diffX) > root.dragConfirmThreshold)
                root.destroyWithAnimation(diffX < 0);
            else 
                dragManager.resetDrag();
        }
    }

    NotificationAppIcon { // App icon
        id: notificationIcon
        opacity: (!onlyNotification && notificationObject.image != "" && expanded) ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        image: notificationObject.image
        anchors.right: background.left
        anchors.top: background.top
        anchors.rightMargin: 10
    }

    Rectangle { // Background of notification item
        id: background
        width: parent.width
        anchors.left: parent.left
        radius: Appearance.rounding.small
        anchors.leftMargin: root.xOffset

        Behavior on anchors.leftMargin {
            enabled: !dragManager.dragging
            NumberAnimation {
                duration: Appearance.animation.elementMove.duration
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
        }

        color: (expanded && !onlyNotification) ? 
            (notificationObject.urgency == NotificationUrgency.Critical) ? 
                ColorUtils.mix(Appearance.colors.colSecondaryContainer, Appearance.colors.colLayer2, 0.35) :
                (Appearance.colors.colLayer3) :
            ColorUtils.transparentize(Appearance.colors.colLayer3)

        implicitHeight: expanded ? (contentColumn.implicitHeight + padding * 2) : summaryRow.implicitHeight
        Behavior on implicitHeight {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout { // Content column
            id: contentColumn
            x: root.expanded ? root.padding : 0
            y: root.expanded ? root.padding : 0
            width: root.contentWidth
            spacing: 3

            RowLayout { // Summary row
                id: summaryRow
                visible: !root.onlyNotification || !root.expanded
                Layout.fillWidth: true
                implicitHeight: Math.max(summaryText.implicitHeight, collapsedBodyText.implicitHeight, codeButton.visible ? codeButton.implicitHeight : 0)
                StyledText {
                    id: summaryText
                    Layout.fillWidth: summaryTextMetrics.width >= root.contentWidth * root.summaryElideRatio
                    visible: !root.onlyNotification && (!root.hasCode || root.expanded)
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    font.pixelSize: root.fontSize
                    color: Appearance.colors.colOnLayer3
                    elide: Text.ElideRight
                    text: root.notificationObject.summary || ""
                }
                StyledText {
                    id: collapsedBodyText
                    opacity: !root.expanded ? 1 : 0
                    visible: opacity > 0
                    Layout.fillWidth: true
                    Behavior on opacity {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                    font.pixelSize: root.fontSize
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    textFormat: root.hasCode ? Text.PlainText : Text.StyledText
                    text: {
                        if (root.hasCode)
                            return (!root.onlyNotification && root.notificationObject.codeSender)
                                || Translation.tr("Verification code");
                        return NotificationUtils.processNotificationBody(notificationObject.body, notificationObject.appName || notificationObject.summary).replace(/\n/g, "<br/>")
                    }
                }
                NotificationCodeButton {
                    id: codeButton
                    visible: root.hasCode && !root.expanded
                    notification: root.notificationObject
                }
            }

            ColumnLayout { // Expanded content
                id: expandedContentColumn
                Layout.fillWidth: true
                opacity: root.expanded ? 1 : 0
                visible: opacity > 0

                StyledText { // Notification body (expanded)
                    id: notificationBodyText
                    property bool _linkDragged: false
                    Behavior on opacity {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                    Layout.fillWidth: true
                    font.pixelSize: root.fontSize
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    textFormat: Text.RichText
                    text: {
                        if (!root.expanded) return "";
                        return `<style>img{max-width:${expandedContentColumn.width}px;}</style>` + 
                            `${NotificationUtils.processNotificationBody(notificationObject.body, notificationObject.appName || notificationObject.summary).replace(/\n/g, "<br/>")}`
                    }

                    PointHandler {
                        acceptedButtons: Qt.LeftButton
                        onActiveChanged: {
                            if (active)
                                notificationBodyText._linkDragged = false;
                        }
                        onPointChanged: {
                            if (active && Math.hypot(
                                point.position.x - point.pressPosition.x,
                                point.position.y - point.pressPosition.y
                            ) >= Qt.styleHints.startDragDistance) {
                                notificationBodyText._linkDragged = true;
                            }
                        }
                    }

                    onLinkActivated: (link) => {
                        if (notificationBodyText._linkDragged)
                            return;
                        Notifications.notifyActivationIntent(3);
                        Notifications.dismissNotificationSurfaces(false);
                        Qt.openUrlExternally(link);
                    }
                    
                    PointingHandLinkHover {}
                }

                Item {
                    Layout.fillWidth: true
                    implicitWidth: actionsFlickable.implicitWidth
                    implicitHeight: actionsFlickable.implicitHeight
                    // Clip without toggling a geometry-dependent layer.enabled:
                    // in Qt 6.12, flipping layer.enabled while ColumnLayout
                    // resizes this item destroys QQuickItemLayer mid-geometryChange
                    // and segfaults Quickshell.
                    clip: true

                    ScrollEdgeFade {
                        target: actionsFlickable
                        vertical: false
                    }

                    StyledFlickable { // Notification actions
                        id: actionsFlickable
                        anchors.fill: parent
                        implicitHeight: actionRowLayout.implicitHeight
                        contentWidth: actionRowLayout.implicitWidth
                        flickableDirection: Flickable.HorizontalFlick
                        interactive: contentWidth > width + 1

                        Behavior on opacity {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on height {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on implicitHeight {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        RowLayout {
                            id: actionRowLayout
                            Layout.alignment: Qt.AlignBottom
                            property int utilityButtonCount: openAppButton.visible ? 3 : 2
                            readonly property bool compactActions: !root.hasCode && !notificationObject.actions.length
                            NotificationCodeButton {
                                visible: root.hasCode && root.expanded
                                notification: root.notificationObject
                            }

                            NotificationActionButton {
                                id: openAppButton
                                visible: Notifications.canActivateNotification(notificationObject.notificationId, true)
                                Layout.fillWidth: true
                                buttonText: Translation.tr("Open App")
                                urgency: notificationObject.urgency
                                implicitWidth: actionRowLayout.compactActions
                                    ? ((actionsFlickable.width - (actionRowLayout.spacing * (actionRowLayout.utilityButtonCount - 1))) / actionRowLayout.utilityButtonCount)
                                    : (contentItem.implicitWidth + leftPadding + rightPadding)

                                onClicked: {
                                    const deferDismiss = Notifications.defersPopupDismissalOnActivate(
                                        notificationObject.notificationId,
                                        true
                                    );
                                    if (Notifications.activateNotification(notificationObject.notificationId, openAppButton, true)) {
                                        // A live action closes itself after the activation
                                        // token arrives and also honours resident=true.
                                        if (!deferDismiss)
                                            root.destroyWithAnimation();
                                    }
                                }

                                contentItem: MaterialSymbol {
                                    iconSize: Appearance.font.pixelSize.larger
                                    horizontalAlignment: Text.AlignHCenter
                                    color: (notificationObject.urgency == NotificationUrgency.Critical) ?
                                        Appearance.m3colors.m3onSurfaceVariant : Appearance.m3colors.m3onSurface
                                    text: "open_in_new"
                                }
                            }

                            NotificationActionButton {
                                Layout.fillWidth: true
                                buttonText: Translation.tr("Close")
                                urgency: notificationObject.urgency
                                implicitWidth: actionRowLayout.compactActions
                                    ? ((actionsFlickable.width - (actionRowLayout.spacing * (actionRowLayout.utilityButtonCount - 1))) / actionRowLayout.utilityButtonCount)
                                    :
                                    (contentItem.implicitWidth + leftPadding + rightPadding)

                                onClicked: {
                                    root.destroyWithAnimation()
                                }

                                contentItem: MaterialSymbol {
                                    iconSize: Appearance.font.pixelSize.larger
                                    horizontalAlignment: Text.AlignHCenter
                                    color: (notificationObject.urgency == NotificationUrgency.Critical) ? 
                                        Appearance.m3colors.m3onSurfaceVariant : Appearance.m3colors.m3onSurface
                                    text: "close"
                                }
                            }

                            Repeater {
                                id: actionRepeater
                                model: notificationObject.actions
                                NotificationActionButton {
                                    id: notifAction
                                    required property var modelData
                                    Layout.fillWidth: true
                                    buttonText: modelData.text
                                    urgency: notificationObject.urgency
                                    onClicked: {
                                        Notifications.attemptInvokeAction(notificationObject.notificationId, modelData.identifier, notifAction);
                                    }
                                }
                            }

                            NotificationActionButton {
                                visible: !root.hasCode
                                buttonText: Translation.tr("Copy")
                                Layout.fillWidth: true
                                urgency: notificationObject.urgency
                                implicitWidth: actionRowLayout.compactActions
                                    ? ((actionsFlickable.width - (actionRowLayout.spacing * (actionRowLayout.utilityButtonCount - 1))) / actionRowLayout.utilityButtonCount)
                                    :
                                    (contentItem.implicitWidth + leftPadding + rightPadding)

                                onClicked: {
                                    Quickshell.clipboardText = notificationObject.body
                                    copyIcon.text = "inventory"
                                    copyIconTimer.restart()
                                }

                                Timer {
                                    id: copyIconTimer
                                    interval: 1500
                                    repeat: false
                                    onTriggered: {
                                        copyIcon.text = "content_copy"
                                    }
                                }

                                contentItem: MaterialSymbol {
                                    id: copyIcon
                                    iconSize: Appearance.font.pixelSize.larger
                                    horizontalAlignment: Text.AlignHCenter
                                    color: (notificationObject.urgency == NotificationUrgency.Critical) ? 
                                        Appearance.m3colors.m3onSurfaceVariant : Appearance.m3colors.m3onSurface
                                    text: "content_copy"
                                }
                            }
                            
                        }
                    }
                }
            }
        }

    }
}
