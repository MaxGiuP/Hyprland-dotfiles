#!/usr/bin/env python3
"""Run the real metadata QML/Process/FileView offscreen; no desktop surface."""
import os, pathlib, subprocess, tempfile
BASE = pathlib.Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='desktop-efficiency-') as tmp:
    root = pathlib.Path(tmp)
    common = root / 'modules/common'
    common.mkdir(parents=True)
    funcs = common / 'functions'
    funcs.mkdir(parents=True)
    (funcs / 'FileUtils.qml').write_text((BASE / 'modules/common/functions/FileUtils.qml').read_text())
    (funcs / 'qmldir').write_text('module qs.modules.common.functions\nsingleton FileUtils 1.0 FileUtils.qml\n')
    (common / 'Config.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { property var options: ({background: {wallpaperPath: "' + tmp + '/wall.ppm", thumbnailPath: ""}}) }')
    services = root / 'services'
    services.mkdir()
    (services / 'WallpaperMetadata.qml').write_text((BASE / 'services/WallpaperMetadata.qml').read_text())
    image = root / 'wall.ppm'
    image.write_text('P3\n2 1\n255\n255 0 0 0 255 0\n')
    subprocess.run(['magick', '-size', '6x1', 'xc:blue', str(root / 'replacement.ppm')], check=True)
    for service in ['SystemMetrics', 'ResourceUsage']:
        text = (BASE / ('services/' + service + '.qml')).read_text()
        text = text.replace('property bool demandTrackingEnabled: false', 'property bool demandTrackingEnabled: true')
        (services / (service + '.qml')).write_text(text)
    (root / 'shell.qml').write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    id: testRoot
    property int phase: 0
    property int ticks: 0
    property int savedRevision: 0
    property double savedNetworkAt: 0
    property bool dialogOpen: false
    Loader {
        id: dialog
        active: dialogOpen
        sourceComponent: Item { property int selectedIndex: 0 }
    }
    Component.onCompleted: {
        SystemMetrics.setConsumerDemand(this, true, ["network"]);
        ResourceUsage.setConsumerDemand(this, true, ["resources"]);
    }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            ticks++;
            if (ticks > 80) { console.error("FAIL metadata/watch timeout", phase, JSON.stringify(WallpaperMetadata.dimensions), WallpaperMetadata.path, WallpaperMetadata.requestPending); Qt.exit(1); }
            const dimensions = WallpaperMetadata.dimensions;
            if (phase === 0 && dimensions) {
                if (dimensions.width !== 2 || dimensions.height !== 1) { console.error("FAIL dimensions"); Qt.exit(1); }
                savedRevision = WallpaperMetadata.revision;
                for (let i = 0; i < 20; i++) WallpaperMetadata.request(WallpaperMetadata.path);
                phase = 1; ticks = 0;
            } else if (phase === 1 && ticks >= 4) {
                if (WallpaperMetadata.revision !== savedRevision) { console.error("FAIL cache dedup"); Qt.exit(1); }
                mutate.running = true; phase = 2; ticks = 0;
            } else if (phase === 2 && dimensions && dimensions.width === 4) {
                replace.running = true; phase = 3; ticks = 0;
            } else if (phase === 3 && dimensions && dimensions.width === 6 && ResourceUsage.memoryTotal > 1) {
                if (!SystemMetrics.networkDemand || !ResourceUsage.resourceDemand || ResourceUsage.memoryTotal <= 1) { console.error("FAIL initial demand sample"); Qt.exit(1); }
                SystemMetrics.setConsumerDemand(testRoot, false, ["network"]);
                ResourceUsage.setConsumerDemand(testRoot, false, ["resources"]);
                dialogOpen = true;
                phase = 4; ticks = 0;
            } else if (phase === 4 && ticks >= 3) {
                if (!dialog.item) { console.error("FAIL loader open"); Qt.exit(1); }
                dialogOpen = false;
                savedNetworkAt = SystemMetrics.lastNetTimestamp;
                phase = 5; ticks = 0;
            } else if (phase === 5 && ticks >= 15) {
                if (dialog.item || SystemMetrics.networkDemand || ResourceUsage.resourceDemand || SystemMetrics.lastNetTimestamp !== savedNetworkAt) { console.error("FAIL hidden demand/loader unload"); Qt.exit(1); }
                SystemMetrics.setConsumerDemand(testRoot, true, ["network"]);
                ResourceUsage.setConsumerDemand(testRoot, true, ["resources"]);
                phase = 6; ticks = 0;
            } else if (phase === 6 && SystemMetrics.lastNetTimestamp > savedNetworkAt && ResourceUsage.previousCpuStats) {
                console.log("PASS QML actual identify/cache/in-place+atomic file invalidation/demand pause+resume/loader lifecycle"); Qt.quit();
            }
        }
    }
    Process {
        id: replace
        command: ["mv", WallpaperMetadata.path.replace("wall.ppm", "replacement.ppm"), WallpaperMetadata.path]
    }
    Process {
        id: mutate
        command: ["magick", "-size", "4x1", "xc:red", WallpaperMetadata.path]
    }
}
''')
    env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QSG_RHI_BACKEND='software')
    env.pop('WAYLAND_DISPLAY', None)
    result = subprocess.run(['quickshell', '-p', str(root), '--no-color'], env=env, timeout=15, text=True, capture_output=True)
    print(result.stdout + result.stderr)
    if 'PASS QML actual' not in result.stdout + result.stderr:
        raise SystemExit(1)
    raise SystemExit(result.returncode)
