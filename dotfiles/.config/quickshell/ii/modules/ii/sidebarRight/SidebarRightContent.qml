import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.classicStyle

import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks

Item {
    id: root
    focus: true
    activeFocusOnTab: true
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.m3colors.m3onSurface
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property int sidebarPadding: 10
    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showBluetoothDialog: false
    property bool showNightLightDialog: false
    property bool showWifiDialog: false
    property bool showIdleLockDialog: false
    property bool editMode: false

    function showDialog(kind) {
        const names = { outputs: "showAudioOutputDialog", inputs: "showAudioInputDialog", bluetooth: "showBluetoothDialog", nightlight: "showNightLightDialog", wifi: "showWifiDialog", idle: "showIdleLockDialog" };
        const selected = names[kind];
        if (!selected) return false;
        Object.values(names).forEach(name => { root[name] = name === selected; });
        return true;
    }

    function interactionState() {
        const dialogs = root.children.filter(child => child.shownPropertyString !== undefined && child.item?.geometryState);
        return { width: width, height: height,
            dialogs: dialogs.map(child => ({ kind: child.shownPropertyString, geometry: child.item.geometryState() })) };
    }

    function scrollDialogToEnd() {
        root.children.forEach(child => {
            if (child.shownPropertyString !== undefined && child.item?.show && child.item?.scrollToEnd)
                child.item.scrollToEnd();
        });
    }

    function focusSidebarControl(forward) {
        const next = root.nextItemInFocusChain(forward);
        if (next && next !== root)
            next.forceActiveFocus();
    }

    function closeOpenDialogs() {
        const hadOpen = root.showWifiDialog || root.showBluetoothDialog
            || root.showAudioOutputDialog || root.showAudioInputDialog
            || root.showNightLightDialog || root.showIdleLockDialog;
        root.showWifiDialog = false;
        root.showBluetoothDialog = false;
        root.showAudioOutputDialog = false;
        root.showAudioInputDialog = false;
        root.showNightLightDialog = false;
        root.showIdleLockDialog = false;
        return hadOpen;
    }

    Keys.onPressed: event => {
        if (event.modifiers === Qt.ControlModifier) {
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4) {
                bottomWidgetGroup.openTab(event.key - Qt.Key_1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_B) {
                Persistent.states.sidebar.bottomGroup.collapsed = !Persistent.states.sidebar.bottomGroup.collapsed;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_N) {
                centerWidgetGroup.focusNotifications();
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_M) {
                Notifications.silent = !Notifications.silent;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_PageDown) {
                bottomWidgetGroup.stepTab(1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_PageUp) {
                bottomWidgetGroup.stepTab(-1);
                event.accepted = true;
                return;
            }
        } else if (event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) {
            if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab) {
                bottomWidgetGroup.stepTab(-1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
                Notifications.discardAllNotifications();
                event.accepted = true;
                return;
            }
        }
        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
            root.focusSidebarControl(true);
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
            root.focusSidebarControl(false);
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            root.forceActiveFocus();
            root.focusSidebarControl(true);
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            if (root.closeOpenDialogs()) {
                root.forceActiveFocus();
            } else {
                GlobalStates.closeSidebarRight();
            }
            event.accepted = true;
        }
    }

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen) {
                root.closeOpenDialogs();
            }
        }
    }

    implicitHeight: sidebarRightBackground.implicitHeight
    implicitWidth: sidebarRightBackground.implicitWidth

    StyledRectangularShadow {
        target: sidebarRightBackground
    }
    Rectangle {
        id: sidebarRightBackground

        anchors.fill: parent
        implicitHeight: parent.height - Appearance.sizes.hyprlandGapsOut * 2
        implicitWidth: sidebarWidth - Appearance.sizes.hyprlandGapsOut * 2
        color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
        radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: sidebarPadding
            spacing: sidebarPadding

            SystemButtonRow {
                Layout.fillHeight: false
                Layout.fillWidth: true
                // Layout.margins: 10
                Layout.topMargin: 5
                Layout.bottomMargin: 0
            }

            Loader {
                id: slidersLoader
                Layout.fillWidth: true
                visible: active
                active: {
                    const configQuickSliders = Config.options.sidebar.quickSliders
                    if (!configQuickSliders.enable) return false
                    if (!configQuickSliders.showMic && !configQuickSliders.showVolume && !configQuickSliders.showBrightness) return false;
                    return true;
                }
                sourceComponent: QuickSliders {}
            }

            LoaderedQuickPanelImplementation {
                styleName: "classic"
                sourceComponent: ClassicQuickPanel {}
            }

            LoaderedQuickPanelImplementation {
                styleName: "android"
                sourceComponent: AndroidQuickPanel {
                    editMode: root.editMode
                }
            }

            CenterWidgetGroup {
                id: centerWidgetGroup
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: true
                Layout.fillWidth: true
            }

            BottomWidgetGroup {
                id: bottomWidgetGroup
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: false
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
            }
        }
    }

    ToggleDialog {
        shownPropertyString: "showAudioOutputDialog"
        dialog: VolumeDialog {
            isSink: true
        }
    }

    ToggleDialog {
        shownPropertyString: "showAudioInputDialog"
        dialog: VolumeDialog {
            isSink: false
        }
    }

    ToggleDialog {
        shownPropertyString: "showBluetoothDialog"
        dialog: BluetoothDialog {}
        onShownChanged: {
            if (!shown)
                BluetoothStatus.setDiscovering(false);
        }
    }

    ToggleDialog {
        shownPropertyString: "showNightLightDialog"
        dialog: NightLightDialog {}
    }

    ToggleDialog {
        shownPropertyString: "showWifiDialog"
        dialog: WifiDialog {}
        onShownChanged: {
            if (!shown) return;
            Network.enableWifi();
            Network.rescanWifi();
        }
    }

    ToggleDialog {
        shownPropertyString: "showIdleLockDialog"
        dialog: IdleLockDialogComponent {}
    }

    component ToggleDialog: Loader {
        id: toggleDialogLoader
        required property string shownPropertyString
        property alias dialog: toggleDialogLoader.sourceComponent
        readonly property bool shown: root[shownPropertyString]
        anchors.fill: parent

        // Load on demand, but retain the item until its exit transition finishes.
        active: false
        onShownChanged: {
            if (shown) {
                if (active && item) {
                    item.show = true;
                    item.forceActiveFocus();
                } else {
                    active = true;
                }
            } else if (item) {
                item.show = false;
            }
        }
        onLoaded: {
            item.show = shown;
            if (shown) item.forceActiveFocus();
        }
        Connections {
            target: toggleDialogLoader.item
            function onDismiss() {
                toggleDialogLoader.item.show = false
                root[toggleDialogLoader.shownPropertyString] = false;
            }
            function onVisibleChanged() {
                if (!toggleDialogLoader.item.visible && !root[toggleDialogLoader.shownPropertyString]) toggleDialogLoader.active = false;
            }
        }
    }

    component IdleLockDialogComponent: SidebarDialog {
        id: idleLockDialog
        backgroundWidth: 400
        backgroundHeight: 560

        WindowDialogTitle {
            text: Translation.tr("Lock & sleep")
        }

        WindowDialogSeparator {
            Layout.topMargin: -22
            Layout.leftMargin: 0
            Layout.rightMargin: 0
        }

        StyledText {
            Layout.fillWidth: true
            color: Idle.inhibit ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
            wrapMode: Text.Wrap
            text: Idle.inhibit
                ? Translation.tr("Coffee mode active: automatic locking is paused and the system stays on.")
                : (Config.options.lock.autoLock
                    ? (Config.options.lock.sleepWhenLocked
                        ? Translation.tr("Locks after %1 min of inactivity, then sleeps after %2 min locked.")
                            .arg(IdleLockConfig.lockTimeoutMinutes())
                            .arg(IdleLockConfig.sleepAfterLockedMinutes())
                        : Translation.tr("Locks after %1 min of inactivity. Sleep while locked is off.")
                            .arg(IdleLockConfig.lockTimeoutMinutes()))
                    : (Config.options.lock.sleepWhenLocked
                        ? Translation.tr("Auto-lock is off. Manual locks sleep after %1 min locked.")
                            .arg(IdleLockConfig.sleepAfterLockedMinutes())
                        : Translation.tr("Auto-lock and post-lock sleep are both off.")))
        }

        ConfigSwitch {
            Layout.fillWidth: true
            iconSize: Appearance.font.pixelSize.larger
            buttonIcon: "coffee"
            text: Translation.tr("Keep awake (prevent auto-lock)")
            checked: Idle.inhibit
            onClicked: Idle.toggleInhibit()
        }

        ConfigSwitch {
            Layout.fillWidth: true
            iconSize: Appearance.font.pixelSize.larger
            buttonIcon: "lock_clock"
            text: Translation.tr("Auto-lock after inactivity")
            checked: Config.options.lock.autoLock
            onClicked: IdleLockConfig.setAutoLockEnabled(!Config.options.lock.autoLock)
        }

        ConfigSpinBox {
            Layout.fillWidth: true
            enabled: Config.options.lock.autoLock && !Idle.inhibit
            icon: "timer"
            text: Translation.tr("Lock after inactivity (min)")
            value: IdleLockConfig.lockTimeoutMinutes()
            from: 1
            to: 240
            stepSize: 1
            onValueChanged: IdleLockConfig.setLockTimeout(value)
        }

        ConfigSwitch {
            Layout.fillWidth: true
            iconSize: Appearance.font.pixelSize.larger
            buttonIcon: "bedtime"
            text: Translation.tr("Sleep after being locked")
            checked: Config.options.lock.sleepWhenLocked
            onClicked: IdleLockConfig.setSleepWhenLockedEnabled(!Config.options.lock.sleepWhenLocked)
        }

        ConfigSpinBox {
            Layout.fillWidth: true
            enabled: Config.options.lock.sleepWhenLocked
            icon: "bedtime"
            text: Translation.tr("Sleep after locked (min)")
            value: IdleLockConfig.sleepAfterLockedMinutes()
            from: 1
            to: 240
            stepSize: 5
            onValueChanged: IdleLockConfig.setSleepAfterLockedTimeout(value)
        }

        WindowDialogButtonRow {
            DialogButton {
                buttonText: Translation.tr("Power settings")
                onClicked: {
                    idleLockDialog.dismiss()
                    GlobalStates.sidebarRightOpen = false
                    GlobalStates.openSettingsPage("display", 2)
                }
            }

            Item {
                Layout.fillWidth: true
            }

            DialogButton {
                buttonText: Translation.tr("Done")
                onClicked: idleLockDialog.dismiss()
            }
        }
    }

    component LoaderedQuickPanelImplementation: Loader {
        id: quickPanelImplLoader
        required property string styleName
        Layout.alignment: item?.Layout.alignment ?? Qt.AlignHCenter
        Layout.fillWidth: item?.Layout.fillWidth ?? false
        visible: active
        active: Config.options.sidebar.quickToggles.style === styleName
        Connections {
            target: quickPanelImplLoader.item
            function onOpenAudioOutputDialog() {
                root.showAudioOutputDialog = true;
            }
            function onOpenAudioInputDialog() {
                root.showAudioInputDialog = true;
            }
            function onOpenBluetoothDialog() {
                root.showBluetoothDialog = true;
            }
            function onOpenNightLightDialog() {
                root.showNightLightDialog = true;
            }
            function onOpenWifiDialog() {
                root.showWifiDialog = true;
            }
            function onOpenIdleLockDialog() {
                root.showIdleLockDialog = true;
            }
        }
    }

    component SystemButtonRow: Item {
        implicitHeight: Math.max(uptimeContainer.implicitHeight, systemButtonsRow.implicitHeight)

        Rectangle {
            id: uptimeContainer
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
            }
            color: Appearance.colors.colLayer1
            radius: height / 2
            implicitWidth: uptimeRow.implicitWidth + 24
            implicitHeight: uptimeRow.implicitHeight + 8
            
            Row {
                id: uptimeRow
                anchors.centerIn: parent
                spacing: 8
                CustomIcon {
                    id: distroIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: 25
                    height: 25
                    source: SystemInfo.distroIcon
                    colorize: true
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer0
                    text: Translation.tr("Up %1").arg(DateTime.uptime)
                    textFormat: Text.MarkdownText
                }
            }

        }

        ButtonGroup {
            id: systemButtonsRow
            anchors {
                top: parent.top
                bottom: parent.bottom
                right: parent.right
            }
            color: Appearance.colors.colLayer1
            padding: 4

            QuickToggleButton {
                toggled: root.editMode
                visible: Config.options.sidebar.quickToggles.style === "android"
                buttonIcon: "edit"
                onClicked: root.editMode = !root.editMode
                StyledToolTip {
                    text: Translation.tr("Edit quick toggles") + (root.editMode ? Translation.tr("\nLMB to enable/disable\nRMB to toggle size\nScroll to swap position") : "")
                }
            }
            QuickToggleButton {
                toggled: false
                buttonIcon: "restart_alt"
                onClicked: {
                    Quickshell.execDetached(["hyprctl", "reload"]);
                    Quickshell.reload(true);
                }
                StyledToolTip {
                    text: Translation.tr("Reload Hyprland & Quickshell")
                }
            }
            QuickToggleButton {
                toggled: false
                buttonIcon: "settings"
                onClicked: {
                    GlobalStates.sidebarRightOpen = false;
                    GlobalStates.openSettings(0);
                }
                StyledToolTip {
                    text: Translation.tr("Settings")
                }
            }
            QuickToggleButton {
                toggled: false
                buttonIcon: "power_settings_new"
                onClicked: {
                    GlobalStates.sessionOpen = true;
                }
                StyledToolTip {
                    text: Translation.tr("Session")
                }
            }
        }
    }
}
