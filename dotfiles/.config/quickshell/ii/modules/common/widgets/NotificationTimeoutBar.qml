import QtQuick
import Qt5Compat.GraphicalEffects

Item {
    id: root

    required property var notification
    property int transferProgress: -1
    property color fillColor: "#ffffff"
    property color trackColor: Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.16)
    property real outerRadius: 0

    readonly property bool _notifPopup: root.notification?.popup ?? false
    readonly property bool _notifPaused: root.notification?.timeoutPaused ?? false
    readonly property int _notifDurationMs: Number(root.notification?.timeoutDurationMs ?? 0)
    readonly property real _notifRemainingMs: Number(root.notification?.timeoutRemainingMs ?? 0)
    readonly property double _notifStartedAt: Number(root.notification?.timeoutStartedAt ?? 0)
    readonly property real _notifStaticProgress: Number(root.notification?.timeoutProgress ?? 0)

    property real displayProgress: 0
    readonly property real progress: root.displayProgress

    function syncProgress() {
        if (root.transferProgress >= 0) {
            countdownAnim.stop();
            root.displayProgress = Math.max(0, Math.min(1, root.transferProgress / 100));
            return;
        }
        if (!root.visible || !root._notifPopup || root._notifDurationMs <= 0) {
            countdownAnim.stop();
            root.displayProgress = 0;
            return;
        }

        const hasLiveTiming = root.notification?.timeoutRemainingMs !== undefined;
        let rem = 0;
        if (hasLiveTiming) {
            const elapsed = (!root._notifPaused && root._notifStartedAt > 0)
                ? Math.max(0, Date.now() - root._notifStartedAt)
                : 0;
            rem = Math.max(0, Math.min(root._notifDurationMs, root._notifRemainingMs - elapsed));
        } else {
            rem = Math.max(0, Math.min(1, root._notifStaticProgress)) * root._notifDurationMs;
        }

        const startProgress = Math.max(0, Math.min(1, rem / root._notifDurationMs));
        countdownAnim.stop();
        root.displayProgress = startProgress;

        if (!root._notifPaused && rem > 0) {
            countdownAnim.from = startProgress;
            countdownAnim.to = 0;
            countdownAnim.duration = Math.max(1, Math.round(rem));
            countdownAnim.start();
        }
    }

    onNotificationChanged: syncProgress()
    onTransferProgressChanged: syncProgress()
    onVisibleChanged: syncProgress()
    on_NotifPopupChanged: syncProgress()
    on_NotifPausedChanged: syncProgress()
    on_NotifDurationMsChanged: syncProgress()
    on_NotifRemainingMsChanged: syncProgress()
    on_NotifStartedAtChanged: syncProgress()
    on_NotifStaticProgressChanged: {
        if (root.notification?.timeoutRemainingMs === undefined)
            syncProgress();
    }
    Component.onCompleted: syncProgress()

    visible: transferProgress >= 0 || (_notifPopup && _notifDurationMs > 0)
    implicitHeight: 3
    layer.enabled: root.visible && root.outerRadius > 0
    layer.effect: OpacityMask {
        maskSource: Item {
            width: root.width
            height: root.height
            clip: true

            Rectangle {
                width: parent.width
                height: parent.height + root.outerRadius
                y: -root.outerRadius
                radius: root.outerRadius
                color: "#ffffff"
            }
        }
    }

    NumberAnimation {
        id: countdownAnim
        target: root
        property: "displayProgress"
        easing.type: Easing.Linear
    }

    Behavior on displayProgress {
        enabled: root.transferProgress >= 0
        NumberAnimation {
            duration: 140
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.trackColor
    }

    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * root.progress
        radius: height / 2
        color: root.fillColor
        opacity: root._notifPaused ? 0.7 : 1
    }
}
