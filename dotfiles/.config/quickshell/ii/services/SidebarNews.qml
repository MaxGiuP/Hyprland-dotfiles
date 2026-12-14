pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// Importing this service does no work: the card owns its explicit panel demand.
Singleton {
    id: root
    readonly property var defaultFeeds: ["https://feeds.bbci.co.uk/news/uk/rss.xml", "https://feeds.bbci.co.uk/news/technology/rss.xml"]
    readonly property var preferences: Config.options?.desktopExpansion?.sidebarWidgets?.news ?? ({})
    readonly property bool enabled: preferences.enabled ?? true
    readonly property var feeds: {
        // JsonAdapter restores QVariantList/Qt sequence wrappers, not JS arrays.
        const value = preferences.feeds;
        if (value === undefined || value === null) return defaultFeeds;
        try {
            const normalized = JSON.parse(JSON.stringify(value));
            return Array.isArray(normalized) ? normalized.slice(0, 2) : defaultFeeds;
        } catch (e) { return defaultFeeds; }
    }
    property var owners: []
    readonly property bool active: Config.ready && enabled && owners.length > 0
    property bool busy: false
    property bool inFlight: false
    property var items: []
    property var feedStates: []
    property string error: ""
    property string requestedFeeds: ""
    property bool received: false
    property bool cancelled: false
    property bool terminating: false
    property bool restartPending: false
    function acquire(owner) { if (!owners.includes(owner)) owners = owners.concat([owner]); }
    function release(owner) { owners = owners.filter(value => value !== owner); }
    function save(changes) {
        const expansion = Config.options.desktopExpansion ?? {};
        const widgets = expansion.sidebarWidgets ?? {};
        Config.options.desktopExpansion = Object.assign({}, expansion, {sidebarWidgets: Object.assign({}, widgets, {news: Object.assign({}, preferences, changes)})});
    }
    function urlAllowed(url) {
        return /^https:\/\/[a-zA-Z0-9.-]+(?::443)?(?:\/[^\s]*)?$/.test(url) && !/^https:\/\/(?:localhost|127\.|0\.|10\.|192\.168\.)/i.test(url);
    }
    function setFeed(index, value) {
        value = value.trim();
        if (!urlAllowed(value)) { error = "Use a public HTTPS feed URL (port 443)."; return false; }
        let next = feeds.slice();
        if (index < 0) { if (next.length >= 2) { error = "Choose at most two feeds."; return false; } next.push(value); }
        else next[index] = value;
        save({feeds: next}); error = ""; return true;
    }
    function removeFeed(index) { save({feeds: feeds.filter((url, i) => i !== index)}); }
    function reset() { save({feeds: defaultFeeds.slice(), enabled: true}); error = ""; }
    function refresh(force) {
        if (!active) return;
        if (inFlight || terminating) { restartPending = true; return; }
        restartPending = false;
        cancelled = false;
        requestedFeeds = JSON.stringify(feeds);
        received = false;
        fetchProcess.command = ["python3", Qt.resolvedUrl("../scripts/desktop_expansion/news_feed.py").toString().replace(/^file:\/\//, ""), requestedFeeds].concat(force ? ["--force"] : []);
        inFlight = true;
        busy = true;
        fetchProcess.running = true;
    }
    function openArticle(url) {
        // Feed/backend validation is authoritative; argv avoids any shell interpretation.
        if (items.some(item => item.url === url) && /^https:\/\//.test(url)) Quickshell.execDetached(["xdg-open", url]);
    }
    onActiveChanged: {
        if (active) refresh(false);
        else { cancelled = true; restartPending = false; if (inFlight) terminating = true; busy = false; fetchProcess.running = false; }
    }
    onFeedsChanged: {
        items = []; feedStates = [];
        cancelled = true;
        if (inFlight) terminating = true; busy = false;
        fetchProcess.running = false;
        Qt.callLater(() => { if (root.active) root.refresh(false); });
    }
    // Opening the news panel and explicit refreshes remain available while gaming.
    Timer {
        interval: 900000
        running: root.active && !SmartGameMode.deferBackgroundWork
        repeat: true
        onTriggered: root.refresh(false)
    }
    Process {
        id: fetchProcess
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.cancelled || !root.active || root.requestedFeeds !== JSON.stringify(root.feeds)) return;
                try {
                    const data = JSON.parse(text);
                    root.items = data.items ?? [];
                    root.feedStates = data.feeds ?? [];
                    root.error = data.error ?? "";
                    root.received = true;
                } catch (e) { root.error = "Could not read feed results."; }
            }
        }
        stderr: StdioCollector {}
        onExited: (exitCode, exitStatus) => {
            if (root.active && !root.cancelled && !root.received && exitCode !== 0) root.error = "News helper failed (" + exitCode + ").";
            root.inFlight = false;
            root.busy = false;
            root.terminating = false;
            // Wait until SIGTERM finishes before restarting the helper. Reopening during
            // that window must queue new demand, not silently lose the fetch.
            Qt.callLater(() => { if (root.active && root.restartPending) root.refresh(false); });
        }
    }
}
