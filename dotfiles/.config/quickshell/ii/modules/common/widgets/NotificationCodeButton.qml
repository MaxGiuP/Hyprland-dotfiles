pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: root
    required property var notification
    property int feedback: 0
    readonly property string currentCode: notification?.verificationCode ?? ""
    onCurrentCodeChanged: feedback = 0
    objectName: "notificationCopyCode"
    visible: !!notification?.verificationCode
    implicitWidth: label.implicitWidth + 20
    implicitHeight: 28
    buttonRadius: height / 2
    colBackground: Appearance.colors.colPrimaryContainer
    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
    colRipple: Appearance.colors.colPrimaryContainerActive
    buttonText: feedback > 0 ? Translation.tr("Copied")
        : feedback < 0 ? Translation.tr("Try again") : Translation.tr("Copy code")
    onClicked: Notifications.copyCode(notification.notificationId)
    onNotificationChanged: feedback = 0

    Connections {
        target: Notifications
        enabled: root.visible
        function onCodeCopyResult(id, ok) {
            if (id !== root.notification?.notificationId) return;
            root.feedback = ok ? 1 : -1;
            reset.restart();
        }
    }
    Timer {
        id: reset
        interval: 1800
        onTriggered: root.feedback = 0
    }

    contentItem: RowLayout {
        id: label
        spacing: 5
        MaterialSymbol {
            Layout.leftMargin: 4
            text: root.feedback > 0 ? "check" : root.feedback < 0 ? "refresh" : "content_copy"
            iconSize: 15
            color: Appearance.colors.colOnPrimaryContainer
        }
        StyledText {
            text: root.buttonText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
            color: Appearance.colors.colOnPrimaryContainer
        }
    }
}
