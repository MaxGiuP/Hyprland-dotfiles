pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ScrollView {
    id: root
    objectName: "screenRecallPage"
    property var scopeRoot: null
    contentWidth: availableWidth
    clip: true

    property int daysFilter: 0
    readonly property color cardColor: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")

    function formatStamp(ts) {
        const val = Number(ts);
        if (!Number.isFinite(val) || val <= 0) return "";
        return new Date(val * 1000).toLocaleString(Translation.locale, "d MMM · HH:mm");
    }

    function formatBytes(bytes) {
        const b = Number(bytes || 0);
        if (b < 1024) return b + " B";
        if (b < 1048576) return (b / 1024).toFixed(1) + " KB";
        return (b / 1048576).toFixed(1) + " MB";
    }

    function focusActiveItem() {
        searchInput.forceActiveFocus();
    }

    function focusSearch() {
        searchInput.forceActiveFocus();
    }

    Component.onCompleted: {
        ScreenRecall.refreshStatus();
        ScreenRecall.search("", root.daysFilter);
    }

    ColumnLayout {
        width: root.availableWidth
        spacing: 10

        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.bottomMargin: 0
            implicitHeight: controlsCol.implicitHeight + 24
            radius: 18
            color: root.cardColor

            ColumnLayout {
                id: controlsCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol { text: "history_edu"; iconSize: 20; color: Appearance.colors.colPrimary }
                    SidebarSectionTitle { text: Translation.tr("Screen Recall"); font.pixelSize: 16 }
                    Item { Layout.fillWidth: true }
                    SidebarDetail {
                        text: `${ScreenRecall.entryCount} · ${root.formatBytes(ScreenRecall.dbBytes)}`
                        font.pixelSize: 11
                    }
                }

                SidebarDetail {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: ScreenRecall.autoCaptureEnabled
                        ? Translation.tr("Auto-indexing active window every 60s. Private windows & secrets are skipped/redacted.")
                        : Translation.tr("Off · 0% idle. Capture manually with Super+Shift+Y, or every region OCR (Super+Shift+T) is auto-indexed.")
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    SidebarActionButton {
                        actionStyle: "filled"
                        iconName: "photo_camera"
                        buttonText: Translation.tr("Capture window")
                        enabled: !ScreenRecall.busy
                        onClicked: ScreenRecall.captureWindow()
                    }
                    SidebarActionButton {
                        actionStyle: "text"
                        iconName: "screenshot_region"
                        buttonText: Translation.tr("Snip OCR")
                        onClicked: Quickshell.execDetached([`${Quickshell.env("HOME") || ""}/.config/hypr/hyprland/scripts/copy_region_text.sh`])
                    }
                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: autoRow.implicitWidth + 18
                        buttonRadius: 16
                        colBackground: ScreenRecall.autoCaptureEnabled
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: ScreenRecall.autoCaptureEnabled
                            ? Appearance.colors.colSecondaryContainerHover
                            : Appearance.colors.colLayer1Hover
                        onClicked: ScreenRecall.setAutoCapture(!ScreenRecall.autoCaptureEnabled)
                        contentItem: Row {
                            id: autoRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                text: ScreenRecall.autoCaptureEnabled ? "motion_photos_on" : "motion_photos_off"
                                iconSize: 15
                                color: ScreenRecall.autoCaptureEnabled
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                text: ScreenRecall.autoCaptureEnabled
                                    ? Translation.tr("Auto: On")
                                    : Translation.tr("Auto: Off")
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: ScreenRecall.autoCaptureEnabled
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                    SidebarActionButton {
                        actionStyle: "text"
                        iconOnly: true
                        iconName: "delete_sweep"
                        buttonText: Translation.tr("Clear vault")
                        enabled: ScreenRecall.entryCount > 0
                        onClicked: ScreenRecall.clearAll()
                    }
                }

                SidebarInput {
                    id: searchInput
                    Layout.fillWidth: true
                    iconName: "search"
                    placeholderText: Translation.tr("Search captured manuals, charts, lectures…")
                    onTextChanged: searchDebounce.restart()
                    onAccepted: ScreenRecall.search(text, root.daysFilter)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { label: Translation.tr("All"), days: 0 },
                            { label: Translation.tr("Today"), days: 1 },
                            { label: Translation.tr("7 days"), days: 7 }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            readonly property bool selected: root.daysFilter === modelData.days
                            implicitHeight: 28
                            implicitWidth: rangeLabel.implicitWidth + 18
                            buttonRadius: 14
                            colBackground: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                            colBackgroundHover: selected ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer1Hover
                            onClicked: {
                                root.daysFilter = modelData.days;
                                ScreenRecall.search(searchInput.text, root.daysFilter);
                            }
                            contentItem: StyledText {
                                id: rangeLabel
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: 11
                                font.weight: selected ? Font.DemiBold : Font.Normal
                                color: selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: ScreenRecall.lastError.length > 0
                    text: ScreenRecall.lastError
                    color: Appearance.m3colors.m3error
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
            }
        }

        StyledIndeterminateProgressBar {
            visible: ScreenRecall.busy
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            height: 3
        }

        PageLoadingSkeleton {
            visible: ScreenRecall.busy && ScreenRecall.results.length === 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            compact: true
            cardCount: 2
        }

        // Empty state
        SidebarDetail {
            Layout.fillWidth: true
            Layout.margins: 16
            visible: !ScreenRecall.busy && ScreenRecall.results.length === 0
            horizontalAlignment: Text.AlignHCenter
            text: searchInput.text.trim().length > 0
                ? Translation.tr("No matching captures")
                : Translation.tr("No captures yet. Press Super+Shift+Y to index the active window or Super+Shift+T to snip text.")
            wrapMode: Text.WordWrap
        }

        // Results
        Repeater {
            model: ScreenRecall.results
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                implicitHeight: itemCol.implicitHeight + 20
                radius: 14
                color: root.cardColor

                ColumnLayout {
                    id: itemCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle {
                            visible: (modelData.appClass || "").length > 0
                            implicitWidth: appBadge.implicitWidth + 12
                            implicitHeight: 20
                            radius: 6
                            color: Appearance.colors.colSecondaryContainer
                            StyledText {
                                id: appBadge
                                anchors.centerIn: parent
                                text: modelData.appClass
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.windowTitle || modelData.source
                            elide: Text.ElideRight
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                        }
                        SidebarDetail {
                            text: root.formatStamp(modelData.lastSeen)
                            font.pixelSize: 10
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: modelData.snippet || ""
                        wrapMode: Text.WordWrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        SidebarActionButton {
                            actionStyle: "text"
                            iconName: "content_copy"
                            buttonText: Translation.tr("Copy")
                            onClicked: Quickshell.clipboardText = modelData.body || modelData.snippet || ""
                        }
                        SidebarActionButton {
                            actionStyle: "text"
                            iconName: "add_task"
                            buttonText: Translation.tr("Task")
                            onClicked: {
                                const title = (modelData.windowTitle || modelData.snippet || "Screen capture").slice(0, 120);
                                TaskBoard.addTask(title);
                            }
                        }
                        Item { Layout.fillWidth: true }
                        SidebarActionButton {
                            actionStyle: "text"
                            iconOnly: true
                            iconName: "delete"
                            buttonText: Translation.tr("Delete capture")
                            onClicked: ScreenRecall.deleteEntry(modelData.id)
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: 180
        repeat: false
        onTriggered: ScreenRecall.search(searchInput.text, root.daysFilter)
    }
}
