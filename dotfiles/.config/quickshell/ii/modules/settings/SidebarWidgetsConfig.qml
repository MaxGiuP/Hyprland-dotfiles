import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
import qs.services
import qs.modules.common.widgets
import "../../scripts/desktop_expansion/sidebar_widgets.js" as SidebarWidgets

ContentPage {
    id: root
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    objectName: "sidebarWidgetsPage"
    property var settingsHost: null
    property bool panelActive: false
    property int currentSubTab: 0
    readonly property var preferences: Config.ready
        ? (Config.options.desktopExpansion?.sidebarWidgets ?? ({})) : ({})
    readonly property var widgetOrder: SidebarWidgets.effectiveOrder(preferences)
    function applySubTab(index, sectionId = "") { currentSubTab = 0; }
    function setEnabled(id, value) {
        Config.options.desktopExpansion = SidebarWidgets.setEnabled(Config.options.desktopExpansion, id, value);
    }
    function moveWidget(id, delta) {
        Config.options.desktopExpansion = SidebarWidgets.move(Config.options.desktopExpansion, id, delta);
    }
    function label(id) {
        return id === "weather" ? Translation.tr("Weather")
            : id === "news" ? Translation.tr("Headlines") : Translation.tr("Market watchlist");
    }
    function icon(id) { return id === "weather" ? "partly_cloudy_day" : id === "news" ? "newspaper" : "monitoring"; }
    forceWidth: true
    enabled: Config.ready
    baseWidth: 760
    MaterialStyle.Material.accent: Appearance.colors.colPrimary

    ContentSection {
        title: Translation.tr("Daily dashboard")
        icon: "dashboard"
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Translation.tr("Keep your day in view. Choose the cards you want on Today, then arrange the supplemental widgets to suit your routine. Your daily actions stay in place.")
            color: Appearance.m3colors.m3onSurfaceVariant
        }
    }

    ContentSection {
        title: Translation.tr("Optional task decisions")
        icon: "psychology"
        Component.onCompleted: Jev.probe()
        ConfigSwitch {
            id: jevEnabled
            objectName: "jevEnabled"
            buttonIcon: "psychology"
            text: Translation.tr("Show Jev task check")
            Binding { target: jevEnabled; property: "checked"; value: Jev.enabled }
            onClicked: Jev.setEnabled(checked)
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("Jev checks a task draft only when you press Check on Tasks. It sends that draft to TypeSafe and suggests a next action and urgency with confidence. No background uploads, task changes, or replacement of your chat assistant.")
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Jev.configured ? Translation.tr("Local Jev key and Rust helper are ready.")
                : Translation.tr("Setup: run sh scripts/desktop_expansion/jev/build.sh. Keep your TypeSafe key in ~/.config/illogical-impulse/credentials/typesafe.key with permissions 0600, outside your dotfiles. Reopen this page after changing it.")
        }
    }

    ContentSection {
        title: Translation.tr("Cards & order")
        icon: "view_agenda"
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Translation.tr("Use the arrows to move a card earlier or later. Hidden cards keep their place, so turning one back on restores your layout.")
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Repeater {
            model: root.widgetOrder
            delegate: ColumnLayout {
                id: cardRow
                required property string modelData
                required property int index
                Layout.fillWidth: true
                spacing: 2
                ConfigSwitch {
                    id: visibilitySwitch
                    objectName: "widgetEnabled_" + cardRow.modelData
                    buttonIcon: root.icon(cardRow.modelData)
                    text: root.label(cardRow.modelData)
                    Accessible.name: root.label(cardRow.modelData)
                    // Explicit Binding restores the persisted value after ConfigSwitch's
                    // internal user assignment, including reset/external preference edits.
                    Binding {
                        target: visibilitySwitch
                        property: "checked"
                        value: SidebarWidgets.enabled(root.preferences, cardRow.modelData)
                    }
                    onClicked: root.setEnabled(cardRow.modelData, checked)
                }
                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Position %1 of %2").arg(cardRow.index + 1).arg(root.widgetOrder.length)
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                    RippleButton {
                        objectName: "widgetMoveUp_" + cardRow.modelData
                        implicitWidth: 48
                        implicitHeight: 44
                        enabled: cardRow.index > 0
                        Accessible.name: Translation.tr("Move %1 earlier").arg(root.label(cardRow.modelData))
                        onClicked: root.moveWidget(cardRow.modelData, -1)
                        contentItem: MaterialSymbol { text: "arrow_upward"; iconSize: 20; horizontalAlignment: Text.AlignHCenter }
                    }
                    RippleButton {
                        objectName: "widgetMoveDown_" + cardRow.modelData
                        implicitWidth: 48
                        implicitHeight: 44
                        enabled: cardRow.index < root.widgetOrder.length - 1
                        Accessible.name: Translation.tr("Move %1 later").arg(root.label(cardRow.modelData))
                        onClicked: root.moveWidget(cardRow.modelData, 1)
                        contentItem: MaterialSymbol { text: "arrow_downward"; iconSize: 20; horizontalAlignment: Text.AlignHCenter }
                    }
                }
            }
        }
    }

    ContentSection {
        title: Translation.tr("Make it yours")
        icon: "tune"
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Translation.tr("Choose news feeds in the Headlines card and stock symbols in the Market watchlist card on Today. Enable a card here to configure it there. Weather uses your existing weather location settings.")
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Translation.tr("Restore the default layout: Weather and Headlines on, Market watchlist off. Your feeds, symbols and other desktop preferences are kept.")
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        RippleButton {
            objectName: "resetSidebarWidgets"
            Layout.fillWidth: true
            implicitHeight: 48
            text: Translation.tr("Restore card defaults")
            onClicked: Config.options.desktopExpansion = SidebarWidgets.reset(Config.options.desktopExpansion)
            contentItem: StyledText {
                text: Translation.tr("Restore card defaults")
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
