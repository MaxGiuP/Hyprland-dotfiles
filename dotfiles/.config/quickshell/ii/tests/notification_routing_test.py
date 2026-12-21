"""Tests for notification click destination routing, window focus fallback, and compositor activation grant."""
from pathlib import Path
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HYPR_ROOT = Path.home() / ".config/hypr"


def _run_qml_router_test() -> subprocess.CompletedProcess[str]:
    router_js = ROOT / "modules/common/functions/NotificationRouting.js"
    assert router_js.exists(), f"Missing {router_js}"

    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        (t / "tst_routing.qml").write_text(
            f"""
import QtQuick
import QtTest
import "{router_js.as_uri()}" as Routing

TestCase {{
    name: "NotificationRouting"

    function test_internal_shell_destinations() {{
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Timer", body: "Countdown finished" }})?.kind, "timer")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Pomodoro", body: "Break: 5 minutes" }})?.kind, "timer")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Weather Service", body: "GPS timed out." }})?.kind, "sidebar_today")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Weather", body: "Refreshing" }})?.kind, "sidebar_today")

        const ollama = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Ollama model installed", body: "Installed qwen3" }})
        compare(ollama?.kind, "sidebar_left_tab")
        compare(ollama?.tab, "ai")

        const gemini = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "New Gemini model available", body: "gemini-2.5-pro" }})
        compare(gemini?.kind, "sidebar_left_tab")
        compare(gemini?.tab, "ai")

        const trans = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Translation complete", body: "File is in /home/linmax/.config/illogical-impulse/translations/de_DE.json" }})
        compare(trans?.kind, "settings")
        compare(trans?.pageId, "language")
        compare(trans?.subTab, 2)

        const warp = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Cloudflare WARP", body: "Connection failed" }})
        compare(warp?.kind, "settings")
        compare(warp?.pageId, "connectivity")
        compare(warp?.subTab, 0)

        const bt = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Bluetooth", body: "Device disconnected" }})
        compare(bt?.kind, "settings")
        compare(bt?.pageId, "connectivity")
        compare(bt?.subTab, 1)

        const batt = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Low battery", body: "Consider plugging in" }})
        compare(batt?.kind, "settings")
        compare(batt?.pageId, "display")
        compare(batt?.subTab, 2)

        const clip = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Superpaste", body: "Usage: /superpaste" }})
        compare(clip?.kind, "settings")
        compare(clip?.pageId, "clipboard")

        const gpu = Routing.resolveSpecialDestination({{ appName: "notify-send", appIcon: "nvidia", summary: "GPU driver version mismatch", body: "nvidia-smi failed" }})
        compare(gpu?.kind, "settings")
        compare(gpu?.pageId, "system")
        compare(gpu?.subTab, 3)

        const storage = Routing.resolveSpecialDestination({{ appName: "notify-send", summary: "Check storage space", body: "Btrfs unallocated space is 0.0 GiB" }})
        compare(storage?.kind, "settings")
        compare(storage?.pageId, "system")
        compare(storage?.subTab, 1)

        const udiskieDev = Routing.resolveSpecialDestination({{ appName: "udiskie", summary: "Gerät erkannt", body: "Gerät ist unter /dev/loop0 erschienen" }})
        compare(udiskieDev?.kind, "settings")
        compare(udiskieDev?.pageId, "system-tools")
        compare(udiskieDev?.subTab, 2)

        const udiskieMounted = Routing.resolveSpecialDestination({{ appName: "udiskie", summary: "Device mounted", body: "Mounted on /run/media/linmax/USB_DRIVE" }})
        compare(udiskieMounted?.kind, "path")
        compare(udiskieMounted?.target, "/run/media/linmax/USB_DRIVE")

        const barLayout = Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Bar layout", body: "Updated modules" }})
        compare(barLayout?.kind, "settings")
        compare(barLayout?.pageId, "bar-layout")

        const wall = Routing.resolveSpecialDestination({{ appName: "", appIcon: "image-missing", summary: "Wallpaper file is missing", body: "Choose a replacement" }})
        compare(wall?.kind, "wallpaper_selector")

        const wall2 = Routing.resolveSpecialDestination({{ appName: "Wallpaper switcher", summary: "Wallpaper switcher", body: "Alright, try again!" }})
        compare(wall2?.kind, "wallpaper_selector")

        const rec = Routing.resolveSpecialDestination({{ appName: "Recorder", summary: "Recording Stopped", body: "Stopped" }})
        compare(rec?.kind, "recordings_dir")

        const quickmail = Routing.resolveSpecialDestination({{ appName: "QuickMail", summary: "QuickMail is not installed", body: "Install QuickMail" }})
        compare(quickmail?.kind, "settings")
        compare(quickmail?.pageId, "accounts")
        compare(quickmail?.subTab, 1)
    }}

    function test_localized_german_and_italian_shell_notifications() {{
        // German (de_DE)
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Wetterdienst", body: "GPS-Zeitüberschreitung" }})?.kind, "sidebar_today")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Wetter", body: "Aktualisiere" }})?.kind, "sidebar_today")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Niedriger Akkustand", body: "Bitte anschließen" }})?.pageId, "display")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Kritisch niedrige Batterie", body: "Bitte laden" }})?.pageId, "display")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Andocken", body: "Kein Starter gefunden" }})?.pageId, "personalisation")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Musik erkannt", body: "Artist - Song" }})?.pageId, "audio")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Dampf kann nicht starten", body: "Fehler" }})?.pageId, "system")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Willkommens-App", body: "Viel Spaß" }})?.pageId, "home")

        // Italian (it_IT)
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Servizio meteo", body: "GPS scaduto" }})?.kind, "sidebar_today")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "Batteria quasi scarica", body: "Collega il caricatore" }})?.pageId, "display")
        compare(Routing.resolveSpecialDestination({{ appName: "Shell", summary: "App di benvenuto", body: "Benvenuto" }})?.pageId, "home")
    }}

    function test_kde_connect_and_phone_notifications_route_to_kde_connect_panel() {{
        const daemonNotif = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Gmail",
            body: "Security alert"
        }})
        compare(daemonNotif?.kind, "kde_connect")

        const phoneNotif = Routing.resolveSpecialDestination({{
            isPhoneNotif: true,
            appName: "WhatsApp",
            deviceId: "pixel10",
            summary: "Alice",
            body: "Hey!"
        }})
        compare(phoneNotif?.kind, "kde_connect")
    }}

    function test_url_and_file_extraction_fallback() {{
        const urlDest = Routing.resolveContentDestination({{
            appName: "CustomWebhook",
            summary: "Build failed",
            body: "Inspect logs at https://ci.example.com/builds/42/log."
        }})
        compare(urlDest?.kind, "url")
        compare(urlDest?.target, "https://ci.example.com/builds/42/log")

        const anchorDest = Routing.resolveContentDestination({{
            appName: "NotifyScript",
            summary: "Report ready",
            body: 'Open <a href="https://example.org/report?id=7">the report</a> now'
        }})
        compare(anchorDest?.kind, "url")
        compare(anchorDest?.target, "https://example.org/report?id=7")

        const pathDest = Routing.resolveContentDestination({{
            appName: "CustomScript",
            summary: "Saved export",
            body: "Output written to /home/linmax/Documents/export.csv"
        }})
        compare(pathDest?.kind, "path")
        compare(pathDest?.target, "/home/linmax/Documents/export.csv")
    }}

    function test_best_matching_window_selection() {{
        const windows = [
            {{ address: "0x1", mapped: true, hidden: false, class: "brave-browser", initialClass: "brave-browser", title: "Ollama - Brave", focusHistoryID: 3 }},
            {{ address: "0x2", mapped: true, hidden: false, class: "brave-browser", initialClass: "brave-browser", title: "Telegram Web - Brave", focusHistoryID: 1 }},
            {{ address: "0x3", mapped: true, hidden: false, class: "org.telegram.desktop", initialClass: "org.telegram.desktop", title: "Max Chat", focusHistoryID: 4 }},
            {{ address: "0x4", mapped: true, hidden: false, class: "kitty", initialClass: "kitty", title: "nvim ~/dotfiles", focusHistoryID: 2 }}
        ]

        // Exact desktopEntry / startupClass match beats generic title match and picks most recent focusHistoryID
        const tgMatch = Routing.findMatchingWindow(
            {{ appName: "Telegram Desktop", desktopEntry: "org.telegram.desktop", summary: "Alice" }},
            {{ id: "org.telegram.desktop.desktop", startupClass: "org.telegram.desktop", name: "Telegram Desktop" }},
            windows
        )
        compare(tgMatch?.address, "0x3")

        // Browser notification matches browser window and prefers title matching summary/sender over unrelated browser window
        const braveTitleMatch = Routing.findMatchingWindow(
            {{ appName: "Brave", desktopEntry: "brave-browser", summary: "Ollama", body: "Model ready" }},
            {{ id: "brave-browser.desktop", startupClass: "brave-browser", name: "Brave" }},
            windows
        )
        compare(braveTitleMatch?.address, "0x1")

        // Without title match, browser notification picks the most recently focused matching window (lowest focusHistoryID)
        const braveRecentMatch = Routing.findMatchingWindow(
            {{ appName: "Brave", desktopEntry: "brave-browser", summary: "Calendar reminder", body: "Meeting in 5m" }},
            {{ id: "brave-browser.desktop", startupClass: "brave-browser", name: "Brave" }},
            windows
        )
        compare(braveRecentMatch?.address, "0x2")

        // Body subject matching disambiguates multiple windows of the same IDE/terminal app
        // even when summary is just the app's own name or an inactive Hyprland group tab (hidden: true)
        const multiWindows = [
            {{ address: "0xa1", mapped: true, hidden: false, class: "antigravity", initialClass: "antigravity", title: "Fix Notification System - Antigravity", focusHistoryID: 0 }},
            {{ address: "0xa2", mapped: true, hidden: false, class: "antigravity", initialClass: "antigravity", title: "Memecoin Trading Strategies And Filters - Antigravity", focusHistoryID: 3 }},
            {{ address: "0xk1", mapped: true, hidden: false, class: "kitty", initialClass: "kitty", title: "nvim ~/dotfiles", focusHistoryID: 1 }},
            {{ address: "0xk2", mapped: true, hidden: true, class: "kitty", initialClass: "kitty", title: "Antigravity CLI · Festive Theme Setup", focusHistoryID: 4 }}
        ]

        const agMatch = Routing.findMatchingWindow(
            {{ appName: "Antigravity", desktopEntry: "antigravity", summary: "Antigravity", body: "Agent finished: Memecoin Trading Strategies And Filters" }},
            {{ id: "antigravity.desktop", startupClass: "antigravity", name: "Antigravity" }},
            multiWindows
        )
        compare(agMatch?.address, "0xa2")

        const kittyMatch = Routing.findMatchingWindow(
            {{ appName: "kitty", desktopEntry: "kitty", appIcon: "/usr/lib/kitty/logo/kitty.png", summary: "Antigravity CLI needs tool confirmation", body: "" }},
            {{ id: "kitty.desktop", startupClass: "kitty", name: "kitty" }},
            multiWindows
        )
        compare(kittyMatch?.address, "0xk2")
    }}
}}
"""
        )
        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        return subprocess.run(
            ["/usr/lib/qt6/bin/qmltestrunner", "-input", str(t / "tst_routing.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )


def test_notification_routing_logic():
    res = _run_qml_router_test()
    output = res.stdout + res.stderr
    assert res.returncode == 0, f"qmltestrunner failed:\n{output}"
    assert "Totals:" in output and "0 failed" in output, output


def test_notifications_service_records_activation_grant_and_focuses_windows():
    notif_service = (ROOT / "services/Notifications.qml").read_text()
    assert "NotificationRouting" in notif_service, "Notifications.qml should use NotificationRouting"
    assert "focusNotificationWindow" in notif_service, "Notifications.qml should focus existing app windows before spawning a new instance"
    assert "notifyActivationIntent" in notif_service, "Notifications.qml should grant compositor focus for intentional notification clicks"


def test_settings_history_cards_are_clickable():
    settings_qml = (ROOT / "modules/settings/NotificationsFocusConfig.qml").read_text()
    assert "activateNotification" in settings_qml, "Settings notification history items should activate when clicked"


def test_hyprland_grants_focus_on_intentional_notification_activation():
    rules_lua = (HYPR_ROOT / "hyprland/rules.lua").read_text()
    assert 'hl.on("window.urgent"' in rules_lua, "Hyprland rules.lua should handle window.urgent for intentional notification activation"
    assert "notification_activation_grant" in rules_lua or "grantNotificationActivation" in rules_lua or "notificationActivationUntil" in rules_lua, (
        "Hyprland rules.lua should gate urgent-window focus behind a short notification-click grant window"
    )
