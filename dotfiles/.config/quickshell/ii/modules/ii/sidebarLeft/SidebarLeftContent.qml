import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Item {
    id: root
    required property var scopeRoot
    readonly property bool panelActive: (scopeRoot?.panelActive ?? false) && visible
    Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
    Material.accent: Appearance.colors.colPrimary
    Material.background: Appearance.colors.colLayer0
    Material.foreground: Appearance.m3colors.m3onSurface
    anchors.fill: parent
    readonly property bool aiEnabled: (Config.options?.policies?.ai ?? 1) !== 0
    readonly property bool translatorEnabled: Config.options?.sidebar?.translator?.enable ?? false
    readonly property string currentSurface: navigation.surface
    readonly property string currentSubpage: navigation.subpage
    readonly property bool compact: width < 560 || height < 370
    property var pendingTaskView: null
    property bool restoring: false
    readonly property var tools: [
        {id:"calculator", title:Translation.tr("Calculator"), icon:"calculate", inline:true},
        ...(translatorEnabled ? [{id:"translator", title:Translation.tr("Translator"), icon:"translate", inline:true}] : []),
        {id:"kde-connect", title:Translation.tr("KDE Connect"), icon:"devices", inline:true},
        {id:"clipboard", title:Translation.tr("Clipboard"), icon:"content_paste"},
        {id:"audio-scenes", title:Translation.tr("Audio scenes"), icon:"speaker_group"},
        {id:"processes", title:Translation.tr("Processes"), icon:"monitoring", page:"system-tools", sub:0},
        {id:"vpn", title:Translation.tr("VPN"), icon:"vpn_key", page:"system-tools", sub:1},
        {id:"drives", title:Translation.tr("Drives"), icon:"hard_drive", page:"system-tools", sub:2},
        {id:"presets", title:Translation.tr("Desktop presets"), icon:"palette"},
        {id:"file-search", title:Translation.tr("File search"), icon:"folder_open"},
        {id:"focus-tools", title:Translation.tr("Focus tools"), icon:"timer"},
        {id:"bar-layout", title:Translation.tr("Bar layout"), icon:"view_quilt"},
        {id:"settings", title:Translation.tr("Settings"), icon:"settings", page:"home"}
    ].filter(tool => tool.inline || tool.id === "settings" || SettingsCatalog.pages.some(page => page.id === (tool.page || tool.id)))
    readonly property var sections: [
        {id:"today", title:Translation.tr("Today"), icon:"today"},
        {id:"tasks", title:Translation.tr("Tasks"), icon:"checklist"},
        {id:"news", title:Translation.tr("News"), icon:"newspaper"},
        {id:"tools", title:Translation.tr("Tools"), icon:"grid_view"},
        {id:"assist", title:Translation.tr("Assist"), icon:"assistant"}
    ]
    readonly property string pageTitle: {
        if (currentSubpage === "agents") return Translation.tr("Agent desk");
        if (currentSubpage === "ai") return Translation.tr("AI workspace");
        const page = currentSubpage ? tools.find(tool => tool.id === currentSubpage) : sections.find(s => s.id === currentSurface);
        return page?.title ?? "";
    }
    SidebarNavigation { id: navigation; sidebarState: Persistent.states.sidebar }
    function restorePersistedTab() {
        if (!Persistent.ready || restoring) return;
        restoring = true;
        navigation.restore();
        if (navigation.subpage === "translator" && !translatorEnabled) navigation.back();
        if (navigation.subpage === "ai" && !aiEnabled) navigation.back();
        restoring = false;
    }
    function selectSurface(id) {
        if (id === "events" || id === "activity") {
            openTaskView(id);
            return true;
        }
        if (!navigation.surfaces.includes(id)) return false;
        railFocusIndex = -1;
        pendingTaskView = null;
        navigation.select(id);
        if (pageLoader.status === Loader.Ready) root.focusActiveItem();
        return true;
    }
    function openTaskView(tab, eventItem = null) {
        railFocusIndex = -1;
        pendingTaskView = { tab, eventItem };
        navigation.select("tasks");
        if (pageLoader.status === Loader.Ready) applyTaskView();
    }
    function applyTaskView() {
        if (pendingTaskView && pageLoader.item?.showTab) {
            pageLoader.item.showTab(pendingTaskView.tab, pendingTaskView.eventItem);
            pendingTaskView = null;
        }
    }
    onCurrentSurfaceChanged: if (currentSurface !== "tasks") pendingTaskView = null
    function step(delta) { navigation.step(delta); }
    function focusActiveItem() {
        const item = pageLoader.item;
        if (item?.focusActiveItem) item.focusActiveItem();
        else if (item?.forceActiveFocus) item.forceActiveFocus();
    }
    function openTool(id) {
        railFocusIndex = -1;
        if (id === "tasks") { openTaskView("board"); return; }
        const tool = tools.find(item => item.id === id);
        if (!tool) return;
        if (tool.inline) navigation.open("tools", id);
        else GlobalStates.openSettingsPage(tool.page || id, tool.sub ?? -1);
    }
    Component.onCompleted: Qt.callLater(restorePersistedTab)
    Connections { target: Persistent; function onReadyChanged() { root.restorePersistedTab(); } }
    Connections { target: Persistent.states.sidebar; function onLeftTabChanged() { root.restorePersistedTab(); } }
    onAiEnabledChanged: if (!aiEnabled && navigation.subpage === "ai") navigation.back()
    onTranslatorEnabledChanged: if (!translatorEnabled && navigation.subpage === "translator") navigation.back()
    Keys.onPressed: event => {
        if (event.modifiers === Qt.ControlModifier && [Qt.Key_PageUp, Qt.Key_PageDown].includes(event.key)) {
            root.step(event.key === Qt.Key_PageDown ? 1 : -1);
            event.accepted = true;
        } else if (event.matches(StandardKey.Find) && pageLoader.item?.focusSearch) {
            pageLoader.item.focusSearch();
            event.accepted = true;
        } else if (event.modifiers === Qt.AltModifier && event.key === Qt.Key_Left && root.currentSubpage) {
            root.railFocusIndex = -1;
            navigation.back();
            event.accepted = true;
        }
    }
    readonly property bool railFocused: sections.some((s, i) => destinations.itemAt(i)?.activeFocus ?? false)
    property int railFocusIndex: -1
    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colLayer0
        radius: Appearance.rounding.normal
    }
    GridLayout {
        anchors.fill: parent
        anchors.margins: 8
        columns: root.compact ? 1 : 2
        columnSpacing: 8
        rowSpacing: 6
        GridLayout {
            objectName: "sidebarNavigationRail"
            Layout.column: 0
            Layout.row: root.compact ? 1 : 0
            Layout.rowSpan: root.compact ? 1 : 2
            columns: root.compact ? root.sections.length : 1
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: root.compact
            Layout.preferredWidth: root.compact ? root.width - 16 : 68
            uniformCellWidths: true
            rowSpacing: 4
            columnSpacing: 2
            Repeater {
                id: destinations
                model: root.sections
                delegate: SidebarRailDestination {
                    required property var modelData
                    required property int index
                    objectName: "nav_" + modelData.id
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    horizontal: root.compact
                    buttonText: modelData.title
                    iconName: modelData.icon
                    selected: root.currentSurface === modelData.id
                    onClicked: root.selectSurface(modelData.id)
                    onStepRequested: delta => {
                        const next = Math.max(0, Math.min(destinations.count - 1, index + delta));
                        root.railFocusIndex = next;
                        navigation.select(destinations.model[next].id);
                        destinations.itemAt(next).forceActiveFocus(Qt.TabFocusReason);
                    }
                }
            }
        }
        RowLayout {
            Layout.column: root.compact ? 0 : 1
            Layout.row: 0
            Layout.fillWidth: true
            Layout.leftMargin: root.currentSubpage ? 0 : 10
            Layout.minimumWidth: 0
            spacing: 2
            SidebarActionButton {
                objectName: "sidebarBack"
                visible: root.currentSubpage !== ""
                actionStyle: "text"
                iconOnly: true
                iconName: "arrow_back"
                buttonText: Translation.tr("Back") + " (Alt+←)"
                onClicked: {
                    root.railFocusIndex = -1;
                    navigation.back();
                }
            }
            StyledText {
                objectName: "sidebarTitle"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.pageTitle
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3onSurface
                elide: Text.ElideRight
            }
            SidebarActionButton {
                objectName: "toggleToolSearch"
                visible: root.currentSurface === "tools" && !root.currentSubpage
                enabled: pageLoader.status === Loader.Ready
                actionStyle: "row"
                iconOnly: true
                iconName: "search"
                toggled: visible && (pageLoader.item?.searchOpen ?? false)
                buttonText: Translation.tr("Search") + " (Ctrl+F)"
                onClicked: pageLoader.item.toggleSearch()
            }
            SidebarActionButton {
                objectName: "sidebarPin"
                iconOnly: true
                actionStyle: "row"
                iconName: "push_pin"
                toggled: root.scopeRoot.pin
                buttonText: (toggled ? Translation.tr("Unpin") : Translation.tr("Pin")) + " (Ctrl+P)"
                onClicked: root.scopeRoot.togglePin()
            }
            SidebarActionButton {
                objectName: "sidebarExtend"
                iconOnly: true
                actionStyle: "row"
                iconName: root.scopeRoot.extend ? "close_fullscreen" : "open_in_full"
                buttonText: (root.scopeRoot.extend ? Translation.tr("Collapse") : Translation.tr("Expand")) + " (Ctrl+O)"
                onClicked: root.scopeRoot.toggleExtend()
            }
            SidebarActionButton {
                objectName: "sidebarDetach"
                iconOnly: true
                actionStyle: "row"
                iconName: "open_in_new"
                toggled: root.scopeRoot.detach
                buttonText: (toggled ? Translation.tr("Dock") : Translation.tr("Detach")) + " (Ctrl+D)"
                onClicked: root.scopeRoot.toggleDetach()
            }
        }
        Rectangle {
            Layout.column: root.compact ? 0 : 1
            Layout.row: root.compact ? 2 : 1
            Layout.minimumWidth: 0
            Layout.minimumHeight: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            clip: true
            Loader {
                id: pageLoader
                objectName: "sidebarPageLoader"
                anchors.fill: parent
                asynchronous: true
                sourceComponent: {
                    if (root.currentSubpage === "calculator") return calculatorPage;
                    if (root.currentSubpage === "translator" && root.translatorEnabled) return translatorPage;
                    if (root.currentSubpage === "kde-connect") return kdePage;
                    if (root.currentSubpage === "agents") return agentsPage;
                    if (root.currentSubpage === "ai" && root.aiEnabled) return aiPage;
                    if (root.currentSurface === "today") return todayPage;
                    if (root.currentSurface === "tasks") return tasksPage;
                    if (root.currentSurface === "news") return newsPage;
                    if (root.currentSurface === "tools") return toolsPage;
                    return assistPage;
                }
                onLoaded: {
                    root.applyTaskView();
                    pageEnter.restart();
                    const requestedRailFocus = root.railFocusIndex;
                    root.railFocusIndex = -1;
                    if (root.panelActive) Qt.callLater(() => {
                        if (requestedRailFocus >= 0) destinations.itemAt(requestedRailFocus)?.forceActiveFocus(Qt.TabFocusReason);
                        else root.focusActiveItem();
                    });
                }
                NumberAnimation {
                    id: pageEnter
                    target: pageLoader
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Appearance.reduceMotion ? 0 : 130
                    easing.type: Easing.OutQuad
                }
            }
        }
    }

    Component {
        id: todayPage
        TodayPage {
            panelActive: root.panelActive
            onOpenTool: id => root.openTool(id)
            onOpenNews: root.selectSurface("news")
            onOpenEvents: eventItem => root.openTaskView("events", eventItem)
        }
    }
    Component {
        id: newsPage
        ScrollView {
            id: newsView
            contentWidth: availableWidth
            clip: true
            padding: 12
            SidebarNewsCard {
                objectName: "sidebarNews"
                width: newsView.availableWidth
                expanded: true
                panelActive: root.panelActive
            }
        }
    }
    Component { id: tasksPage; TaskBoardPage {} }
    Component {
        id: calculatorPage
        Calculator {
            id: sidebarCalculator
            Component.onCompleted: {
                if (root.scopeRoot?.calculatorState)
                    sidebarCalculator.restore(root.scopeRoot.calculatorState);
            }
            Component.onDestruction: {
                const owner = root?.scopeRoot;
                if (owner && owner.calculatorState !== undefined)
                    owner.calculatorState = sidebarCalculator.snapshot();
            }
        }
    }
    Component { id: translatorPage; Translator {} }
    Component { id: kdePage; KdeConnect {} }
    Component { id: agentsPage; AgentDesk { scopeRoot: root.scopeRoot } }
    Component { id: aiPage; AiHarness {} }

    Component {
        id: toolsPage
        ScrollView {
            id: toolsView
            contentWidth: availableWidth
            clip: true
            padding: 12
            property bool searchOpen: false
            Keys.onShortcutOverride: event => {
                if (searchOpen && event.key === Qt.Key_Escape) event.accepted = true;
            }
            Keys.onEscapePressed: event => {
                event.accepted = searchOpen;
                if (searchOpen) toggleSearch();
            }
            readonly property string query: search.text.trim().toLowerCase()
            readonly property var matches: query ? root.tools.filter(tool =>
                tool.title.toLowerCase().includes(query) || tool.id.includes(query)) : root.tools
            function focusActiveItem() {
                if (searchOpen) search.forceActiveFocus();
                else toolButtons.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason);
            }
            function focusSearch() {
                searchOpen = true;
                contentItem.contentY = 0;
                search.forceActiveFocus(Qt.ShortcutFocusReason);
                search.selectAll();
            }
            function toggleSearch() {
                if (!searchOpen) return focusSearch();
                searchOpen = false;
                search.clear();
                focusActiveItem();
            }
            ColumnLayout {
                width: toolsView.availableWidth
                spacing: 8
                SidebarInput {
                    id: search
                    objectName: "toolsSearch"
                    visible: toolsView.searchOpen
                    iconName: "search"
                    placeholderText: Translation.tr("Search tools…")
                    onAccepted: if (toolsView.query && toolsView.matches.length) root.openTool(toolsView.matches[0].id)
                    Keys.onDownPressed: toolButtons.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason)
                }
                SidebarDetail {
                    objectName: "noMatchingTools"
                    visible: toolsView.matches.length === 0
                    text: Translation.tr("No matching tools")
                    horizontalAlignment: Text.AlignHCenter
                    Layout.topMargin: 12
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 530 ? 2 : 1
                    uniformCellWidths: true
                    rowSpacing: 5
                    columnSpacing: 6
                    Repeater {
                        id: toolButtons
                        model: toolsView.matches
                        delegate: SidebarLaunchRow {
                            required property var modelData
                            objectName: "tool_" + modelData.id
                            buttonText: modelData.title
                            iconName: modelData.icon
                            external: !modelData.inline
                            onClicked: root.openTool(modelData.id)
                        }
                    }
                }
            }
        }
    }
    Component {
        id: assistPage
        ScrollView {
            id: assistView
            contentWidth: availableWidth
            clip: true
            padding: 12
            function focusActiveItem() { agents.forceActiveFocus(Qt.TabFocusReason); }
            ColumnLayout {
                width: assistView.availableWidth
                spacing: 8
                SidebarLaunchRow {
                    id: agents
                    iconName: "smart_toy"
                    buttonText: Translation.tr("Agent desk")
                    subtitle: Translation.tr("Review active sessions and resume work")
                    onClicked: navigation.open("assist", "agents")
                }
                SidebarLaunchRow {
                    objectName: "assistantAi"
                    iconName: "chat"
                    visible: root.aiEnabled
                    buttonText: Translation.tr("AI workspace")
                    subtitle: Translation.tr("Start a chat or continue a conversation")
                    onClicked: navigation.open("assist", "ai")
                }
                StyledText {
                    visible: !root.aiEnabled
                    text: Translation.tr("AI is disabled by policy. Agent desk remains available.")
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
            }
        }
    }
}
