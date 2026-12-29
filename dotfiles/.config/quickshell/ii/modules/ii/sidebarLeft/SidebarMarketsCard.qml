pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    property bool panelActive: false
    property bool expanded: false
    property bool editing: false
    readonly property string demandToken: "market-card-" + Math.random().toString(36).slice(2)
    readonly property bool demand: panelActive && visible && SidebarMarkets.enabled
    readonly property bool narrow: width < 336
    readonly property var names: ({"^FTSE": "FTSE 100", "^GSPC": "S&P 500", "^IXIC": "Nasdaq",
        "^DJI": "Dow Jones", "^GDAXI": "DAX", "^N225": "Nikkei 225"})
    readonly property var draft: symbolInput.text.toUpperCase().split(",")
        .map(s => s.trim()).filter((s, i, all) => !!s && all.indexOf(s) === i)
    readonly property bool validDraft: draft.length > 0 && draft.length <= 8
        && draft.every(s => /^\^?[A-Z0-9][A-Z0-9.=\-]{0,19}$/.test(s))

    function updateDemand() {
        if (demand) SidebarMarkets.acquire(demandToken);
        else SidebarMarkets.release(demandToken);
    }
    function setPreferences(changes) {
        const expansion = Config.options.desktopExpansion ?? {};
        const widgets = expansion.sidebarWidgets ?? {};
        const markets = Object.assign({}, widgets.markets ?? {}, changes);
        Config.options.desktopExpansion = Object.assign({}, expansion, {
            sidebarWidgets: Object.assign({}, widgets, {markets})
        });
    }
    function save() {
        if (!validDraft) return;
        const symbols = draft;
        editing = false;
        setPreferences({symbols});
    }
    function formatPrice(quote) {
        const value = Number(quote.price);
        const precision = Math.abs(value) < 10 ? 4 : 2;
        return value.toLocaleString(Translation.locale, "f", precision);
    }

    implicitHeight: content.implicitHeight + 18
    color: Appearance.m3colors.darkmode ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")
    radius: 18
    onDemandChanged: updateDemand()
    Component.onCompleted: updateDemand()
    Component.onDestruction: SidebarMarkets.release(demandToken)

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 6
        spacing: 2

        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            MaterialSymbol { text: "monitoring"; iconSize: 21; color: Appearance.colors.colPrimary }
            SidebarSectionTitle {
                Layout.leftMargin: 4
                text: Translation.tr("Markets")
                font.pixelSize: 17
            }
            SidebarActionButton {
                objectName: "marketRefresh"
                actionStyle: "text"
                iconOnly: true
                iconName: SidebarMarkets.busy ? "hourglass_top" : "refresh"
                buttonText: SidebarMarkets.busy ? Translation.tr("Updating…") : Translation.tr("Refresh")
                enabled: root.demand && !SidebarMarkets.busy
                onClicked: SidebarMarkets.refresh()
            }
            SidebarActionButton {
                objectName: "marketFinanceDesk"
                actionStyle: "text"
                iconOnly: true
                iconName: "currency_exchange"
                buttonText: Translation.tr("FX converter & IBKR desk")
                onClicked: Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "sidebarLeft", "openTool", "finance"])
            }
            SidebarActionButton {
                objectName: "marketPreferences"
                actionStyle: "text"
                iconOnly: true
                iconName: root.editing ? "close" : "tune"
                buttonText: root.editing ? Translation.tr("Cancel") : Translation.tr("Edit watchlist")
                onClicked: {
                    root.editing = !root.editing;
                    if (root.editing) {
                        symbolInput.text = SidebarMarkets.symbols.join(", ");
                        symbolInput.forceActiveFocus();
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.editing
            spacing: 6
            SidebarDetail {
                text: Translation.tr("Enter up to 8 Yahoo Finance symbols, separated by commas.")
            }
            SidebarInput {
                id: symbolInput
                objectName: "marketSymbols"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                iconName: "monitoring"
                placeholderText: "^FTSE, ^GSPC, ^IXIC"
                onAccepted: root.save()
                Keys.onEscapePressed: root.editing = false
            }
            RowLayout {
                Layout.fillWidth: true
                SidebarDetail {
                    text: root.validDraft ? root.draft.length + " / 8" : Translation.tr("Check the symbols")
                }
                SidebarActionButton {
                    objectName: "marketSave"
                    enabled: root.validDraft
                    actionStyle: "filled"
                    buttonText: Translation.tr("Save")
                    onClicked: root.save()
                }
            }
        }

        Item {
            id: marketsBusyBar
            visible: SidebarMarkets.busy && SidebarMarkets.enabled && !root.editing
            Layout.fillWidth: true
            Layout.topMargin: 2
            Layout.bottomMargin: 2
            implicitHeight: 3
            clip: true
            property real phase: 0
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
            NumberAnimation on phase {
                from: 0; to: 1; duration: 1150; loops: Animation.Infinite
                running: marketsBusyBar.animating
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
                    : parent.width * (0.24 + 0.22 * Math.sin(marketsBusyBar.phase * Math.PI))
                x: Appearance.reduceMotion
                    ? (parent.width - width) / 2
                    : -width + marketsBusyBar.phase * (parent.width + width)
            }
        }

        ColumnLayout {
            id: marketsSkeleton
            visible: SidebarMarkets.busy && SidebarMarkets.enabled && !root.editing && SidebarMarkets.quotes.length === 0
            Layout.fillWidth: true
            spacing: 4
            property real pulseOpacity: 0.68
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
            SequentialAnimation on pulseOpacity {
                running: marketsSkeleton.animating
                loops: Animation.Infinite
                NumberAnimation { from: 0.4; to: 0.82; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.82; to: 0.4; duration: 900; easing.type: Easing.InOutSine }
            }
            Repeater {
                model: 3
                delegate: RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 45
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Rectangle {
                            Layout.preferredWidth: 88
                            Layout.preferredHeight: 12
                            radius: 6
                            color: Appearance.colors.colLayer1
                            opacity: marketsSkeleton.animating ? marketsSkeleton.pulseOpacity : 0.6
                        }
                        Rectangle {
                            Layout.preferredWidth: 56
                            Layout.preferredHeight: 8
                            radius: 4
                            color: Appearance.colors.colLayer1
                            opacity: marketsSkeleton.animating ? marketsSkeleton.pulseOpacity * 0.8 : 0.5
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 68
                        Layout.preferredHeight: 14
                        radius: 7
                        color: Appearance.colors.colLayer1
                        opacity: marketsSkeleton.animating ? marketsSkeleton.pulseOpacity : 0.6
                    }
                }
            }
        }

        Repeater {
            model: root.editing || !SidebarMarkets.enabled ? [] : SidebarMarkets.quotes.slice(0, root.expanded ? 8 : 3)
            delegate: RowLayout {
                id: row
                required property var modelData
                required property int index
                readonly property var quote: modelData
                readonly property real delta: Number.isFinite(quote.changePercent) ? quote.changePercent : NaN
                readonly property bool dark: Appearance.m3colors.darkmode
                readonly property color tone: delta > 0 ? (dark ? "#79dfb6" : "#086744")
                    : delta < 0 ? (dark ? "#ffabae" : "#a42b42") : Appearance.m3colors.m3onSurfaceVariant
                readonly property string label: root.names[quote.symbol] ?? quote.symbol
                readonly property string timeText: new Date(quote.quotedAt * 1000)
                    .toLocaleString(Translation.locale, quote.stale ? "d MMM HH:mm" : "HH:mm")
                readonly property string details: [quote.name || quote.symbol, quote.symbol, quote.currency,
                    new Date(quote.quotedAt * 1000).toLocaleString(Translation.locale, "ddd d MMM yyyy HH:mm"),
                    Translation.tr("Local time"), Translation.tr("1 month chart · Daily change")].join(" · ")
                objectName: "marketRow" + index
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredHeight: 45
                spacing: root.narrow ? 6 : 12
                Accessible.name: details + " " + price.text + " " + change.text
                HoverHandler { id: hover }
                ToolTip {
                    id: marketToolTip
                    visible: hover.hovered
                    delay: 400
                    padding: 0
                    margins: 6
                    implicitWidth: marketTipBg.implicitWidth
                    implicitHeight: marketTipBg.implicitHeight
                    background: Rectangle {
                        id: marketTipBg
                        implicitWidth: Math.min(root.width - 16, marketTipLabel.implicitWidth + 20)
                        implicitHeight: marketTipLabel.implicitHeight + 10
                        radius: Appearance.rounding?.verysmall ?? 8
                        color: {
                            const c = Qt.color(Appearance.colors?.colTooltip ?? "#e2e2e9");
                            return Qt.rgba(c.r, c.g, c.b, 1);
                        }
                    }
                    contentItem: StyledText {
                        id: marketTipLabel
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        width: Math.min(root.width - 36, implicitWidth)
                        text: row.details
                        wrapMode: Text.Wrap
                        font.pixelSize: Appearance.font?.pixelSize?.smaller ?? 12
                        color: Appearance.colors?.colOnTooltip ?? "#2e3036"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1
                    SidebarSectionTitle {
                        text: row.label
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        MaterialSymbol {
                            objectName: "marketStale" + row.index
                            visible: !!row.quote.stale
                            text: "schedule"
                            iconSize: 13
                            color: Appearance.m3colors.m3onSurfaceVariant
                            Accessible.name: Translation.tr("Last available quote")
                        }
                        SidebarDetail {
                            text: row.timeText + (row.quote.unit === "points" ? "" : "  " + row.quote.currency)
                            font.pixelSize: 11
                            maximumLineCount: 1
                            elide: Text.ElideRight
                        }
                    }
                }
                Canvas {
                    id: trend
                    objectName: "marketTrend" + row.index
                    readonly property var points: row.quote.series ?? []
                    readonly property color ink: Appearance.colors.colPrimary
                    visible: !root.narrow && points.length > 1
                    Layout.preferredWidth: Math.min(140, root.width * 0.2)
                    Layout.preferredHeight: 32
                    onInkChanged: requestPaint()
                    onPointsChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        if (points.length < 2) return;
                        const low = Math.min(...points), high = Math.max(...points);
                        const step = (width - 4) / (points.length - 1);
                        const y = value => high === low ? height / 2 : 4 + (high - value) * (height - 8) / (high - low);
                        ctx.beginPath();
                        for (let i = 0; i < points.length; ++i) {
                            const x = 2 + i * step;
                            if (i === 0) ctx.moveTo(x, y(points[i]));
                            else ctx.lineTo(x, y(points[i]));
                        }
                        ctx.lineJoin = "round";
                        ctx.lineWidth = 1.6;
                        ctx.strokeStyle = ink;
                        ctx.stroke();
                        ctx.lineTo(width - 2, height);
                        ctx.lineTo(2, height);
                        const fill = ctx.createLinearGradient(0, 0, 0, height);
                        fill.addColorStop(0, Qt.alpha(ink, 0.23));
                        fill.addColorStop(1, Qt.alpha(ink, 0));
                        ctx.fillStyle = fill;
                        ctx.fill();
                    }
                }
                StyledText {
                    id: price
                    objectName: "marketPrice" + row.index
                    Layout.preferredWidth: Math.max(implicitWidth, root.narrow ? 60 : 84)
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: root.narrow ? 14 : 16
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3onSurface
                    text: root.formatPrice(row.quote)
                }
                Rectangle {
                    implicitWidth: Math.max(root.narrow ? 57 : 70, change.implicitWidth + 12)
                    implicitHeight: 27
                    radius: 8
                    color: Qt.alpha(row.tone, row.dark ? 0.15 : 0.09)
                    StyledText {
                        id: change
                        objectName: "marketChange" + row.index
                        anchors.centerIn: parent
                        font.pixelSize: root.narrow ? 12 : 13
                        font.weight: Font.DemiBold
                        text: Number.isFinite(row.delta) ? (row.delta > 0 ? "+" : "")
                            + row.delta.toLocaleString(Translation.locale, "f", 2) + "%" : "—"
                        color: row.tone
                    }
                }
            }
        }
        SidebarDetail {
            visible: !root.editing && (!SidebarMarkets.quotes.length || !!SidebarMarkets.error)
            text: SidebarMarkets.busy ? Translation.tr("Updating…") : SidebarMarkets.quotes.length
                ? Translation.tr("Some quotes could not be updated") : Translation.tr("No quotes available")
            Layout.topMargin: 4
            Layout.bottomMargin: 6
        }
        SidebarActionButton {
            visible: !root.editing && SidebarMarkets.quotes.length > 3
            actionStyle: "text"
            buttonText: root.expanded ? Translation.tr("Show fewer") : Translation.tr("More markets")
            iconName: root.expanded ? "expand_less" : "expand_more"
            Layout.alignment: Qt.AlignHCenter
            onClicked: root.expanded = !root.expanded
        }
        RowLayout {
            visible: !root.editing
            Layout.fillWidth: true
            Layout.topMargin: 4
            SidebarDetail {
                text: Translation.tr("Yahoo Finance · Delayed")
                font.pixelSize: 11
            }
            SidebarDetail {
                visible: !root.narrow
                text: Translation.tr("1 month chart · Daily change")
                horizontalAlignment: Text.AlignRight
                font.pixelSize: 11
            }
        }
    }
}
