import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 760
    property int currentSubTab: 0
    readonly property var tabs: [
        { name: Translation.tr("AI & search"), icon: "neurology" },
        { name: Translation.tr("Integrations"), icon: "hub" },
        { name: Translation.tr("Data & performance"), icon: "memory" }
    ]

    readonly property var aiStylePresets: [
        {
            id: "concise",
            label: Translation.tr("Direct & concise"),
            icon: "bolt",
            prompt: "Be direct, concise, and technically accurate. Prefer short bullet points and concrete answers over long prose."
        },
        {
            id: "balanced",
            label: Translation.tr("Balanced"),
            icon: "balance",
            prompt: "Be helpful, clear, and well-structured. Match the depth of your answer to the question."
        },
        {
            id: "detailed",
            label: Translation.tr("Detailed"),
            icon: "menu_book",
            prompt: "Give thorough, step-by-step explanations with examples and reasoning."
        },
        {
            id: "study",
            label: Translation.tr("Study helper"),
            icon: "school",
            prompt: "Explain concepts clearly from first principles, highlight key mechanisms, and offer brief recap questions when helpful."
        }
    ]

    readonly property string activeAiStyleId: {
        const current = (Config.options.ai.systemPrompt ?? "").trim()
        const match = aiStylePresets.find(p => p.prompt === current)
        return match ? match.id : (current.length ? "custom" : "balanced")
    }

    readonly property var searchEngines: [
        { name: "Brave Search", url: "https://search.brave.com/search?q=" },
        { name: "Google", url: "https://www.google.com/search?q=" },
        { name: "DuckDuckGo", url: "https://duckduckgo.com/?q=" },
        { name: "Startpage", url: "https://www.startpage.com/sp/search?query=" },
        { name: "Kagi", url: "https://kagi.com/search?q=" },
        { name: "Ecosia", url: "https://www.ecosia.org/search?q=" },
        { name: "Perplexity", url: "https://www.perplexity.ai/search?q=" }
    ]

    readonly property int selectedSearchEngineIndex: {
        const current = (Config.options.search.engineBaseUrl ?? "").trim()
        const idx = searchEngines.findIndex(e => e.url === current)
        return idx >= 0 ? idx : searchEngines.length
    }

    readonly property var prefixChoices: ["/", ";", ":", "=", "$", "?", ">", "!", "@", "#", "~", "."]
    readonly property var prefixEntries: [
        { key: "action", icon: "bolt", label: Translation.tr("Action"), fallback: "/" },
        { key: "clipboard", icon: "content_paste", label: Translation.tr("Clipboard"), fallback: ";" },
        { key: "emojis", icon: "mood", label: Translation.tr("Emojis"), fallback: ":" },
        { key: "math", icon: "calculate", label: Translation.tr("Math"), fallback: "=" },
        { key: "shellCommand", icon: "terminal", label: Translation.tr("Shell command"), fallback: "$" },
        { key: "webSearch", icon: "travel_explore", label: Translation.tr("Web search"), fallback: "?" }
    ]

    readonly property var userAgentPresets: [
        {
            id: "chrome",
            label: Translation.tr("Chrome / Brave"),
            icon: "public",
            value: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
        },
        {
            id: "firefox",
            label: Translation.tr("Firefox"),
            icon: "language",
            value: "Mozilla/5.0 (X11; Linux x86_64; rv:132.0) Gecko/20100101 Firefox/132.0"
        },
        {
            id: "safari",
            label: Translation.tr("Safari"),
            icon: "explore",
            value: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        },
        {
            id: "default",
            label: Translation.tr("Minimal"),
            icon: "dns",
            value: "Quickshell/1.0"
        }
    ]

    readonly property string activeUserAgentId: {
        const current = (Config.options.networking.userAgent ?? "").trim()
        const match = userAgentPresets.find(p => p.value === current)
        return match ? match.id : "chrome"
    }

    function applySubTab(subTab, sectionId = "") {
        root.currentSubTab = Math.max(0, Math.min(subTab, root.tabs.length - 1))
        root.contentY = 0
    }

    function friendlyPath(path, emptyLabel) {
        if (!path || !path.trim().length)
            return emptyLabel
        const home = Quickshell.env("HOME") || ""
        return home && path.startsWith(home) ? "~" + path.slice(home.length) : path
    }

    FolderDialog {
        id: recordFolderDialog
        title: Translation.tr("Choose video recording folder")
        currentFolder: Config.options.screenRecord.savePath
            ? "file://" + Config.options.screenRecord.savePath
            : "file://" + (Quickshell.env("HOME") || "/")
        onAccepted: {
            const path = FileUtils.trimFileProtocol(selectedFolder.toString())
            if (path.length)
                Config.options.screenRecord.savePath = path
        }
    }

    FolderDialog {
        id: snipFolderDialog
        title: Translation.tr("Choose screenshot folder")
        currentFolder: Config.options.screenSnip.savePath
            ? "file://" + Config.options.screenSnip.savePath
            : "file://" + (Quickshell.env("HOME") || "/")
        onAccepted: {
            const path = FileUtils.trimFileProtocol(selectedFolder.toString())
            if (path.length)
                Config.options.screenSnip.savePath = path
        }
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentSubTab
        onCurrentIndexChanged: {
            root.currentSubTab = currentIndex
            root.contentY = 0
        }

        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 0
        icon: "neurology"
        title: Translation.tr("AI assistant")
        description: root.activeAiStyleId === "custom"
            ? Translation.tr("Using your custom instructions. Pick a preset below to switch styles.")
            : Translation.tr("Choose how the built-in AI assistant responds.")

        ConfigSelectionArray {
            currentValue: root.activeAiStyleId
            options: root.aiStylePresets.map(p => ({ displayName: p.label, icon: p.icon, value: p.id }))
            onSelected: newValue => {
                const preset = root.aiStylePresets.find(p => p.id === newValue)
                if (preset)
                    Config.options.ai.systemPrompt = preset.prompt
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 0
        icon: "search"
        title: Translation.tr("Search")

        ConfigSwitch {
            buttonIcon: "spellcheck"
            text: Translation.tr("Tolerate more typos (Levenshtein matching)")
            checked: Config.options.search.sloppy
            onCheckedChanged: Config.options.search.sloppy = checked
            StyledToolTip {
                text: Translation.tr("Better if you make frequent typos, though acronyms may match less accurately.")
            }
        }

        ContentSubsection {
            title: Translation.tr("Web search engine")

            StyledComboBox {
                Layout.fillWidth: true
                buttonIcon: "travel_explore"
                textRole: "name"
                model: root.searchEngines.concat([{ name: Translation.tr("Custom search engine"), url: "" }])
                currentIndex: root.selectedSearchEngineIndex
                onActivated: index => {
                    if (index < root.searchEngines.length)
                        Config.options.search.engineBaseUrl = root.searchEngines[index].url
                }
            }

            MaterialTextField {
                visible: root.selectedSearchEngineIndex === root.searchEngines.length
                Layout.fillWidth: true
                placeholderText: Translation.tr("Custom search URL ending with ?q=")
                text: Config.options.search.engineBaseUrl
                onEditingFinished: if (text.trim().length) Config.options.search.engineBaseUrl = text.trim()
            }
        }

        ContentSubsection {
            title: Translation.tr("Quick prefixes")
            tooltip: Translation.tr("Leading symbol typed in the launcher to jump straight into a search mode.")

            GridLayout {
                Layout.fillWidth: true
                columns: width > 540 ? 2 : 1
                columnSpacing: 16
                rowSpacing: 8

                Repeater {
                    model: root.prefixEntries
                    delegate: RowLayout {
                        id: prefixRow
                        required property var modelData
                        readonly property string currentPrefix: Config.options.search.prefix[modelData.key] || modelData.fallback
                        readonly property var choices: root.prefixChoices.indexOf(currentPrefix) >= 0
                            ? root.prefixChoices
                            : [currentPrefix].concat(root.prefixChoices)
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            text: prefixRow.modelData.icon
                            iconSize: 19
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: prefixRow.modelData.label
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }
                        StyledComboBox {
                            Layout.preferredWidth: 84
                            model: prefixRow.choices
                            currentIndex: Math.max(0, prefixRow.choices.indexOf(prefixRow.currentPrefix))
                            onActivated: index => Config.options.search.prefix[prefixRow.modelData.key] = prefixRow.choices[index]
                        }
                    }
                }
            }

            RippleButtonWithIcon {
                materialIcon: "restart_alt"
                mainText: Translation.tr("Reset prefixes to defaults")
                onClicked: {
                    for (const entry of root.prefixEntries)
                        Config.options.search.prefix[entry.key] = entry.fallback
                }
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 1
        icon: "music_cast"
        title: Translation.tr("Music recognition")

        ConfigSpinBox {
            icon: "timer_off"
            text: Translation.tr("Total duration timeout (s)")
            value: Config.options.musicRecognition.timeout
            from: 10
            to: 100
            stepSize: 2
            onValueChanged: Config.options.musicRecognition.timeout = value
        }
        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Polling interval (s)")
            value: Config.options.musicRecognition.interval
            from: 2
            to: 10
            stepSize: 1
            onValueChanged: Config.options.musicRecognition.interval = value
        }
    }

    ContentSection {
        visible: root.currentSubTab === 1
        icon: "cell_tower"
        title: Translation.tr("Networking")
        description: Translation.tr("Browser identity sent to online services such as weather and lookup providers.")

        ConfigSelectionArray {
            currentValue: root.activeUserAgentId
            options: root.userAgentPresets.map(p => ({ displayName: p.label, icon: p.icon, value: p.id }))
            onSelected: newValue => {
                const preset = root.userAgentPresets.find(p => p.id === newValue)
                if (preset)
                    Config.options.networking.userAgent = preset.value
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 1
        icon: "weather_mix"
        title: Translation.tr("Weather")

        ConfigSwitch {
            buttonIcon: "check"
            text: Translation.tr("Enable weather")
            checked: Config.options.bar.weather.enable
            onCheckedChanged: Config.options.bar.weather.enable = checked
        }
        ConfigRow {
            ConfigSwitch {
                buttonIcon: "assistant_navigation"
                text: Translation.tr("Use automatic location (GPS)")
                checked: Config.options.bar.weather.enableGPS
                onCheckedChanged: Config.options.bar.weather.enableGPS = checked
            }
            ConfigSwitch {
                buttonIcon: "thermometer"
                text: Translation.tr("Use Fahrenheit")
                checked: Config.options.bar.weather.useUSCS
                onCheckedChanged: Config.options.bar.weather.useUSCS = checked
                StyledToolTip { text: Translation.tr("It may take a few seconds to update") }
            }
        }

        MaterialTextField {
            visible: !Config.options.bar.weather.enableGPS
            Layout.fillWidth: true
            placeholderText: Translation.tr("City name, e.g. Abingdon")
            text: Config.options.bar.weather.city
            onEditingFinished: Config.options.bar.weather.city = text.trim()
        }

        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Refresh interval (minutes)")
            value: Config.options.bar.weather.fetchInterval
            from: 5
            to: 50
            stepSize: 5
            onValueChanged: Config.options.bar.weather.fetchInterval = value
        }
    }

    ContentSection {
        visible: root.currentSubTab === 2
        icon: "memory"
        title: Translation.tr("Resources")

        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Polling interval (ms)")
            value: Config.options.resources.updateInterval
            from: 100
            to: 10000
            stepSize: 100
            onValueChanged: Config.options.resources.updateInterval = value
        }
    }

    ContentSection {
        visible: root.currentSubTab === 2
        icon: "folder"
        title: Translation.tr("Save folders")

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: recordRow.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            RowLayout {
                id: recordRow
                anchors { fill: parent; leftMargin: 14; rightMargin: 8; topMargin: 8; bottomMargin: 8 }
                spacing: 10

                MaterialSymbol { text: "videocam"; iconSize: 20; color: Appearance.colors.colOnLayer2 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("Screen recordings")
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: root.friendlyPath(Config.options.screenRecord.savePath, Translation.tr("Default videos folder"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                RippleButtonWithIcon {
                    materialIcon: "folder_open"
                    mainText: Translation.tr("Choose folder")
                    onClicked: recordFolderDialog.open()
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: snipRow.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            RowLayout {
                id: snipRow
                anchors { fill: parent; leftMargin: 14; rightMargin: 8; topMargin: 8; bottomMargin: 8 }
                spacing: 10

                MaterialSymbol { text: "screenshot_region"; iconSize: 20; color: Appearance.colors.colOnLayer2 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("Screenshots")
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: root.friendlyPath(Config.options.screenSnip.savePath, Translation.tr("Copy to clipboard only"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                RippleButtonWithIcon {
                    visible: (Config.options.screenSnip.savePath ?? "").length > 0
                    mainText: ""
                    materialIcon: "close"
                    Accessible.name: Translation.tr("Copy to clipboard only")
                    onClicked: Config.options.screenSnip.savePath = ""
                    StyledToolTip { text: Translation.tr("Don't save to disk (clipboard only)") }
                }
                RippleButtonWithIcon {
                    materialIcon: "folder_open"
                    mainText: Translation.tr("Choose folder")
                    onClicked: snipFolderDialog.open()
                }
            }
        }
    }
}
