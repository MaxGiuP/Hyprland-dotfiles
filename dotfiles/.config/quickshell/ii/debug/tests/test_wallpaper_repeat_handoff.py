"""Exercise production reveal functions, frame warmup, animation and shader.

Isolated Xvfb/OpenGL fixture with real Qt Images and final pixel assertions;
no live config, palette workers, or desktop windows. Shell/monitor plumbing
is substituted, but transition lifecycle code is extracted unchanged.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class WallpaperRepeatHandoffTest(unittest.TestCase):
    def test_consecutive_local_wallpapers_release_the_reveal(self):
        source_path = Path(os.environ.get('WALLPAPER_BACKGROUND_SOURCE', ROOT / 'modules/ii/background/Background.qml'))
        source = source_path.read_text()
        properties = source[source.index('        property bool wallpaperAnimationArmed:'):source.index('        readonly property real wallpaperRevealOriginX:')]
        functions = source[source.index('        function wallpaperSourceSize(') if '        function wallpaperSourceSize(' in source else source.index('        function commitWallpaperPath('):source.index('        function startWallpaperPreloadWarmupIfReady(')]
        handler = source[source.index('        onWallpaperPathChanged:'):source.index('        Component.onCompleted:')]
        animation = source[source.index('        SequentialAnimation {\n            id: wallpaperRevealAnimation'):source.index('        FrameAnimation {\n            running: bgRoot.wallpaperPreloadWarming')]
        renderer = source[source.index('            Item {\n                id: wallpaperRevealSourceItem'):source.index('            Rectangle {\n                id: tvWorkspaceBackground')]
        main_image = source[source.index('            StyledImage {'):source.index('            Item {\n                id: wallpaperRevealSourceItem')]
        size_block = re.search(r'                sourceSize \{.*?\n                \}', main_image, re.S)
        if size_block:
            main_size = size_block.group(0)
        else:
            main_size = re.search(r'                sourceSize: [^\n]+', main_image).group(0)
        shader = (ROOT / 'modules/ii/background/shaders/wallpaper_reveal.frag.qsb').as_uri()
        renderer = renderer.replace('"shaders/wallpaper_reveal.frag.qsb"', '"' + shader + '"')
        with tempfile.TemporaryDirectory(prefix='wallpaper-handoff-') as directory:
            d = Path(directory)
            # Tiny local images, including a path needing URL escaping.
            paths = []
            for name, color in [('a', '#ff0000'), ('b space', '#00ff00'), ('c', '#0000ff'), ('d', '#ffffff')]:
                p = d / (name + '.svg')
                p.write_text('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="' + color + '"/></svg>')
                paths.append(str(p))
            import json
            qml = '''import QtQuick
import QtTest
TestCase {
    id: test
    name: "WallpaperRepeatHandoff"
    when: windowShown
    width: 32; height: 32
    visible: true
    Item {
        id: bgRoot
        property string wallpaperPath: ""
        property bool wallpaperIsVideo: false
        property bool wallpaperSafetyTriggered: false
''' + properties + functions + handler + '''
        anchors.fill: parent
        property real screenWidth: width
        property real screenHeight: height
        property real monitorScale: 1
        property real effectiveWallpaperScale: 2
        property real wallpaperRevealOriginX: screenWidth
        property real wallpaperRevealOriginY: 0
        property real wallpaperRevealEdge: 4
        property real wallpaperRevealMaxRadius: 80
        property real wallpaperRevealRadius: wallpaperRevealMaxRadius * wallpaperRevealProgress
        function updateZoomScale() {}
        Image {
            id: wallpaper; anchors.fill: parent
            source: bgRoot.displayedWallpaperPath; asynchronous: true; cache: false
''' + main_size + '''
            onSourceChanged: bgRoot.startWallpaperRevealHandoffIfReady()
            onStatusChanged: bgRoot.startWallpaperRevealHandoffIfReady()
        }
''' + animation + renderer + '''
    }
    function test_decode_budget() {
        bgRoot.screenWidth = 7680;
        bgRoot.screenHeight = 4320;
        bgRoot.monitorScale = 2;
        const w = wallpaper.sourceSize.width, h = wallpaper.sourceSize.height;
        bgRoot.screenWidth = 32;
        bgRoot.screenHeight = 32;
        bgRoot.monitorScale = 1;
        verify(w <= 4096, "decode width budget exceeded: " + w);
        verify(h <= 4096);
        verify(w * h <= 8 * 1024 * 1024);
    }
    function test_nonfinite_decode_inputs() {
        const values = [NaN, Infinity, -Infinity, 0, -1, 1e308];
        for (let i=0; i<values.length; ++i) {
            bgRoot.screenWidth = values[i];
            bgRoot.screenHeight = values[i];
            bgRoot.monitorScale = values[i];
            const size = bgRoot.wallpaperSourceSize(values[i]);
            bgRoot.screenWidth = 32;
            bgRoot.screenHeight = 32;
            bgRoot.monitorScale = 1;
            verify(Number.isFinite(size.width) && Number.isFinite(size.height));
            verify(size.width >= 1 && size.height >= 1);
            verify(size.width <= 4096 && size.height <= 4096);
            verify(size.width * size.height <= 8 * 1024 * 1024);
        }
    }
    function test_reselect_current_before_readiness() {
        const paths = ''' + json.dumps(paths) + ''';
        bgRoot.commitWallpaperPath(paths[0]);
        bgRoot.wallpaperAnimationArmed = true;
        bgRoot.wallpaperPath = paths[0];
        tryCompare(wallpaper, "status", Image.Ready);
        bgRoot.wallpaperPath = paths[1];
        bgRoot.wallpaperPath = paths[0];
        tryCompare(bgRoot, "wallpaperRevealActive", false, 5000);
        compare(bgRoot.displayedWallpaperPath, paths[0]);
        compare(grabImage(bgRoot).pixel(16,16), "#ff0000");
    }
    function test_error_does_not_discard_newer_selection() {
        const paths = ''' + json.dumps(paths) + ''';
        bgRoot.commitWallpaperPath(paths[0]);
        bgRoot.wallpaperAnimationArmed = true;
        bgRoot.wallpaperPath = paths[0];
        tryCompare(wallpaper, "status", Image.Ready);
        bgRoot.wallpaperPath = paths[0] + ".missing";
        bgRoot.wallpaperPath = paths[2];
        tryCompare(bgRoot, "displayedWallpaperPath", paths[2]);
        tryCompare(bgRoot, "wallpaperRevealActive", false);
        tryCompare(wallpaper, "status", Image.Ready);
        compare(grabImage(bgRoot).pixel(16,16), "#0000ff");
    }
    function test_missing_retains_current_without_retry() {
        const paths = ''' + json.dumps(paths) + ''';
        bgRoot.commitWallpaperPath(paths[0]);
        bgRoot.wallpaperPath = paths[0];
        bgRoot.wallpaperAnimationArmed = true;
        tryCompare(wallpaper, "status", Image.Ready);
        bgRoot.wallpaperPath = paths[0] + ".missing";
        tryCompare(bgRoot, "wallpaperRevealActive", false);
        wait(100);
        compare(bgRoot.displayedWallpaperPath, paths[0]);
        compare(grabImage(bgRoot).pixel(16,16), "#ff0000");
    }
    function test_rapid_latest_wins() {
        const paths = ''' + json.dumps(paths) + ''';
        bgRoot.commitWallpaperPath(paths[0]);
        bgRoot.wallpaperPath = paths[0];
        bgRoot.wallpaperAnimationArmed = true;
        for (let i=0; i<24; ++i) {
            bgRoot.wallpaperPath = paths[1 + (i % 3)];
            wait(10);
        }
        bgRoot.wallpaperPath = paths[2];
        tryCompare(bgRoot, "wallpaperRevealActive", false, 5000);
        compare(bgRoot.displayedWallpaperPath, paths[2]);
        compare(bgRoot.queuedRevealWallpaperPath, "");
        compare(grabImage(bgRoot).pixel(16,16), "#0000ff");
    }
    function test_repeat() {
        const paths = ''' + json.dumps(paths) + ''';
        bgRoot.commitWallpaperPath(paths[0]);
        bgRoot.wallpaperAnimationArmed = true;
        bgRoot.wallpaperPath = paths[0];
        tryCompare(wallpaper, "status", Image.Ready);
        for (let i = 1; i < paths.length; ++i) {
            bgRoot.wallpaperPath = paths[i];
            tryCompare(bgRoot, "displayedWallpaperPath", paths[i]);
            tryCompare(bgRoot, "wallpaperRevealActive", false);
            compare(bgRoot.wallpaperRevealHandoffPending, false);
            compare(bgRoot.queuedRevealWallpaperPath, "");
            const pixel = grabImage(bgRoot);
            const colors = ["#ff0000", "#00ff00", "#0000ff", "#ffffff"];
            compare(pixel.pixel(16, 16), colors[i]);
        }
    }
}
'''
            (d / 'tst_repeat.qml').write_text(qml)
            env = dict(os.environ, QT_QPA_PLATFORM='xcb', QSG_RHI_BACKEND='opengl', LIBGL_ALWAYS_SOFTWARE='1')
            env.pop('QT_QUICK_BACKEND', None)
            result = subprocess.run(['xvfb-run', '-a', '/usr/lib/qt6/bin/qmltestrunner', '-input', str(d)], env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
