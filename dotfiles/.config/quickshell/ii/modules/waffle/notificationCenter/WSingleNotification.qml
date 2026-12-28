pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.waffle.looks

MouseArea {
    id: root

    required property var notification
    property bool expanded: !notification.verificationCode && notification.actions.length > 0
    readonly property bool compactCode: !!notification?.verificationCode && !root.expanded
    property string groupExpandControlMessage: ""
    readonly property real timeoutBarReservedSpace: root.isPopup && ((notification?.timeoutDurationMs ?? 0) > 0) ? 8 : 0

    readonly property bool isPopup: notification?.popup ?? false

    signal groupExpandToggle
    hoverEnabled: true
    cursorShape: Notifications.canActivateNotification(root.notification?.notificationId)
        ? Qt.PointingHandCursor
        : Qt.ArrowCursor

    onContainsMouseChanged: {
        if (!root.isPopup)
            return;

        if (root.containsMouse)
            Notifications.cancelTimeout(root.notification.notificationId);
        else
            Notifications.resumeTimeout(root.notification.notificationId);
    }

    function handleLeftClick() {
        const notificationId = root.notification?.notificationId;
        const wasPopup = root.notification?.popup ?? false;
        const deferDismiss = Notifications.defersPopupDismissalOnActivate(notificationId, false);
        if (!Notifications.activateNotification(notificationId, root)) return;
        if (wasPopup && !deferDismiss)
            Notifications.timeoutNotification(notificationId);
    }

    function dismiss() {
        Qt.callLater(() => {
            Notifications.discardNotification(root.notification?.notificationId);
        });
        removeAnimation.start();
    }

    WNotificationDismissAnim {
        id: removeAnimation
        target: root
    }

    implicitHeight: contentItem.implicitHeight
    implicitWidth: contentItem.implicitWidth

    property real _pressX: 0
    property real _pressY: 0
    property bool _wasDragged: false

    onPressed: mouse => {
        if (mouse.button === Qt.LeftButton) {
            root._pressX = mouse.x;
            root._pressY = mouse.y;
            root._wasDragged = false;
        }
    }

    onPositionChanged: mouse => {
        if (root.pressed && (mouse.buttons & Qt.LeftButton)
            && Math.hypot(mouse.x - root._pressX, mouse.y - root._pressY) >= Qt.styleHints.startDragDistance) {
            root._wasDragged = true;
        }
    }

    onCanceled: () => {
        root._wasDragged = true;
    }

    onClicked: mouse => {
        if (mouse.button === Qt.LeftButton && !root._wasDragged)
            root.handleLeftClick();
    }

    Behavior on implicitHeight {
        animation: Looks.transition.enter.createObject(this)
    }

    property real dragDismissThreshold: 100
    drag {
        axis: Drag.XAxis
        target: contentItem
        minimumX: 0
        onActiveChanged: {
            if (drag.active) {
                root._wasDragged = true;
                return;
            }
            if (contentItem.x > root.dragDismissThreshold) {
                root.dismiss();
            } else {
                contentItem.x = 0;
            }
        }
    }

    Rectangle {
        id: contentItem
        width: parent.width
        color: root.isPopup ? Looks.colors.bg0 : Looks.colors.bgPanelBody
        radius: root.isPopup ? Looks.radius.large : Looks.radius.medium
        property real padding: 12
        implicitHeight: notificationContent.implicitHeight + padding * 2 + root.timeoutBarReservedSpace
        implicitWidth: notificationContent.implicitWidth + padding * 2
        border.width: 1
        border.color: root.isPopup ? Looks.colors.bg2Border : Looks.colors.bgPanelSeparator

        Behavior on x {
            animation: Looks.transition.enter.createObject(this)
        }

        ColumnLayout {
            id: notificationContent
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: contentItem.padding
            anchors.leftMargin: contentItem.padding
            anchors.rightMargin: contentItem.padding
            anchors.bottomMargin: contentItem.padding + root.timeoutBarReservedSpace
            spacing: 19

            // Header
            SingleNotificationHeader {
                Layout.fillWidth: true
            }

            // Content
            Item {
                id: actualContent
                Layout.fillWidth: true
                Layout.fillHeight: true
                property real spacing: 16
                implicitHeight: Math.max(contentColumn.implicitHeight, imageLoader.height)
                implicitWidth: contentColumn.implicitWidth

                Loader {
                    id: imageLoader
                    anchors {
                        top: parent.top
                        left: parent.left
                    }
                    active: !root.compactCode && root.notification.image != ""
                    sourceComponent: StyledImage {
                        readonly property int size: 48
                        width: size
                        height: size
                        sourceSize.width: size
                        sourceSize.height: size
                        source: root.notification.image
                        fillMode: Image.PreserveAspectFit
                    }
                }

                ColumnLayout {
                    id: contentColumn
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                    }
                    spacing: 3

                    SummaryText {
                        id: summaryText
                        Layout.leftMargin: imageLoader.active ? imageLoader.width + actualContent.spacing : 0
                    }
                    BodyText {
                        Layout.leftMargin: imageLoader.active ? imageLoader.width + actualContent.spacing : 0
                        // onLineLaidOut: (line) => {
                        //     if (!imageLoader.active) return;
                        //     const dodgeDistance = imageLoader.width + actualContent.spacing;
                        //     // print(line.y, dodgeDistance)
                        //     if (summaryText.height + line.y > dodgeDistance) {
                        //         line.x -= dodgeDistance;
                        //         line.width += dodgeDistance;
                        //     }
                        // }
                    }
                }
            }

            NotificationCodeButton {
                notification: root.notification
            }

            // Actions
            ActionsRow {
                Layout.fillWidth: true
            }

            // "+1 notifications" button
            GroupExpandButton {
                Layout.bottomMargin: 2
            }
        }

        NotificationTimeoutBar {
            notification: root.notification
            fillColor: Looks.colors.accent
            trackColor: Qt.rgba(Looks.colors.accent.r, Looks.colors.accent.g, Looks.colors.accent.b, 0.18)
            outerRadius: parent.radius + 2
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: 5
                rightMargin: 5
                bottomMargin: 0
            }
        }
    }

    component SingleNotificationHeader: RowLayout {
        ExpandButton {
            Layout.topMargin: -2
        }

        Item {
            Layout.fillWidth: true
        }

        NotificationHeaderButton {
            Layout.rightMargin: 4
            opacity: (root.containsMouse || root.isPopup) ? 1 : 0
            icon.name: "dismiss"
            implicitSize: 14
            onClicked: root.dismiss()
        }
    }

    component ActionsRow: RowLayout {
        visible: root.expanded && root.notification.actions.length > 0
        uniformCellSizes: true
        Repeater {
            id: actionRepeater
            model: root.notification.actions
            delegate: WBorderedButton {
                id: actionButton
                Layout.fillHeight: true
                required property var modelData
                Layout.fillWidth: true
                verticalPadding: 16
                horizontalPadding: 12
                text: modelData.text
                onClicked: Notifications.attemptInvokeAction(root.notification.notificationId, modelData.identifier, actionButton)
                implicitHeight: actionButtonText.implicitHeight + verticalPadding * 2
                contentItem: WText {
                    id: actionButtonText
                    text: actionButton.text
                    font.pixelSize: Looks.font.pixelSize.large
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    component SummaryText: WText {
        Layout.fillWidth: true
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: root.compactCode ? root.notification.appName : root.notification?.summary
        font.pixelSize: Looks.font.pixelSize.large
    }

    component BodyText: WText {
        id: bodyTextItem
        property bool _linkDragged: false
        Layout.fillWidth: true
        Layout.fillHeight: true
        elide: Text.ElideRight
        verticalAlignment: Text.AlignTop
        wrapMode: Text.Wrap
        maximumLineCount: root.expanded ? 100 : 1
        text: {
            if (root.compactCode) return Translation.tr("Verification code");
            if (root.expanded)
                return `<style>img{max-width:${summaryText.width}px; align: right}</style>` + `${NotificationUtils.processNotificationBody(root.notification.body, root.notification.appName || root.notification.summary).replace(/\n/g, "<br/>")}`;
            return NotificationUtils.processNotificationBody(root.notification.body, root.notification.appName || root.notification.summary).replace(/\n/g, "<br/>");
        }
        color: Looks.colors.subfg
        textFormat: root.expanded ? Text.RichText : Text.StyledText
        PointHandler {
            acceptedButtons: Qt.LeftButton
            onActiveChanged: {
                if (active)
                    bodyTextItem._linkDragged = false;
            }
            onPointChanged: {
                if (active && Math.hypot(
                    point.position.x - point.pressPosition.x,
                    point.position.y - point.pressPosition.y
                ) >= Qt.styleHints.startDragDistance) {
                    bodyTextItem._linkDragged = true;
                }
            }
        }
        onLinkActivated: link => {
            if (bodyTextItem._linkDragged)
                return;
            Notifications.notifyActivationIntent(3);
            Notifications.dismissNotificationSurfaces(false);
            Qt.openUrlExternally(link);
        }
    }

    component ExpandButton: NotificationHeaderButton {
        id: expandButton
        implicitWidth: expandButtonContent.implicitWidth
        onClicked: root.expanded = !root.expanded

        contentItem: Item {
            id: expandButtonContent
            implicitWidth: expandButtonRow.implicitWidth
            implicitHeight: expandButtonRow.implicitHeight
            RowLayout {
                id: expandButtonRow
                anchors.centerIn: parent
                spacing: 8
                WText {
                    color: expandButton.colForeground
                    text: NotificationUtils.getFriendlyNotifTimeString(root.notification?.time)
                }
                FluentIcon {
                    Layout.rightMargin: 12
                    icon: "chevron-down"
                    implicitSize: 18
                    rotation: root.expanded ? -180 : 0
                    color: expandButton.colForeground
                    Behavior on rotation {
                        animation: Looks.transition.rotate.createObject(this)
                    }
                }
            }
        }
    }

    component GroupExpandButton: AcrylicButton {
        id: groupExpandButton
        visible: root.groupExpandControlMessage !== ""
        horizontalPadding: 10
        implicitHeight: 24
        implicitWidth: expandButtonText.implicitWidth + horizontalPadding * 2
        onClicked: root.groupExpandToggle()
        contentItem: Item {
            WText {
                id: expandButtonText
                anchors.centerIn: parent
                text: root.groupExpandControlMessage
            }
        }
    }
}
