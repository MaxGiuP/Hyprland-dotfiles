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
    readonly property var drafts: scopeRoot?.sidebarDrafts ?? ({})
    property bool quickToolsOpen: false
    property Item previousFocus: null
    readonly property bool toolsActive: currentSurface === "tools" && currentSubpage === ""
    property var pendingTaskView: null
    property bool restoring: false
    readonly property var customLinks: {
        const raw = Config.options?.desktopExpansion?.sidebar?.customLinks;
        if (!raw || typeof raw.length !== "number") return [];
        const items = [];
        for (let i = 0; i < raw.length; ++i) {
            const entry = raw[i];
            if (entry && entry.id && entry.title && entry.url) {
                items.push({
                    id: String(entry.id),
                    title: String(entry.title),
                    url: String(entry.url),
                    icon: String(entry.icon || "open_in_new"),
                    keywords: String(entry.keywords || ""),
                    external: true
                });
            }
        }
        return items;
    }
    readonly property var tools: [
        {id:"calculator", title:Translation.tr("Calculator"), icon:"calculate", inline:true},
        ...(translatorEnabled ? [{id:"translator", title:Translation.tr("Translator"), icon:"translate", shortcut:"Ctrl+T", inline:true}] : []),
        {id:"practice", title:Translation.tr("German practice"), icon:"school", shortcut:"Ctrl+G", keywords:"deutsch german vokabeln vocabulary flashcards", inline:true},
        {id:"kde-connect", title:Translation.tr("Phone Link"), icon:"phonelink", keywords:"phone link pixel google quick share messages photos find contacts kde connect", inline:true},
        {id:"finance", title:Translation.tr("Finance & IBKR"), icon:"currency_exchange", shortcut:"Ctrl+Shift+M", keywords:"ibkr fx currency converter options wheel crypto portfolio", inline:true},
        {id:"recall", title:Translation.tr("Screen recall"), icon:"history_edu", shortcut:"Ctrl+Shift+F", keywords:"ocr memory recall screenpipe search history manual", inline:true},
        {id:"clipboard", title:Translation.tr("Clipboard"), icon:"content_paste"},
        {id:"audio-scenes", title:Translation.tr("Audio scenes"), icon:"speaker_group"},
        {id:"equalizer", title:Translation.tr("Equalizer"), icon:"equalizer", keywords:"eq audio bass sound pipewire", page:"audio", sub:3},
        {id:"processes", title:Translation.tr("Processes"), icon:"monitoring", page:"system-tools", sub:0},
        {id:"vpn", title:Translation.tr("VPN"), icon:"vpn_key", page:"system-tools", sub:1},
        {id:"drives", title:Translation.tr("Drives"), icon:"hard_drive", page:"system-tools", sub:2},
        {id:"presets", title:Translation.tr("Desktop presets"), icon:"palette"},
        {id:"file-search", title:Translation.tr("File search"), icon:"folder_open"},
        {id:"focus-tools", title:Translation.tr("Focus tools"), icon:"timer"},
        {id:"bar-layout", title:Translation.tr("Bar layout"), icon:"view_quilt"},
        {id:"usage", title:Translation.tr("Usage & insights"), icon:"insights", keywords:"usage graphs telemetry analytics unused prune shortcuts"},
        {id:"settings", title:Translation.tr("Settings"), icon:"settings", page:"home"}
    ].filter(tool => tool.inline || tool.id === "settings" || SettingsCatalog.pages.some(page => page.id === (tool.page || tool.id)))
        .concat(customLinks)
    readonly property var sections: [
        {id:"agent", title:Translation.tr("Agent"), icon:"auto_awesome"},
        {id:"today", title:Translation.tr("Today"), icon:"today"},
        {id:"tasks", title:Translation.tr("Tasks"), icon:"checklist"},
        {id:"tools", title:Translation.tr("Tools"), icon:"grid_view"}
    ]
    readonly property string pageTitle: {
        const page = currentSubpage ? tools.find(tool => tool.id === currentSubpage) : sections.find(s => s.id === currentSurface);
        return page?.title ?? "";
    }
    SidebarNavigation { id: navigation; sidebarState: Persistent.states.sidebar }
    function restorePersistedTab() {
        if (!Persistent.ready || restoring) return;
        closeFinder(false);
        restoring = true;
        navigation.restore();
        if (navigation.subpage === "translator" && !translatorEnabled) navigation.back();
        if (navigation.subpage === "ai" && !aiEnabled) navigation.back();
        restoring = false;
    }
    function selectSurface(id) {
        if (id === "translator" && !translatorEnabled) return false;
        closeFinder(false);
        if (id === "translator" || id === "practice") {
            openTool(id);
            if (pageLoader.status === Loader.Ready) focusActiveItem();
            return true;
        }
        if (id === "events" || id === "activity") {
            openTaskView(id);
            return true;
        }
        if (id === "assist" || id === "agents" || id === "ai") {
            id = "agent";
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
    onCurrentSurfaceChanged: {
        closeFinder(false);
        if (currentSurface !== "tasks") pendingTaskView = null;
    }
    onCurrentSubpageChanged: closeFinder(false)
    onPanelActiveChanged: if (!panelActive) closeFinder(false)
    // A transient finder keeps the editor and its selection mounted until an
    // inline tool is chosen. Escape returns to exactly where the user was.
    function focusFinder() {
        if (toolsActive && pageLoader.status === Loader.Ready) {
            pageLoader.item.focusSearch();
        } else if (quickToolsOpen) {
            finder.item?.focusSearch();
        } else {
            previousFocus = root.Window.window?.activeFocusItem ?? null;
            quickToolsOpen = true;
        }
    }
    function closeFinder(restore) {
        if (!quickToolsOpen) return;
        quickToolsOpen = false;
        if (restore && previousFocus?.visible && previousFocus?.enabled)
            previousFocus.forceActiveFocus(Qt.ShortcutFocusReason);
        else if (restore) focusActiveItem();
        previousFocus = null;
    }
    function step(delta) { navigation.step(delta); }
    function cycleSurface(delta) {
        const list = navigation.surfaces;
        const idx = Math.max(0, list.indexOf(currentSurface));
        selectSurface(list[(idx + delta + list.length) % list.length]);
    }
    function focusActiveItem() {
        const item = quickToolsOpen ? finder.item : pageLoader.item;
        if (item?.focusActiveItem) item.focusActiveItem();
        else if (item?.forceActiveFocus) item.forceActiveFocus();
    }
    function openTool(id) {
        closeFinder(false);
        railFocusIndex = -1;
        if (id === "tasks") { openTaskView("board"); return; }
        const tool = tools.find(item => item.id === id);
        if (!tool) return;
        if (tool.url) { Qt.openUrlExternally(tool.url); return; }
        if (currentSubpage === id) focusActiveItem();
        else if (tool.inline) navigation.open("tools", id);
        else GlobalStates.openSettingsPage(tool.page || id, tool.sub ?? -1);
    }
    Component.onCompleted: Qt.callLater(restorePersistedTab)
    Connections { target: Persistent; function onReadyChanged() { root.restorePersistedTab(); } }
    Connections { target: Persistent.states.sidebar; function onLeftTabChanged() { root.restorePersistedTab(); } }
    Connections {
        target: GlobalStates
        function onSidebarLeftNavigationSerialChanged() {
            const requested = GlobalStates.sidebarLeftTabRequest;
            if (requested === "events" || requested === "activity") {
                root.selectSurface(requested);
            } else {
                root.restorePersistedTab();
            }
        }
    }
    onAiEnabledChanged: if (!aiEnabled && navigation.subpage === "ai") navigation.back()
    onTranslatorEnabledChanged: if (!translatorEnabled && navigation.subpage === "translator") navigation.back()
    Shortcut {
        sequence: "Ctrl+K"
        enabled: root.panelActive
        onActivated: root.focusFinder()
    }
    Shortcut {
        sequence: "Ctrl+T"
        enabled: root.panelActive && root.translatorEnabled
        onActivated: root.selectSurface("translator")
    }
    Shortcut {
        sequence: "Ctrl+G"
        enabled: root.panelActive
        onActivated: root.selectSurface("practice")
    }
    Shortcut {
        sequence: "Ctrl+Shift+M"
        enabled: root.panelActive
        onActivated: root.openTool("finance")
    }
    Shortcut {
        sequence: "Ctrl+Shift+F"
        enabled: root.panelActive
        onActivated: root.openTool("recall")
    }
    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape && (root.quickToolsOpen || root.currentSubpage !== ""))
            event.accepted = true;
    }
    Keys.onPressed: event => {
        if (event.modifiers === Qt.ControlModifier && [Qt.Key_PageUp, Qt.Key_PageDown].includes(event.key)) {
            root.cycleSurface(event.key === Qt.Key_PageDown ? 1 : -1);
            event.accepted = true;
        } else if (event.modifiers === Qt.ControlModifier && event.key === Qt.Key_Tab) {
            root.cycleSurface(1);
            event.accepted = true;
        } else if (event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier) && (event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab)) {
            root.cycleSurface(-1);
            event.accepted = true;
        } else if (event.matches(StandardKey.Find) && root.quickToolsOpen) {
            root.focusFinder();
            event.accepted = true;
        } else if (event.matches(StandardKey.Find) && pageLoader.item?.focusSearch) {
            pageLoader.item.focusSearch();
            event.accepted = true;
        } else if ((event.modifiers === Qt.AltModifier && event.key === Qt.Key_Left || event.key === Qt.Key_Escape) && (root.currentSubpage || root.quickToolsOpen)) {
            root.railFocusIndex = -1;
            if (root.quickToolsOpen) root.closeFinder(true);
            else navigation.back();
            event.accepted = true;
        }
    }
    readonly property bool railFocused: sections.some((s, i) => destinations.itemAt(i)?.activeFocus ?? false)
    property int railFocusIndex: -1
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(Appearance.colors.colLayer0.r, Appearance.colors.colLayer0.g, Appearance.colors.colLayer0.b, 1)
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
                    badgeCount: (modelData.id === "agent" && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                        ? AgentProcessMonitor.effectiveWorkingAgents
                        : 0
                    badgeHighlight: (modelData.id === "agent" && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                        ? (AgentProcessMonitor.effectiveNearlyFinishedCount > 0)
                        : false
                    readonly property string shortcutLabel: "Ctrl+" + (index + 1)
                    Accessible.description: shortcutLabel
                    StyledToolTip {
                        text: buttonText + "  ·  " + shortcutLabel
                    }
                    Shortcut {
                        sequence: "Ctrl+" + (index + 1)
                        enabled: root.panelActive
                        onActivated: root.selectSurface(modelData.id)
                    }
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
                visible: root.currentSubpage !== "" && !root.quickToolsOpen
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
                text: root.quickToolsOpen ? Translation.tr("Tools") : root.pageTitle
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3onSurface
                elide: Text.ElideRight
            }
            SidebarActionButton {
                objectName: "toggleToolSearch"
                visible: root.toolsActive || root.quickToolsOpen || root.width >= (root.currentSubpage ? 425 : 350)
                enabled: pageLoader.status === Loader.Ready
                actionStyle: "row"
                iconOnly: true
                iconName: "search"
                toggled: root.quickToolsOpen || (root.toolsActive && (pageLoader.item?.searchOpen ?? false))
                buttonText: Translation.tr("Search tools…") + " (Ctrl+K)"
                onClicked: {
                    if (root.quickToolsOpen) root.closeFinder(true);
                    else if (root.toolsActive) pageLoader.item.toggleSearch();
                    else root.focusFinder();
                }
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
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65)
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Always-on Live Agents & Running Processes Telemetry Strip + Expandable Drawer
                Loader {
                    id: agentProcessBarLoader
                    objectName: "agentProcessBarLoader"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    active: typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor !== null
                    asynchronous: true
                    source: active ? Qt.resolvedUrl("SidebarAgentProcessBar.qml") : ""
                    onLoaded: {
                        if (item) {
                            item.panelActive = Qt.binding(() => root.panelActive);
                        }
                    }
                }

                // Pinned Cross-Tab Live Voice & Transcript Strip when browsing other Left Sidebar tabs
                Rectangle {
                    objectName: "crossTabLiveVoiceStrip"
                    visible: QuickAgent.liveVoiceActive && (root.currentSurface !== "agent" || root.currentSubpage !== "" || root.quickToolsOpen)
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 40
                    color: Appearance.colors.colTertiaryContainer

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        RippleButton {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: 30
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnTertiaryContainer, 0.90)
                            onClicked: {
                                root.closeFinder(false);
                                if (root.currentSubpage !== "") {
                                    navigation.back();
                                }
                                root.selectSurface("agent");
                            }

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 6

                                MaterialSymbol {
                                    text: QuickAgent.liveMicMuted ? "mic_off" : "graphic_eq"
                                    fill: 1
                                    iconSize: 16
                                    color: Appearance.colors.colOnTertiaryContainer
                                }

                                StyledText {
                                    text: QuickAgent.liveCallDurationText
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnTertiaryContainer
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: QuickAgent.voicePartialText.length > 0
                                        ? `${QuickAgent.voicePartialText}▍`
                                        : (QuickAgent.speaking && QuickAgent.liveAssistantPreview.length > 0
                                            ? QuickAgent.liveAssistantPreview
                                            : (QuickAgent.lastTranscribedText.length > 0
                                                ? QuickAgent.lastTranscribedText
                                                : Translation.tr("Gemini 4 Live active · Tap to view")))
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnTertiaryContainer
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    visible: typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && AgentProcessMonitor.effectiveWorkingAgents > 0
                                    implicitHeight: 22
                                    implicitWidth: crossTabAgentTxt.implicitWidth + 10
                                    radius: 11
                                    color: Appearance.colors.colPrimaryContainer

                                    StyledText {
                                        id: crossTabAgentTxt
                                        anchors.centerIn: parent
                                        text: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                            ? `⚙ ${AgentProcessMonitor.effectiveWorkingAgents}`
                                            : ""
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 26
                            implicitHeight: 26
                            buttonRadius: 13
                            colBackground: ColorUtils.transparentize(Appearance.colors.colOnTertiaryContainer, 0.88)
                            colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnTertiaryContainer, 0.78)
                            onClicked: QuickAgent.toggleLiveMute()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: QuickAgent.liveMicMuted ? "mic_off" : "mic"
                                iconSize: 15
                                color: Appearance.colors.colOnTertiaryContainer
                            }
                            StyledToolTip {
                                text: QuickAgent.liveMicMuted ? Translation.tr("Unmute Live Voice") : Translation.tr("Mute Live Voice")
                            }
                        }

                        RippleButton {
                            implicitWidth: 26
                            implicitHeight: 26
                            buttonRadius: 13
                            colBackground: Appearance.colors.colErrorContainer
                            colBackgroundHover: Appearance.colors.colErrorContainer
                            onClicked: QuickAgent.stopLiveVoice()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "call_end"
                                fill: 1
                                iconSize: 15
                                color: Appearance.colors.colOnErrorContainer
                            }
                            StyledToolTip {
                                text: Translation.tr("End Live Voice")
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Item {
                        id: sidebarPageLoadingSkeleton
                        objectName: "sidebarPageLoadingSkeleton"
                        anchors.fill: parent
                        z: 2
                        visible: !root.quickToolsOpen
                            && (pageLoader.status === Loader.Loading
                                || (pageLoader.item !== null && pageLoader.item.status === Loader.Loading))
                        property real pulseOpacity: 0.72
                        readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion

                        SequentialAnimation on pulseOpacity {
                            running: sidebarPageLoadingSkeleton.animating
                            loops: Animation.Infinite
                            NumberAnimation { from: 0.45; to: 0.85; duration: 900; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.85; to: 0.45; duration: 900; easing.type: Easing.InOutSine }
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
                                running: sidebarPageLoadingSkeleton.animating
                                easing.type: Easing.InOutCubic
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
                            }
                            Rectangle {
                                height: parent.height
                                radius: height / 2
                                color: Appearance.colors.colPrimary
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
                            anchors.margins: 14
                            anchors.topMargin: 18
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: root.pageTitle.length > 0
                                MaterialSymbol {
                                    text: "hourglass_top"
                                    iconSize: 18
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Loading %1…").arg(root.pageTitle)
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }
                            }

                            Repeater {
                                model: 3
                                delegate: Rectangle {
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: index === 0 ? 92 : 76
                                    radius: 16
                                    color: Appearance.colors.colLayer1
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8
                                        Rectangle {
                                            Layout.preferredWidth: Math.max(72, parent.width * (index === 0 ? 0.46 : 0.36))
                                            Layout.preferredHeight: 12
                                            radius: 6
                                            color: Appearance.colors.colLayer2
                                            opacity: sidebarPageLoadingSkeleton.animating ? sidebarPageLoadingSkeleton.pulseOpacity : 0.65
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 9
                                            radius: 4.5
                                            color: Appearance.colors.colLayer2
                                            opacity: sidebarPageLoadingSkeleton.animating ? sidebarPageLoadingSkeleton.pulseOpacity * 0.85 : 0.55
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: Math.max(96, parent.width * (index % 2 === 0 ? 0.72 : 0.55))
                                            Layout.preferredHeight: 9
                                            radius: 4.5
                                            color: Appearance.colors.colLayer2
                                            opacity: sidebarPageLoadingSkeleton.animating ? sidebarPageLoadingSkeleton.pulseOpacity * 0.75 : 0.5
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        id: pageLoader
                        readonly property bool animatePage: !Appearance.reduceMotion && root.panelActive && visible
                        onAnimatePageChanged: if (!animatePage && pageEnter.running) pageEnter.complete()
                        transform: Translate { y: (1 - pageLoader.opacity) * 8 }
                        objectName: "sidebarPageLoader"
                        anchors.fill: parent
                        asynchronous: true
                        visible: !root.quickToolsOpen
                        sourceComponent: {
                            if (root.currentSubpage === "practice") return practicePage;
                            if (root.currentSubpage === "calculator") return calculatorPage;
                            if (root.currentSubpage === "translator" && root.translatorEnabled) return translatorPage;
                            if (root.currentSubpage === "kde-connect") return kdePage;
                            if (root.currentSubpage === "finance") return financePage;
                            if (root.currentSubpage === "recall") return recallPage;
                            if (root.currentSurface === "agent") return agentPage;
                            if (root.currentSurface === "today") return todayPage;
                            if (root.currentSurface === "tasks") return tasksPage;
                            return toolsPage;
                        }
                        onLoaded: {
                            root.applyTaskView();
                            if (animatePage) pageEnter.restart();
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
                            from: 0.35
                            to: 1
                            duration: 155
                            easing.type: Easing.OutCubic
                        }
                    }
                    Loader {
                        id: finder
                        anchors.fill: parent
                        active: root.quickToolsOpen
                        sourceComponent: toolsPage
                        onLoaded: item.focusSearch()
                    }
                }
            }
        }
    }

    Component {
        id: agentPage
        VoiceAgentPage {}
    }
    Component {
        id: todayPage
        TodayPage {
            quickDraft: root.drafts.today ?? ""
            onQuickDraftChanged: root.drafts.today = quickDraft
            panelActive: root.panelActive
            onOpenTool: id => root.openTool(id)
            onOpenEvents: eventItem => root.openTaskView("events", eventItem)
        }
    }
    Component {
        id: tasksPage
        TaskBoardPage {
            quickDraft: root.drafts.tasks ?? ""
            onQuickDraftChanged: root.drafts.tasks = quickDraft
        }
    }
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
    Component {
        id: translatorPage
        Translator {
            id: translator
            saveFeedback: StudyDeck.feedback
            onSavePhrase: (source, translated, fromLang, toLang) => StudyDeck.savePhrase(source, translated, fromLang, toLang)
            onOpenPractice: root.selectSurface("practice")
            Component.onCompleted: if (root.drafts.translator) restore(root.drafts.translator)
            Component.onDestruction: if (root?.drafts) root.drafts.translator = translator.snapshot()
        }
    }
    Component {
        id: practicePage
        StudyPage { onOpenTranslator: root.selectSurface("translator") }
    }
    Component { id: kdePage; KdeConnect {} }
    Component {
        id: financePage
        Loader {
            anchors.fill: parent
            asynchronous: true
            source: Qt.resolvedUrl("FinanceDesk.qml")
        }
    }
    Component {
        id: recallPage
        Loader {
            anchors.fill: parent
            asynchronous: true
            source: Qt.resolvedUrl("ScreenRecallPage.qml")
            onLoaded: if (item && item.scopeRoot !== undefined) item.scopeRoot = root.scopeRoot
        }
    }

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
                tool.title.toLowerCase().includes(query) || tool.id.includes(query) || tool.keywords?.includes(query)) : root.tools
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
                if (root.quickToolsOpen) return root.closeFinder(true);
                if (!searchOpen) return focusSearch();
                searchOpen = false;
                search.clear();
                focusActiveItem();
            }
            function move(index, key) {
                const columns = toolGrid.columns;
                let next = index;
                if (key === Qt.Key_Home) next = 0;
                else if (key === Qt.Key_End) next = toolButtons.count - 1;
                else if (key === Qt.Key_Down) next = Math.min(index + columns, toolButtons.count - 1);
                else if (key === Qt.Key_Up) next = index - columns;
                else if (key === Qt.Key_Left && index % columns) --next;
                else if (key === Qt.Key_Right && (index + 1) % columns) ++next;
                else return false;
                if (next < 0 && searchOpen) focusSearch();
                else toolButtons.itemAt(next)?.forceActiveFocus(Qt.TabFocusReason);
                return true;
            }
            function reveal(button) {
                const top = button.mapToItem(contentItem, 0, 0).y;
                const bottom = top + button.height;
                if (top < contentItem.contentY) contentItem.contentY = top;
                else if (bottom > contentItem.contentY + availableHeight)
                    contentItem.contentY = bottom - availableHeight;
            }
            ColumnLayout {
                width: toolsView.availableWidth
                spacing: 8
                SidebarInput {
                    id: search
                    objectName: "toolsSearch"
                    // During filtering the result grid can briefly occupy y=0
                    // before its next layout pass. Keep the input clickable.
                    z: 1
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
                    id: toolGrid
                    Layout.fillWidth: true
                    columns: 3
                    uniformCellWidths: true
                    rowSpacing: 8
                    columnSpacing: 8
                    Repeater {
                        id: toolButtons
                        model: toolsView.matches
                        delegate: RippleButton {
                            id: toolTile
                            required property var modelData
                            required property int index
                            objectName: "tool_" + modelData.id
                            Layout.fillWidth: true
                            implicitHeight: 114
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colLayer1
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: root.openTool(modelData.id)
                            onActiveFocusChanged: if (activeFocus) toolsView.reveal(toolTile)
                            Keys.onPressed: event => {
                                if (event.modifiers === Qt.NoModifier)
                                    event.accepted = toolsView.move(index, event.key);
                            }

                            contentItem: Item {
                                anchors.fill: parent

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    spacing: 8

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 54
                                        height: 54
                                        radius: 18
                                        color: toolTile.modelData.inline
                                            ? Appearance.colors.colSecondaryContainer
                                            : Appearance.colors.colLayer2

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: toolTile.modelData.icon
                                            fill: 1
                                            iconSize: 30
                                            color: toolTile.modelData.inline
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnLayer1
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: toolTile.modelData.title
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnLayer1
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
