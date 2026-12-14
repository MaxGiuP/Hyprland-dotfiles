pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    readonly property var preferences: Config.options?.desktopExpansion?.sidebarWidgets?.markets ?? ({})
    readonly property bool enabled: preferences.enabled === true
    readonly property var symbols: preferences.symbols ?? ["^FTSE", "^GSPC", "^IXIC"]
    // A scalar key avoids restarting requests when unrelated dashboard settings change.
    readonly property string symbolList: symbols.join(",")
    property var consumers: ({})
    readonly property bool active: enabled && Object.keys(consumers).length > 0
    property var quotes: []
    property string error: ""
    property string provider: "Yahoo Finance (public chart)"
    property double updatedAt: 0
    property double attemptedAt: 0
    property var backendCommand: ["python3", Qt.resolvedUrl("../scripts/desktop_expansion/markets.py").toString().replace(/^file:\/\//, "")]
    property bool busy: false
    readonly property int refreshPeriod: error ? 60000 : 900000

    function acquire(token) {
        consumers = Object.assign({}, consumers, {[token]: true});
    }
    function release(token) {
        const next = Object.assign({}, consumers);
        delete next[token];
        consumers = next;
    }
    function refresh(force = true) {
        if (!active || busy || !symbolList) return;
        attemptedAt = Date.now();
        error = "";
        fetcher.requestedSymbols = symbolList;
        fetcher.command = backendCommand.concat(["--symbols", symbolList], force ? ["--force"] : []);
        busy = true;
        fetcher.running = true;
    }
    function refreshIfDue() {
        if (Date.now() - attemptedAt >= refreshPeriod)
            refresh(false);
    }

    onActiveChanged: {
        if (active) {
            Qt.callLater(refreshIfDue);
        } else if (busy) {
            // Closing the last panel cancels its demand. Reopening during
            // process shutdown will start a fresh read from onExited.
            attemptedAt = 0;
            fetcher.requestedSymbols = "";
            fetcher.running = false;
        }
    }
    onSymbolListChanged: {
        quotes = [];
        updatedAt = 0;
        attemptedAt = 0;
        error = "";
        if (active) Qt.callLater(refreshIfDue);
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.active
        onTriggered: root.refreshIfDue()
    }
    Process {
        id: fetcher
        property string requestedSymbols: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.active || fetcher.requestedSymbols !== root.symbolList) return;
                try {
                    const data = JSON.parse(text);
                    root.quotes = data.quotes ?? [];
                    root.error = data.error ?? "";
                    root.provider = data.provider ?? root.provider;
                    root.updatedAt = data.updatedAt ?? 0;
                } catch (e) {
                    root.error = "Market data unavailable";
                }
            }
        }
        onExited: code => {
            root.busy = false;
            if (!root.active) return;
            if (requestedSymbols !== root.symbolList)
                Qt.callLater(root.refreshIfDue);
            else if (code !== 0)
                root.error = "Market provider unavailable";
        }
    }
}
