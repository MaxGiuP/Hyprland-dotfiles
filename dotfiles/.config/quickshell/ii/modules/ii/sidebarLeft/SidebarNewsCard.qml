import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    // Parent MUST bind to the actual open panel state, not merely page existence.
    property bool panelActive: false
    property bool editing: false
    readonly property bool demand: panelActive && visible && SidebarNews.enabled

    function syncDemand() {
        if (demand)
            SidebarNews.acquire(root);
        else
            SidebarNews.release(root);
    }

    function hostCaption(url) {
        return url.replace(/^https:\/\//, "").split("/")[0];
    }

    function dateCaption(value) {
        const parsed = new Date(value);
        return isNaN(parsed.getTime()) ? value : parsed.toLocaleString(Translation.locale, "ddd d MMM hh:mm");
    }

    implicitHeight: body.implicitHeight + 24
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer2
    onDemandChanged: syncDemand()
    Component.onCompleted: syncDemand()
    Component.onDestruction: SidebarNews.release(root)

    ColumnLayout {
        id: body

        spacing: 8

        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }

        ColumnLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                objectName: "newsTitle"
                wrapMode: Text.Wrap
                text: Translation.tr("UK & technology")
                font.pixelSize: 16
                font.bold: true
                textFormat: Text.PlainText
            }

            RowLayout {
                Layout.fillWidth: true
            SidebarActionButton {






                actionStyle: "text"; iconName: "refresh"; objectName: "newsRefresh"
                buttonText: Translation.tr("Refresh")
                visible: SidebarNews.enabled
                enabled: root.demand && !SidebarNews.busy
                onClicked: SidebarNews.refresh(true)
            }

            SidebarActionButton {






                actionStyle: "text"; iconName: "rss_feed"; objectName: "newsConfigure"
                buttonText: root.editing ? Translation.tr("Done") : Translation.tr("Feeds")
                onClicked: root.editing = !root.editing
            }

        }
            }

        StyledText {
            Layout.fillWidth: true
            text: !SidebarNews.enabled ? Translation.tr("Headlines hidden · use Feeds to restore") : SidebarNews.busy ? Translation.tr("Updating public RSS feeds…") : Translation.tr("Public RSS · no personalised feed")
            color: Appearance.m3colors.m3onSurfaceVariant
            font.pixelSize: 12
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        Repeater {
            model: SidebarNews.enabled ? SidebarNews.items.slice(0, 5) : []

            delegate: SidebarActionButton {
                actionStyle: "row";
                id: headline

                required property var modelData
                required property int index






                objectName: "newsHeadline_" + index
                Layout.fillWidth: true
                implicitHeight: headlineBody.implicitHeight + 14
                Accessible.name: Translation.tr("%1, %2").arg(modelData.title).arg(modelData.source)
                onClicked: SidebarNews.openArticle(modelData.url)

                contentItem: ColumnLayout {
                    id: headlineBody

                    spacing: 4

                    Rectangle {
                        id: preview
                        objectName: "newsPreview_" + headline.index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 88
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainerHighest
                        clip: true
                        readonly property bool ready: articleImage.status === Image.Ready
                        Accessible.role: Accessible.Graphic
                        Accessible.name: ready ? Translation.tr("Article preview: %1").arg(headline.modelData.title) : Translation.tr("No article preview available: %1").arg(headline.modelData.title)
                        Image {
                            id: articleImage
                            objectName: "newsImage_" + headline.index
                            anchors.fill: parent
                            // Helper emits only normalized cache files; remote URLs never reach Qt.
                            source: /^file:\/\/\/.*\/sidebar-news\/previews\/[a-f0-9]{64}\.jpg$/.test(headline.modelData.image || "") ? headline.modelData.image : ""
                            asynchronous: true
                            cache: false
                            sourceSize.width: 256
                            sourceSize.height: 160
                            fillMode: Image.PreserveAspectCrop
                            visible: preview.ready
                        }
                        RowLayout {
                            anchors.centerIn: parent
                            width: parent.width - 24
                            visible: !preview.ready
                            MaterialSymbol { text: "newspaper"; iconSize: 24; color: Appearance.m3colors.m3onSurfaceVariant }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("No preview image")
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                font.pixelSize: 12
                                color: Appearance.m3colors.m3onSurfaceVariant
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: headline.modelData.title
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: (headline.modelData.source || "RSS") + " · " + (headline.modelData.published ? root.dateCaption(headline.modelData.published) : Translation.tr("No publication date")) + (headline.modelData.stale ? Translation.tr(" · stale") : "")
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        color: Appearance.m3colors.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }

                }

            }

        }

        StyledText {
            Layout.fillWidth: true
            visible: SidebarNews.enabled && !SidebarNews.busy && SidebarNews.items.length === 0
            text: SidebarNews.feeds.length ? Translation.tr("No headlines available yet. Refresh or check your feeds.") : Translation.tr("No feeds configured. Add a public RSS URL below.")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 13
            color: Appearance.m3colors.m3onSurfaceVariant
        }

        StyledText {
            objectName: "newsErrors"
            Layout.fillWidth: true
            text: [Translation.tr(SidebarNews.error)].concat(SidebarNews.feedStates.filter((f) => {
                return !!f.error;
            }).map((f) => {
                return root.hostCaption(f.url) + ": " + Translation.tr(f.error) + (f.updated ? Translation.tr(" · showing last good headlines") : "");
            })).filter(Boolean).join("\n")
            visible: SidebarNews.enabled && text.length > 0
            textFormat: Text.PlainText
            font.pixelSize: 12
            color: Appearance.colors.colPrimary
            wrapMode: Text.Wrap
        }

        StyledText {
            Layout.fillWidth: true
            visible: SidebarNews.enabled && SidebarNews.feedStates.some((f) => {
                return f.updated;
            })
            text: SidebarNews.feedStates.filter((f) => {
                return f.updated;
            }).map((f) => {
                return Translation.tr("%1 · updated %2").arg(root.hostCaption(f.url)).arg(new Date(f.updated * 1000).toLocaleString(Translation.locale, "ddd hh:mm")) + (f.stale ? Translation.tr(" · stale") : "");
            }).join("\n")
            font.pixelSize: 11
            color: Appearance.m3colors.m3onSurfaceVariant
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        ScrollView {
            id: editorScroll

            objectName: "newsEditorScroll"
            visible: root.editing
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(400, editor.implicitHeight + 12)
            contentWidth: availableWidth
            clip: true

            ColumnLayout {
                id: editor

                width: editorScroll.availableWidth
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true

                    StyledSwitch {
                        objectName: "newsEnabled"
                        checked: SidebarNews.enabled
                        onClicked: SidebarNews.save({
                            "enabled": checked
                        })
                    }

                    StyledText {
                        text: Translation.tr("Show headlines")
                        Layout.fillWidth: true
                    }

                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Up to two public HTTPS RSS/Atom feeds. Fetched only while this panel is open; cached for 15 minutes.")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                }

                Repeater {
                    model: SidebarNews.feeds

                    delegate: ColumnLayout {
                        required property string modelData
                        required property int index

                        Layout.fillWidth: true

                        ToolbarTextField {
                Material.containerStyle: Material.Filled
                topPadding: 20
                bottomPadding: 6
                color: Appearance.m3colors.m3onSurface
                placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                selectionColor: Appearance.colors.colPrimary
                selectedTextColor: Appearance.colors.colOnPrimary
                background: Rectangle {
                    implicitHeight: 56
                    color: Appearance.m3colors.m3surfaceContainerHighest
                    radius: Appearance.rounding.small
                    border.width: feedURL.activeFocus ? 2 : 1
                    border.color: feedURL.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                }
                cursorDelegate: Rectangle { width: 2; color: Appearance.colors.colPrimary; visible: feedURL.activeFocus }
                            id: feedURL

                            Layout.fillHeight: false
                            implicitHeight: 56
                            objectName: "newsFeed_" + index
                            Layout.fillWidth: true
                            text: modelData
                            placeholderText: Translation.tr("https://…/rss.xml")
                            selectByMouse: true
                            maximumLength: 2048
                        }

                        RowLayout {
                            SidebarActionButton {






                                actionStyle: "filled"; iconName: "save"; objectName: "newsSave_" + index
                                buttonText: Translation.tr("Save URL")
                                onClicked: SidebarNews.setFeed(index, feedURL.text)
                            }

                            SidebarActionButton {






                                actionStyle: "text"; iconName: "delete"; objectName: "newsRemove_" + index
                                buttonText: Translation.tr("Remove")
                                onClicked: SidebarNews.removeFeed(index)
                            }

                        }

                    }

                }

                ToolbarTextField {
                Material.containerStyle: Material.Filled
                topPadding: 20
                bottomPadding: 6
                color: Appearance.m3colors.m3onSurface
                placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                selectionColor: Appearance.colors.colPrimary
                selectedTextColor: Appearance.colors.colOnPrimary
                background: Rectangle {
                    implicitHeight: 56
                    color: Appearance.m3colors.m3surfaceContainerHighest
                    radius: Appearance.rounding.small
                    border.width: newURL.activeFocus ? 2 : 1
                    border.color: newURL.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                }
                cursorDelegate: Rectangle { width: 2; color: Appearance.colors.colPrimary; visible: newURL.activeFocus }
                    id: newURL

                    Layout.fillHeight: false
                    implicitHeight: 56
                    objectName: "newsAddURL"
                    Layout.fillWidth: true
                    visible: SidebarNews.feeds.length < 2
                    placeholderText: Translation.tr("Add public HTTPS RSS URL")
                    selectByMouse: true
                    maximumLength: 2048
                }

                RowLayout {
                    SidebarActionButton {






                        actionStyle: "outlined"; iconName: "add"; objectName: "newsAdd"
                        buttonText: Translation.tr("Add feed")
                        visible: SidebarNews.feeds.length < 2
                        onClicked: {
                            if (SidebarNews.setFeed(-1, newURL.text))
                                newURL.clear();

                        }
                    }

                    SidebarActionButton {






                        actionStyle: "text"; iconName: "restart_alt"; objectName: "newsReset"
                        buttonText: Translation.tr("Reset BBC UK + tech")
                        onClicked: SidebarNews.reset()
                    }

                }

            }

        }

    }

}
