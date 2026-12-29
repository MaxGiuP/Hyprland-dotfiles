//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env II_SETTINGS_APP=1
//@ pragma Env II_STANDALONE_APP=1

//@ pragma Env QT_SCALE_FACTOR=1

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
// Register peer types before loading settings pages by dynamic URL.
import qs.modules.settings as SettingsPages

ApplicationWindow {
    id: root

    property real contentPadding: 8
    property int currentPage: 0
    property bool configPathCopied: false
    readonly property bool showWindowHeader: Config.options?.windows?.showTitlebar ?? true
    // Sub-tab + scroll-target forwarded from search results (-1 = no pending nav)
    property int requestedSubTab: -1
    property string requestedSectionId: ""
    property string searchQuery: ""

    readonly property var pages: SettingsCatalog.pages

    function copyConfigPath() {
        root.configPathCopied = true
        Quickshell.clipboardText = Directories.shellConfigPath
        configPathCopyResetTimer.restart()
    }

    function previewMotion() { pageLoaders.itemAt(root.currentPage).replay() }

    function openConfigFile() {
        Quickshell.execDetached(["xdg-open", Directories.shellConfigPath])
    }

    function updateSearchQuery(query) {
        root.searchQuery = query
    }

    function applyNavigation(page, subTab = -1, sectionId = "") {
        root.requestedSubTab = subTab
        root.requestedSectionId = sectionId
        root.currentPage = Math.max(0, Math.min(page, root.pages.length - 1))

        Qt.callLater(() => {
            const loader = pageLoaders.itemAt(root.currentPage)
            if (loader && loader.status === Loader.Ready)
                root.applyRequestedNavigationTo(loader.item)
        })
    }

    function applyNavigationById(pageId, subTab = -1, sectionId = "") {
        root.applyNavigation(SettingsCatalog.indexOf(pageId), subTab, sectionId)
    }

    onCurrentPageChanged: {
        if (root.searchQuery.length > 0)
            root.searchQuery = ""
        usagePageRecordTimer.restart()
    }

    function applyRequestedNavigationTo(item) {
        if (!item || root.requestedSubTab < 0 || typeof item.applySubTab !== "function")
            return

        item.applySubTab(root.requestedSubTab, root.requestedSectionId)
        root.requestedSubTab = -1
        root.requestedSectionId = ""
    }

    readonly property bool residentMode: Quickshell.env("II_SETTINGS_RESIDENT") === "1"
    visible: Quickshell.env("II_SETTINGS_HIDDEN") !== "1"
    function syncBackgroundWatchers() {
        if (typeof Idle !== "undefined" && Idle)
            Idle.hostWindowVisible = root.visible
        if (typeof DesktopModes !== "undefined" && DesktopModes)
            DesktopModes.hostWindowVisible = root.visible
    }
    onVisibleChanged: root.syncBackgroundWatchers()
    onClosing: close => {
        if (root.residentMode) {
            close.accepted = false
            root.visible = false
            idlePageTrimTimer.restart()
        } else {
            Qt.quit()
        }
    }
    title: Translation.tr("illogical-impulse Settings")

    function trimInactiveCachedPages() {
        if (root.visible)
            return
        for (let i = 0; i < pageLoaders.count; ++i) {
            const loader = pageLoaders.itemAt(i)
            if (loader && i !== root.currentPage)
                loader.loadedOnce = false
        }
    }

    Timer {
        id: idlePageTrimTimer
        interval: 30000
        repeat: false
        onTriggered: root.trimInactiveCachedPages()
    }

    Component.onCompleted: {
        root.syncBackgroundWatchers()
        MaterialThemeLoader.reapplyTheme()
        DesktopEffects.load()
        Config.readWriteDelay = 0

        const initialPageId = Quickshell.env("II_SETTINGS_PAGE")
        if (initialPageId) {
            const subTabText = Quickshell.env("II_SETTINGS_SUBTAB")
            const subTab = subTabText ? Number(subTabText) : -1
            root.applyNavigationById(
                initialPageId,
                Number.isFinite(subTab) ? Math.trunc(subTab) : -1,
                Quickshell.env("II_SETTINGS_SECTION")
            )
        }
    }

    minimumWidth: 750
    minimumHeight: 500
    width: 1100
    height: 750
    color: Appearance.m3colors.m3background

    // Basic-style Qt controls must inherit the shell palette, not the Qt platform theme.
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
    palette.toolTipBase: Appearance.m3colors.m3inverseSurface
    palette.toolTipText: Appearance.m3colors.m3inverseOnSurface

    Timer {
        id: configPathCopyResetTimer
        interval: 1500
        onTriggered: root.configPathCopied = false
    }

    Timer {
        id: usagePageRecordTimer
        interval: 1200
        repeat: false
        onTriggered: {
            if (!root.visible || !Config.ready || Directories.shellConfigPath === "fixture-only")
                return
            const pageId = root.pages[root.currentPage]?.id ?? ""
            if (!pageId)
                return
            usagePageRecordProc.command = [
                "python3",
                Quickshell.shellPath("scripts/system/ii_usage.py"),
                "record",
                "--feature",
                `settings:${pageId}`,
                "--category",
                "settings",
                "--action",
                "1"
            ]
            usagePageRecordProc.running = true
        }
    }

    Process {
        id: usagePageRecordProc
    }

    Connections {
        target: typeof GlobalStates !== "undefined" ? GlobalStates : null
        enabled: target !== null
        ignoreUnknownSignals: true

        function onSettingsNavigationSerialChanged() {
            if (typeof GlobalStates === "undefined" || !GlobalStates)
                return
            root.applyNavigation(
                GlobalStates.settingsPageRequest,
                GlobalStates.settingsSubTabRequest,
                GlobalStates.settingsSectionRequest
            )
        }
    }

    IpcHandler {
        target: "settingsApp"

        function state(): string {
            const loader = pageLoaders.itemAt(root.currentPage)
            return JSON.stringify({
                pageId: root.pages[root.currentPage]?.id ?? "",
                loaderStatus: loader?.status ?? Loader.Null,
                visible: root.visible,
                width: root.width,
                height: root.height,
                details: typeof loader?.item?.diagnosticState === "function"
                    ? loader.item.diagnosticState() : null
            })
        }

        function showWindow(): void {
            idlePageTrimTimer.stop()
            if (!root.visible)
                root.visible = true
            root.show()
            root.raise()
            root.requestActivate()
        }

        function navigate(pageId: string, subTab: int, sectionId: string): void {
            idlePageTrimTimer.stop()
            if (pageId && pageId.length > 0)
                root.applyNavigationById(pageId, subTab, sectionId)
            if (!root.visible)
                root.visible = true
            root.show()
            root.raise()
            root.requestActivate()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.contentPadding
        spacing: root.contentPadding

        // Titlebar
        Item {
            visible: root.showWindowHeader
            Layout.fillWidth: true
            Layout.fillHeight: false
            implicitHeight: Math.max(titleText.implicitHeight, windowControlsRow.implicitHeight)

            StyledText {
                id: titleText
                anchors {
                    left: (Config.options?.windows?.centerTitle ?? true) ? undefined : parent.left
                    horizontalCenter: (Config.options?.windows?.centerTitle ?? true) ? parent.horizontalCenter : undefined
                    verticalCenter: parent.verticalCenter
                    leftMargin: 12
                }
                color: Appearance.colors.colOnLayer0
                text: Translation.tr("Settings")
                font {
                    family: Appearance.font.family.title
                    pixelSize: Appearance.font.pixelSize.title
                    variableAxes: Appearance.disableVariableFonts ? ({}) : Appearance.font.variableAxes.title
                }
            }

            RowLayout {
                id: windowControlsRow
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right

                RippleButton {
                    buttonRadius: Appearance.rounding.full
                    implicitWidth: 35
                    implicitHeight: 35
                    onClicked: root.close()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: "close"
                        iconSize: 20
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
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

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    SettingsPageHeader {
                        id: pageHeader
                        host: root
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Appearance.colors.colOutlineVariant
                        opacity: 0.45
                    }

                    Control {
                        id: pageStack
                        padding: 0
                        background: null
                        palette: root.palette
                        clip: true
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        readonly property Item activePageLoader: pageLoaders.count > root.currentPage ? pageLoaders.itemAt(root.currentPage) : null

                        Item {
                            id: settingsLoadingOverlay
                            anchors.fill: parent
                            z: 10
                            visible: !Config.ready
                                || !pageStack.activePageLoader
                                || pageStack.activePageLoader.status === Loader.Loading
                            property real pulseOpacity: 0.72
                            readonly property bool animating: root.visible && visible && !Appearance.reduceMotion

                            SequentialAnimation on pulseOpacity {
                                running: settingsLoadingOverlay.animating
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
                                    running: settingsLoadingOverlay.animating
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
                                anchors.margins: 24
                                anchors.topMargin: 28
                                spacing: 14

                                Repeater {
                                    model: 3
                                    delegate: Rectangle {
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.maximumWidth: 820
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitHeight: index === 0 ? 116 : 92
                                        radius: Appearance.rounding.small + 6
                                        color: Appearance.m3colors.m3surfaceContainer
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 18
                                            spacing: 10
                                            Rectangle {
                                                Layout.preferredWidth: Math.max(90, parent.width * (index === 0 ? 0.36 : 0.28))
                                                Layout.preferredHeight: 14
                                                radius: 7
                                                color: Appearance.m3colors.m3surfaceContainerHighest
                                                opacity: settingsLoadingOverlay.animating ? settingsLoadingOverlay.pulseOpacity : 0.7
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 10
                                                radius: 5
                                                color: Appearance.m3colors.m3surfaceContainerHighest
                                                opacity: settingsLoadingOverlay.animating ? settingsLoadingOverlay.pulseOpacity * 0.85 : 0.6
                                            }
                                            Rectangle {
                                                Layout.preferredWidth: Math.max(120, parent.width * (index % 2 === 0 ? 0.68 : 0.52))
                                                Layout.preferredHeight: 10
                                                radius: 5
                                                color: Appearance.m3colors.m3surfaceContainerHighest
                                                opacity: settingsLoadingOverlay.animating ? settingsLoadingOverlay.pulseOpacity * 0.75 : 0.55
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            id: pageLoaders
                            model: root.pages

                            SettingsPageLoader {
                                required property int index
                                required property var modelData
                                property bool loadedOnce: false

                                host: root
                                current: root.currentPage === index
                                anchors.fill: parent
                                active: Config.ready && (current || loadedOnce)
                                asynchronous: true
                                source: modelData.component
                                onLoaded: loadedOnce = true
                            }
                        }
                    }
                }
            }
        }
    }
}
