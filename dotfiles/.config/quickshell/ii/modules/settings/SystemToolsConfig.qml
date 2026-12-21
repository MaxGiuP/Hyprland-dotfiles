import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
import qs.services
import "../../services" as Services

Pane {
    id: root
    padding: 0
    background: null
    // Basic-style native controls use Qt palettes, not Material attached colours.
    palette.window: Appearance.colors.colLayer0
    palette.windowText: Appearance.colors.colOnLayer0
    palette.base: Appearance.colors.colLayer1
    palette.alternateBase: Appearance.colors.colLayer0
    palette.text: Appearance.colors.colOnLayer1
    palette.button: Appearance.colors.colLayer1
    palette.buttonText: Appearance.colors.colOnLayer1
    palette.highlight: Appearance.colors.colPrimary
    palette.highlightedText: Appearance.colors.colOnPrimary
    palette.toolTipBase: Appearance.colors.colLayer1
    palette.toolTipText: Appearance.colors.colOnLayer1
    palette.light: Appearance.colors.colLayer1
    palette.midlight: Appearance.colors.colLayer1
    palette.mid: Appearance.colors.colOutline
    palette.dark: Appearance.colors.colOutline
    palette.shadow: Appearance.colors.colOutline
    palette.placeholderText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.text: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.buttonText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.windowText: Appearance.m3colors.m3onSurfaceVariant
    property bool panelActive: true
    property int currentSubTab: 0
    property var settingsHost: null
    property alias controller: tools
    readonly property bool confirmationOpen: confirmDialog.opened
    readonly property bool reduceMotion: Config.options.accessibility.reduceMotion
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    function applySubTab(subTab, sectionId = "") { currentSubTab = Math.max(0, Math.min(2, subTab)) }

    Services.DesktopSystemTools {
        id: tools
        demanded: root.visible && root.panelActive
        tab: root.currentSubTab
        onPendingChanged: { if (pending) confirmDialog.open(); else confirmDialog.close() }
    }
    readonly property color card: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer1 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
    readonly property color muted: Appearance.m3colors.m3onSurfaceVariant
    readonly property bool narrow: width < 540
    property string expandedProcess
    onCurrentSubTabChanged: expandedProcess = ""
    onPanelActiveChanged: if (!panelActive) expandedProcess = ""
    onVisibleChanged: if (!visible) expandedProcess = ""

    component ActionButton: Button {
        id: action
        property bool caution: false
        implicitHeight: 38
        horizontalPadding: 12
        font.pixelSize: Appearance.font.pixelSize.small
        opacity: enabled ? 1 : 0.55
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 12
            color: action.down || action.hovered ? Appearance.colors.colSecondaryContainer
                : Qt.alpha(action.caution ? Appearance.m3colors.m3error : Appearance.colors.colPrimary, 0.10)
            border.width: action.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
        contentItem: Text {
            text: action.text
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font: action.font
            color: action.caution ? Appearance.m3colors.m3error : Appearance.colors.colOnLayer1
        }
    }
    component Segment: TabButton {
        id: tab
        implicitHeight: 38
        padding: 2
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 12
            color: tab.checked ? Appearance.colors.colSecondaryContainer : tab.hovered ? root.card : "transparent"
            border.width: tab.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
        contentItem: Text {
            text: tab.text
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: tab.checked ? Font.DemiBold : Font.Medium
            color: Appearance.colors.colOnLayer1
        }
        ToolTip.visible: hovered && contentItem.truncated
        ToolTip.text: text
    }
    component Field: TextField {
        id: field
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 42
        leftPadding: 13
        rightPadding: 13
        font.pixelSize: Appearance.font.pixelSize.small
        Accessible.name: placeholderText
        background: Rectangle {
            color: root.card
            radius: 13
            border.color: field.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.35)
        }
    }
    component Selector: ComboBox {
        id: selector
        implicitWidth: 140
        implicitHeight: 42
        font.pixelSize: Appearance.font.pixelSize.small
        popup.palette: root.palette
        background: Rectangle {
            radius: 13
            color: root.card
            border.width: selector.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.narrow ? 12 : 20
        spacing: 10
        TabBar {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            padding: 4
            spacing: 4
            Layout.preferredHeight: 46
            background: Rectangle {
                radius: 16
                color: Qt.alpha(Appearance.colors.colOutline, 0.12)
            }
            currentIndex: root.currentSubTab
            onCurrentIndexChanged: root.currentSubTab = currentIndex
            Segment { text: Translation.tr("Processes") }
            Segment { text: Translation.tr("VPN") }
            Segment { text: root.narrow ? Translation.tr("Drives") : Translation.tr("Removable drives") }
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                color: root.muted
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: root.currentSubTab === 0 ? Translation.tr("Sampled CPU % (one core = 100%). Refreshes only while this page is visible. Session processes are protected.")
                    : root.currentSubTab === 1 ? Translation.tr("NetworkManager VPN and WireGuard profiles. Authentication uses your system secret agent; no passwords are shown here.")
                    : Translation.tr("UDisks removable volumes only. System, swap and parent disks are protected. Unmount every volume before ejecting a disk.")
            }
            ActionButton {
                text: root.narrow ? "refresh" : Translation.tr("Refresh")
                font.family: root.narrow ? "Material Symbols Rounded" : root.font.family
                font.pixelSize: root.narrow ? 20 : Appearance.font.pixelSize.small
                contentItem.visible: !tools.busy
                BusyIndicator {
                    anchors.centerIn: parent
                    width: 26
                    height: 26
                    running: tools.busy
                    visible: running
                }
                Accessible.name: Translation.tr("Refresh")
                enabled: !tools.busy
                onClicked: tools.refresh()
                ToolTip.visible: hovered && root.narrow
                ToolTip.text: Accessible.name
            }
        }
        RowLayout {
            visible: root.currentSubTab === 0
            Layout.fillWidth: true
            spacing: 8
            Field {
                placeholderText: Translation.tr("Search command or PID")
                onTextChanged: { root.expandedProcess = ""; tools.query = text }
            }
            Selector {
                Layout.preferredWidth: root.narrow ? 116 : 170
                model: [Translation.tr("CPU"), Translation.tr("Memory"), Translation.tr("Command"), Translation.tr("PID")]
                onCurrentIndexChanged: tools.sort = ["cpu", "memory", "command", "pid"][currentIndex]
                Accessible.name: Translation.tr("Process sort order")
            }
        }
        GridLayout {
            visible: root.currentSubTab === 1
            Layout.fillWidth: true
            columns: root.narrow ? 2 : 3
            columnSpacing: 8
            rowSpacing: 8
            Selector { id: importType; model: ["WireGuard", "OpenVPN"]; Accessible.name: Translation.tr("VPN import format") }
            Field {
                id: importFile
                objectName: "vpnFile"
                Layout.row: root.narrow ? 1 : 0
                Layout.column: root.narrow ? 0 : 1
                Layout.columnSpan: root.narrow ? 2 : 1
                placeholderText: Translation.tr("Absolute path to .conf or .ovpn profile")
            }
            ActionButton {
                Layout.fillWidth: root.narrow
                Layout.row: 0
                Layout.column: root.narrow ? 1 : 2
                objectName: "vpnImport"
                text: Translation.tr("Import")
                enabled: tools.available && !tools.busy && importFile.text.length > 0
                onClicked: tools.importVpn(importType.currentIndex === 0 ? "wireguard" : "openvpn", importFile.text)
            }
        }
        Label {
            Layout.fillWidth: true
            visible: tools.error.length > 0 || tools.message.length > 0
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: tools.error || tools.message
            color: tools.error ? Appearance.m3colors.m3error : MaterialStyle.Material.foreground
            Accessible.role: Accessible.AlertMessage
        }
        Label {
            visible: !tools.busy && tools.items.length === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: !tools.available ? Translation.tr("Unavailable. Refresh to retry; failed operations are never reported as success.")
                : root.currentSubTab === 0 ? Translation.tr("No matching processes.")
                : root.currentSubTab === 1 ? Translation.tr("No VPN profiles. Import a WireGuard or OpenVPN profile above.")
                : Translation.tr("No removable volumes detected.")
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: tools.items
            ScrollBar.vertical: ScrollBar {}
            delegate: Pane {
                id: row
                required property var modelData
                width: list.width
                padding: 12
                readonly property bool process: root.currentSubTab === 0
                readonly property string identity: process ? modelData.pid + ":" + modelData.start : ""
                readonly property bool expanded: process && identity === root.expandedProcess
                background: Rectangle { radius: 15; color: root.card }
                contentItem: ColumnLayout {
                    spacing: 6
                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.narrow ? 1 : 2
                        columnSpacing: 10
                        rowSpacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 3
                            Label {
                                objectName: "name_" + row.modelData.pid
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                text: row.process ? row.modelData.name || String(row.modelData.command ?? "").split(/\s+/)[0].split("/").pop()
                                    : root.currentSubTab === 1 ? row.modelData.name : row.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                textFormat: Text.PlainText
                                color: root.muted
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                wrapMode: Text.Wrap
                                text: row.process
                                    ? "PID " + row.modelData.pid + "  ·  " + Number(row.modelData.cpu).toFixed(1) + "% CPU  ·  " + (row.modelData.memory / 1048576).toFixed(1) + " MiB" + (row.modelData.protected ? Translation.tr("  ·  Protected") : "")
                                    : root.currentSubTab === 1 ? row.modelData.type + "  ·  " + (row.modelData.active ? Translation.tr("Connected") : Translation.tr("Disconnected"))
                                    : row.modelData.device + "  ·  " + row.modelData.size + "  ·  " + (row.modelData.mounts?.length ? row.modelData.mounts.join(", ") : Translation.tr("Unmounted")) + (row.modelData.safe ? "" : "  ·  " + row.modelData.reason)
                            }
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            spacing: 5
                            ActionButton {
                                visible: row.process
                                objectName: "details_" + row.modelData.pid
                                text: row.expanded ? "expand_less" : "expand_more"
                                font.family: "Material Symbols Rounded"
                                font.pixelSize: 21
                                horizontalPadding: 8
                                Accessible.name: row.expanded ? Translation.tr("Hide command") : Translation.tr("Show command")
                                ToolTip.visible: hovered || visualFocus
                                ToolTip.text: Accessible.name
                                onClicked: root.expandedProcess = row.expanded ? "" : row.identity
                            }
                            ActionButton {
                                visible: root.currentSubTab === 0
                                objectName: "terminate_" + row.modelData.pid
                                text: Translation.tr("End")
                                enabled: !tools.busy && !row.modelData.protected
                                onClicked: tools.askTerminate(row.modelData, false)
                            }
                            ActionButton {
                                visible: root.currentSubTab === 0
                                objectName: "force_" + row.modelData.pid
                                caution: true
                                text: Translation.tr("Force end")
                                enabled: !tools.busy && !row.modelData.protected
                                onClicked: tools.askTerminate(row.modelData, true)
                            }
                            ActionButton {
                                visible: root.currentSubTab === 1
                                text: row.modelData.active ? Translation.tr("Disconnect") : Translation.tr("Connect")
                                enabled: !tools.busy
                                onClicked: tools.vpnAction(row.modelData)
                            }
                            ActionButton {
                                visible: root.currentSubTab === 2
                                objectName: "mount_" + row.modelData.device
                                text: row.modelData.mounts && row.modelData.mounts.length ? Translation.tr("Unmount") : Translation.tr("Mount")
                                enabled: !tools.busy && row.modelData.safe === true
                                onClicked: tools.askDrive(row.modelData, row.modelData.mounts.length ? "unmount" : "mount")
                            }
                            ActionButton {
                                visible: root.currentSubTab === 2
                                text: Translation.tr("Eject disk")
                                enabled: !tools.busy && row.modelData.safe === true && !row.modelData.diskMounted
                                onClicked: tools.askDrive(row.modelData, "eject")
                            }
                        }
                    }
                    Label {
                        objectName: "command_" + row.modelData.pid
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        visible: row.expanded
                        textFormat: Text.PlainText
                        text: row.expanded ? row.modelData.command : ""
                        wrapMode: Text.WrapAnywhere
                        color: root.muted
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }
        }
    }
    Dialog {
        palette: root.palette
        MaterialStyle.Material.theme: root.MaterialStyle.Material.theme
        MaterialStyle.Material.background: Appearance.colors.colLayer0
        MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        id: confirmDialog
        objectName: "systemToolsConfirmation"
        anchors.centerIn: parent
        width: Math.min(root.width - 40, 540)
        modal: true
        title: tools.pending && tools.pending.op === "terminate" ? (tools.pending.force ? Translation.tr("Force terminate process?") : Translation.tr("End process?"))
            : tools.pending && tools.pending.op === "vpn-action" ? Translation.tr("Confirm VPN change") : Translation.tr("Confirm drive operation")
        standardButtons: Dialog.Ok | Dialog.Cancel
        closePolicy: Popup.CloseOnEscape
        onAccepted: tools.confirmPending()
        onRejected: tools.cancelPending()
        contentItem: ScrollView {
            palette: root.palette
            id: confirmationScroll
            implicitHeight: Math.min(confirmationText.implicitHeight, Math.max(80, root.height - 220))
            clip: true
            contentWidth: availableWidth
            Label {
                id: confirmationText
                textFormat: Text.PlainText
                palette: root.palette
                width: confirmationScroll.availableWidth
                wrapMode: Text.WrapAnywhere
                text: !tools.pending ? "" : tools.pending.op === "terminate"
                    ? tools.pending.identity.command + "\nPID " + tools.pending.identity.pid + "\n" + (tools.pending.force ? Translation.tr("Force termination may lose unsaved work.") : Translation.tr("A graceful termination signal will be sent. Unsaved work may be lost."))
                    : tools.pending.op === "vpn-action" ? tools.pending.action + " " + tools.pending.name + "\n" + Translation.tr("This changes network routing and may interrupt connections.")
                    : tools.pending.action + " " + tools.pending.identity.device + (tools.pending.action === "eject" ? "\n" + Translation.tr("The entire parent disk will be powered off.") : "")
            }
        }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.reduceMotion ? 0 : 150 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: root.reduceMotion ? 0 : 150 } }
    }
}
