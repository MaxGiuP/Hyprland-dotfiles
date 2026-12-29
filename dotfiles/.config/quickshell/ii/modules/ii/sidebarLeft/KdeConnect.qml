import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    property var scopeRoot: null
    property var devices: KdeConnectService.devices
    property var phoneNotifications: KdeConnectService.phoneNotifications
    property string lastError: KdeConnectService.lastError
    readonly property var primaryDevice: (root.devices ?? []).length > 0 ? root.devices[0] : null
    readonly property var quickShare: root.primaryDevice?.quickShare ?? null
    readonly property var activeTransfer: root.quickShare?.activeTransfer ?? null
    readonly property var nearbyPeers: root.quickShare?.peers ?? []
    readonly property var recentHistory: (root.quickShare?.history ?? []).slice(0, 3)
    readonly property var conversations: (root.primaryDevice?.smsConversations ?? []).slice(0, 3)
    readonly property var media: root.primaryDevice?.media ?? ({})
    readonly property int batteryPct: Number(root.primaryDevice?.battery ?? -1)
    readonly property bool charging: Boolean(root.primaryDevice?.charging)
    readonly property string downloadsPath: root.primaryDevice?.mountPoint
        || `${Quickshell.env("HOME")}/Downloads/Pixel10`
    readonly property bool quickShareActive: Boolean(root.quickShare?.active)
    readonly property string visibilityMode: String(root.quickShare?.visibility ?? "visible")
    readonly property bool autoAcceptEnabled: Boolean(root.quickShare?.autoAccept)
    readonly property bool mediaPlaying: Boolean(root.media?.playing)
    readonly property bool hasTrack: String(root.media?.title ?? "").length > 0
    readonly property string statusText: {
        if (!root.quickShareActive)
            return Translation.tr("Starting…");
        if (root.visibilityMode === "hidden")
            return Translation.tr("Quick Share hidden");
        return Translation.tr("Signed in · Ready");
    }
    readonly property string vitalsLine: {
        const ssid = String(root.primaryDevice?.wifiSsid ?? "");
        const phoneStatus = String(root.primaryDevice?.phoneStatusText ?? "");
        if (ssid.length > 0 && phoneStatus.length > 0)
            return `${ssid} · ${phoneStatus}`;
        if (ssid.length > 0)
            return `Wi-Fi · ${ssid}`;
        if (phoneStatus.length > 0)
            return phoneStatus;
        return root.statusText;
    }

    function batteryIcon(pct, isCharging) {
        if (isCharging) return "battery_charging_full";
        if (pct >= 90) return "battery_full";
        if (pct >= 65) return "battery_5_bar";
        if (pct >= 40) return "battery_3_bar";
        if (pct >= 20) return "battery_2_bar";
        return "battery_1_bar";
    }

    property var activeFocusRequest: GlobalStates.kdeConnectFocusRequest
    property int appliedFocusSerial: -1

    signal focusRequestedItem()

    function refresh() { KdeConnectService.refresh() }

    function focusActiveItem() {
        openAppBtn.forceActiveFocus(Qt.TabFocusReason);
    }

    function openPhoneLink(tab) {
        const cmd = [`${Quickshell.env("HOME")}/.local/bin/phonelink`];
        if (tab && tab.length > 0) {
            cmd.push("--tab");
            cmd.push(tab);
        }
        Quickshell.execDetached(cmd);
    }

    function runCtl(args) {
        Quickshell.execDetached([`${Quickshell.env("HOME")}/.local/bin/phonelinkctl`, ...args]);
    }

    function runMediaAction(action, value) {
        const cmd = [`${Quickshell.env("HOME")}/.local/bin/phonelinkctl`, "media", action];
        if (value !== undefined && value !== null)
            cmd.push(String(Math.round(value)));
        Quickshell.execDetached(cmd);
    }

    function batteryColor(pct) {
        if (pct < 0) return Appearance.colors.colSubtext;
        if (pct < 20) return Appearance.colors.colError;
        if (pct < 40) return Qt.rgba(1, 0.6, 0, 1);
        return Appearance.colors.colPrimary;
    }

    function matchesFocusRequest(textA, textB) {
        const req = root.activeFocusRequest;
        if (!req) return false;
        const needleSummary = String(req.summary ?? "").trim().toLowerCase();
        const needleBody = String(req.body ?? "").trim().toLowerCase();
        const hayA = String(textA ?? "").trim().toLowerCase();
        const hayB = String(textB ?? "").trim().toLowerCase();
        if (needleSummary.length >= 2 && hayA.length > 0 && (hayA === needleSummary || hayA.includes(needleSummary) || needleSummary.includes(hayA)))
            return true;
        if (needleBody.length >= 6 && hayB.length > 0 && hayB.includes(needleBody.slice(0, 32)))
            return true;
        return false;
    }

    function scrollToSection(item) {
        if (!item || !contentFlickable.contentItem) return;
        Qt.callLater(() => {
            if (!item || !contentFlickable.contentItem) return;
            const pos = item.mapToItem(contentFlickable.contentItem, 0, 0);
            const maxScroll = Math.max(0, contentFlickable.contentHeight - contentFlickable.height);
            contentFlickable.contentY = Math.max(0, Math.min(maxScroll, pos.y - 12));
        });
    }

    Connections {
        target: GlobalStates
        function onKdeConnectNavigationSerialChanged() {
            root.activeFocusRequest = GlobalStates.kdeConnectFocusRequest;
            focusScrollTimer.restart();
        }
    }

    Timer {
        id: focusScrollTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.activeFocusRequest || GlobalStates.kdeConnectNavigationSerial === root.appliedFocusSerial)
                return;
            root.appliedFocusSerial = GlobalStates.kdeConnectNavigationSerial;
            root.focusRequestedItem();
        }
    }

    Component.onCompleted: {
        root.refresh();
        if (GlobalStates.kdeConnectFocusRequest && GlobalStates.kdeConnectNavigationSerial > 0) {
            root.activeFocusRequest = GlobalStates.kdeConnectFocusRequest;
            focusScrollTimer.restart();
        }
    }

    component PillLabel: StyledText {
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    readonly property bool wideLayout: root.width >= 540
    property string clockTime: Qt.formatTime(new Date(), "hh:mm")
    property string clockDate: Qt.formatDate(new Date(), "ddd, d MMM")

    Timer {
        interval: 15000
        running: root.wideLayout && root.visible
        repeat: true
        onTriggered: {
            const now = new Date();
            root.clockTime = Qt.formatTime(now, "hh:mm");
            root.clockDate = Qt.formatDate(now, "ddd, d MMM");
        }
    }

    GridLayout {
        anchors.fill: parent
        anchors.margins: 10
        columns: root.wideLayout ? 2 : 1
        columnSpacing: 12
        rowSpacing: 10

        // ── Hero Card: Pixel 10 vitals (+ visual phone frame when wide) ──
        Rectangle {
            Layout.fillWidth: !root.wideLayout
            Layout.preferredWidth: root.wideLayout ? Math.min(240, Math.round(root.width * 0.37)) : -1
            Layout.fillHeight: root.wideLayout
            Layout.alignment: Qt.AlignTop
            implicitHeight: heroCol.implicitHeight + 24
            radius: Appearance.rounding.normal
            color: Appearance.colors.colPrimaryContainer
            clip: true

            ColumnLayout {
                id: heroCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 9

                // Sleek phone preview shown when sidebar is wide/extended
                Rectangle {
                    visible: root.wideLayout
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.maximumWidth: 164
                    Layout.fillHeight: true
                    Layout.minimumHeight: 210
                    Layout.maximumHeight: 300
                    radius: 26
                    color: "#17181c"
                    border.width: 2
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.35)

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 7
                        radius: 20
                        color: "#090a0d"

                        RowLayout {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 9
                            spacing: 4

                            StyledText {
                                Layout.fillWidth: true
                                text: String(root.primaryDevice?.wifiSsid ?? "").length > 0
                                    ? String(root.primaryDevice.wifiSsid)
                                    : "Wi-Fi"
                                font.pixelSize: 9
                                color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.72)
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                implicitWidth: 8
                                implicitHeight: 8
                                radius: 4
                                color: "#000000"
                                border.width: 1
                                border.color: Qt.alpha("#ffffff", 0.16)
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: root.batteryPct >= 0
                                    ? (root.charging ? `⚡${root.batteryPct}%` : `${root.batteryPct}%`)
                                    : "—"
                                font.pixelSize: 9
                                color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.72)
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.clockTime
                                font.pixelSize: 34
                                font.weight: Font.Light
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.clockDate
                                font.pixelSize: 10
                                color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.7)
                            }
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 12
                            width: Math.min(parent.width - 18, phonePillTxt.implicitWidth + 18)
                            height: 22
                            radius: 11
                            color: Qt.alpha(Appearance.colors.colLayer2, 0.85)
                            border.width: 1
                            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.25)

                            StyledText {
                                id: phonePillTxt
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.parent.width - 34)
                                horizontalAlignment: Text.AlignHCenter
                                text: (root.mediaPlaying && root.hasTrack)
                                    ? `♫ ${root.media.title}`
                                    : root.statusText
                                font.pixelSize: 9
                                color: Appearance.colors.colOnPrimaryContainer
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        implicitWidth: 42
                        implicitHeight: 42
                        radius: 21
                        color: Qt.alpha(Appearance.colors.colPrimary, 0.16)

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.charging ? "battery_charging_full" : "smartphone"
                            iconSize: 21
                            color: Appearance.colors.colPrimary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: root.primaryDevice?.name || "Pixel 10"
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimaryContainer
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.vitalsLine
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.8)
                            elide: Text.ElideRight
                        }
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                        colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.24)
                        onClicked: root.runCtl(["ring"])
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "ring_volume"
                            iconSize: 17
                            color: Appearance.colors.colPrimary
                        }
                        StyledToolTip { text: Translation.tr("Ring phone") }
                    }

                    RippleButton {
                        id: openAppBtn
                        implicitHeight: 32
                        implicitWidth: openLbl.implicitWidth + 22
                        buttonRadius: 16
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Qt.tint(Appearance.colors.colPrimary, "#18ffffff")
                        onClicked: root.openPhoneLink("")
                        contentItem: PillLabel {
                            id: openLbl
                            text: Translation.tr("Open")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }
                        StyledToolTip { text: Translation.tr("Open Phone Link") }
                    }
                }

                // Explicit Battery Indicator + Bar
                ColumnLayout {
                    visible: root.batteryPct >= 0
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialSymbol {
                            text: root.batteryIcon(root.batteryPct, root.charging)
                            iconSize: 15
                            color: root.batteryColor(root.batteryPct)
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.charging
                                ? Translation.tr("Battery · Charging")
                                : Translation.tr("Battery")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        StyledText {
                            text: `${root.batteryPct}%`
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.14)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: 3
                            width: parent.width * Math.max(0.02, Math.min(1, root.batteryPct / 100))
                            color: root.batteryColor(root.batteryPct)
                            Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                RippleButton {
                    visible: root.batteryPct < 0 && Boolean(root.primaryDevice?.findNeedsAttention)
                    Layout.fillWidth: true
                    implicitHeight: 28
                    buttonRadius: 14
                    colBackground: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                    colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.24)
                    onClicked: root.openPhoneLink("find")
                    contentItem: PillLabel {
                        text: Translation.tr("Tap to enable battery")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Rectangle {
                visible: root.lastError.length > 0
                Layout.fillWidth: true
                implicitHeight: errorText.implicitHeight + 16
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colError, 0.12)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8
                    MaterialSymbol {
                        text: "error_outline"
                        iconSize: 16
                        color: Appearance.colors.colError
                    }
                    StyledText {
                        id: errorText
                        Layout.fillWidth: true
                        text: root.lastError
                        color: Appearance.colors.colError
                        wrapMode: Text.Wrap
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }

            StyledFlickable {
                id: contentFlickable
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: contentColumn.implicitHeight
                clip: true

            ColumnLayout {
                id: contentColumn
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 10

                // ── Active Quick Share Transfer ──
                Rectangle {
                    visible: root.activeTransfer !== null
                    Layout.fillWidth: true
                    implicitHeight: transferCol.implicitHeight + 20
                    radius: Appearance.rounding.normal
                    color: Qt.alpha(Appearance.colors.colPrimaryContainer, 0.6)
                    border.width: 1
                    border.color: Appearance.colors.colPrimary

                    ColumnLayout {
                        id: transferCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.activeTransfer?.state === "waiting_consent"
                                        ? Translation.tr("Incoming from %1").arg(root.activeTransfer?.peerName || "Device")
                                        : Translation.tr("Sending to %1…").arg(root.activeTransfer?.peerName || "Device")
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnPrimaryContainer
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: {
                                        const tr = root.activeTransfer;
                                        if (!tr) return "";
                                        if (tr.textPayload) return tr.textPayload;
                                        if ((tr.files ?? []).length > 0) return tr.files.join(", ");
                                        return Translation.tr("Preparing transfer…");
                                    }
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.8)
                                    elide: Text.ElideMiddle
                                }
                            }

                            Rectangle {
                                visible: Boolean(root.activeTransfer?.pinCode)
                                implicitWidth: pinLbl.implicitWidth + 14
                                implicitHeight: 24
                                radius: 10
                                color: Appearance.colors.colLayer0
                                border.width: 1
                                border.color: Appearance.colors.colPrimary
                                StyledText {
                                    id: pinLbl
                                    anchors.centerIn: parent
                                    text: `PIN ${root.activeTransfer?.pinCode ?? ""}`
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        RowLayout {
                            visible: root.activeTransfer?.state === "waiting_consent"
                            Layout.fillWidth: true
                            spacing: 6

                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: 32
                                buttonRadius: 16
                                colBackground: Appearance.colors.colPrimary
                                colBackgroundHover: Qt.tint(Appearance.colors.colPrimary, "#18ffffff")
                                onClicked: root.runCtl(["qs-accept", root.activeTransfer?.id ?? ""])
                                contentItem: PillLabel {
                                    text: Translation.tr("Accept")
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnPrimary
                                }
                            }

                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: 32
                                buttonRadius: 16
                                colBackground: Appearance.colors.colErrorContainer
                                colBackgroundHover: Appearance.colors.colErrorContainer
                                onClicked: root.runCtl(["qs-reject", root.activeTransfer?.id ?? ""])
                                contentItem: PillLabel {
                                    text: Translation.tr("Decline")
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnErrorContainer
                                }
                            }
                        }

                        ColumnLayout {
                            visible: root.activeTransfer !== null && root.activeTransfer?.state !== "waiting_consent"
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 6
                                radius: 3
                                color: Appearance.colors.colLayer3

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    radius: 3
                                    color: Appearance.colors.colPrimary
                                    width: {
                                        const tr = root.activeTransfer;
                                        const frac = (tr && tr.totalBytes > 0)
                                            ? Math.max(0.05, Math.min(1, tr.ackBytes / tr.totalBytes))
                                            : 0.35;
                                        return parent.width * frac;
                                    }
                                }
                            }

                            RippleButton {
                                implicitHeight: 28
                                implicitWidth: cancelLbl.implicitWidth + 20
                                buttonRadius: 14
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: root.runCtl(["qs-cancel", root.activeTransfer?.id ?? ""])
                                contentItem: PillLabel {
                                    id: cancelLbl
                                    text: Translation.tr("Cancel")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer3
                                }
                            }
                        }
                    }
                }

                // ── Media Player ──
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: mediaCol.implicitHeight + 20
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2

                    ColumnLayout {
                        id: mediaCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                implicitWidth: 38
                                implicitHeight: 38
                                radius: 12
                                color: Appearance.colors.colTertiaryContainer
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: root.mediaPlaying ? "graphic_eq" : "music_note"
                                    iconSize: 19
                                    color: Appearance.colors.colOnTertiaryContainer
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.hasTrack ? root.media.title : Translation.tr("Media Player")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer2
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: {
                                        const artist = String(root.media?.artist ?? "").trim();
                                        const app = String(root.media?.app ?? "").trim();
                                        if (artist.length > 0 && app.length > 0) return `${artist} · ${app}`;
                                        if (artist.length > 0) return artist;
                                        if (root.hasTrack && app.length > 0) return app;
                                        return Translation.tr("Nothing playing");
                                    }
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RippleButton {
                                implicitWidth: 30; implicitHeight: 30; buttonRadius: 15
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer3
                                onClicked: root.runMediaAction("prev")
                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "skip_previous"; iconSize: 18; color: Appearance.colors.colOnLayer2 }
                            }
                            RippleButton {
                                implicitWidth: 36; implicitHeight: 36; buttonRadius: 18
                                colBackground: Appearance.colors.colPrimary
                                colBackgroundHover: Qt.tint(Appearance.colors.colPrimary, "#18ffffff")
                                onClicked: root.runMediaAction("play-pause")
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: root.mediaPlaying ? "pause" : "play_arrow"
                                    iconSize: 20
                                    color: Appearance.colors.colOnPrimary
                                }
                            }
                            RippleButton {
                                implicitWidth: 30; implicitHeight: 30; buttonRadius: 15
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer3
                                onClicked: root.runMediaAction("next")
                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "skip_next"; iconSize: 18; color: Appearance.colors.colOnLayer2 }
                            }

                            MaterialSymbol { text: "volume_down"; iconSize: 15; color: Appearance.colors.colSubtext }
                            StyledSlider {
                                id: volumeSlider
                                Layout.fillWidth: true
                                from: 0; to: 100
                                value: pressed ? value : (Number(root.media?.volume_pct ?? -1) >= 0 ? Number(root.media.volume_pct) : 70)
                                onMoved: volumeThrottle.restart()
                            }
                            MaterialSymbol { text: "volume_up"; iconSize: 15; color: Appearance.colors.colSubtext }

                            Timer {
                                id: volumeThrottle
                                interval: 140
                                repeat: false
                                onTriggered: root.runMediaAction("volume", volumeSlider.value)
                            }
                        }
                    }
                }

                // ── Google Apps ──
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8
                    uniformCellWidths: true

                    Repeater {
                        model: [
                            { tab: "messages", title: Translation.tr("Messages"), sub: Translation.tr("Texts & RCS"), icon: "chat" },
                            { tab: "photos", title: Translation.tr("Photos"), sub: Translation.tr("Cloud library"), icon: "photo_library" },
                            { tab: "find", title: Translation.tr("Find Phone"), sub: Translation.tr("Ring & locate"), icon: "my_location" },
                            { tab: "contacts", title: Translation.tr("Contacts"), sub: Translation.tr("Google Contacts"), icon: "contacts" }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 58
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: root.openPhoneLink(modelData.tab)

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 10

                                Rectangle {
                                    implicitWidth: 36
                                    implicitHeight: 36
                                    radius: 12
                                    color: Appearance.colors.colSecondaryContainer
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.icon
                                        iconSize: 19
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.title
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer2
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.sub
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Recent Messages ──
                Rectangle {
                    visible: root.conversations.length > 0
                    Layout.fillWidth: true
                    implicitHeight: msgCol.implicitHeight + 22
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2

                    ColumnLayout {
                        id: msgCol
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MaterialSymbol {
                                text: "chat"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Recent Messages")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                            }
                            RippleButton {
                                implicitHeight: 26
                                implicitWidth: msgOpenLbl.implicitWidth + 18
                                buttonRadius: 13
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: root.openPhoneLink("messages")
                                contentItem: PillLabel {
                                    id: msgOpenLbl
                                    text: Translation.tr("Open")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    color: Appearance.colors.colOnLayer3
                                }
                            }
                        }

                        Repeater {
                            model: root.conversations
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 44
                                buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: root.openPhoneLink("messages")
                                contentItem: ColumnLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    anchors.topMargin: 5
                                    anchors.bottomMargin: 5
                                    spacing: 1
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.contact || ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: modelData.read ? Font.Medium : Font.Bold
                                        color: modelData.read ? Appearance.colors.colOnLayer3 : Appearance.colors.colPrimary
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.body || ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Quick Share ──
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: qsCol.implicitHeight + 22
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2

                    ColumnLayout {
                        id: qsCol
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 9

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MaterialSymbol {
                                text: "share"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Quick Share")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                            }
                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: root.runCtl(["qs-scan"])
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "radar"
                                    iconSize: 15
                                    color: Appearance.colors.colPrimary
                                }
                                StyledToolTip { text: Translation.tr("Scan nearby") }
                            }
                            RippleButton {
                                implicitHeight: 28
                                implicitWidth: dlLabel.implicitWidth + 18
                                buttonRadius: 14
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: Qt.openUrlExternally(`file://${root.downloadsPath}`)
                                contentItem: PillLabel {
                                    id: dlLabel
                                    text: Translation.tr("Downloads")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    color: Appearance.colors.colOnLayer3
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { id: "visible", label: Translation.tr("Visible") },
                                    { id: "temporarily", label: Translation.tr("1 min") },
                                    { id: "hidden", label: Translation.tr("Hidden") }
                                ]
                                delegate: RippleButton {
                                    required property var modelData
                                    readonly property bool selected: root.visibilityMode === modelData.id
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    buttonRadius: 14
                                    colBackground: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
                                    colBackgroundHover: selected
                                        ? Qt.tint(Appearance.colors.colPrimary, "#14ffffff")
                                        : Appearance.colors.colLayer3Hover
                                    onClicked: root.runCtl(["qs-visibility", modelData.id])
                                    contentItem: PillLabel {
                                        text: modelData.label
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                        font.weight: selected ? Font.DemiBold : Font.Normal
                                        color: selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer3
                                    }
                                }
                            }

                            RippleButton {
                                implicitHeight: 28
                                implicitWidth: autoLbl.implicitWidth + 18
                                buttonRadius: 14
                                colBackground: root.autoAcceptEnabled
                                    ? Appearance.colors.colTertiaryContainer
                                    : Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                onClicked: root.runCtl(["qs-auto-accept", root.autoAcceptEnabled ? "off" : "on"])
                                contentItem: PillLabel {
                                    id: autoLbl
                                    text: Translation.tr("Auto")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    font.weight: root.autoAcceptEnabled ? Font.DemiBold : Font.Normal
                                    color: root.autoAcceptEnabled
                                        ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colSubtext
                                }
                                StyledToolTip { text: Translation.tr("Auto-accept incoming files") }
                            }
                        }

                        Repeater {
                            model: root.nearbyPeers
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 42
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colLayer3

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    MaterialSymbol {
                                        text: modelData.deviceType === "laptop" || modelData.deviceType === "tablet"
                                            ? "laptop_mac" : "smartphone"
                                        iconSize: 17
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.name || "Device"
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colOnLayer3
                                        elide: Text.ElideRight
                                    }
                                    RippleButton {
                                        implicitHeight: 26
                                        implicitWidth: sendLbl.implicitWidth + 18
                                        buttonRadius: 13
                                        colBackground: Appearance.colors.colPrimary
                                        colBackgroundHover: Qt.tint(Appearance.colors.colPrimary, "#18ffffff")
                                        onClicked: root.openPhoneLink("quickshare")
                                        contentItem: PillLabel {
                                            id: sendLbl
                                            text: Translation.tr("Send")
                                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnPrimary
                                        }
                                    }
                                }
                            }
                        }

                        StyledText {
                            visible: root.nearbyPeers.length === 0
                            Layout.fillWidth: true
                            text: Translation.tr("Nearby devices appear here automatically")
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            color: Appearance.colors.colSubtext
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Repeater {
                            model: root.recentHistory
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 36
                                buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colLayer1
                                colBackgroundHover: Appearance.colors.colLayer3
                                onClicked: Qt.openUrlExternally(`file://${modelData.destinationDir || root.downloadsPath}`)
                                contentItem: RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 9
                                    spacing: 8
                                    MaterialSymbol {
                                        text: modelData.state === "finished" ? "check_circle" : "info"
                                        iconSize: 15
                                        color: modelData.state === "finished"
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSubtext
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.textPayload || ((modelData.files ?? []).join(", ") || modelData.peerName)
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideMiddle
                                    }
                                    StyledText {
                                        text: modelData.peerName || ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 2
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Notifications ──
                Rectangle {
                    id: notifSection
                    Layout.fillWidth: true
                    implicitHeight: notifCol.implicitHeight + 22
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2

                    Connections {
                        target: root
                        function onFocusRequestedItem() {
                            const req = root.activeFocusRequest;
                            if (!req) return;
                            if (String(req.summary ?? "").toLowerCase() !== "phone link") {
                                root.scrollToSection(notifSection);
                            }
                        }
                    }

                    ColumnLayout {
                        id: notifCol
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 7

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MaterialSymbol {
                                text: "notifications"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Notifications")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                            }
                            Rectangle {
                                visible: root.phoneNotifications.length > 0
                                implicitWidth: nCount.implicitWidth + 12
                                implicitHeight: 20
                                radius: 10
                                color: Appearance.colors.colPrimaryContainer
                                StyledText {
                                    id: nCount
                                    anchors.centerIn: parent
                                    text: `${root.phoneNotifications.length}`
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnPrimaryContainer
                                }
                            }
                        }

                        Repeater {
                            model: root.phoneNotifications
                            delegate: Rectangle {
                                id: phoneNotifCard
                                required property var modelData
                                property var notif: modelData
                                property bool expanded: false

                                Connections {
                                    target: root
                                    function onFocusRequestedItem() {
                                        if (root.matchesFocusRequest(phoneNotifCard.notif?.title || phoneNotifCard.notif?.appName, phoneNotifCard.notif?.text || phoneNotifCard.notif?.ticker)) {
                                            phoneNotifCard.expanded = true;
                                            root.scrollToSection(phoneNotifCard);
                                        }
                                    }
                                }

                                Layout.fillWidth: true
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colLayer3
                                clip: true
                                implicitHeight: notifItemCol.implicitHeight + 14

                                Behavior on implicitHeight {
                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    property real _pressX: 0
                                    property real _pressY: 0
                                    property bool _wasDragged: false
                                    onPressed: mouse => {
                                        if (mouse.button === Qt.LeftButton) {
                                            _pressX = mouse.x;
                                            _pressY = mouse.y;
                                            _wasDragged = false;
                                        }
                                    }
                                    onPositionChanged: mouse => {
                                        if (pressed && (mouse.buttons & Qt.LeftButton)
                                            && Math.hypot(mouse.x - _pressX, mouse.y - _pressY) >= Qt.styleHints.startDragDistance) {
                                            _wasDragged = true;
                                        }
                                    }
                                    onCanceled: () => { _wasDragged = true; }
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            phoneNotifCard.expanded = !phoneNotifCard.expanded;
                                            return;
                                        }
                                        if (_wasDragged) return;
                                        if (!Notifications.activatePhoneNotificationPayload(phoneNotifCard.notif, phoneNotifCard))
                                            phoneNotifCard.expanded = !phoneNotifCard.expanded;
                                    }
                                }

                                ColumnLayout {
                                    id: notifItemCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: phoneNotifCard.notif?.title || phoneNotifCard.notif?.appName || ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Medium
                                            color: Appearance.colors.colOnLayer3
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            text: phoneNotifCard.notif?.appName || ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller - 2
                                            color: Appearance.colors.colSubtext
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: (phoneNotifCard.notif?.text || phoneNotifCard.notif?.ticker || "").length > 0
                                        text: phoneNotifCard.notif?.text || phoneNotifCard.notif?.ticker || ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                        color: Appearance.colors.colSubtext
                                        elide: phoneNotifCard.expanded ? Text.ElideNone : Text.ElideRight
                                        maximumLineCount: phoneNotifCard.expanded ? 12 : 1
                                        wrapMode: phoneNotifCard.expanded ? Text.Wrap : Text.NoWrap
                                    }
                                }
                            }
                        }

                        StyledText {
                            visible: root.phoneNotifications.length === 0
                            Layout.fillWidth: true
                            text: Translation.tr("New messages and shared files appear here")
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            color: Appearance.colors.colSubtext
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
            }
        }
        }
    }
}
