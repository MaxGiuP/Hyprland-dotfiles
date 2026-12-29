pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
// Register peer types before loading settings pages by dynamic URL.
import qs.modules.settings as SettingsPages
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root

    title: Translation.tr("Settings")
    showCenterButton: true
    minimumWidth: 600
    minimumHeight: 400

    property real contentPadding: 8
    property int currentPage: 0
    property bool configPathCopied: false
    property int requestedSubTab: -1
    property string requestedSectionId: ""
    property string searchQuery: ""

    readonly property var pages: SettingsCatalog.pages

    function normalizedPage(page) {
        return Math.max(0, Math.min(page, root.pages.length - 1))
    }

    function pageComponent(page) {
        return root.pages[root.normalizedPage(page)].component
    }

    onCurrentPageChanged: {
        const safePage = root.normalizedPage(currentPage)
        if (safePage !== currentPage) {
            currentPage = safePage
            return
        }
        Persistent.states.overlay.settingsMenu.currentPage = currentPage
        if (root.searchQuery.length > 0)
            root.searchQuery = ""
    }

    Component.onCompleted: {
        currentPage = root.normalizedPage(Persistent.states.overlay.settingsMenu.currentPage ?? 0)
        if (GlobalStates.settingsNavigationSerial > 0)
            root.applyNavigation(
                GlobalStates.settingsPageRequest,
                GlobalStates.settingsSubTabRequest,
                GlobalStates.settingsSectionRequest
            )
    }

    Connections {
        target: GlobalStates

        function onSettingsNavigationSerialChanged() {
            root.applyNavigation(
                GlobalStates.settingsPageRequest,
                GlobalStates.settingsSubTabRequest,
                GlobalStates.settingsSectionRequest
            )
        }
    }

    IpcHandler {
        target: "settingsMenu-" + root.screenName

        function navigate(pageId: string, subTab: int, sectionId: string): void {
            root.applyNavigation(SettingsCatalog.indexOf(pageId), subTab, sectionId)
        }

        function state(): string {
            return JSON.stringify({
                pageId: root.pages[root.currentPage]?.id ?? "",
                loaderStatus: pageLoader.status,
                visible: root.visible,
                width: root.width,
                height: root.height,
                pageWidth: pageLoader.width,
                pageHeight: pageLoader.height,
                pendingSubTab: root.requestedSubTab,
                details: typeof pageLoader.item?.diagnosticState === "function"
                    ? pageLoader.item.diagnosticState() : null
            })
        }
    }

    function copyConfigPath() {
        root.configPathCopied = true
        Quickshell.clipboardText = Directories.shellConfigPath
        configPathCopyResetTimer.restart()
    }

    function previewMotion() { pageLoader.replay() }

    function openConfigFile() {
        Quickshell.execDetached(["xdg-open", Directories.shellConfigPath])
    }

    function updateSearchQuery(query) {
        root.searchQuery = query
    }

    function applyNavigation(page, subTab = -1, sectionId = "") {
        root.requestedSubTab = subTab
        root.requestedSectionId = sectionId
        const targetPage = Math.max(0, Math.min(page, root.pages.length - 1))

        if (root.currentPage === targetPage) {
            root.applyRequestedNavigationTo(pageLoader.item)
            return
        }

        root.currentPage = targetPage
    }

    function applyRequestedNavigationTo(item) {
        if (!item || root.requestedSubTab < 0 || typeof item.applySubTab !== "function")
            return

        item.applySubTab(root.requestedSubTab, root.requestedSectionId)
        root.requestedSubTab = -1
        root.requestedSectionId = ""
    }

    contentItem: Control {
        id: contentRoot
        anchors.fill: parent
        implicitWidth: 1100
        implicitHeight: 750
        padding: 0
        background: Rectangle {
            radius: root.contentRadius
            color: Appearance.m3colors.m3background
        }
        // Inherit the shell theme through Loaders into native Qt controls.
        palette.window: Appearance.m3colors.m3background
        palette.windowText: Appearance.m3colors.m3onSurface
        palette.base: Appearance.m3colors.m3surfaceContainer
        palette.alternateBase: Appearance.m3colors.m3surfaceContainerHighest
        palette.text: Appearance.m3colors.m3onSurface
        palette.button: Appearance.m3colors.m3surfaceContainerHighest
        palette.buttonText: Appearance.m3colors.m3onSurface
        palette.highlight: Appearance.m3colors.m3primary
        palette.highlightedText: Appearance.m3colors.m3onPrimary
        palette.placeholderText: Appearance.m3colors.m3onSurfaceVariant
        palette.mid: Appearance.m3colors.m3outline
        palette.dark: Appearance.m3colors.m3outline
        palette.light: Appearance.m3colors.m3surfaceContainerHighest
        palette.link: Appearance.m3colors.m3primary
        clip: true
        focus: true

        Timer {
            id: configPathCopyResetTimer
            interval: 1500
            onTriggered: root.configPathCopied = false
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: root.contentPadding
            spacing: root.contentPadding

            SettingsNavigation {
                id: menu
                host: root
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Appearance.m3colors.m3surfaceContainerLow
                radius: Appearance.rounding.windowRounding - root.contentPadding
                clip: true

                SettingsPageHeader {
                    id: pageHeader
                    host: root
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: implicitHeight
                }

                Rectangle {
                    id: pageDivider
                    anchors.top: pageHeader.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Appearance.colors.colOutlineVariant
                    opacity: 0.45
                }

                Item {
                    id: overlayLoadingPage
                    anchors {
                        top: pageDivider.bottom
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                    }
                    z: 10
                    visible: !Config.ready || pageLoader.status === Loader.Loading
                    property real pulseOpacity: 0.72
                    readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

                    SequentialAnimation on pulseOpacity {
                        running: overlayLoadingPage.animating
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.5; to: 0.9; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.9; to: 0.5; duration: 900; easing.type: Easing.InOutSine }
                    }

                    Item {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 3
                        clip: true
                        property real phase: 0
                        NumberAnimation on phase {
                            from: 0; to: 1; duration: 1150; loops: Animation.Infinite
                            running: overlayLoadingPage.animating
                            easing.type: Easing.InOutCubic
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: Appearance.m3colors.m3surfaceContainerHighest
                        }
                        Rectangle {
                            height: parent.height
                            radius: height / 2
                            color: Appearance.m3colors.m3primary
                            width: Appearance.reduceMotion
                                ? parent.width * 0.45
                                : parent.width * (0.24 + 0.22 * Math.sin(parent.phase * Math.PI))
                            x: Appearance.reduceMotion
                                ? (parent.width - width) / 2
                                : -width + parent.phase * (parent.width + width)
                        }
                    }

                    ColumnLayout {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 20
                        anchors.topMargin: 24
                        spacing: 12

                        Repeater {
                            model: 3
                            delegate: Rectangle {
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: index === 0 ? 104 : 84
                                radius: Appearance.rounding.small + 4
                                color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 8
                                    Rectangle {
                                        Layout.preferredWidth: Math.max(84, parent.width * (index === 0 ? 0.38 : 0.28))
                                        Layout.preferredHeight: 13
                                        radius: 6.5
                                        color: Appearance.m3colors.m3surfaceContainerHighest
                                        opacity: overlayLoadingPage.animating ? overlayLoadingPage.pulseOpacity : 0.7
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 9
                                        radius: 4.5
                                        color: Appearance.m3colors.m3surfaceContainerHighest
                                        opacity: overlayLoadingPage.animating ? overlayLoadingPage.pulseOpacity * 0.85 : 0.6
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: Math.max(100, parent.width * (index % 2 === 0 ? 0.66 : 0.5))
                                        Layout.preferredHeight: 9
                                        radius: 4.5
                                        color: Appearance.m3colors.m3surfaceContainerHighest
                                        opacity: overlayLoadingPage.animating ? overlayLoadingPage.pulseOpacity * 0.75 : 0.55
                                    }
                                }
                            }
                        }
                    }
                }

                SettingsPageLoader {
                    id: pageLoader
                    host: root
                    anchors {
                        top: pageDivider.bottom
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                    }
                    active: Config.ready
                    asynchronous: true
                    source: Quickshell.shellPath(root.pageComponent(root.currentPage))
                }
            }
        }
    }
}
