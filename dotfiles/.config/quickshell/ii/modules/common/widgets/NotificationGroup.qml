import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications

/**
 * A group of notifications from the same app.
 * Similar to Android's notifications
 */
MouseArea { // Notification group area
    id: root
    activeFocusOnTab: !popup
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    property var notificationGroup
    property var notifications: notificationGroup?.notifications ?? []
    property int notificationCount: notifications.length
    property bool multipleNotifications: notificationCount > 1
    readonly property var latest: root.notifications[root.notificationCount - 1] ?? null
    readonly property bool compactCode: !expanded && !!latest?.verificationCode
    readonly property bool progressVisible: (latest?.transferProgress ?? -1) >= 0
    property bool expanded: false
    property bool popup: false
    property real padding: 10
    readonly property var countdownNotification: notifications.reduce((candidate, notif) => {
        if (!(notif?.popup ?? false) || ((notif?.timeoutDurationMs ?? 0) <= 0))
            return candidate;

        if (candidate == null)
            return notif;

        const remFor = (n) => (n?.timeoutRemainingMs !== undefined && typeof Notifications !== "undefined" && Notifications.currentRemainingTimeoutMs)
            ? Notifications.currentRemainingTimeoutMs(n)
            : (Number(n?.timeoutProgress ?? 0) * Number(n?.timeoutDurationMs ?? 0));
        return remFor(notif) < remFor(candidate) ? notif : candidate;
    }, null)
    readonly property real timeoutBarReservedSpace: progressVisible || countdownNotification != null ? 8 : 0
    implicitHeight: background.implicitHeight

    property real dragConfirmThreshold: 70 // Drag further to discard notification
    property real dismissOvershoot: 20 // Account for gaps and bouncy animations
    property var qmlParent: root?.parent?.parent // There's something between this and the parent ListView
    property var parentDragIndex: qmlParent?.dragIndex
    property var parentDragDistance: qmlParent?.dragDistance
    property var dragIndexDiff: Math.abs(parentDragIndex - index)
    property real xOffset: dragIndexDiff == 0 ? parentDragDistance : 
        Math.abs(parentDragDistance) > dragConfirmThreshold ? 0 :
        dragIndexDiff == 1 ? (parentDragDistance * 0.3) :
        dragIndexDiff == 2 ? (parentDragDistance * 0.1) : 0

    function destroyWithAnimation(left = false) {
        root.qmlParent.resetDrag()
        background.anchors.leftMargin = background.anchors.leftMargin; // Break binding
        destroyAnimation.left = left;
        destroyAnimation.running = true;
    }

    function notificationForClickPosition(clickX, clickY) {
        if (root.notificationCount === 0)
            return null;
        if (clickX !== undefined && clickY !== undefined && root.multipleNotifications && notificationsColumn.count > 1) {
            const pt = root.mapToItem(notificationsColumn, clickX, clickY);
            if (pt.x >= 0 && pt.x <= notificationsColumn.width && pt.y >= 0 && pt.y <= notificationsColumn.height) {
                const hit = notificationsColumn.itemAt(
                    notificationsColumn.contentX + Math.min(Math.max(4, pt.x), Math.max(4, notificationsColumn.width - 4)),
                    notificationsColumn.contentY + pt.y
                );
                if (hit?.notificationObject?.notificationId)
                    return hit.notificationObject;
            }
        }
        return root.notifications[root.notificationCount - 1] ?? null;
    }

    function handleLeftClick(clickX, clickY) {
        if (root.notificationCount === 0) return;

        const targetNotif = root.notificationForClickPosition(clickX, clickY);
        if (!targetNotif) return;
        const popupNotificationIds = root.popup
            ? root.notifications.map((notif) => notif.notificationId)
            : [];
        const deferDismiss = Notifications.defersPopupDismissalOnActivate(targetNotif.notificationId, false);
        if (!Notifications.activateNotification(targetNotif.notificationId, root, false, popupNotificationIds)) return;

        if (popupNotificationIds.length > 0 && !deferDismiss) {
            popupNotificationIds.forEach((notificationId) => {
                Notifications.timeoutNotification(notificationId);
            });
        }
    }

    property real _pressX: 0
    property real _pressY: 0
    property bool _wasDragged: false

    onPressed: (mouse) => {
        if (mouse.button === Qt.LeftButton) {
            root._pressX = mouse.x;
            root._pressY = mouse.y;
            root._wasDragged = false;
        }
    }

    onPositionChanged: (mouse) => {
        if (root.pressed && (mouse.buttons & Qt.LeftButton)
            && Math.hypot(mouse.x - root._pressX, mouse.y - root._pressY) >= Qt.styleHints.startDragDistance) {
            root._wasDragged = true;
        }
    }

    onCanceled: () => {
        root._wasDragged = true;
    }

    onClicked: (mouse) => {
        if (mouse.button === Qt.LeftButton) {
            if (root._wasDragged || (dragManager.interactive && dragManager.wasDragged))
                return;
            root.handleLeftClick(mouse.x, mouse.y);
        }
        else if (mouse.button === Qt.RightButton)
            root.toggleExpanded();
        else if (mouse.button === Qt.MiddleButton)
            root.destroyWithAnimation();
    }

    // A new message can arrive under a pointer already in this group.
    onNotificationsChanged: {
        if (popup && containsMouse)
            notifications.forEach(notif => Notifications.cancelTimeout(notif.notificationId));
    }
    hoverEnabled: true
    onContainsMouseChanged: {
        if (!root.popup) return;
        if (root.containsMouse) root.notifications.forEach(notif => {
            Notifications.cancelTimeout(notif.notificationId);
        });
        else root.notifications.forEach(notif => {
            Notifications.resumeTimeout(notif.notificationId);
        });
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
            root.notifications.forEach((notif) => {
                Qt.callLater(() => {
                    Notifications.discardNotification(notif.notificationId);
                });
            });
        }
    }

    function toggleExpanded() {
        if (expanded) implicitHeightAnim.enabled = true;
        else implicitHeightAnim.enabled = false;
        root.expanded = !root.expanded;
    }

    Keys.onPressed: event => {
        if (root.popup) return;
        if (event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.handleLeftClick();
                event.accepted = true;
            } else if (event.key === Qt.Key_Space || event.key === Qt.Key_E) {
                root.toggleExpanded();
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                if (!root.expanded) root.toggleExpanded();
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                if (root.expanded) root.toggleExpanded();
                event.accepted = true;
            } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace || event.key === Qt.Key_X) {
                const list = root.qmlParent;
                const nextIdx = Math.max(0, (root.index ?? 0) - 1);
                root.destroyWithAnimation();
                if (list?.focusNotificationAt) Qt.callLater(() => list.focusNotificationAt(nextIdx));
                event.accepted = true;
            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                if (root.qmlParent?.stepNotificationFocus?.(root.index ?? 0, 1))
                    event.accepted = true;
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                if (root.qmlParent?.stepNotificationFocus?.(root.index ?? 0, -1))
                    event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                if (root.qmlParent?.focusNotificationAt?.(0))
                    event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                if (root.qmlParent?.focusNotificationAt?.((root.qmlParent?.count ?? 1) - 1))
                    event.accepted = true;
            }
        }
    }

    DragManager { // Drag manager
        id: dragManager
        anchors.fill: parent
        interactive: !expanded
        automaticallyReset: false
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: dragging
            ? Qt.ClosedHandCursor
            : ((root.latest && Notifications.canActivateNotification(root.latest.notificationId))
                ? Qt.PointingHandCursor
                : Qt.ArrowCursor)

        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) 
                root.toggleExpanded();
        }

        onClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton) {
                if (dragManager.wasDragged)
                    return;
                root.handleLeftClick(mouse.x, mouse.y);
            }
            if (mouse.button === Qt.MiddleButton) 
                root.destroyWithAnimation();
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

    StyledRectangularShadow {
        target: background
        visible: popup
    }
    Rectangle { // Background of the notification
        id: background
        objectName: "notificationGroupBackground"
        anchors.left: parent.left
        width: parent.width
        color: popup
            ? Appearance.m3colors.m3surfaceContainer
            : (root.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2)
        border.width: root.activeFocus ? 2 : 1
        border.color: root.activeFocus
            ? Appearance.colors.colPrimary
            : (popup
                ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainer, Appearance.colors.colOutlineVariant, 0.72)
                : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.6))
        radius: Appearance.rounding.normal
        anchors.leftMargin: root.xOffset

        Behavior on color {
            enabled: !Appearance.reduceMotion
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        Behavior on anchors.leftMargin {
            enabled: !dragManager.dragging
            NumberAnimation {
                duration: Appearance.animation.elementMove.duration
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
        }
        clip: true
        implicitHeight: root.expanded ? 
            row.implicitHeight + padding * 2 + root.timeoutBarReservedSpace :
            Math.min(100, row.implicitHeight + padding * 2) + root.timeoutBarReservedSpace

        Behavior on implicitHeight {
            id: implicitHeightAnim
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        RowLayout { // Left column for icon, right column for content
            id: row
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: root.padding
            spacing: 10

            NotificationAppIcon { // Icons
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: false
                image: root.multipleNotifications || root.compactCode ? "" : root.latest?.image ?? ""
                appIcon: root.compactCode ? "material:password" : root.notificationGroup?.appIcon ?? ""
                summary: root.latest?.summary ?? ""
                urgency: root.notifications.some(n => n.urgency === NotificationUrgency.Critical.toString()) ? 
                    NotificationUrgency.Critical : NotificationUrgency.Normal
            }

            ColumnLayout { // Content
                Layout.fillWidth: true
                spacing: expanded ? (root.multipleNotifications ? 
                    (notificationGroup?.notifications[root.notificationCount - 1].image != "") ? 35 : 
                    5 : 0) : 0
                // spacing: 00
                Behavior on spacing {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                Item { // App name (or summary when there's only 1 notif) and time
                    id: topRow
                    // spacing: 0
                    Layout.fillWidth: true
                    property real fontSize: Appearance.font.pixelSize.smaller
                    property bool showAppName: root.multipleNotifications || root.compactCode || !root.latest?.summary
                    implicitHeight: Math.max(topTextRow.implicitHeight, expandButton.implicitHeight)

                    RowLayout {
                        id: topTextRow
                        anchors.left: parent.left
                        anchors.right: expandButton.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        StyledText {
                            id: appName
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            maximumLineCount: 1
                            font.weight: Font.Medium
                            text: (root.compactCode && !root.multipleNotifications && root.latest?.codeSender)
                                || (topRow.showAppName ? notificationGroup?.appName : root.latest?.summary) || ""
                            font.pixelSize: topRow.showAppName ?
                                topRow.fontSize :
                                Appearance.font.pixelSize.small
                            color: topRow.showAppName ?
                                Appearance.colors.colSubtext :
                                Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            id: timeText
                            // Layout.fillWidth: true
                            Layout.rightMargin: 10
                            horizontalAlignment: Text.AlignLeft
                            visible: !root.compactCode
                            text: root.progressVisible ? root.latest.transferProgress + "%"
                                : NotificationUtils.getFriendlyNotifTimeString(notificationGroup?.time)
                            font.pixelSize: topRow.fontSize
                            color: Appearance.colors.colSubtext
                        }
                    }
                    RippleButton {
                        id: hideButton
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.popup
                        width: visible ? 28 : 0
                        height: 28
                        buttonRadius: 14
                        buttonText: Translation.tr("Hide banner")
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: {
                            for (const notif of root.notifications.slice())
                                Notifications.timeoutNotification(notif.notificationId);
                        }
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 17
                            color: Appearance.colors.colSubtext
                            text: "close"
                        }
                    }
                    NotificationGroupExpandButton {
                        id: expandButton
                        anchors.right: hideButton.left
                        anchors.rightMargin: hideButton.visible ? 4 : 0
                        anchors.verticalCenter: parent.verticalCenter
                        count: root.notificationCount
                        expanded: root.expanded
                        fontSize: topRow.fontSize
                        onClicked: { root.toggleExpanded() }
                        altAction: () => { root.toggleExpanded() }

                        StyledToolTip {
                            text: Translation.tr("Tip: right-click or press Space\nto expand a group")
                        }
                    }
                }

                StyledListView { // Notification body (expanded)
                    id: notificationsColumn
                    implicitHeight: contentHeight
                    Layout.fillWidth: true
                    spacing: expanded ? 5 : 3
                    // clip: true
                    interactive: false
                    Behavior on spacing {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                    model: ScriptModel {
                        values: root.expanded ? root.notifications.filter(Boolean).slice().reverse() :
                            root.notifications.filter(Boolean).slice().reverse().slice(0, 2)
                    }
                    delegate: NotificationItem {
                        required property int index
                        required property var modelData
                        notificationObject: modelData
                        expanded: root.expanded
                        onlyNotification: (root.notificationCount === 1)
                        opacity: (!root.expanded && index == 1 && root.notificationCount > 2) ? 0.5 : 1
                        visible: root.expanded || (index < 2)
                        anchors.left: parent?.left
                        anchors.right: parent?.right
                    }
                }

            }
        }

        NotificationTimeoutBar {
            notification: root.countdownNotification
            transferProgress: root.latest?.transferProgress ?? -1
            fillColor: Appearance.colors.colPrimary
            outerRadius: parent.radius + 2
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: 5
                rightMargin: 5
            }
        }
    }
}
