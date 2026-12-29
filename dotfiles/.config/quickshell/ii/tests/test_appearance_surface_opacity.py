"""Verify real Appearance.qml semantic surfaces stay opaque even with transparency enabled."""
from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class AppearanceSurfaceOpacityTests(unittest.TestCase):
    def test_semantic_surfaces_and_spawned_controls_stay_opaque(self) -> None:
        with tempfile.TemporaryDirectory(prefix="appearance-opacity-") as temporary:
            r = Path(temporary)

            def put(rel: str, content: str) -> None:
                dest = r / rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_text(content)

            for rel in (
                "modules/common/Appearance.qml",
                "modules/common/functions/ColorUtils.qml",
                "modules/common/widgets/StyledComboBox.qml",
                "modules/common/widgets/StyledScrollBar.qml",
                "modules/common/widgets/StyledRectangularShadow.qml",
                "modules/common/widgets/StyledText.qml",
                "modules/common/widgets/MaterialSymbol.qml",
            ):
                put(rel, (ROOT / rel).read_text())

            put(
                "modules/common/functions/FileUtils.qml",
                "pragma Singleton\nimport QtQuick\nQtObject { function isVideoWallpaper(p) { return false; } }\n",
            )
            put(
                "modules/common/Config.qml",
                """pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject accessibility: QtObject {
            property bool reduceMotion: true
            property bool reduceTransparency: false
            property bool highContrast: false
            property real textScale: 1.0
            property string cursorTheme: ""
            property int cursorSize: 24
        }
        property QtObject appearance: QtObject {
            property bool extraBackgroundTint: true
            property QtObject transparency: QtObject {
                property bool enable: true
                property bool automatic: false
                property real backgroundTransparency: 0.25
                property real contentTransparency: 0.77
            }
            property QtObject fonts: QtObject {
                property string main: "Sans"
                property string numbers: "Sans"
                property string title: "Sans"
                property string iconNerd: "Monospace"
                property string monospace: "Monospace"
                property string reading: "Sans"
                property string expressive: "Sans"
            }
        }
        property QtObject background: QtObject {
            property string wallpaperPath: ""
            property string thumbnailPath: ""
        }
        property QtObject bar: QtObject {
            property int cornerStyle: 0
            property bool bottom: false
            property bool verbose: false
        }
    }
}
""",
            )
            put(
                "modules/common/Translation.qml",
                "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s; } }\n",
            )
            put(
                "services/Fixture.qml",
                "import QtQuick\nQtObject {}\n",
            )
            put(
                "shell.qml",
                """import QtQuick
import QtQuick.Controls.Basic as Basic
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

ShellRoot {
    id: driver
    property int phase: 0

    function check(cond, msg) {
        if (!cond) {
            console.error("OPACITY_FAIL " + msg)
            Qt.quit()
            throw new Error(msg)
        }
    }

    function checkAllTokens(label) {
        const names = [
            "colLayer0Base", "colLayer0", "colLayer0Hover", "colLayer0Active", "colLayer0Border",
            "colLayer1Base", "colLayer1", "colLayer1Hover", "colLayer1Active",
            "colLayer2Base", "colLayer2", "colLayer2Hover", "colLayer2Active", "colLayer2Disabled",
            "colLayer3Base", "colLayer3", "colLayer3Hover", "colLayer3Active",
            "colLayer4Base", "colLayer4", "colLayer4Hover", "colLayer4Active",
            "colBackgroundSurfaceContainer",
            "colSurfaceContainerLow", "colSurfaceContainer",
            "colSurfaceContainerHigh", "colSurfaceContainerHighest"
        ]
        const alphas = {}
        for (const n of names) {
            const c = Appearance.colors[n]
            alphas[n] = c.a
            check(c.a === 1, label + ": " + n + " alpha=" + c.a)
        }
        return alphas
    }

    Window {
        id: win
        visible: true
        width: 500
        height: 400
        color: Appearance.colors.colLayer0
        palette.window: Appearance.colors.colLayer0
        palette.base: Appearance.colors.colSurfaceContainer
        palette.button: Appearance.colors.colLayer3
        palette.text: Appearance.colors.colOnSurface
        palette.windowText: Appearance.colors.colOnLayer0

        Basic.Popup {
            id: basicPopup
            width: 180
            height: 80
        }
        Basic.Dialog {
            id: basicDialog
            width: 220
            height: 120
        }
        Basic.Menu {
            id: basicMenu
            Basic.MenuItem { text: "Item" }
        }
        StyledComboBox {
            id: combo
            width: 180
            model: ["One", "Two"]
        }
    }

    Timer {
        interval: 80
        running: true
        repeat: true
        onTriggered: {
            if (driver.phase === 0) {
                // Mode 1: manual transparency enabled (0.25 bg, 0.77 content)
                Config.options.appearance.transparency.enable = true
                Config.options.appearance.transparency.automatic = false
                Config.options.appearance.transparency.backgroundTransparency = 0.25
                Config.options.appearance.transparency.contentTransparency = 0.77
                checkAllTokens("manual-enabled")
                check(Appearance.colors.colGlassLayer0.a < 1, "colGlassLayer0 should stay translucent when enabled")
                check(Appearance.colors.colGlassSurfaceContainer.a < 1, "colGlassSurfaceContainer should stay translucent when enabled")

                basicPopup.open()
                basicDialog.open()
                basicMenu.open()
                combo.popup.open()
                check(basicPopup.background.color.a === 1, "Basic.Popup background must be opaque")
                check(basicDialog.background.color.a === 1, "Basic.Dialog background must be opaque")
                check(basicMenu.background.color.a === 1, "Basic.Menu background must be opaque")
                // StyledComboBox popup background wraps StyledRectangularShadow + popupBackground Rectangle
                const comboBg = Array.from(combo.popup.background.children).find(ch => ch.border !== undefined && ch.color !== undefined)
                check(!!comboBg && comboBg.color.a === 1, "StyledComboBox popup background must be opaque (found=" + comboBg + ", alpha=" + (comboBg?.color?.a ?? "none") + ")")
                basicPopup.close()
                basicDialog.close()
                basicMenu.close()
                combo.popup.close()
            } else if (driver.phase === 1) {
                // Mode 2: automatic transparency enabled
                Config.options.appearance.transparency.enable = true
                Config.options.appearance.transparency.automatic = true
                checkAllTokens("auto-enabled")
                check(Appearance.contentTransparency > 0, "auto contentTransparency should be active when enabled")
            } else if (driver.phase === 2) {
                // Mode 3: transparency disabled -> contentTransparency must be 0
                Config.options.appearance.transparency.enable = false
                Config.options.appearance.transparency.automatic = false
                checkAllTokens("disabled")
                check(Appearance.contentTransparency === 0, "contentTransparency must be 0 when transparency.enable is false, got " + Appearance.contentTransparency)
                check(Appearance.backgroundTransparency === 0, "backgroundTransparency must be 0 when transparency.enable is false")
                check(Appearance.colors.colGlassLayer0.a === 1, "colGlassLayer0 must be opaque when transparency disabled")
                console.log("OPACITY_TEST_PASS")
                Qt.quit()
            }
            driver.phase++
        }
    }
}
""",
            )

            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_QUICK_CONTROLS_STYLE="Basic",
                XDG_CONFIG_HOME=str(r / "config"),
                XDG_STATE_HOME=str(r / "state"),
                XDG_CACHE_HOME=str(r / "cache"),
            )
            result = subprocess.run(
                ["qs", "-p", str(r), "--no-color"],
                env=env,
                text=True,
                capture_output=True,
                timeout=20,
            )
            output = result.stdout + result.stderr
            self.assertIn("OPACITY_TEST_PASS", output, output)
            for bad in ("OPACITY_FAIL", "TypeError", "ReferenceError", "Binding loop", "WARN scene:"):
                self.assertNotIn(bad, output, output)


if __name__ == "__main__":
    unittest.main()
