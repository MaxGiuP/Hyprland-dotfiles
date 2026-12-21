"""Regression tests for ScreencopyView DMA-BUF OpenGL teardown under QSG_RENDER_LOOP=basic.

Quickshell's WlDmaBufferQSGTexture::~WlDmaBufferQSGTexture() calls
QOpenGLContext::currentContext()->nativeInterface<QNativeInterface::QEGLContext>()
without checking for a null QOpenGLContext*. Under QSG_RENDER_LOOP=basic on Wayland,
hiding a PanelWindow/PopupWindow destroys its wl_surface and tears down scene-graph
nodes while QOpenGLContext::currentContext() is nullptr, causing a SIGSEGV at offset
0x8 inside QOpenGLContext::resolveInterface().
"""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BUILD_SCRIPT = ROOT / "native/dmabuf-context-guard/build.sh"
GUARD_LIB = Path.home() / ".local/lib/quickshell/libqsdmabufguard.so"
START_SCRIPT = Path.home() / ".config/hypr/hyprland/scripts/start_quickshell.sh"
LOCAL_QS = Path.home() / ".local/bin/qs"


def test_dmabuf_guard_wired_in_launchers():
    assert BUILD_SCRIPT.is_file() and os.access(BUILD_SCRIPT, os.X_OK), (
        f"Missing executable native build script: {BUILD_SCRIPT}"
    )
    start_text = START_SCRIPT.read_text()
    assert "dmabuf-context-guard/build.sh" in start_text
    assert "libqsdmabufguard.so" in start_text

    qs_text = LOCAL_QS.read_text()
    assert "libqsdmabufguard.so" in qs_text


def test_screencopy_window_hide_survives_basic_render_loop_and_cleans_ld_preload():
    if BUILD_SCRIPT.is_file() and os.access(BUILD_SCRIPT, os.X_OK):
        subprocess.run([str(BUILD_SCRIPT)], check=True, timeout=30)

    qml = """import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    property bool showTransient: true
    property int cycles: 0

    Process {
        running: true
        command: ["sh", "-c", "printf 'CHILD_LD_PRELOAD=%s\\\\n' \\"${LD_PRELOAD:-<empty>}\\""]
        stdout: SplitParser {
            onRead: data => console.log(data)
        }
    }

    PanelWindow {
        id: persistentBar
        visible: true
        implicitWidth: 32
        implicitHeight: 32
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Background
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        ScreencopyView {
            anchors.fill: parent
            captureSource: persistentBar.screen
            live: true
        }
    }

    PanelWindow {
        id: transientOverlay
        visible: root.showTransient
        implicitWidth: 64
        implicitHeight: 64
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Background
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        ScreencopyView {
            anchors.fill: parent
            captureSource: root.showTransient ? transientOverlay.screen : null
            live: true
        }
    }

    Timer {
        interval: 110
        running: true
        repeat: true
        onTriggered: {
            root.showTransient = !root.showTransient;
            root.cycles += 1;
            if (root.cycles >= 8) {
                console.log("SCREENCOPY_TEARDOWN_OK");
                Qt.quit();
            }
        }
    }
}
"""
    with tempfile.TemporaryDirectory() as tmp:
        shell_qml = Path(tmp) / "shell.qml"
        shell_qml.write_text(qml)
        env = dict(os.environ, QSG_RENDER_LOOP="basic")
        env.pop("LD_PRELOAD", None)
        result = subprocess.run(
            [str(LOCAL_QS), "-p", str(shell_qml), "--no-color"],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )

    combined = f"{result.stdout}\n{result.stderr}"
    assert result.returncode == 0, (
        f"Quickshell crashed during ScreencopyView window hide (rc={result.returncode}):\n{combined}"
    )
    assert "SCREENCOPY_TEARDOWN_OK" in combined, f"Did not complete hide/show cycles:\n{combined}"
    assert "CHILD_LD_PRELOAD=<empty>" in combined, (
        f"Guard leaked LD_PRELOAD into child process environment:\n{combined}"
    )
