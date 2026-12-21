pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

Item {
    id: root

    signal appLaunched()
    property var returnToSearchAction: null
    property var closeAction: null

    readonly property int sideInset: Math.round(Math.max(12, Math.min(160, width * 0.085)))
    readonly property int columns: Math.max(1, Math.min(8, Math.floor((width - 2 * sideInset - 16) / 122)))
    property int preferredColumn: -1
    onColumnsChanged: preferredColumn = -1
    onNavigationAppsChanged: selectedAppIndex = Math.min(selectedAppIndex, Math.max(0, navigationApps.length - 1))
    readonly property int cellHeight: 108
    readonly property int iconSize: 52
    property int selectedAppIndex: 0
    readonly property var navigationApps: root.recentApps.concat(root.sortedApps)
    readonly property var rowModel: root.buildRowModel(root.sortedApps, root.recentApps)

    function activateFirstApp() {
        root.preferredColumn = -1
        root.selectedAppIndex = 0
        Qt.callLater(() => appList.positionViewAtBeginning())
    }

    function navigationCell(navigationIndex) {
        for (let rowIndex = 0; rowIndex < root.rowModel.length; ++rowIndex) {
            const row = root.rowModel[rowIndex]
            if (row.type !== "apps")
                continue

            const offset = row.navigationOffset ?? -1
            const appCount = (row.apps ?? []).length
            if (navigationIndex >= offset && navigationIndex < offset + appCount)
                return { rowIndex: rowIndex, column: navigationIndex - offset }
        }
        return null
    }

    function revealSelection() {
        const cell = root.navigationCell(root.selectedAppIndex)
        if (cell)
            appList.positionViewAtIndex(cell.rowIndex, ListView.Contain)
    }

    function moveSelection(delta) {
        const count = root.navigationApps.length
        if (count === 0)
            return
        root.preferredColumn = -1
        root.selectedAppIndex = Math.max(0, Math.min(count - 1, root.selectedAppIndex + delta))
        Qt.callLater(root.revealSelection)
    }

    function moveVerticalSelection(direction) {
        const cell = root.navigationCell(root.selectedAppIndex)
        if (!cell)
            return

        for (let rowIndex = cell.rowIndex + direction;
                rowIndex >= 0 && rowIndex < root.rowModel.length;
                rowIndex += direction) {
            const row = root.rowModel[rowIndex]
            const apps = row.apps ?? []
            if (row.type !== "apps" || apps.length === 0)
                continue

            // Short alphabet groups are still reachable. Restore the preferred
            // column when the next row has enough icons.
            if (root.preferredColumn < 0) root.preferredColumn = cell.column
            root.selectedAppIndex = row.navigationOffset + Math.min(root.preferredColumn, apps.length - 1)
            Qt.callLater(root.revealSelection)
            return
        }

        if (direction < 0)
            root.returnToSearchAction?.()
    }

    function launchSelectedApp() {
        const app = root.navigationApps[root.selectedAppIndex]
        if (!app)
            return
        AppLaunch.launchDesktopEntry(app)
        root.appLaunched()
    }

    function handleKey(key) {
        if (contextMenu.visible) {
            if (key === Qt.Key_Escape) contextMenu.visible = false
            return true
        }
        if (key === Qt.Key_Right) {
            root.moveSelection(1)
        } else if (key === Qt.Key_Left) {
            root.moveSelection(-1)
        } else if (key === Qt.Key_Down) {
            root.moveVerticalSelection(1)
        } else if (key === Qt.Key_Up) {
            root.moveVerticalSelection(-1)
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            root.launchSelectedApp()
        } else if (key === Qt.Key_Escape) {
            root.closeAction?.()
        } else {
            return false
        }
        return true
    }

    // All apps sorted A-Z
    readonly property var sortedApps: {
        return AppSearch.list.slice().sort((a, b) => {
            const aName = (a?.name ?? "").toLowerCase()
            const bName = (b?.name ?? "").toLowerCase()
            return aName.localeCompare(bName)
        })
    }

    readonly property var recentApps: {
        const appsById = new Map(AppSearch.list.map(app => [String(app?.id ?? ""), app]))
        return Array.from(Persistent.states.drawer.recentAppIds ?? [])
            .map(id => appsById.get(id))
            .filter(app => app !== undefined)
            .slice(0, root.columns)
    }

    // Build recent apps first, followed by the complete A-Z application list.
    function buildRowModel(apps, recentApps) {
        const COLS = root.columns
        const rows = [
            { type: "section", label: Translation.tr("Recently used") },
            recentApps.length > 0
                ? { type: "apps", apps: recentApps.slice(0, COLS), navigationOffset: 0 }
                : { type: "emptyRecent" },
            { type: "section", label: Translation.tr("All applications") }
        ]
        let currentLetter = null
        let currentRow = []
        let currentRowOffset = recentApps.length
        let navigationIndex = recentApps.length

        for (const app of apps) {
            const firstChar = (app?.name ?? "").charAt(0).toUpperCase()
            const letter = /[A-Z]/.test(firstChar) ? firstChar : "#"

            if (letter !== currentLetter) {
                if (currentRow.length > 0) {
                    rows.push({ type: "apps", apps: currentRow.slice(), navigationOffset: currentRowOffset })
                    currentRow = []
                }
                rows.push({ type: "header", letter: letter })
                currentLetter = letter
            }

            if (currentRow.length === 0)
                currentRowOffset = navigationIndex
            currentRow.push(app)
            navigationIndex += 1
            if (currentRow.length >= COLS) {
                rows.push({ type: "apps", apps: currentRow.slice(), navigationOffset: currentRowOffset })
                currentRow = []
            }
        }
        if (currentRow.length > 0)
            rows.push({ type: "apps", apps: currentRow.slice(), navigationOffset: currentRowOffset })

        return rows
    }

    // Click-outside dismiss overlay — sits above the app grid but below the menu
    MouseArea {
        anchors.fill: parent
        visible: contextMenu.visible
        z: 99
        acceptedButtons: Qt.AllButtons
        onClicked: contextMenu.visible = false
    }

    // Context menu — content lives inside the background Rectangle so the
    // rounded corners correctly contain everything (DesktopContextMenu pattern)
    Item {
        id: contextMenu
        visible: false
        z: 100
        property var targetApp: null

        width: menuBackground.width
        height: menuBackground.height

        Rectangle {
            id: menuBackground
            width: 180
            height: menuItems.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Qt.rgba(Appearance.colors.colLayer1.r,
                           Appearance.colors.colLayer1.g,
                           Appearance.colors.colLayer1.b, 1.0)
            border.color: Qt.rgba(1, 1, 1, 0.08)
            border.width: 1
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.45)
                shadowBlur: 0.25
                shadowVerticalOffset: 8
            }

            ColumnLayout {
                id: menuItems
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    topMargin: 8
                    leftMargin: 8
                    rightMargin: 8
                }
                spacing: 2

                // Open
                Item {
                    implicitHeight: 34
                    Layout.fillWidth: true
                    Rectangle {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: openHover.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 8
                        IconImage {
                            source: Quickshell.iconPath("document-open")
                            implicitSize: 16
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text {
                            text: Translation.tr("Open")
                            color: Appearance.colors.colOnLayer1
                            font.pixelSize: 13
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }
                    MouseArea {
                        id: openHover
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            contextMenu.visible = false
                            AppLaunch.launchDesktopEntry(contextMenu.targetApp)
                            root.appLaunched()
                        }
                    }
                }

                // Separator
                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.1)
                }

                // Delete
                Item {
                    implicitHeight: 34
                    Layout.fillWidth: true
                    Rectangle {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: deleteHover.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 8
                        IconImage {
                            source: Quickshell.iconPath("user-trash")
                            implicitSize: 16
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text {
                            text: Translation.tr("Uninstall…")
                            color: Appearance.m3colors.m3error
                            font.pixelSize: 13
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }
                    MouseArea {
                        id: deleteHover
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            contextMenu.visible = false
                            const app = contextMenu.targetApp
                            if (!app) return
                            const exec = (app.command ?? [])[0] ?? ""
                            const innerCmd = `pkg=$(pacman -Qoq "$(which '${StringUtils.shellSingleQuoteEscape(exec)}')\" 2>/dev/null); sudo pacman -Rns \"$pkg\"; echo; read -p 'Done. Press Enter.'`
                            Quickshell.execDetached(["bash", "-c", `${Config.options.apps.terminal} -e bash -c '${StringUtils.shellSingleQuoteEscape(innerCmd)}'`])
                            root.appLaunched()
                        }
                    }
                }
            }
        }
    }

    // Frosted glass panel — rounded top corners, squared-off at screen bottom, gaps on sides.
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: root.sideInset
        anchors.rightMargin: root.sideInset
        topLeftRadius: Appearance.rounding.large
        topRightRadius: Appearance.rounding.large
        color: Qt.alpha(Appearance.m3colors.m3surfaceContainer, 0.97)
        border.width: 1
        border.color: Appearance.m3colors.m3outlineVariant
        anchors.bottomMargin: -1
    }

    ListView {
        id: appList
        anchors {
            fill: parent
            leftMargin: root.sideInset + 8
            rightMargin: root.sideInset + 8
            topMargin: 12
            bottomMargin: 12
        }
        clip: true
        // Reusing delegates backed by this JavaScript row model can crash Qt's
        // QML model bridge when the drawer is exposed. Keep delegates stable.
        reuseItems: false
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        model: root.rowModel

        delegate: Item {
            id: rowItem
            required property var modelData
            required property int index
            width: appList.width
            height: rowItem.modelData.type === "header" || rowItem.modelData.type === "section"
                ? 48
                : rowItem.modelData.type === "emptyRecent" ? 56 : root.cellHeight

            // Section header — pill badge + horizontal rule
            RowLayout {
                visible: rowItem.modelData.type === "header" || rowItem.modelData.type === "section"
                anchors {
                    left: parent.left
                    right: parent.right
                    leftMargin: 4
                    rightMargin: 4
                    verticalCenter: parent.verticalCenter
                }
                spacing: 10

                Rectangle {
                    implicitWidth: headerLabel.implicitWidth + 20
                    implicitHeight: headerLabel.implicitHeight + 12
                    radius: height / 2
                    color: Appearance.colors.colPrimaryContainer

                    Text {
                        id: headerLabel
                        anchors.centerIn: parent
                        text: rowItem.modelData.type === "header"
                            ? (rowItem.modelData.letter ?? "")
                            : (rowItem.modelData.label ?? "")
                        color: Appearance.colors.colOnPrimaryContainer
                        font.pixelSize: Appearance.font.pixelSize.small + 2
                        font.weight: Font.Bold
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Appearance.colors.colOnSurfaceVariant
                    opacity: 0.2
                }
            }

            Text {
                visible: rowItem.modelData.type === "emptyRecent"
                anchors.centerIn: parent
                width: parent.width - 16
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Applications you launch will appear here")
                color: Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                opacity: 0.75
            }

            // Apps row
            Row {
                visible: rowItem.modelData.type === "apps"
                anchors.fill: parent
                spacing: 0

                Repeater {
                    model: rowItem.modelData.type === "apps" ? (rowItem.modelData.apps ?? []) : []
                    delegate: Item {
                        id: appCell
                        required property var modelData
                        required property int index
                        property var app: appCell.modelData
                        readonly property int navigationIndex: (rowItem.modelData.navigationOffset ?? 0) + appCell.index
                        readonly property bool selected: appCell.navigationIndex === root.selectedAppIndex
                        width: appList.width / root.columns
                        height: root.cellHeight
                        Accessible.role: Accessible.Button
                        Accessible.name: appCell.app?.name ?? ""
                        Accessible.selected: appCell.selected

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 6
                            radius: Appearance.rounding.normal
                            color: appCell.selected
                                ? Appearance.colors.colPrimary
                                : appArea.containsMouse
                                ? Qt.rgba(
                                    Appearance.colors.colPrimary.r,
                                    Appearance.colors.colPrimary.g,
                                    Appearance.colors.colPrimary.b,
                                    0.12
                                  )
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 120 } }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4

                            IconImage {
                                Layout.alignment: Qt.AlignHCenter
                                source: AppSearch.resolvedIconPath(appCell.app?.icon ?? "")
                                implicitSize: root.iconSize
                                scale: appArea.containsMouse ? 1.08 : 1.0
                                Behavior on scale {
                                    NumberAnimation { duration: Appearance.reduceMotion ? 0 : 120; easing.type: Easing.OutCubic }
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: (appList.width / root.columns) - 16
                                text: appCell.app?.name ?? ""
                                textFormat: Text.PlainText
                                color: appCell.selected
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.small - 1
                                font.weight: appCell.selected ? Font.DemiBold : Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                            }
                        }

                        MouseArea {
                            id: appArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // Scrolling the list under a stationary pointer must
                            // not take the selection away from the keyboard.
                            onPositionChanged: if (containsMouse) {
                                root.preferredColumn = -1
                                root.selectedAppIndex = appCell.navigationIndex
                            }
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    contextMenu.targetApp = appCell.app
                                    const pos = appCell.mapToItem(root, mouse.x, mouse.y)
                                    contextMenu.x = Math.min(pos.x, root.width - contextMenu.width - 4)
                                    contextMenu.y = Math.min(pos.y, root.height - contextMenu.height - 4)
                                    contextMenu.visible = true
                                } else {
                                    AppLaunch.launchDesktopEntry(appCell.app)
                                    root.appLaunched()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
