pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ScrollView {
    id: root
    objectName: "financeDesk"
    contentWidth: availableWidth
    clip: true

    readonly property string demandToken: "finance-desk-" + Math.random().toString(36).slice(2)
    readonly property color cardColor: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")
    property string fromCode: FinanceHub.savedFrom
    property string toCode: FinanceHub.savedTo
    property bool showCsvImport: false

    function runConvert() {
        const val = parseFloat(amountInput.text.replace(",", "."));
        if (Number.isFinite(val) && val >= 0) {
            FinanceHub.convert(val, root.fromCode, root.toCode, false);
        }
    }

    function swapPair() {
        const oldFrom = root.fromCode;
        root.fromCode = root.toCode;
        root.toCode = oldFrom;
        FinanceHub.savePair(root.fromCode, root.toCode);
        root.runConvert();
    }

    function formatMoney(value, currency) {
        const n = Number(value);
        if (!Number.isFinite(n)) return "—";
        const sign = n < 0 ? "−" : "";
        return sign + Math.abs(n).toLocaleString(Translation.locale, "f", 2) + " " + (currency || "GBP");
    }

    function focusActiveItem() {
        amountInput.forceActiveFocus();
    }

    Component.onCompleted: {
        FinanceHub.acquire(demandToken);
        root.runConvert();
    }
    Component.onDestruction: FinanceHub.release(demandToken)

    ColumnLayout {
        width: root.availableWidth
        spacing: 10

        // ── FX & Crypto Converter Card ───────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.bottomMargin: 0
            implicitHeight: fxCol.implicitHeight + 24
            radius: 18
            color: root.cardColor

            ColumnLayout {
                id: fxCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol { text: "currency_exchange"; iconSize: 20; color: Appearance.colors.colPrimary }
                    SidebarSectionTitle { text: Translation.tr("FX & Crypto Converter"); font.pixelSize: 16 }
                    Item { Layout.fillWidth: true }
                    SidebarActionButton {
                        actionStyle: "text"
                        iconOnly: true
                        iconName: "refresh"
                        buttonText: Translation.tr("Refresh rates")
                        onClicked: {
                            FinanceHub.refreshRates(true);
                            FinanceHub.convert(parseFloat(amountInput.text.replace(",", ".")) || 1, root.fromCode, root.toCode, true);
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    SidebarInput {
                        id: amountInput
                        Layout.fillWidth: true
                        text: "100"
                        iconName: "payments"
                        placeholderText: "Amount"
                        onTextChanged: convertDebounce.restart()
                        onAccepted: root.runConvert()
                    }

                    RippleButton {
                        implicitWidth: 38
                        implicitHeight: 38
                        buttonRadius: 19
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: root.swapPair()
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "swap_horiz"
                            iconSize: 20
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    ComboBox {
                        id: fromCombo
                        Layout.fillWidth: true
                        model: FinanceHub.supportedCodes
                        currentIndex: Math.max(0, FinanceHub.supportedCodes.indexOf(root.fromCode))
                        onActivated: {
                            root.fromCode = currentText;
                            FinanceHub.savePair(root.fromCode, root.toCode);
                            root.runConvert();
                        }
                    }

                    MaterialSymbol {
                        text: "arrow_forward"
                        iconSize: 16
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }

                    ComboBox {
                        id: toCombo
                        Layout.fillWidth: true
                        model: FinanceHub.supportedCodes
                        currentIndex: Math.max(0, FinanceHub.supportedCodes.indexOf(root.toCode))
                        onActivated: {
                            root.toCode = currentText;
                            FinanceHub.savePair(root.fromCode, root.toCode);
                            root.runConvert();
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: resultRow.implicitHeight + 16
                    radius: 12
                    color: Appearance.colors.colLayer1

                    RowLayout {
                        id: resultRow
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                                text: FinanceHub.conversion
                                    ? `${FinanceHub.conversion.formattedResult} ${FinanceHub.conversion.to}`
                                    : "—"
                            }
                            SidebarDetail {
                                text: FinanceHub.conversion && Number.isFinite(FinanceHub.conversion.rate)
                                    ? `1 ${FinanceHub.conversion.from} = ${FinanceHub.conversion.rate.toFixed(FinanceHub.conversion.rate < 0.1 ? 6 : 4)} ${FinanceHub.conversion.to}${FinanceHub.conversion.stale ? " · cached" : ""}`
                                    : Translation.tr("Enter an amount to convert")
                                font.pixelSize: 11
                            }
                        }

                        SidebarActionButton {
                            actionStyle: "text"
                            iconOnly: true
                            iconName: "content_copy"
                            buttonText: Translation.tr("Copy result")
                            enabled: !!FinanceHub.conversion
                            onClicked: Quickshell.clipboardText = FinanceHub.conversion.formattedResult
                        }
                    }
                }
            }
        }

        StyledIndeterminateProgressBar {
            visible: FinanceHub.busy
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            height: 3
        }

        // ── IBKR & Options Income Card ───────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 12
            Layout.topMargin: 0
            implicitHeight: ibkrCol.implicitHeight + 24
            radius: 18
            color: root.cardColor

            ColumnLayout {
                id: ibkrCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol { text: "candlestick_chart"; iconSize: 20; color: Appearance.colors.colPrimary }
                    SidebarSectionTitle { text: Translation.tr("IBKR & Options Desk"); font.pixelSize: 16 }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: gwRow.implicitWidth + 14
                        implicitHeight: 22
                        radius: 11
                        color: FinanceHub.gateway?.connected
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.2)
                            : Appearance.colors.colLayer1
                        Row {
                            id: gwRow
                            anchors.centerIn: parent
                            spacing: 4
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: FinanceHub.gateway?.connected ? "#4ade80" : Appearance.m3colors.m3outline
                            }
                            StyledText {
                                font.pixelSize: 10
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                                text: FinanceHub.gateway?.connected
                                    ? `${FinanceHub.gateway.label} :${FinanceHub.gateway.port}`
                                    : Translation.tr("Gateway offline")
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    SidebarActionButton {
                        actionStyle: "filled"
                        iconName: "upload_file"
                        buttonText: Translation.tr("Import CSV")
                        onClicked: root.showCsvImport = !root.showCsvImport
                    }
                    SidebarActionButton {
                        actionStyle: "text"
                        iconName: "auto_fix_high"
                        buttonText: Translation.tr("Latest Download")
                        onClicked: {
                            FinanceHub.findLatestCsv(found => {
                                if (found) FinanceHub.importCsv(found);
                                else {
                                    root.showCsvImport = true;
                                    csvPathInput.placeholderText = Translation.tr("No .csv found in ~/Downloads");
                                }
                            });
                        }
                    }
                    Item { Layout.fillWidth: true }
                    SidebarActionButton {
                        visible: !!FinanceHub.portfolio
                        actionStyle: "text"
                        iconOnly: true
                        iconName: "delete"
                        buttonText: Translation.tr("Clear local data")
                        onClicked: FinanceHub.clearPortfolio()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.showCsvImport
                    spacing: 6

                    SidebarInput {
                        id: csvPathInput
                        Layout.fillWidth: true
                        iconName: "description"
                        placeholderText: "/path/to/IBKR_Activity_Statement.csv"
                        onAccepted: {
                            FinanceHub.importCsv(text.trim());
                            root.showCsvImport = false;
                        }
                    }
                    SidebarActionButton {
                        actionStyle: "filled"
                        buttonText: Translation.tr("Load")
                        enabled: csvPathInput.text.trim().length > 0
                        onClicked: {
                            FinanceHub.importCsv(csvPathInput.text.trim());
                            root.showCsvImport = false;
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: FinanceHub.lastError.length > 0
                    text: FinanceHub.lastError
                    color: Appearance.m3colors.m3error
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.WordWrap
                }

                SidebarDetail {
                    Layout.fillWidth: true
                    visible: !FinanceHub.portfolio
                    text: Translation.tr("Export an Activity Statement (.csv) from IBKR Client Portal and import it locally. Zero credentials stored; stays offline on this machine.")
                    wrapMode: Text.WordWrap
                }

                GridLayout {
                    Layout.fillWidth: true
                    visible: !!FinanceHub.portfolio
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 58
                        radius: 12
                        color: Appearance.colors.colLayer1
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            SidebarDetail { text: Translation.tr("Net Asset Value"); font.pixelSize: 10; anchors.horizontalCenter: parent.horizontalCenter }
                            StyledText {
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                                text: root.formatMoney(FinanceHub.portfolio?.navTotal, FinanceHub.portfolio?.baseCurrency)
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 58
                        radius: 12
                        color: Appearance.colors.colLayer1
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            SidebarDetail { text: Translation.tr("Options Realized P&L"); font.pixelSize: 10; anchors.horizontalCenter: parent.horizontalCenter }
                            StyledText {
                                readonly property real pnl: Number(FinanceHub.portfolio?.realizedOptionPremium ?? 0)
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                color: pnl > 0 ? "#4ade80" : (pnl < 0 ? "#f87171" : Appearance.colors.colOnLayer1)
                                text: root.formatMoney(pnl, FinanceHub.portfolio?.baseCurrency)
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: 12
                        color: Appearance.colors.colLayer1
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            SidebarDetail { text: Translation.tr("Option Win Rate"); font.pixelSize: 10; anchors.horizontalCenter: parent.horizontalCenter }
                            StyledText {
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                                text: FinanceHub.portfolio?.optionWinRatePct !== null && FinanceHub.portfolio?.optionWinRatePct !== undefined
                                    ? `${FinanceHub.portfolio.optionWinRatePct}% (${FinanceHub.portfolio.winningOptionTrades}/${FinanceHub.portfolio.closedOptionTrades})`
                                    : "—"
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: 12
                        color: Appearance.colors.colLayer1
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            SidebarDetail { text: Translation.tr("Open Short Options"); font.pixelSize: 10; anchors.horizontalCenter: parent.horizontalCenter }
                            StyledText {
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                                text: `${FinanceHub.portfolio?.openShortPuts ?? 0}P · ${FinanceHub.portfolio?.openShortCalls ?? 0}C`
                            }
                        }
                    }
                }

                // Open options list
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !!FinanceHub.portfolio && (FinanceHub.portfolio.optionPositions?.length ?? 0) > 0
                    spacing: 4

                    SidebarDetail { text: Translation.tr("Open Options"); font.weight: Font.DemiBold }
                    Repeater {
                        model: (FinanceHub.portfolio?.optionPositions ?? []).slice(0, 8)
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: 10
                            color: Appearance.colors.colLayer1
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 6
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.symbol
                                    elide: Text.ElideRight
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                }
                                StyledText {
                                    visible: modelData.dte !== null && modelData.dte !== undefined
                                    text: `${modelData.dte}d`
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: modelData.dte <= 7 ? "#fbbf24" : Appearance.colors.colPrimary
                                }
                                StyledText {
                                    font.family: Appearance.font.family.numbers
                                    font.pixelSize: 12
                                    color: Number(modelData.unrealizedPnl) >= 0 ? "#4ade80" : "#f87171"
                                    text: root.formatMoney(modelData.unrealizedPnl, modelData.currency)
                                }
                            }
                        }
                    }
                }

                // Top stock/ETF holdings
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !!FinanceHub.portfolio && (FinanceHub.portfolio.stockPositions?.length ?? 0) > 0
                    spacing: 4

                    SidebarDetail { text: Translation.tr("Top Holdings"); font.weight: Font.DemiBold }
                    Repeater {
                        model: (FinanceHub.portfolio?.stockPositions ?? []).slice(0, 6)
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: 10
                            color: Appearance.colors.colLayer1
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 6
                                StyledText {
                                    text: modelData.symbol
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer1
                                }
                                SidebarDetail {
                                    Layout.fillWidth: true
                                    text: `×${modelData.quantity}`
                                    font.pixelSize: 11
                                }
                                StyledText {
                                    font.family: Appearance.font.family.numbers
                                    font.pixelSize: 12
                                    color: Appearance.colors.colOnLayer1
                                    text: root.formatMoney(modelData.value, modelData.currency)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: convertDebounce
        interval: 220
        repeat: false
        onTriggered: root.runConvert()
    }
}
