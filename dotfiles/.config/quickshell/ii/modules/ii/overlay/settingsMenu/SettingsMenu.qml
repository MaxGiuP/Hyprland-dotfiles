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
                    source: Quickshell.shellPath(root.pageComponent(root.currentPage))
                }
            }
        }
    }
}
