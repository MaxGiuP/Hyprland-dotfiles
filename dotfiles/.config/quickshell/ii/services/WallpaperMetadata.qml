pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

// One dimension lookup for the selected wallpaper, shared by every monitor.
// Cache only the watched path: revisiting an unwatched file must revalidate it.
Singleton {
    id: root
    readonly property string wallpaperPath: Config.options.background.wallpaperPath
    readonly property bool isVideo: FileUtils.isVideoWallpaper(wallpaperPath)
    readonly property string path: isVideo ? Config.options.background.thumbnailPath : wallpaperPath
    property var cache: ({})
    property int generation: 0
    property int revision: 0
    property bool requestPending: false
    readonly property var dimensions: cache[path] ?? null

    function request(requestedPath) {
        if (!requestedPath || requestedPath !== root.path || cache[requestedPath]) return;
        if (identify.running && identify.sampledPath === requestedPath && identify.sampledGeneration === generation) return;
        requestPending = true;
        refresh.restart();
    }
    function invalidate(changedPath) {
        if (changedPath !== root.path) return;
        generation += 1;
        cache = ({});
        revision += 1;
        request(changedPath);
    }
    function acceptResult(sampledPath, sampledGeneration, output, code) {
        if (sampledPath !== root.path || sampledGeneration !== generation) return;
        const fields = output.trim().split(/\s+/).map(Number);
        const valid = code === 0 && fields.length === 2 && fields.every(value => Number.isFinite(value) && value > 0);
        const next = {};
        next[sampledPath] = { width: valid ? fields[0] : 0, height: valid ? fields[1] : 0 };
        cache = next;
        revision += 1;
    }
    onPathChanged: invalidate(path)
    Component.onCompleted: request(path)

    FileView {
        path: root.path
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: root.invalidate(root.path)
    }
    Timer {
        id: refresh
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.requestPending || identify.running) return;
            root.requestPending = false;
            identify.sampledPath = root.path;
            identify.sampledGeneration = root.generation;
            identify.running = true;
        }
    }
    Process {
        id: identify
        property string sampledPath: ""
        property int sampledGeneration: 0
        command: ["magick", "identify", "-ping", "-format", "%w %h", sampledPath + "[0]"]
        stdout: StdioCollector { id: result }
        onExited: code => {
            root.acceptResult(sampledPath, sampledGeneration, result.text, code);
            if (root.requestPending) refresh.restart();
        }
    }
}
