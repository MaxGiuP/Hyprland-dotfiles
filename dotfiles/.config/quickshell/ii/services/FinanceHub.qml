pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    readonly property var supportedCodes: ["GBP", "EUR", "USD", "CHF", "JPY", "CAD", "AUD", "BTC", "ETH", "SOL"]
    readonly property string scriptPath: Qt.resolvedUrl("../scripts/desktop_expansion/finance_hub.py").toString().replace(/^file:\/\//, "")

    readonly property var prefs: Config.options?.desktopExpansion?.finance ?? ({})
    readonly property string savedFrom: String(prefs.from ?? "GBP")
    readonly property string savedTo: String(prefs.to ?? "EUR")

    property var consumers: ({})
    readonly property bool active: Object.keys(consumers).length > 0

    property var usdPerUnit: ({})
    property double ratesUpdatedAt: 0
    property bool ratesStale: false
    property var conversion: null
    property var portfolio: null
    property var gateway: ({ connected: false, port: null, label: "Offline" })
    property bool busy: false
    property string lastError: ""

    function cloneObj(value) {
        return value && typeof value === "object" && !Array.isArray(value)
            ? JSON.parse(JSON.stringify(value)) : ({});
    }

    function acquire(token) {
        consumers = Object.assign({}, consumers, { [token]: true });
    }

    function release(token) {
        const next = Object.assign({}, consumers);
        delete next[token];
        consumers = next;
    }

    function savePair(fromCode, toCode) {
        const expansion = cloneObj(Config.options.desktopExpansion);
        const finance = cloneObj(expansion.finance);
        finance.from = fromCode;
        finance.to = toCode;
        expansion.finance = finance;
        Config.options.desktopExpansion = expansion;
    }

    function callBackend(request, proc) {
        proc.command = ["python3", scriptPath, JSON.stringify(request)];
        proc.running = true;
    }

    function refreshRates(force = false) {
        if (ratesProc.running) return;
        callBackend({ action: "rates", force: force }, ratesProc);
    }

    function convert(amount, fromCode, toCode, force = false) {
        const num = Number(amount);
        if (!Number.isFinite(num) || num < 0) {
            conversion = null;
            return;
        }
        if (fromCode === toCode) {
            conversion = {
                amount: num, from: fromCode, to: toCode, rate: 1, inverseRate: 1,
                result: num, formattedAmount: String(num), formattedResult: String(num),
                formatted: `${num} ${fromCode} = ${num} ${toCode}`, stale: false
            };
            return;
        }
        callBackend({ action: "convert", amount: num, from: fromCode, to: toCode, force: force }, convertProc);
    }

    function refreshPortfolio() {
        if (portfolioProc.running) return;
        busy = true;
        callBackend({ action: "portfolio" }, portfolioProc);
    }

    function importCsv(path) {
        busy = true;
        lastError = "";
        callBackend({ action: "import_csv", path: path }, portfolioProc);
    }

    function clearPortfolio() {
        busy = true;
        lastError = "";
        callBackend({ action: "clear_portfolio" }, portfolioProc);
    }

    function findLatestCsv(callback) {
        csvFinder.onFound = callback;
        callBackend({ action: "find_latest_csv" }, csvFinder);
    }

    onActiveChanged: {
        if (active) {
            refreshRates(false);
            refreshPortfolio();
        }
    }

    Process {
        id: ratesProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) {
                        root.usdPerUnit = payload.data.usdPerUnit ?? ({});
                        root.ratesUpdatedAt = payload.data.updatedAt ?? 0;
                        root.ratesStale = !!payload.data.stale;
                        root.lastError = payload.data.error ?? "";
                    }
                } catch (e) {
                    root.lastError = "Unable to load exchange rates";
                }
            }
        }
    }

    Process {
        id: convertProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) {
                        root.conversion = payload.data;
                        root.lastError = payload.data.error ?? "";
                    } else if (payload.error) {
                        root.lastError = payload.error;
                    }
                } catch (e) {
                    root.lastError = "Conversion failed";
                }
            }
        }
    }

    Process {
        id: portfolioProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) {
                        root.portfolio = payload.data.portfolio ?? null;
                        root.gateway = payload.data.gateway ?? ({ connected: false, port: null, label: "Offline" });
                    } else if (payload.error) {
                        root.lastError = payload.error;
                    }
                } catch (e) {
                    root.lastError = "Unable to read portfolio data";
                }
            }
        }
        onExited: root.busy = false
    }

    Process {
        id: csvFinder
        property var onFound: null
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data && typeof csvFinder.onFound === "function") {
                        csvFinder.onFound(payload.data.path || "");
                    }
                } catch (_) {}
                csvFinder.onFound = null;
            }
        }
    }
}
