import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.sidebarRight.notifications
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65)
    clip: true

    function focusNotifications() {
        return notificationList.focusNotifications();
    }

    NotificationList {
        id: notificationList
        anchors.fill: parent
        anchors.margins: 5
    }
}
