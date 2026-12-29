pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQml.Models
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root
    required property var screen
    property bool panelOpen: GlobalStates.overviewOpen
    property bool motionArmed: false
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property var toplevels: ToplevelManager.toplevels
    readonly property int workspacesShown: Config.options.overview.rows * Config.options.overview.columns
    readonly property int workspaceGroup: Math.floor(((monitor?.activeWorkspace?.id ?? 1) - 1) / workspacesShown)
    property bool monitorIsFocused: monitor !== null && Hyprland.focusedMonitor?.name == monitor.name
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var windowAddresses: HyprlandData.addresses
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)
    property real scale: Config.options.overview.scale
    property color activeBorderColor: Appearance.colors.colSecondary
    property alias windowQuery: windowSearch.query
    onWindowQueryChanged: windowFilter.text = windowQuery
    WindowSearchModel {
        id: windowSearch
        windows: root.windows
    }
    function searchWindows(text) { windowSearch.query = text; windowFilter.text = text; }
    function resetWindowSearch() { windowSearch.reset(); windowFilter.text = ""; }
    function activateSelectedWindow() {
        if (!windowSearch.selectedWindow) return;
        WindowActions.focus(windowSearch.selectedWindow.address);
        GlobalStates.overviewOpen = false;
    }
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() { if (!GlobalStates.overviewOpen) root.resetWindowSearch(); }
    }
    property var contextWindow: null
    readonly property int workspaceActionCount: workspaceMenu.count
    readonly property int monitorActionCount: monitorMenu.count
    readonly property var filteredWindows: windowSearch.results
    readonly property int selectedWindowIndex: windowSearch.selectedIndex
    function selectWindow(delta) { windowSearch.selectNext(delta); }
    Menu {
        id: windowMenu
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        palette.window: Appearance.m3colors.m3surfaceContainerHigh
        palette.windowText: Appearance.m3colors.m3onSurface
        palette.base: Appearance.m3colors.m3surfaceContainerHigh
        palette.text: Appearance.m3colors.m3onSurface
        palette.button: Appearance.m3colors.m3surfaceContainerHighest
        palette.buttonText: Appearance.m3colors.m3onSurface
        palette.highlight: Appearance.m3colors.m3secondaryContainer
        palette.highlightedText: Appearance.m3colors.m3onSecondaryContainer
        palette.mid: Appearance.m3colors.m3outlineVariant
        background: Rectangle {
            implicitWidth: 210
            radius: Appearance.rounding.small
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }
        MenuItem { text: Translation.tr("Focus"); onTriggered: { WindowActions.focus(root.contextWindow.address); GlobalStates.overviewOpen = false; } }
        Menu {
            id: workspaceMenu
            title: Translation.tr("Move to workspace")
            font: windowMenu.font
            palette: windowMenu.palette
            background: Rectangle {
                implicitWidth: 120
                radius: Appearance.rounding.small
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant
            }
            Instantiator {
                model: 20
                delegate: MenuItem {
                    required property int index
                    text: String(index + 1)
                    onTriggered: WindowActions.perform("workspace", root.contextWindow.address, index + 1)
                }
                onObjectAdded: (index, object) => workspaceMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => workspaceMenu.removeItem(object)
            }
        }
        Menu {
            id: monitorMenu
            title: Translation.tr("Move to monitor")
            font: windowMenu.font
            palette: windowMenu.palette
            background: Rectangle {
                implicitWidth: 160
                radius: Appearance.rounding.small
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant
            }
            Instantiator {
                model: HyprlandData.monitors
                delegate: MenuItem {
                    required property var modelData
                    text: modelData.name
                    onTriggered: WindowActions.perform("monitor", root.contextWindow.address, modelData.name)
                }
                onObjectAdded: (index, object) => monitorMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => monitorMenu.removeItem(object)
            }
        }
        MenuItem { text: root.contextWindow?.floating ? Translation.tr("Tile") : Translation.tr("Float"); onTriggered: WindowActions.perform(root.contextWindow.floating ? "tile" : "float", root.contextWindow.address) }
        MenuItem { text: Translation.tr("Toggle fullscreen"); onTriggered: WindowActions.perform("fullscreen", root.contextWindow.address) }
        MenuSeparator {}
        MenuItem { text: Translation.tr("Close window"); onTriggered: WindowActions.perform("close", root.contextWindow.address) }
    }

    property real workspaceImplicitWidth: {
        if (!monitor || !monitorData) return 1
        return (monitorData.transform % 2 === 1)
            ? ((monitor.height - monitorData.reserved[0] - monitorData.reserved[2]) * root.scale / monitor.scale)
            : ((monitor.width - monitorData.reserved[0] - monitorData.reserved[2]) * root.scale / monitor.scale)
    }
    property real workspaceImplicitHeight: {
        if (!monitor || !monitorData) return 1
        return (monitorData.transform % 2 === 1)
            ? ((monitor.width - monitorData.reserved[1] - monitorData.reserved[3]) * root.scale / monitor.scale)
            : ((monitor.height - monitorData.reserved[1] - monitorData.reserved[3]) * root.scale / monitor.scale)
    }
    property real largeWorkspaceRadius: Appearance.rounding.large
    property real smallWorkspaceRadius: Appearance.rounding.verysmall

    property real workspaceNumberMargin: 80
    property real workspaceNumberSize: 250 * monitor.scale
    property int workspaceZ: 0
    property int windowZ: 1
    property int windowDraggingZ: 99999
    property real workspaceSpacing: 5

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1

    implicitWidth: overviewBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: overviewBackground.implicitHeight + Appearance.sizes.elevationMargin * 2

    property Component windowComponent: OverviewWindow {}
    property list<OverviewWindow> windowWidgets: []
    
    function getWsRow(ws) {
        // 1-indexed workspace, 0-indexed row
        var normalRow = Math.floor((ws - 1) / Config.options.overview.columns) % Config.options.overview.rows;
        return (Config.options.overview.orderBottomUp ? Config.options.overview.rows - normalRow - 1 : normalRow);
    }
    function getWsColumn(ws) {
        // 1-indexed workspace, 0-indexed column
        var normalCol = (ws - 1) % Config.options.overview.columns;
        return (Config.options.overview.orderRightLeft ? Config.options.overview.columns - normalCol - 1 : normalCol);
    }
    function getWsInCell(ri, ci) {
        // 1-indexed workspace, 0-indexed row and column index
        return (Config.options.overview.orderBottomUp ? Config.options.overview.rows - ri - 1 : ri) * Config.options.overview.columns + (Config.options.overview.orderRightLeft ? Config.options.overview.columns - ci - 1 : ci) + 1
    }

    // Resolve a drop from the pointer coordinates instead of relying on
    // DropArea enter/exit events underneath the moving window preview.
    function workspaceAtPoint(item, x, y) {
        const point = item.mapToItem(workspaceColumnLayout, x, y)
        const columnStride = root.workspaceImplicitWidth + root.workspaceSpacing
        const rowStride = root.workspaceImplicitHeight + root.workspaceSpacing
        const column = Math.floor(point.x / columnStride)
        const row = Math.floor(point.y / rowStride)

        if (column < 0 || column >= Config.options.overview.columns
                || row < 0 || row >= Config.options.overview.rows)
            return -1
        if ((point.x - column * columnStride) > root.workspaceImplicitWidth
                || (point.y - row * rowStride) > root.workspaceImplicitHeight)
            return -1

        return root.workspaceGroup * root.workspacesShown + root.getWsInCell(row, column)
    }

    StyledRectangularShadow {
        target: overviewBackground
    }
    Rectangle { // Background
        id: overviewBackground
        property real padding: 10
        anchors.fill: parent
        anchors.margins: Appearance.sizes.elevationMargin

        implicitWidth: workspaceColumnLayout.implicitWidth + padding * 2
        implicitHeight: workspaceColumnLayout.implicitHeight + padding * 2 + 52 + (windowSearch.query ? 48 : 0)
        radius: root.largeWorkspaceRadius + padding
        color: Appearance.colors.colBackgroundSurfaceContainer

        ToolbarTextField {
            id: windowFilter
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 10 }
            height: 40
            placeholderText: Translation.tr("Filter windows by title or app · ↑↓ select · Enter focus")
            onTextChanged: windowSearch.query = text
            onAccepted: root.activateSelectedWindow()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) { windowSearch.selectNext(event.key === Qt.Key_Down ? 1 : -1); event.accepted = true; }
                else if (event.key === Qt.Key_Escape && text.length) { root.resetWindowSearch(); event.accepted = true; }
                else if (event.key === Qt.Key_Menu && windowSearch.selectedWindow) { root.contextWindow = windowSearch.selectedWindow; windowMenu.popup(); event.accepted = true; }
            }
        }
        ListView {
            id: windowResults
            anchors { top: windowFilter.bottom; left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10 }
            height: windowSearch.query ? 48 : 0
            visible: !!windowSearch.query
            orientation: ListView.Horizontal
            clip: true
            spacing: 6
            model: windowSearch.results
            currentIndex: windowSearch.selectedIndex
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                id: resultCard
                required property var modelData
                required property int index
                width: 240; height: 40; radius: Appearance.rounding.small
                color: index === windowSearch.selectedIndex ? Appearance.colors.colSecondaryContainer : Appearance.colors.colSurfaceContainerLow
                StyledText {
                    anchors { fill: parent; margins: 8 }
                    text: `${resultCard.modelData.title || resultCard.modelData.class} · ${resultCard.modelData.workspace?.id ?? "?"}`
                    elide: Text.ElideRight
                    color: resultCard.index === windowSearch.selectedIndex ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: event => {
                        if (event.button === Qt.RightButton) { root.contextWindow = resultCard.modelData; windowMenu.popup(resultCard); }
                        else if (event.button === Qt.MiddleButton) WindowActions.perform("close", resultCard.modelData.address);
                        else { WindowActions.focus(resultCard.modelData.address); GlobalStates.overviewOpen = false; }
                    }
                }
            }
            StyledText { anchors.centerIn: parent; visible: windowResults.count === 0; text: Translation.tr("No matching windows"); }
        }
        Column { // Workspaces
            id: workspaceColumnLayout

            z: root.workspaceZ
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 26 + (windowSearch.query ? 24 : 0)
            spacing: workspaceSpacing
            
            Repeater {
                model: Config.options.overview.rows
                delegate: Row {
                    id: row
                    required property int index
                    spacing: workspaceSpacing

                    Repeater { // Workspace repeater
                        model: Config.options.overview.columns
                        Rectangle { // Workspace
                            id: workspace
                            required property int index
                            property int colIndex: index
                            property int workspaceValue: root.workspaceGroup * root.workspacesShown + getWsInCell(row.index, colIndex)
                            property color defaultWorkspaceColor: Appearance.colors.colSurfaceContainerLow
                            property color hoveredWorkspaceColor: ColorUtils.mix(defaultWorkspaceColor, Appearance.colors.colLayer1Hover, 0.1)
                            property color hoveredBorderColor: Appearance.colors.colLayer2Hover
                            property bool hoveredWhileDragging: root.draggingFromWorkspace !== -1
                                && root.draggingTargetWorkspace === workspace.workspaceValue
                                && root.draggingFromWorkspace !== workspace.workspaceValue

                            implicitWidth: root.workspaceImplicitWidth
                            implicitHeight: root.workspaceImplicitHeight
                            color: hoveredWhileDragging ? hoveredWorkspaceColor : defaultWorkspaceColor
                            property bool workspaceAtLeft: colIndex === 0
                            property bool workspaceAtRight: colIndex === Config.options.overview.columns - 1
                            property bool workspaceAtTop: row.index === 0
                            property bool workspaceAtBottom: row.index === Config.options.overview.rows - 1
                            topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            border.width: 2
                            border.color: hoveredWhileDragging ? hoveredBorderColor : "transparent"

                            StyledText {
                                anchors.centerIn: parent
                                text: workspace.workspaceValue
                                font {
                                    pixelSize: root.workspaceNumberSize * root.scale
                                    weight: Font.DemiBold
                                    family: Appearance.font.family.expressive
                                }
                                color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.8)
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            MouseArea {
                                id: workspaceArea
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                onPressed: {
                                    if (root.draggingTargetWorkspace === -1) {
                                        GlobalStates.overviewOpen = false
                                        HyprlandDispatch.dispatch(`workspace ${workspace.workspaceValue}`)
                                    }
                                }
                            }

                        }
                    }
                }
            }
        }

        Item { // Windows & focused workspace indicator
            id: windowSpace
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 26 + (windowSearch.query ? 24 : 0)
            implicitWidth: workspaceColumnLayout.implicitWidth
            implicitHeight: workspaceColumnLayout.implicitHeight

            Repeater { // Window repeater
                model: ScriptModel {
                    values: {
                        // console.log(JSON.stringify(ToplevelManager.toplevels.values.map(t => t), null, 2))
                        return ToplevelManager.toplevels.values.filter((toplevel) => {
                            const address = `0x${toplevel.HyprlandToplevel?.address}`
                            var win = windowByAddress[address]
                            const inWorkspaceGroup = (root.workspaceGroup * root.workspacesShown < win?.workspace?.id && win?.workspace?.id <= (root.workspaceGroup + 1) * root.workspacesShown)
                            return inWorkspaceGroup;
                        })
                    }
                }
                delegate: OverviewWindow {
                    id: window
                    required property var modelData
                    panelOpen: root.panelOpen
                    animateLayout: root.motionArmed && !Appearance.reduceMotion
                    property int monitorId: windowData?.monitor
                    property var monitor: HyprlandData.monitors.find(m => m.id == monitorId)
                    property var address: `0x${modelData.HyprlandToplevel.address}`
                    property int pendingWorkspaceId: -1
                    property int effectiveWorkspaceId: pendingWorkspaceId > 0
                        ? pendingWorkspaceId : (windowData?.workspace?.id ?? 1)
                    visible: !windowSearch.query || windowSearch.results.some(w => w.address === address)
                    hovered: dragArea.containsMouse || (!!windowSearch.query && windowSearch.selectedWindow?.address === address)
                    toplevel: modelData
                    monitorData: this.monitor
                    scale: root.scale
                    widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor.id)
                    windowData: windowByAddress[address]

                    property bool atInitPosition: (initX == x && initY == y)
                    property bool didDrag: false

                    // Offset on the canvas
                    property int workspaceColIndex: getWsColumn(effectiveWorkspaceId)
                    property int workspaceRowIndex: getWsRow(effectiveWorkspaceId)
                    xOffset: (root.workspaceImplicitWidth + workspaceSpacing) * workspaceColIndex
                    yOffset: (root.workspaceImplicitHeight + workspaceSpacing) * workspaceRowIndex
                    property real xWithinWorkspaceWidget: Math.max((windowData?.at[0] - (monitor?.x ?? 0) - monitorData?.reserved[0]) * root.scale, 0)
                    property real yWithinWorkspaceWidget: Math.max((windowData?.at[1] - (monitor?.y ?? 0) - monitorData?.reserved[1]) * root.scale, 0)

                    // Radius
                    property real minRadius: Appearance.rounding.small
                    property bool workspaceAtLeft: workspaceColIndex === 0
                    property bool workspaceAtRight: workspaceColIndex === Config.options.overview.columns - 1
                    property bool workspaceAtTop: workspaceRowIndex === 0
                    property bool workspaceAtBottom: workspaceRowIndex === Config.options.overview.rows - 1
                    property bool workspaceAtTopLeft: (workspaceAtLeft && workspaceAtTop) 
                    property bool workspaceAtTopRight: (workspaceAtRight && workspaceAtTop) 
                    property bool workspaceAtBottomLeft: (workspaceAtLeft && workspaceAtBottom) 
                    property bool workspaceAtBottomRight: (workspaceAtRight && workspaceAtBottom) 
                    property real distanceFromLeftEdge: xWithinWorkspaceWidget
                    property real distanceFromRightEdge: root.workspaceImplicitWidth - (xWithinWorkspaceWidget + targetWindowWidth)
                    property real distanceFromTopEdge: yWithinWorkspaceWidget
                    property real distanceFromBottomEdge: root.workspaceImplicitHeight - (yWithinWorkspaceWidget + targetWindowHeight)
                    property real distanceFromTopLeftCorner: Math.max(distanceFromLeftEdge, distanceFromTopEdge)
                    property real distanceFromTopRightCorner: Math.max(distanceFromRightEdge, distanceFromTopEdge)
                    property real distanceFromBottomLeftCorner: Math.max(distanceFromLeftEdge, distanceFromBottomEdge)
                    property real distanceFromBottomRightCorner: Math.max(distanceFromRightEdge, distanceFromBottomEdge)
                    topLeftRadius: Math.max((workspaceAtTopLeft ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromTopLeftCorner, minRadius)
                    topRightRadius: Math.max((workspaceAtTopRight ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromTopRightCorner, minRadius)
                    bottomLeftRadius: Math.max((workspaceAtBottomLeft ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromBottomLeftCorner, minRadius)
                    bottomRightRadius: Math.max((workspaceAtBottomRight ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromBottomRightCorner, minRadius)

                    Timer {
                        id: updateWindowPosition
                        interval: Config.options.hacks.arbitraryRaceConditionDelay
                        repeat: false
                        running: false
                        onTriggered: {
                            window.x = Qt.binding(() => Math.round(window.initX))
                            window.y = Qt.binding(() => Math.round(window.initY))
                        }
                    }

                    Timer {
                        id: pendingWorkspaceTimeout
                        interval: 1500
                        repeat: false
                        onTriggered: {
                            window.pendingWorkspaceId = -1
                            HyprlandData.updateWindowList()
                            updateWindowPosition.restart()
                        }
                    }

                    onWindowDataChanged: {
                        if (pendingWorkspaceId > 0 && windowData?.workspace?.id === pendingWorkspaceId) {
                            pendingWorkspaceId = -1
                            pendingWorkspaceTimeout.stop()
                        }
                        if (!window.Drag.active)
                            updateWindowPosition.restart()
                    }

                    z: Drag.active ? root.windowDraggingZ : (root.windowZ + windowData?.floating)
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        drag.target: parent
                        onPressed: (mouse) => {
                            if (mouse.button !== Qt.LeftButton) return;
                            root.draggingFromWorkspace = windowData?.workspace.id
                            root.draggingTargetWorkspace = root.draggingFromWorkspace
                            window.didDrag = false
                            window.pressed = true
                            window.Drag.source = window
                            window.Drag.hotSpot.x = mouse.x
                            window.Drag.hotSpot.y = mouse.y
                        }
                        onPositionChanged: (mouse) => {
                            if (!drag.active)
                                return
                            window.didDrag = true
                            window.Drag.active = true
                            root.draggingTargetWorkspace = root.workspaceAtPoint(dragArea, mouse.x, mouse.y)
                        }
                        onReleased: (mouse) => {
                            if (mouse.button !== Qt.LeftButton) return;
                            const pointerWorkspace = root.workspaceAtPoint(dragArea, mouse.x, mouse.y)
                            const targetWorkspace = pointerWorkspace !== -1
                                ? pointerWorkspace : root.draggingTargetWorkspace
                            const sourceWorkspace = Number(windowData?.workspace?.id ?? -1)
                            const address = String(window.windowData?.address ?? "")
                            window.pressed = false
                            window.Drag.active = false
                            root.draggingFromWorkspace = -1
                            root.draggingTargetWorkspace = -1
                            if (window.didDrag && targetWorkspace !== -1
                                    && targetWorkspace !== sourceWorkspace
                                    && /^0x[0-9a-f]+$/i.test(address)) {
                                window.pendingWorkspaceId = targetWorkspace
                                pendingWorkspaceTimeout.restart()
                                HyprlandDispatch.dispatch(`movetoworkspacesilent ${targetWorkspace}, address:${address}`)
                                HyprlandData.updateWindowList()
                                updateWindowPosition.restart()
                            }
                            else if (window.didDrag) {
                                if (!window.windowData.floating) {
                                    updateWindowPosition.restart()
                                    return
                                }
                                const percentageX = Math.round((window.x - xOffset) / root.workspaceImplicitWidth * 100)
                                const percentageY = Math.round((window.y - yOffset) / root.workspaceImplicitHeight * 100)
                                HyprlandDispatch.dispatch(`movewindowpixel exact ${percentageX}% ${percentageY}%, address:${window.windowData?.address}`)
                                updateWindowPosition.restart()
                            }
                        }
                        onCanceled: {
                            window.pressed = false
                            window.Drag.active = false
                            root.draggingFromWorkspace = -1
                            root.draggingTargetWorkspace = -1
                            updateWindowPosition.restart()
                        }
                        onClicked: (event) => {
                            if (!windowData) return;

                            if (window.didDrag) {
                                event.accepted = true
                                return
                            }

                            if (event.button === Qt.RightButton) {
                                root.contextWindow = windowData;
                                const point = dragArea.mapToItem(root, event.x, event.y);
                                windowMenu.popup(root, point.x, point.y);
                                event.accepted = true;
                            } else if (event.button === Qt.LeftButton) {
                                GlobalStates.overviewOpen = false
                                WindowActions.focus(windowData.address)
                                event.accepted = true
                            } else if (event.button === Qt.MiddleButton) {
                                WindowActions.perform("close", windowData.address)
                                event.accepted = true
                            }
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: dragArea.containsMouse && !window.Drag.active
                            text: `${windowData?.title}\n[${windowData?.class}] ${windowData?.xwayland ? "[XWayland] " : ""}`
                        }
                    }
                }
            }

            Rectangle { // Focused workspace indicator
                id: focusedWorkspaceIndicator
                property int rowIndex: getWsRow(monitor?.activeWorkspace?.id ?? 1)
                property int colIndex: getWsColumn(monitor?.activeWorkspace?.id ?? 1)
                x: (root.workspaceImplicitWidth + workspaceSpacing) * colIndex
                y: (root.workspaceImplicitHeight + workspaceSpacing) * rowIndex
                z: root.windowZ
                width: root.workspaceImplicitWidth
                height: root.workspaceImplicitHeight
                color: "transparent"
                property bool workspaceAtLeft: colIndex === 0
                property bool workspaceAtRight: colIndex === Config.options.overview.columns - 1
                property bool workspaceAtTop: rowIndex === 0
                property bool workspaceAtBottom: rowIndex === Config.options.overview.rows - 1
                topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                border.width: 2
                border.color: root.activeBorderColor
                Behavior on x {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on y {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on topLeftRadius {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on topRightRadius {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomLeftRadius {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomRightRadius {
                    enabled: root.motionArmed && !Appearance.reduceMotion
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
            }
        }
    }
}
