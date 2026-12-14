import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property bool panelActive: false
    property bool expanded: false
    property bool editing: false
    property string demandToken: "market-card-" + Math.random().toString(36).slice(2)

    function updateDemand() {
        if (panelActive && visible)
            SidebarMarkets.acquire(demandToken);
        else
            SidebarMarkets.release(demandToken);
    }

    function setPreferences(changes) {
        const e = Config.options.desktopExpansion ?? {
        };
        const w = e.sidebarWidgets ?? {
        };
        Config.options.desktopExpansion = Object.assign({
        }, e, {
            "sidebarWidgets": Object.assign({
            }, w, {
                "markets": Object.assign({
                }, w.markets ?? {
                }, changes)
            })
        });
    }

    implicitHeight: content.implicitHeight + 24
    color: Appearance.colors.colLayer2
    radius: Appearance.rounding.normal
    onPanelActiveChanged: updateDemand()
    onVisibleChanged: updateDemand()
    Component.onCompleted: updateDemand()
    Component.onDestruction: SidebarMarkets.release(demandToken)

    ColumnLayout {
        id: content

        spacing: 6

        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                text: Translation.tr("Markets")
                font.bold: true
                color: Appearance.m3colors.m3onSurface
                Layout.fillWidth: true
            }

            SidebarActionButton {



                implicitHeight: 40



                actionStyle: "text"; iconName: "edit"; objectName: "marketPreferences"
                buttonText: root.editing ? Translation.tr("Done") : Translation.tr("Edit")
                onClicked: root.editing = !root.editing
            }

        }

        StyledText {
            visible: !SidebarMarkets.enabled
            text: Translation.tr("Optional public watchlist · off")
            color: Appearance.m3colors.m3onSurfaceVariant
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }

        SidebarActionButton {



            implicitHeight: 40



            actionStyle: "outlined"; iconName: "monitoring"; objectName: "marketEnable"
            visible: !SidebarMarkets.enabled
            buttonText: Translation.tr("Enable market examples")
            onClicked: root.setPreferences({
                "enabled": true
            })
        }

        ColumnLayout {
            visible: root.editing
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true

                StyledSwitch {
                    checked: SidebarMarkets.enabled
                    onClicked: root.setPreferences({
                        "enabled": checked
                    })
                }

                StyledText {
                    text: Translation.tr("Enable public watchlist")
                    Layout.fillWidth: true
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
                    border.width: symbolInput.activeFocus ? 2 : 1
                    border.color: symbolInput.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                }
                cursorDelegate: Rectangle { width: 2; color: Appearance.colors.colPrimary; visible: symbolInput.activeFocus }
                id: symbolInput

                Layout.fillHeight: false
                implicitHeight: 56
                objectName: "marketSymbols"
                Layout.fillWidth: true
                text: SidebarMarkets.symbols.join(",")
                placeholderText: Translation.tr("^FTSE,^GSPC · max 8")
            }

            SidebarActionButton {



                implicitHeight: 40



            actionStyle: "filled"; iconName: "save";
                buttonText: Translation.tr("Save symbols")
                onClicked: root.setPreferences({
                    "symbols": symbolInput.text.toUpperCase().split(",").map((s) => {
                        return s.trim();
                    }).filter((s) => {
                        return s.length > 0;
                    }).slice(0, 8)
                })
            }

        }

        Repeater {
            model: SidebarMarkets.enabled ? SidebarMarkets.quotes.slice(0, root.expanded ? 8 : 3) : []

            delegate: StyledText {
                required property var modelData
                required property int index

                objectName: "marketRow" + index
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Appearance.m3colors.m3onSurface
                text: modelData.name + " · " + Number(modelData.price).toFixed(2) + " " + modelData.unit + " (" + modelData.currency + ")\n" + new Date(modelData.quotedAt * 1000).toLocaleString(Translation.locale, "ddd d MMM hh:mm") + Translation.tr(" local · ") + (modelData.stale ? Translation.tr("stale / market closed") : Translation.tr("delayed"))
            }

        }

        SidebarActionButton {



            implicitHeight: 40



            visible: SidebarMarkets.enabled && SidebarMarkets.quotes.length > 3
            actionStyle: "text"; iconName: "unfold_less";
            buttonText: root.expanded ? Translation.tr("Show fewer") : Translation.tr("More markets")
            onClicked: root.expanded = !root.expanded
        }

        StyledText {
            visible: SidebarMarkets.enabled
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("%1 · delayed, not live\n%2 · public examples, not advice").arg(SidebarMarkets.provider).arg(SidebarMarkets.updatedAt ? Translation.tr("Checked %1").arg(new Date(SidebarMarkets.updatedAt * 1000).toLocaleString(Translation.locale, "ddd hh:mm")) : Translation.tr("Not yet updated"))
        }

        StyledText {
            visible: SidebarMarkets.enabled && (SidebarMarkets.error.length > 0 || SidebarMarkets.quotes.length === 0)
            text: Translation.tr(SidebarMarkets.error) || (SidebarMarkets.busy ? Translation.tr("Loading…") : Translation.tr("No quotes available"))
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
        }

        SidebarActionButton {



            implicitHeight: 40



            visible: SidebarMarkets.enabled
            actionStyle: "text"; iconName: "refresh";
            buttonText: SidebarMarkets.busy ? Translation.tr("Updating…") : Translation.tr("Retry / refresh")
            enabled: root.panelActive && !SidebarMarkets.busy
            onClicked: SidebarMarkets.refresh()
        }

    }

}
