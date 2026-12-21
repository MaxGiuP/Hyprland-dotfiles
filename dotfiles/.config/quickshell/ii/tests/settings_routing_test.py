"""Verify Quickshell local Settings is the sole Settings entry and GNOME/KDE settings are filtered out."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
LOCAL_APPS = Path.home() / ".local/share/applications"


def test_local_xdg_settings_overrides():
    ii_settings = LOCAL_APPS / "ii-settings.desktop"
    assert ii_settings.exists(), "Missing ii-settings.desktop"
    text = ii_settings.read_text()
    assert "launch_quickshell_settings.sh" in text
    assert "Name=Settings" in text

    for hidden_id in (
        "org.gnome.Settings.desktop",
        "systemsettings.desktop",
        "kdesystemsettings.desktop",
        "kcm_bluetooth.desktop",
        "gnome-display-panel.desktop",
    ):
        override = LOCAL_APPS / hidden_id
        assert override.exists(), f"Missing XDG override for {hidden_id}"
        body = override.read_text()
        assert "Hidden=true" in body and "NoDisplay=true" in body, f"{hidden_id} not hidden"


def test_app_search_filters_external_de_settings():
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        os.symlink(ROOT / "modules", t / "modules")
        (t / "services").mkdir()
        (t / "services/AppSearch.qml").write_text((ROOT / "services/AppSearch.qml").read_text())
        (t / "services/qmldir").write_text("module qs.services\nsingleton AppSearch 1.0 AppSearch.qml\n")
        (t / "shell.qml").write_text("""
import QtQuick
import Quickshell
import qs.services

ShellRoot {
    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: {
            const blocked = [
                { id: "org.gnome.Settings", name: "Settings", execString: "gnome-control-center", command: ["gnome-control-center"], icon: "preferences-system", noDisplay: false, categories: ["Settings"] },
                { id: "systemsettings", name: "System Settings", execString: "systemsettings", command: ["systemsettings"], icon: "preferences-system", noDisplay: false, categories: ["Settings"] },
                { id: "kcm_bluetooth", name: "Bluetooth", execString: "systemsettings kcm_bluetooth", command: ["systemsettings", "kcm_bluetooth"], icon: "preferences-system-bluetooth", noDisplay: false, categories: ["Settings"] },
                { id: "gnome-display-panel", name: "Displays", execString: "gnome-control-center display", command: ["gnome-control-center", "display"], icon: "preferences-desktop-display", noDisplay: false, categories: ["Settings"] },
                { id: "com.ml4w.settings", name: "ML4W Settings", execString: "flatpak run com.ml4w.settings", command: ["flatpak", "run", "com.ml4w.settings"], icon: "preferences-system", noDisplay: false, categories: ["Settings"] },
            ];
            for (const app of blocked) {
                if (AppSearch.shouldShowApp(app))
                    throw Error("External DE settings app was NOT filtered: " + app.id);
            }
            const localSettings = {
                id: "ii-settings",
                name: "Settings",
                execString: "/home/linmax/.config/hypr/hyprland/scripts/launch_quickshell_settings.sh",
                command: ["/home/linmax/.config/hypr/hyprland/scripts/launch_quickshell_settings.sh"],
                icon: "preferences-system",
                noDisplay: false,
                categories: ["Settings", "System"],
            };
            if (!AppSearch.shouldShowApp(localSettings))
                throw Error("Local ii-settings was unexpectedly filtered out");
            console.log("SETTINGS_ROUTING_OK");
            Qt.quit();
        }
    }
}
""")
        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QS_NO_RELOAD_POPUP"] = "1"
        res = subprocess.run(
            ["/usr/bin/quickshell", "-p", str(t / "shell.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
        )
        output = res.stdout + res.stderr
        assert res.returncode == 0 and "SETTINGS_ROUTING_OK" in output, output


if __name__ == "__main__":
    test_local_xdg_settings_overrides()
    test_app_search_filters_external_de_settings()
    print("OK")
