pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "news_stories.js" as Stories

Rectangle {
    id: root

    property bool panelActive: false
    property bool expanded: false
    property bool editing: false
    signal showAll()

    readonly property bool demand: panelActive && visible && SidebarNews.enabled
    readonly property var channels: Stories.channels(SidebarNews.items)
    property string selectedFeed: ""
    readonly property var articles: SidebarNews.enabled && !editing
        ? Stories.select(SidebarNews.items, expanded, selectedFeed) : []
    readonly property bool hasErrors: SidebarNews.error.length > 0 || SidebarNews.feedStates.some(feed => feed.error)
    readonly property real updated: Math.max(0, ...SidebarNews.feedStates.map(feed => feed.updated || 0))

    implicitHeight: body.implicitHeight + 16
    radius: Appearance.rounding.normal
    color: Appearance.m3colors.darkmode ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")

    function syncDemand() {
        if (demand) SidebarNews.acquire(root);
        else SidebarNews.release(root);
    }
    onDemandChanged: syncDemand()
    Component.onCompleted: syncDemand()
    Component.onDestruction: SidebarNews.release(root)
    onChannelsChanged: if (!channels.includes(selectedFeed)) selectedFeed = ""

    function channelName(url) {
        if (!url) return Translation.tr("All");
        if (url === SidebarNews.defaultFeeds[0]) return Translation.tr("UK");
        if (url === SidebarNews.defaultFeeds[1]) return Translation.tr("Technology");
        const name = SidebarNews.items.find(item => item.feed === url)?.source;
        if (name && !SidebarNews.items.some(item => item.feed !== url && item.source === name)) return name;
        return Translation.tr("Feed %1").arg(channels.indexOf(url) + 1);
    }

    function dateCaption(value) {
        const date = new Date(value);
        if (!value || !Number.isFinite(date.getTime())) return "";
        return date.toLocaleString(Translation.locale, Translation.locale.name.startsWith("de") ? "d. MMM HH:mm" : "d MMM HH:mm");
    }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            spacing: 4
            MaterialSymbol {
                text: "newspaper"
                iconSize: 21
                color: Appearance.colors.colPrimary
            }
            SidebarSectionTitle {
                objectName: "newsTitle"
                text: root.editing ? Translation.tr("Manage feeds") : Translation.tr("Headlines")
            }
            SidebarActionButton {
                objectName: "newsRefresh"
                iconOnly: true
                actionStyle: "text"
                iconName: "refresh"
                buttonText: Translation.tr("Refresh")
                visible: !root.editing && SidebarNews.enabled && SidebarNews.feeds.length > 0
                enabled: root.demand && !SidebarNews.busy
                onClicked: SidebarNews.refresh(true)
            }
            SidebarActionButton {
                objectName: "newsConfigure"
                actionStyle: "text"
                iconOnly: root.editing || root.width < 285
                iconName: root.editing ? "close" : "rss_feed"
                buttonText: root.editing ? Translation.tr("Close editor") : Translation.tr("Feeds")
                onClicked: root.editing = !root.editing
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 4
            visible: root.expanded && !root.editing && SidebarNews.enabled && root.channels.length > 1
            Repeater {
                model: [""].concat(root.channels)
                delegate: SidebarActionButton {
                    required property string modelData
                    required property int index
                    objectName: "newsFeedFilter_" + index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: Math.min(implicitWidth, 150)
                    implicitHeight: 36
                    horizontalPadding: 10
                    actionStyle: toggled ? "tonal" : "row"
                    toggled: root.selectedFeed === modelData
                    buttonText: root.channelName(modelData)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: toggled
                    onClicked: root.selectedFeed = modelData
                }
            }
        }

        Item {
            id: newsBusyBar
            visible: SidebarNews.busy && SidebarNews.enabled && !root.editing
            Layout.fillWidth: true
            Layout.topMargin: 2
            Layout.bottomMargin: 2
            implicitHeight: 3
            clip: true
            property real phase: 0
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
            NumberAnimation on phase {
                from: 0; to: 1; duration: 1150; loops: Animation.Infinite
                running: newsBusyBar.animating
                easing.type: Easing.InOutCubic
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
            }
            Rectangle {
                height: parent.height
                radius: height / 2
                color: Appearance.colors.colPrimary
                width: Appearance.reduceMotion
                    ? parent.width * 0.45
                    : parent.width * (0.24 + 0.22 * Math.sin(newsBusyBar.phase * Math.PI))
                x: Appearance.reduceMotion
                    ? (parent.width - width) / 2
                    : -width + newsBusyBar.phase * (parent.width + width)
            }
        }

        SidebarDetail {
            Layout.margins: 6
            visible: !root.editing && (!SidebarNews.enabled || SidebarNews.busy || !root.articles.length && !root.hasErrors)
            text: !SidebarNews.enabled ? Translation.tr("Headlines hidden · use Feeds to restore")
                : !SidebarNews.feeds.length ? Translation.tr("Add a feed to see headlines.")
                : SidebarNews.busy ? Translation.tr("Updating…")
                : Translation.tr("No headlines available yet. Refresh or check your feeds.")
        }

        ColumnLayout {
            id: newsSkeleton
            visible: SidebarNews.busy && SidebarNews.enabled && !root.editing && root.articles.length === 0
            Layout.fillWidth: true
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            spacing: 10
            property real pulseOpacity: 0.68
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
            SequentialAnimation on pulseOpacity {
                running: newsSkeleton.animating
                loops: Animation.Infinite
                NumberAnimation { from: 0.4; to: 0.82; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.82; to: 0.4; duration: 900; easing.type: Easing.InOutSine }
            }
            Repeater {
                model: 3
                delegate: RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 11
                            radius: 5.5
                            color: Appearance.colors.colLayer1
                            opacity: newsSkeleton.animating ? newsSkeleton.pulseOpacity : 0.6
                        }
                        Rectangle {
                            Layout.preferredWidth: Math.max(80, parent.width * 0.65)
                            Layout.preferredHeight: 10
                            radius: 5
                            color: Appearance.colors.colLayer1
                            opacity: newsSkeleton.animating ? newsSkeleton.pulseOpacity * 0.82 : 0.5
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 68
                        Layout.preferredHeight: 46
                        radius: 10
                        color: Appearance.colors.colLayer1
                        opacity: newsSkeleton.animating ? newsSkeleton.pulseOpacity * 0.9 : 0.55
                    }
                }
            }
        }

        SidebarDetail {
            objectName: "newsErrors"
            Layout.margins: 6
            visible: root.hasErrors && (SidebarNews.enabled || root.editing)
            color: Appearance.colors.colPrimary
            text: [Translation.tr(SidebarNews.error)].concat(SidebarNews.feedStates.filter(feed => feed.error)
                .map(feed => feed.url.replace(/^https:\/\//, "").split("/")[0] + " · " + Translation.tr(feed.error)
                    + (feed.updated ? Translation.tr(" · showing last good headlines") : ""))).filter(Boolean).join("\n")
        }

        Repeater {
            model: root.articles
            delegate: SidebarActionButton {
                id: headline
                required property var modelData
                required property int index
                objectName: "newsHeadline_" + index
                actionStyle: "row"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                horizontalPadding: 8
                verticalPadding: 9
                implicitHeight: contentItem.implicitHeight + 2 * verticalPadding
                Accessible.name: modelData.title + ", " + metadata.text
                onClicked: SidebarNews.openArticle(modelData.url)

                Rectangle {
                    visible: headline.index > 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    y: -2
                    height: 1
                    color: Appearance.m3colors.m3outlineVariant
                    opacity: 0.55
                }
                contentItem: RowLayout {
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 4
                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: headline.modelData.title
                            textFormat: Text.PlainText
                            font.pixelSize: root.expanded ? 16 : 14
                            font.weight: root.expanded ? Font.DemiBold : Font.Medium
                            color: Appearance.m3colors.m3onSurface
                            wrapMode: Text.Wrap
                            maximumLineCount: root.expanded ? 10 : 3
                            elide: Text.ElideRight
                        }
                        SidebarDetail {
                            id: metadata
                            font.pixelSize: 12
                            text: [headline.modelData.source || "RSS", root.dateCaption(headline.modelData.published),
                                headline.modelData.stale ? Translation.tr("Cached") : ""].filter(Boolean).join("  ·  ")
                        }
                    }
                    Item {
                        objectName: "newsPreview_" + headline.index
                        Layout.preferredWidth: root.expanded && root.width >= 320 ? 94 : 72
                        Layout.preferredHeight: root.expanded && root.width >= 320 ? 74 : 54
                        visible: articleImage.status === Image.Ready && root.width >= 260
                        clip: true
                        Image {
                            id: articleImage
                            objectName: "newsImage_" + headline.index
                            anchors.fill: parent
                            source: Stories.previewPath(headline.modelData.image)
                            asynchronous: true
                            cache: false
                            sourceSize: Qt.size(256, 160)
                            fillMode: Image.PreserveAspectCrop
                            Accessible.ignored: true
                            layer.enabled: true
                            layer.effect: OpacityMask {
                                maskSource: Rectangle {
                                    width: articleImage.width
                                    height: articleImage.height
                                    radius: Appearance.rounding.small
                                }
                            }
                        }
                    }
                }
            }
        }

        SidebarActionButton {
            objectName: "newsShowAll"
            Layout.fillWidth: true
            visible: !root.expanded && !root.editing && SidebarNews.enabled && root.articles.length < SidebarNews.items.length
            actionStyle: "text"
            iconName: "arrow_forward"
            buttonText: Translation.tr("Show all %1").arg(SidebarNews.items.length)
            onClicked: root.showAll()
        }

        SidebarDetail {
            visible: root.expanded && !root.editing && SidebarNews.enabled && !SidebarNews.busy && root.updated > 0
            Layout.margins: 6
            text: Translation.tr("Updated %1").arg(root.dateCaption(root.updated * 1000))
            font.pixelSize: 12
        }

        // The outer page scrolls. Keeping one scroll surface makes the editor
        // reachable with a wheel or keyboard even on a short display.
        ColumnLayout {
            visible: root.editing
            Layout.fillWidth: true
            Layout.margins: 6
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                SidebarSectionTitle { text: Translation.tr("Show headlines") }
                StyledSwitch {
                    objectName: "newsEnabled"
                    Accessible.name: Translation.tr("Show headlines")
                    checked: SidebarNews.enabled
                    onClicked: SidebarNews.save({enabled: checked})
                }
            }
            SidebarDetail {
                text: Translation.tr("Up to two public HTTPS RSS/Atom feeds. Fetched only while this panel is open and cached for 15 minutes.")
            }
            Repeater {
                model: SidebarNews.feeds
                delegate: ColumnLayout {
                    id: entry
                    required property string modelData
                    required property int index
                    readonly property var feedState: SidebarNews.feedStates.find(feed => feed.url === modelData)
                    Layout.fillWidth: true
                    spacing: 5
                    SidebarDetail {
                        text: Translation.tr("Feed %1").arg(entry.index + 1) + (entry.feedState?.updated
                            ? "  ·  " + Translation.tr("Updated %1").arg(root.dateCaption(entry.feedState.updated * 1000)) : "")
                    }
                    SidebarFeedField {
                        id: feedURL
                        objectName: "newsFeed_" + entry.index
                        text: entry.modelData
                        Accessible.name: Translation.tr("Feed %1").arg(entry.index + 1)
                        onAccepted: SidebarNews.setFeed(entry.index, text)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        SidebarActionButton {
                            objectName: "newsSave_" + entry.index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            actionStyle: "tonal"
                            iconName: "save"
                            buttonText: Translation.tr("Save")
                            enabled: feedURL.text.trim() !== entry.modelData
                            onClicked: SidebarNews.setFeed(entry.index, feedURL.text)
                        }
                        SidebarActionButton {
                            objectName: "newsRemove_" + entry.index
                            actionStyle: "text"
                            iconOnly: root.width < 286
                            iconName: "delete"
                            buttonText: Translation.tr("Remove")
                            onClicked: SidebarNews.removeFeed(entry.index)
                        }
                    }
                }
            }
            RowLayout {
                visible: SidebarNews.feeds.length < 2
                Layout.fillWidth: true
                SidebarFeedField {
                    id: newURL
                    objectName: "newsAddURL"
                    Accessible.name: Translation.tr("Add feed")
                    onAccepted: if (SidebarNews.setFeed(-1, text)) clear()
                }
                SidebarActionButton {
                    objectName: "newsAdd"
                    iconOnly: true
                    iconName: "add"
                    buttonText: Translation.tr("Add feed")
                    enabled: newURL.text.trim().length > 0
                    onClicked: if (SidebarNews.setFeed(-1, newURL.text)) newURL.clear()
                }
            }
            SidebarActionButton {
                objectName: "newsReset"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                actionStyle: "text"
                iconName: "restart_alt"
                buttonText: Translation.tr("Restore BBC feeds")
                onClicked: SidebarNews.reset()
            }
        }
    }
}
