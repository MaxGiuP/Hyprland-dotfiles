import QtQuick
import qs.modules.common

// Keep the outgoing page out of the input and rendering paths. Only the
// ready page moves, so a slow first load never consumes its own transition.
Loader {
    id: root
    required property var host
    property bool current: true
    property Item presented: null
    property real progress: 1
    readonly property real offset: Math.round(16 * (1 - progress))
    readonly property bool instant: Appearance.reduceMotion
    visible: current && status === Loader.Ready
    enabled: visible
    opacity: 0.16 + 0.84 * progress
    transform: Translate { y: root.offset }

    function finish() {
        enter.stop()
        progress = 1
    }
    function replay() {
        if (!current || instant || !host.visible || status !== Loader.Ready) return
        progress = 0
        enter.restart()
    }
    function prepareLoadedPage(item) {
        if (item && "settingsHost" in item) item.settingsHost = host
        if (item && host && item.palette !== undefined && host.palette !== undefined)
            item.palette = Qt.binding(() => root.host.palette)
    }
    function syncPageActivity(item, shown) {
        if ("pageActive" in item) item.pageActive = shown
        if ("panelActive" in item) item.panelActive = shown
    }
    function syncPage() {
        if (!item || !host) return
        if (item !== presented) prepareLoadedPage(item)
        const shown = current && status === Loader.Ready && host.visible
        syncPageActivity(item, shown)
        if (!current || status !== Loader.Ready) {
            presented = null
            finish()
            return
        }
        if (presented !== item) {
            presented = item
            host.applyRequestedNavigationTo(item)
            if (shown && !instant) replay()
            else finish()
        } else if (!shown) finish()
    }
    onInstantChanged: if (instant) finish()
    Connections {
        target: root.host
        function onVisibleChanged() { root.syncPage() }
    }
    onCurrentChanged: syncPage()
    onLoaded: syncPage()
    NumberAnimation {
        id: enter
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: 225
        easing.type: Easing.OutCubic
    }
}
