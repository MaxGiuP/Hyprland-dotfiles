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

        const quickmailAuth = Routing.resolveSpecialDestination({{ appName: "QuickMail", summary: "Account needs authorization", body: "Google account needs authorization in GNOME Online Accounts" }})
        compare(quickmailAuth?.kind, "settings")
        compare(quickmailAuth?.pageId, "accounts")
        compare(quickmailAuth?.subTab, 1)

        const quickmailMail = Routing.resolveSpecialDestination({{ appName: "QuickMail", desktopEntry: "io.github.MaxGiuP.QuickMail", summary: "Alice Smith", body: "Quarterly drive report attached" }})
        compare(quickmailMail?.kind, "email")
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

    function test_email_and_kde_connect_smart_bridging() {{
        // KDE Connect forwarded Gmail notification routes to email app, NOT KDE Connect device sidebar
        const kdeGmail = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Gmail",
            body: "Sportsbikeshop: We'll deliver your parcel to Abingdon Post Office"
        }})
        compare(kdeGmail?.kind, "email")
        compare(kdeGmail?.provider, "gmail")
        compare(kdeGmail?.summary, "Sportsbikeshop")

        // Phone-bridge email notifications (Outlook, Proton Mail, etc.) also route to email app
        const phoneOutlook = Routing.resolveSpecialDestination({{
            isPhoneNotif: true,
            appName: "Outlook",
            deviceId: "pixel10",
            summary: "NORD DRIVESYSTEMS",
            body: "Inverter firmware release notes"
        }})
        compare(phoneOutlook?.kind, "email")
        compare(phoneOutlook?.provider, "outlook")

        // KDE Connect forwarded weather notification routes to Today sidebar weather card
        const kdeWeather = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Meteo Pixel",
            body: "Previsioni di Abingdon: Massima: 11°"
        }})
        compare(kdeWeather?.kind, "sidebar_today")

        // KDE Connect forwarded Calendar & Clock route to desktop calendar & timer
        const kdeCalendar = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Google Calendar",
            body: "Clinical skills seminar in 15 min"
        }})
        compare(kdeCalendar?.kind, "calendar")

        const kdeClock = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Orologio",
            body: "Timer scaduto"
        }})
        compare(kdeClock?.kind, "timer")

        // KDE Connect forwarded third-party app (Telegram, Instagram, WhatsApp) produces bridged_app
        // with kde_connect fallback when no desktop counterpart or URL exists
        const kdeTelegram = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Telegram",
            body: "FluffyAlpha: Big announcement coming tonight"
        }})
        compare(kdeTelegram?.kind, "bridged_app")
        compare(kdeTelegram?.appName, "Telegram")
        compare(kdeTelegram?.summary, "FluffyAlpha")
        compare(kdeTelegram?.fallback?.kind, "kde_connect")

        // SMS / Google Messages / Phone calls & direct KDE Connect daemon alerts still route to KDE Connect panel
        const phoneSms = Routing.resolveSpecialDestination({{
            isPhoneNotif: true,
            appName: "Messages",
            deviceId: "pixel10",
            summary: "Alice",
            body: "Hey, call me when free!"
        }})
        compare(phoneSms?.kind, "kde_connect")

        const kdeDaemonBattery = Routing.resolveSpecialDestination({{
            appName: "KDE Connect",
            desktopEntry: "org.kde.kdeconnect.daemon",
            appIcon: "kdeconnect",
            summary: "Pixel 10",
            body: "Battery low (14%)"
        }})
        compare(kdeDaemonBattery?.kind, "kde_connect")
    }}

    function test_email_and_bridged_browser_window_matching() {{
        const windows = [
            {{ address: "0xb1", mapped: true, hidden: false, class: "brave-browser", initialClass: "brave-browser", title: "Projects | Google AI Studio - Brave", focusHistoryID: 0 }},
            {{ address: "0xb2", mapped: true, hidden: false, class: "brave-browser", initialClass: "brave-browser", title: "Instagram - Brave", focusHistoryID: 2 }},
            {{ address: "0xb3", mapped: true, hidden: false, class: "brave-browser", initialClass: "brave-browser", title: "Posta in arrivo (4) - max@gmail.com - Gmail - Brave", focusHistoryID: 3 }}
        ]

        // Email destination finds open Gmail browser tab when no native mail window is open
        const gmailWin = Routing.findMatchingEmailWindow(
            {{ kind: "email", provider: "gmail", summary: "Sportsbikeshop", body: "Parcel update" }},
            "",
            windows
        )
        compare(gmailWin?.address, "0xb3")

        // Native QuickMail window beats generic webmail tab when open
        const windowsWithQuickMail = windows.concat([
            {{ address: "0xqm", mapped: true, hidden: false, class: "io.github.MaxGiuP.QuickMail", initialClass: "io.github.MaxGiuP.QuickMail", title: "QuickMail", focusHistoryID: 4 }}
        ])
        const qmWin = Routing.findMatchingEmailWindow(
            {{ kind: "email", provider: "gmail", summary: "Sportsbikeshop", body: "Parcel update" }},
            "io.github.MaxGiuP.QuickMail.desktop",
            windowsWithQuickMail
        )
        compare(qmWin?.address, "0xqm")

        // Bridged app notification matches open browser tab for that web app (e.g. Instagram - Brave)
        const igWin = Routing.findMatchingBrowserWindowForApp(
            "Instagram",
            {{ summary: "luca", body: "sent a reel" }},
            windows
        )
        compare(igWin?.address, "0xb2")

        // Known web URLs for phone-bridged apps when no desktop app or open tab exists
        compare(Routing.bridgedWebUrlFor("WhatsApp", "Nicola", "Ciao"), "https://web.whatsapp.com/")
        compare(Routing.bridgedWebUrlFor("Telegram", "FluffyAlpha", "Update"), "https://web.telegram.org/")
        verify(Routing.bridgedWebUrlFor("FT", "Exclusive", "Kering chief Luca de Meo backtracks").indexOf("https://www.ft.com/search?q=") === 0)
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


def test_otp_notification_click_autoinserts_and_preserves_open_app_escape_hatch():
    notif_service = (ROOT / "services/Notifications.qml").read_text()
    notif_item = (ROOT / "modules/common/widgets/NotificationItem.qml").read_text()
    assert "function insertCode(" in notif_service, "Notifications.qml must expose insertCode(id) for OTP autoinsert"
    assert '"wtype"' in notif_service and '"-"' in notif_service, (
        "OTP autoinsert must type via wtype reading code over stdin so secrets never appear in argv"
    )
    assert "notif.verificationCode" in notif_service, (
        "canActivateNotification / activateNotification must prioritize verificationCode autoinsert on card click"
    )
    assert "openEmailDestination" in notif_service, (
        "Notifications.qml must open or focus the user's email client / webmail window for email notifications"
    )
    assert "openBridgedAppDestination" in notif_service, (
        "Notifications.qml must route phone-bridged app notifications to open/installed desktop apps before falling back to KDE Connect"
    )
    assert "Notifications.activateNotification(notificationObject.notificationId, openAppButton, true)" in notif_item, (
        "Expanded 'Open App' button should pass skipCodeInsert=true so users can still open the source app of an OTP notification"
    )


def test_otp_autoinsert_end_to_end_stdin_pipeline():
    """Verify the OTP stdin typing pipeline feeds the exact code over stdin without exposing it in argv."""
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        captured_file = t / "typed_otp.txt"
        captured_argv = t / "argv.txt"
        fake_wtype = t / "wtype"
        fake_wtype.write_text(
            "#!/usr/bin/env python3\n"
            "import pathlib, sys\n"
            f"pathlib.Path({str(captured_argv)!r}).write_text(' '.join(sys.argv[1:]))\n"
            "assert '-' in sys.argv[1:], 'expected stdin placeholder -'\n"
            f"pathlib.Path({str(captured_file)!r}).write_text(sys.stdin.read())\n"
        )
        fake_wtype.chmod(0o755)
        fake_wl_copy = t / "wl-copy"
        fake_wl_copy.write_text("#!/usr/bin/env sh\ncat >/dev/null\n")
        fake_wl_copy.chmod(0o755)

        (t / "shell.qml").write_text(f"""
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {{
    id: root
    property string code: "482910"
    Process {{
        id: typer
        command: ["{fake_wtype}", "-s", "50", "-d", "12", "-"]
        stdinEnabled: true
        running: true
        onStarted: {{
            typer.write(root.code);
            typer.stdinEnabled = false;
        }}
        onExited: (exitCode, exitStatus) => {{
            if (exitCode !== 0) throw Error("typer exited with " + exitCode);
            console.log("OTP_TYPED_OK");
            Qt.quit();
        }}
    }}
}}
""")
        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QS_NO_RELOAD_POPUP"] = "1"
        res = subprocess.run(
            ["/usr/bin/quickshell", "-p", str(t / "shell.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        output = res.stdout + res.stderr
        assert res.returncode == 0 and "OTP_TYPED_OK" in output, output
        assert captured_file.read_text() == "482910"
        assert "482910" not in captured_argv.read_text()


def test_notifications_service_runtime_end_to_end():
    """Load the real services/Notifications.qml in offscreen Quickshell and verify end-to-end click routing & OTP autoinsert."""
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        typed_otp_file = t / "typed_otp.txt"
        copied_otp_file = t / "copied_otp.txt"

        bin_dir = t / "bin"
        bin_dir.mkdir()
        fake_wtype = bin_dir / "wtype"
        fake_wtype.write_text(
            "#!/usr/bin/env python3\n"
            "import pathlib, sys\n"
            "assert '-' in sys.argv[1:]\n"
            f"pathlib.Path({str(typed_otp_file)!r}).write_text(sys.stdin.read())\n"
        )
        fake_wtype.chmod(0o755)

        fake_wl_copy = bin_dir / "wl-copy"
        fake_wl_copy.write_text(
            "#!/usr/bin/env python3\n"
            "import pathlib, sys\n"
            f"pathlib.Path({str(copied_otp_file)!r}).write_text(sys.stdin.read())\n"
        )
        fake_wl_copy.chmod(0o755)

        fake_timeout = bin_dir / "timeout"
        fake_timeout.write_text("#!/usr/bin/env sh\nshift\nexec \"$@\"\n")
        fake_timeout.chmod(0o755)

        fake_xdg_mime = bin_dir / "xdg-mime"
        fake_xdg_mime.write_text("#!/usr/bin/env sh\necho io.github.MaxGiuP.QuickMail.desktop\n")
        fake_xdg_mime.chmod(0o755)

        # Symlink modules and stub sibling services so real Notifications.qml compiles & runs cleanly
        (t / "modules").mkdir()
        os.symlink(ROOT / "modules/common", t / "modules/common")
        (t / "services").mkdir()
        os.symlink(ROOT / "services/Notifications.qml", t / "services/Notifications.qml")
        (t / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton Notifications 1.0 Notifications.qml\n"
            "singleton HyprlandData 1.0 HyprlandData.qml\n"
            "singleton KdeConnectService 1.0 KdeConnectService.qml\n"
            "singleton DndController 1.0 DndController.qml\n"
            "singleton TaskbarApps 1.0 TaskbarApps.qml\n"
            "singleton UnifiedAgenda 1.0 UnifiedAgenda.qml\n"
            "singleton WindowActions 1.0 WindowActions.qml\n"
        )
        (t / "services/HyprlandData.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property var windowList: [\n"
            "    { address: '0xig', mapped: true, hidden: false, class: 'brave-browser', initialClass: 'brave-browser', title: 'Instagram - Brave', focusHistoryID: 1 },\n"
            "    { address: '0xgm', mapped: true, hidden: false, class: 'brave-browser', initialClass: 'brave-browser', title: 'Inbox - max@gmail.com - Gmail - Brave', focusHistoryID: 2 }\n"
            "  ]\n"
            "  function monitorShouldSuppressShell(s) { return false }\n"
            "  function monitorShowsTvModeWorkspace(s) { return false }\n"
            "  function updateWindowList() {}\n"
            "}\n"
        )
        (t / "services/KdeConnectService.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { signal newPhoneNotification(var notif, bool showPopup) }\n"
        )
        (t / "services/DndController.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool quiet: false; function manualChanged() {} }\n"
        )
        (t / "services/TaskbarApps.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { function resolveDesktopEntry(id) { return null } }\n"
        )
        (t / "services/UnifiedAgenda.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property int openMailCalls: 0\n"
            "  function openMail() { openMailCalls++ }\n"
            "  function openCalendarApp() {}\n"
            "}\n"
        )
        (t / "services/WindowActions.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property bool dryRun: true\n"
            "  property var lastCommand: []\n"
            "  property string lastFocused: ''\n"
            "  signal dispatched(var cmd)\n"
            "  function focus(addr) { lastFocused = addr; return true }\n"
            "}\n"
        )
        (t / "GlobalStates.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property bool screenLocked: false\n"
            "  property bool sidebarRightOpen: true\n"
            "  property bool overlayOpen: false\n"
            "  property bool wallpaperSelectorOpen: false\n"
            "  property var lastKdeConnectDest: null\n"
            "  property string lastSidebarLeftTab: ''\n"
            "  function closeSidebarRight() { sidebarRightOpen = false }\n"
            "  function closeOverlay() { overlayOpen = false }\n"
            "  function openKdeConnect(scr, dest) { lastKdeConnectDest = dest }\n"
            "  function openSidebarLeftTab(tab) { lastSidebarLeftTab = tab }\n"
            "  function openTimer() {}\n"
            "  function openCalendar() {}\n"
            "  function openTodo() {}\n"
            "  function openSettingsPage(p, s, sec) {}\n"
            "}\n"
        )
        (t / "qmldir").write_text("module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")

        notif_json = t / "notifications.json"
        notif_json.write_text("[]")

        (t / "shell.qml").write_text(f"""
import QtQuick
import Quickshell
import qs
import qs.services

ShellRoot {{
    Component.onCompleted: {{
        Notifications.filePath = "{notif_json}";
        // Simulate phone/KDE Connect notifications arriving:
        // 1. OTP via Gmail (id = -1)
        KdeConnectService.newPhoneNotification({{
            deviceId: "pixel10",
            deviceName: "Pixel 10",
            appName: "Gmail",
            title: "Google",
            text: "Il tuo codice di verifica Google è 654321",
            ticker: ""
        }}, true);
        // 2. Normal Gmail email (id = -2)
        KdeConnectService.newPhoneNotification({{
            deviceId: "pixel10",
            deviceName: "Pixel 10",
            appName: "Gmail",
            title: "Sportsbikeshop",
            text: "Parcel dispatched",
            ticker: ""
        }}, true);
        // 3. Instagram notification matching open Brave tab (id = -3)
        KdeConnectService.newPhoneNotification({{
            deviceId: "pixel10",
            deviceName: "Pixel 10",
            appName: "Instagram",
            title: "luca",
            text: "sent you a reel",
            ticker: ""
        }}, true);
        // 4. SMS Messages notification routing to KDE Connect panel (id = -4)
        KdeConnectService.newPhoneNotification({{
            deviceId: "pixel10",
            deviceName: "Pixel 10",
            appName: "Messages",
            title: "Alice",
            text: "See you at 7",
            ticker: ""
        }}, true);
    }}

    property bool insertDone: false
    property bool copyDone: false

    function maybeFinish() {{
        if (!insertDone || !copyDone) return;

        // Escape hatch ("Open App" with skipCodeInsert=true) on OTP email focuses Gmail window
        if (!Notifications.activateNotification(-1, null, true))
            throw Error("Expected skipCodeInsert=true on -1 to open email");
        if (WindowActions.lastFocused !== "0xgm")
            throw Error("Expected OTP skipCodeInsert to focus 0xgm, got " + WindowActions.lastFocused);

        // Normal email focuses open Gmail window (and launches default mail client when no window exists)
        WindowActions.lastFocused = "";
        if (!Notifications.activateNotification(-2, null))
            throw Error("Expected Gmail notification -2 to activate");
        if (WindowActions.lastFocused !== "0xgm")
            throw Error("Expected Gmail notification to focus 0xgm, got " + WindowActions.lastFocused);

        // With no open email windows, clicking Gmail launches QuickMail via UnifiedAgenda.openMail
        HyprlandData.windowList = [HyprlandData.windowList[0]];
        if (!Notifications.activateNotification(-2, null))
            throw Error("Expected Gmail notification -2 to launch QuickMail");
        if (UnifiedAgenda.openMailCalls !== 1)
            throw Error("Expected UnifiedAgenda.openMailCalls === 1, got " + UnifiedAgenda.openMailCalls);

        // Bridged Instagram notification focuses open Instagram - Brave window
        if (!Notifications.activateNotification(-3, null))
            throw Error("Expected Instagram notification -3 to activate");
        if (WindowActions.lastFocused !== "0xig")
            throw Error("Expected Instagram notification to focus 0xig, got " + WindowActions.lastFocused);

        // SMS Messages notification routes to KDE Connect panel
        if (!Notifications.activateNotification(-4, null))
            throw Error("Expected SMS notification -4 to activate");
        if (GlobalStates.lastKdeConnectDest?.kind !== "kde_connect")
            throw Error("Expected SMS notification to route to kde_connect");

        console.log("NOTIFICATIONS_E2E_OK");
        Qt.quit();
    }}

    Connections {{
        target: Notifications
        function onCodeInsertResult(id, ok) {{
            if (id !== -1 || !ok) throw Error("Expected OTP insert ok for -1");
            insertDone = true;
            maybeFinish();
        }}
        function onCodeCopyResult(id, ok) {{
            if (id !== -1 || !ok) throw Error("Expected OTP copy ok for -1");
            copyDone = true;
            maybeFinish();
        }}
    }}

    Timer {{
        interval: 80
        repeat: false
        running: true
        onTriggered: {{
            if (!Notifications.canActivateNotification(-1))
                throw Error("OTP notification must be activatable");
            // Clicking OTP notification card autoinserts without focusing Gmail or opening KDE Connect
            if (!Notifications.activateNotification(-1, null))
                throw Error("OTP activateNotification returned false");
            if (GlobalStates.sidebarRightOpen !== false)
                throw Error("Expected SidebarRight to close before typing OTP");
            if (WindowActions.lastFocused !== "")
                throw Error("OTP click must NOT steal focus to another window");
            if (GlobalStates.lastKdeConnectDest !== null)
                throw Error("OTP click must NOT open KDE Connect sidebar");
        }}
    }}

    Timer {{
        interval: 4000
        repeat: false
        running: true
        onTriggered: {{
            throw Error("Timed out waiting for onCodeInsertResult");
        }}
    }}
}}
""")

        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QS_NO_RELOAD_POPUP"] = "1"
        env["HYPRLAND_INSTANCE_SIGNATURE"] = ""
        env["PATH"] = f"{bin_dir}:{env.get('PATH', '')}"
        qml_import_root = Path.home() / ".local/lib/qt6/qml"
        env["QML2_IMPORT_PATH"] = f"{t}:{qml_import_root}:{env.get('QML2_IMPORT_PATH', '')}"

        res = subprocess.run(
            ["/usr/bin/quickshell", "-p", str(t / "shell.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        output = res.stdout + res.stderr
        assert res.returncode == 0 and "NOTIFICATIONS_E2E_OK" in output, output
        assert typed_otp_file.read_text() == "654321"
        assert copied_otp_file.read_text() == "654321"


def test_taskbar_apps_resolves_desktop_suffix_and_pwa_names():
    """Verify real TaskbarApps.resolveDesktopEntry strips .desktop and matches installed PWAs like WhatsApp Web / Telegram Web."""
    taskbar_qml = (ROOT / "services/TaskbarApps.qml").read_text()
    code_btn_qml = (ROOT / "modules/common/widgets/NotificationCodeButton.qml").read_text()
    kde_qml = (ROOT / "modules/ii/sidebarLeft/KdeConnect.qml").read_text()
    assert ".replace(/\\.desktop$/i" in taskbar_qml, (
        "TaskbarApps.resolveDesktopEntry must strip .desktop suffixes so XDG MIME & mail/bridged candidates resolve"
    )
    assert "entry?.name" in taskbar_qml, (
        "TaskbarApps.resolveDesktopEntry should match PWA names (e.g. 'WhatsApp Web', 'Telegram Web')"
    )
    assert "Notifications.insertCode(" in code_btn_qml, (
        "Clicking NotificationCodeButton primary pill must autoinsert the OTP (and copy to clipboard)"
    )
    assert "activatePhoneNotificationPayload" in kde_qml, (
        "Clicking phone notification cards inside SidebarLeft -> KdeConnect.qml should activate the notification"
    )


def test_settings_history_cards_are_clickable():
    settings_qml = (ROOT / "modules/settings/NotificationsFocusConfig.qml").read_text()
    assert "activateNotification" in settings_qml, "Settings notification history items should activate when clicked"


def test_hyprland_grants_focus_on_intentional_notification_activation():
    rules_lua = (HYPR_ROOT / "hyprland/rules.lua").read_text()
    assert 'hl.on("window.urgent"' in rules_lua, "Hyprland rules.lua should handle window.urgent for intentional notification activation"
    assert "notification_activation_grant" in rules_lua or "grantNotificationActivation" in rules_lua or "notificationActivationUntil" in rules_lua, (
        "Hyprland rules.lua should gate urgent-window focus behind a short notification-click grant window"
    )


def test_notification_drag_does_not_activate():
    """Verify dragging across NotificationGroup, NotificationItem, buttons, links, and Waffle notifications never activates them."""
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        os.symlink(ROOT / "modules", t / "modules")
        os.symlink(ROOT / "translations", t / "translations")
        (t / "services").mkdir()
        (t / "services/qmldir").write_text(
            "module qs.services\n"
            "singleton Notifications 1.0 Notifications.qml\n"
            "singleton Translation 1.0 Translation.qml\n"
        )
        (t / "services/Translation.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s } }\n"
        )
        (t / "services/Notifications.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject {\n"
            "  property bool silent: false\n"
            "  property var list: []\n"
            "  property var popupList: []\n"
            "  property var appNameList: []\n"
            "  property var popupAppNameList: []\n"
            "  property var groupsByAppName: ({})\n"
            "  property var popupGroupsByAppName: ({})\n"
            "  property int activateCalls: 0\n"
            "  property int discardCalls: 0\n"
            "  property int insertCodeCalls: 0\n"
            "  property int intentCalls: 0\n"
            "  property int timeoutCalls: 0\n"
            "  function resetCounters() { activateCalls = 0; discardCalls = 0; insertCodeCalls = 0; intentCalls = 0; timeoutCalls = 0; }\n"
            "  function canActivateNotification(id, skipCodeInsert) { return true }\n"
            "  function liveActionForNotification(id, a) { return null }\n"
            "  function defersPopupDismissalOnActivate(id, skipCodeInsert) { return false }\n"
            "  function activateNotification(id, src, skipCodeInsert, popupIds) { activateCalls++; return true }\n"
            "  function cancelTimeout(id) {}\n"
            "  function resumeTimeout(id) {}\n"
            "  function timeoutNotification(id) { timeoutCalls++ }\n"
            "  function discardNotification(id) { discardCalls++ }\n"
            "  function copyCode(id) {}\n"
            "  function insertCode(id) { insertCodeCalls++; return true }\n"
            "  function notifyActivationIntent(s) { intentCalls++ }\n"
            "  function dismissNotificationSurfaces(v) {}\n"
            "  function attemptInvokeAction(id, a, src) { activateCalls++ }\n"
            "  signal codeCopyResult(int id, bool ok)\n"
            "  signal codeInsertResult(int id, bool ok)\n"
            "}\n"
        )
        (t / "GlobalStates.qml").write_text(
            "pragma Singleton\nimport QtQuick\nQtObject { property bool sidebarRightOpen: true }\n"
        )
        (t / "qmldir").write_text("module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
        (t / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.waffle.notificationCenter

ShellRoot {
    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 460
        implicitHeight: 900
        color: "#1e1e2e"

        function makeGroup(name, id, bodyText, code) {
            return {
                appName: name,
                appIcon: "",
                time: Date.now(),
                notifications: [{
                    notificationId: id,
                    popup: false,
                    appName: name,
                    appIcon: "",
                    summary: name + " Summary",
                    body: bodyText,
                    image: "",
                    time: Date.now(),
                    urgency: "1",
                    verificationCode: code || "",
                    codeSender: code ? name : "",
                    transferProgress: -1,
                    timeoutDurationMs: 0,
                    timeoutProgress: 0,
                    timeoutPaused: false,
                    actions: []
                }]
            };
        }

        property var notifLink: makeGroup("LinkApp", 101, '<a href="https://example.com">Very wide clickable link label text for drag test</a>', "").notifications[0]
        property var notifCode: makeGroup("CodeApp", 102, "Your verification code is 123456", "123456").notifications[0]
        property var groupA: makeGroup("AppA", 1, "Message body A", "")
        property var groupB: makeGroup("AppB", 2, "Message body B", "")
        property var groupC: ({
            appName: "AppC",
            appIcon: "",
            time: Date.now(),
            notifications: [
                makeGroup("AppC", 3, "Older plain message", "").notifications[0],
                makeGroup("AppC", 4, '<a href="https://example.com">Very wide clickable link label text for drag test</a>', "").notifications[0]
            ]
        })
        property var groupMap: ({ "AppA": groupA, "AppB": groupB, "AppC": groupC })
        property string testFailure: ""

        Column {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 12

            NotificationListView {
                id: listView
                width: parent.width
                height: 120
                popup: false
                customAppNameList: ["AppA"]
                customGroupsByAppName: win.groupMap
            }

            NotificationListView {
                id: expandedListView
                width: parent.width
                height: 180
                popup: false
                customAppNameList: ["AppC"]
                customGroupsByAppName: win.groupMap
            }

            WSingleNotification {
                id: wSingle
                width: parent.width
                notification: win.notifLink
                expanded: true
            }

            WNotificationGroup {
                id: wGroup
                width: parent.width
                notificationGroup: win.groupB
            }

            Row {
                id: btnRow
                spacing: 8
                NotificationActionButton {
                    id: actionBtn
                    buttonText: "Open App Action Button Wide"
                    urgency: "1"
                    onClicked: Notifications.activateCalls++
                }
                NotificationCodeButton {
                    id: codeBtn
                    notification: win.notifCode
                }
            }
        }

        TestCase {
            id: tc
            name: "NotificationDragSuppression"
            when: win.visible

            function assertTrue(cond, msg) {
                if (!cond) {
                    win.testFailure = msg;
                    console.warn("ASSERT_FAIL: " + msg);
                }
            }

            function assertEq(actual, expected, msg) {
                if (actual !== expected) {
                    const detail = msg + " (got " + actual + ", expected " + expected + ")";
                    win.testFailure = detail;
                    console.warn("ASSERT_FAIL: " + detail);
                }
            }

            function findFirstTextWithLink(rootItem) {
                if (!rootItem) return null;
                if (rootItem.textFormat === Text.RichText && String(rootItem.text || "").indexOf("href=") !== -1)
                    return rootItem;
                const kids = rootItem.children || [];
                for (let i = 0; i < kids.length; i++) {
                    const hit = findFirstTextWithLink(kids[i]);
                    if (hit) return hit;
                }
                return null;
            }

            function findFirstNotificationItem(rootItem) {
                if (!rootItem) return null;
                if (rootItem.notificationObject && rootItem.notificationObject.notificationId > 0)
                    return rootItem;
                const kids = rootItem.children || [];
                for (let i = 0; i < kids.length; i++) {
                    const hit = findFirstNotificationItem(kids[i]);
                    if (hit) return hit;
                }
                return null;
            }

            function drag(item, x1, y1, x2, y2, midX, midY) {
                tc.mousePress(item, x1, y1, Qt.LeftButton);
                if (midX !== undefined && midY !== undefined)
                    tc.mouseMove(item, midX, midY, 10, Qt.LeftButton);
                tc.mouseMove(item, x2, y2, 10, Qt.LeftButton);
                tc.mouseRelease(item, x2, y2, Qt.LeftButton);
            }

            function test_all_drag_surfaces() {
                tc.wait(100);
                const group = listView.itemAtIndex(0);
                assertTrue(!!group, "NotificationGroup delegate missing");

                // 1a. Collapsed NotificationGroup: pure click activates once
                Notifications.resetCounters();
                tc.mouseClick(group, 80, group.height / 2, Qt.LeftButton);
                assertEq(Notifications.activateCalls, 1, "collapsed pure click should activate once");

                // 1b. Collapsed NotificationGroup: micro-jitter (< startDragDistance) activates once
                Notifications.resetCounters();
                drag(group, 80, group.height / 2, 82, group.height / 2);
                assertEq(Notifications.activateCalls, 1, "collapsed micro-jitter click should activate once");

                // 1c. Collapsed NotificationGroup: partial right drag (+30px) does NOT activate or dismiss
                Notifications.resetCounters();
                drag(group, 80, group.height / 2, 110, group.height / 2);
                assertEq(Notifications.activateCalls, 0, "collapsed partial right drag must not activate");
                assertEq(Notifications.discardCalls, 0, "collapsed partial right drag must not dismiss");

                // 1d. Collapsed NotificationGroup: vertical drag (+30px) does NOT activate
                Notifications.resetCounters();
                drag(group, 80, 10, 80, 40);
                assertEq(Notifications.activateCalls, 0, "collapsed vertical drag must not activate");

                // 1e. Collapsed NotificationGroup: drag +90px out and back to start does NOT activate or dismiss
                Notifications.resetCounters();
                drag(group, 80, group.height / 2, 80, group.height / 2, 170, group.height / 2);
                assertEq(Notifications.activateCalls, 0, "collapsed out-and-back drag must not activate");
                assertEq(Notifications.discardCalls, 0, "collapsed out-and-back drag must not dismiss");

                // 1f. Collapsed NotificationGroup: dismiss drag (+120px right) does NOT activate (and dismisses)
                Notifications.resetCounters();
                drag(group, 60, group.height / 2, 180, group.height / 2);
                assertEq(Notifications.activateCalls, 0, "collapsed right dismiss drag must not activate");
                tc.wait(450);
                assertEq(Notifications.discardCalls, 1, "collapsed right dismiss drag should dismiss");

                // 1g. Collapsed NotificationGroup: dismiss drag (-120px left) does NOT activate
                Notifications.resetCounters();
                drag(group, 260, group.height / 2, 140, group.height / 2);
                assertEq(Notifications.activateCalls, 0, "collapsed left dismiss drag must not activate");
                tc.wait(450);

                // 2. Expanded NotificationGroup & NotificationItem (fresh non-dismissed group)
                const expGroup = expandedListView.itemAtIndex(0);
                assertTrue(!!expGroup, "Expanded NotificationGroup delegate missing");
                expGroup.expanded = true;
                tc.wait(250);
                const notifItem = findFirstNotificationItem(expGroup);
                assertTrue(!!notifItem, "Expanded NotificationItem missing");

                // 2a. Drag on expanded group header must NOT activate
                Notifications.resetCounters();
                drag(expGroup, 80, 18, 130, 18);
                assertEq(Notifications.activateCalls, 0, "expanded group header drag must not activate");

                // 2b. Click on expanded NotificationItem activates once (summary row, clear of action buttons)
                Notifications.resetCounters();
                tc.mouseClick(notifItem, 80, 12, Qt.LeftButton);
                assertEq(Notifications.activateCalls, 1, "expanded item click should activate once");

                // 2c. Drag on RichText link inside expanded NotificationItem must NOT trigger linkActivated
                const richLink = findFirstTextWithLink(notifItem);
                assertTrue(!!richLink, "RichText link in expanded NotificationItem missing");
                if (richLink) {
                    Notifications.resetCounters();
                    drag(richLink, 10, 8, 90, 8);
                    assertEq(Notifications.intentCalls, 0, "dragging RichText link in NotificationItem must not activate link");
                }

                // 2d. Partial & dismiss drags on expanded NotificationItem must NOT activate
                Notifications.resetCounters();
                drag(notifItem, 80, 8, 110, 8);
                assertEq(Notifications.activateCalls, 0, "expanded item partial drag must not activate");

                Notifications.resetCounters();
                drag(notifItem, 60, 8, 180, 8);
                assertEq(Notifications.activateCalls, 0, "expanded item dismiss drag must not activate");
                tc.wait(450);

                // 3. NotificationActionButton & NotificationCodeButton
                Notifications.resetCounters();
                drag(actionBtn, 10, actionBtn.height / 2, actionBtn.width - 10, actionBtn.height / 2);
                assertEq(Notifications.activateCalls, 0, "dragging NotificationActionButton must not click");
                tc.mouseClick(actionBtn, actionBtn.width / 2, actionBtn.height / 2, Qt.LeftButton);
                assertEq(Notifications.activateCalls, 1, "clicking NotificationActionButton should click");

                Notifications.resetCounters();
                drag(codeBtn, 10, codeBtn.height / 2, codeBtn.width - 10, codeBtn.height / 2);
                assertEq(Notifications.insertCodeCalls, 0, "dragging NotificationCodeButton must not insert code");
                tc.mouseClick(codeBtn, codeBtn.width / 2, codeBtn.height / 2, Qt.LeftButton);
                assertEq(Notifications.insertCodeCalls, 1, "clicking NotificationCodeButton should insert code");

                // 4. WSingleNotification & WNotificationGroup (left, right, vertical drag vs click)
                Notifications.resetCounters();
                drag(wSingle, 220, 40, 100, 40);
                assertEq(Notifications.activateCalls, 0, "WSingleNotification left drag must not activate");
                drag(wSingle, 100, 40, 140, 40);
                assertEq(Notifications.activateCalls, 0, "WSingleNotification right partial drag must not activate");
                drag(wSingle, 100, 20, 100, 50);
                assertEq(Notifications.activateCalls, 0, "WSingleNotification vertical drag must not activate");
                tc.wait(250);
                tc.mouseClick(wSingle, 80, 12, Qt.LeftButton);
                assertEq(Notifications.activateCalls, 1, "WSingleNotification pure click should activate once");

                Notifications.resetCounters();
                drag(wGroup, 220, 20, 100, 20);
                assertEq(Notifications.activateCalls, 0, "WNotificationGroup left drag must not activate");
                drag(wGroup, 100, 20, 140, 20);
                assertEq(Notifications.activateCalls, 0, "WNotificationGroup right partial drag must not activate");
                drag(wGroup, 100, 10, 100, 40);
                assertEq(Notifications.activateCalls, 0, "WNotificationGroup vertical drag must not activate");
                tc.wait(250);
                tc.mouseClick(wGroup, 80, 20, Qt.LeftButton);
                assertEq(Notifications.activateCalls, 1, "WNotificationGroup pure click should activate once");

                // 4b. RichText link drag inside WSingleNotification must NOT activate link
                const wLink = findFirstTextWithLink(wSingle);
                assertTrue(!!wLink, "RichText link in WSingleNotification missing");
                if (wLink) {
                    Notifications.resetCounters();
                    drag(wLink, 10, 8, 90, 8);
                    assertEq(Notifications.intentCalls, 0, "dragging RichText link in WSingleNotification must not activate link");
                }

                if (win.testFailure.length > 0) {
                    console.warn("NOTIF_DRAG_FAIL: " + win.testFailure);
                } else {
                    console.warn("NOTIF_DRAG_OK");
                }
            }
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
            timeout=25,
        )
        output = res.stdout + res.stderr
        assert res.returncode == 0, f"quickshell failed (rc={res.returncode}):\n{output}"
        assert "NOTIF_DRAG_FAIL" not in output, output
        assert "NOTIF_DRAG_OK" in output, output
        assert "FAIL!" not in output, output


def test_wayland_virtual_pointer_click_e2e():
    """Exercise real Wayland pointer clicks on NotificationPopup & NotificationListView with real wtype, wl-paste, and TaskbarApps."""
    import json
    import shutil

    if not (shutil.which("sway") and shutil.which("quickshell") and shutil.which("wtype") and shutil.which("wl-paste")):
        return

    with tempfile.TemporaryDirectory(prefix="qs-notif-wl-") as tmp:
        t = Path(tmp)
        cache_dir, state_dir, runtime_dir, bin_dir = t / "cache", t / "state", t / "run", t / "bin"
        for d in (cache_dir, state_dir, runtime_dir, runtime_dir / "linmax-desktop-bridge", bin_dir):
            d.mkdir(parents=True, exist_ok=True)

        hyprctl_shim = bin_dir / "hyprctl"
        hyprctl_shim.write_text(
            "#!/usr/bin/env python3\n"
            "import json, sys\n"
            "a = sys.argv[1:]\n"
            "if 'monitors' in a:\n"
            "    print(json.dumps([{'id': 0, 'name': 'HEADLESS-1', 'x': 0, 'y': 0, 'width': 1920, 'height': 1080,\n"
            "                       'activeWorkspace': {'id': 1, 'name': '1'}, 'specialWorkspace': {'id': 0, 'name': ''},\n"
            "                       'focused': True, 'dpmsStatus': True}]))\n"
            "elif 'clients' in a:\n"
            "    print('[]')\n"
            "elif 'workspaces' in a:\n"
            "    print(json.dumps([{'id': 1, 'name': '1', 'monitor': 'HEADLESS-1', 'windows': 1}]))\n"
            "elif 'activeworkspace' in a:\n"
            "    print(json.dumps({'id': 1, 'name': '1', 'monitor': 'HEADLESS-1', 'windows': 1}))\n"
            "elif 'layers' in a:\n"
            "    print('{}')\n"
            "else:\n"
            "    print('ok')\n"
        )
        hyprctl_shim.chmod(0o755)

        launched_log = t / "launched.jsonl"
        for tool in ("gtk-launch", "gio"):
            shim = bin_dir / tool
            shim.write_text(
                "#!/usr/bin/env python3\n"
                "import json, pathlib, sys\n"
                f"with pathlib.Path({str(launched_log)!r}).open('a') as fh:\n"
                f"    fh.write(json.dumps({{'tool': {tool!r}, 'argv': sys.argv[1:]}}) + '\\n')\n"
            )
            shim.chmod(0o755)

        (runtime_dir / "linmax-desktop-bridge/kdeconnect.json").write_text(json.dumps({
            "devices": [{
                "id": "pixel10",
                "name": "Pixel 10",
                "available": True,
                "notifications": [
                    {"appName": "Gmail", "title": "Google", "text": "Security alert", "ticker": "Google: Security alert"},
                    {"appName": "WhatsApp", "title": "Nicola", "text": "Dinner tomorrow?", "ticker": "Nicola: Dinner"},
                ]
            }]
        }))

        for name in ("modules", "services", "scripts", "translations", "GlobalStates.qml", "qmldir"):
            os.symlink(ROOT / name, t / name)

        (t / "driver.qml").write_text("""
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.notificationPopup

ShellRoot {
    NotificationPopup {}

    FloatingWindow {
        id: targetWin
        title: "OtpTarget:" + otpField.text
        visible: true
        implicitWidth: 500
        implicitHeight: 200
        TextInput {
            id: otpField
            anchors.fill: parent
            focus: true
            Component.onCompleted: forceActiveFocus()
        }
    }

    FloatingWindow {
        id: centerWin
        title: "NotifCenterWindow"
        visible: GlobalStates.sidebarRightOpen
        implicitWidth: 420
        implicitHeight: 680
        NotificationListView {
            id: listView
            anchors.fill: parent
            anchors.margins: 10
            popup: false
        }
    }

    IpcHandler {
        target: "testProbe"
        function setCenterOpen(v: bool): void { GlobalStates.sidebarRightOpen = v; }
        function getOtpText(): string { return otpField.text; }
        function dumpState(): string {
            const items = [];
            for (let i = 0; i < listView.count; i++) {
                const g = listView.itemAtIndex(i);
                if (g) items.push({ appName: g.notificationGroup?.appName, x: g.x, y: g.y, w: g.width, h: g.height });
            }
            return JSON.stringify({
                popupNames: Notifications.popupAppNameList,
                sidebarRightOpen: GlobalStates.sidebarRightOpen,
                sidebarLeftTab: GlobalStates.sidebarLeftTabRequest,
                items: items
            });
        }
    }
}
""")
        sway_conf = t / "sway.conf"
        sway_conf.write_text(
            "default_border none\ninput * xkb_layout it\n"
            'for_window [title="NotifCenterWindow"] floating enable, move position 20 20, resize set 420 680\n'
            'for_window [title="^OtpTarget:"] floating enable, move position 500 200, resize set 500 200\n'
        )

        inner = t / "inner.py"
        inner.write_text(f"""
import glob, json, os, subprocess, time
from pathlib import Path
from pywayland.client import Display
from pywayland.protocol.wayland import WlSeat
from pywayland.protocol_core import Argument, ArgumentType, Interface, Proxy

UINT, INT = Argument(ArgumentType.Uint), Argument(ArgumentType.Int)
class VP(Interface):
    name, version = "zwlr_virtual_pointer_v1", 1
class VPProxy(Proxy):
    interface = VP
    @VP.request(UINT, INT, INT)
    def motion(self, t, dx, dy): self._marshal(0, t, dx, dy)
    @VP.request(UINT, UINT, UINT, UINT, UINT)
    def motion_absolute(self, t, x, y, xe, ye): self._marshal(1, t, x, y, xe, ye)
    @VP.request(UINT, UINT, UINT)
    def button(self, t, b, s): self._marshal(2, t, b, s)
    @VP.request(UINT, UINT, INT)
    def axis(self, t, a, v): self._marshal(3, a, v)
    @VP.request()
    def frame(self): self._marshal(4)
class VPM(Interface):
    name, version = "zwlr_virtual_pointer_manager_v1", 1
class VPMProxy(Proxy):
    interface = VPM
    @VPM.request(Argument(ArgumentType.Object, interface=WlSeat, nullable=True), Argument(ArgumentType.NewId, interface=VP))
    def create(self, seat): return self._marshal_constructor(0, VP, seat)
VP._gen_c(); VP.proxy_class = VPProxy
VPM._gen_c(); VPM.proxy_class = VPMProxy

sway = subprocess.Popen(["sway", "-c", "{sway_conf}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    for _ in range(60):
        if (Path("{runtime_dir}") / "wayland-1").exists(): break
        time.sleep(0.05)
    os.environ["WAYLAND_DISPLAY"] = "wayland-1"
    os.environ["SWAYSOCK"] = glob.glob("{runtime_dir}/sway-ipc.*.sock")[0]
    subprocess.run(["swaymsg", "output", "HEADLESS-1", "resolution", "1920x1080"], check=True, stdout=subprocess.DEVNULL)

    qs = subprocess.Popen(["/usr/bin/quickshell", "--no-color", "-p", "{t / 'driver.qml'}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2.2)

    d = Display(); d.connect()
    state = {{}}
    def on_global(r, n, i, v):
        if i == WlSeat.name and "seat" not in state:
            state["seat"] = r.bind(n, WlSeat, 1)
        elif i == VPM.name:
            state["mgr"] = r.bind(n, VPM, 1)
    reg = d.get_registry()
    reg.dispatcher["global"] = on_global
    d.roundtrip()
    ptr = state["mgr"].create(state.get("seat"))
    d.roundtrip()

    def click(x, y):
        now = int(time.monotonic() * 1000) & 0xFFFFFFFF
        ptr.motion_absolute(now, int(x), int(y), 1920, 1080); ptr.frame(); d.roundtrip(); time.sleep(0.03)
        ptr.button(now + 30, 0x110, 1); ptr.frame(); d.roundtrip(); time.sleep(0.03)
        ptr.button(now + 60, 0x110, 0); ptr.frame(); d.roundtrip()

    def drag(x1, y1, x2, y2, steps=5):
        now = int(time.monotonic() * 1000) & 0xFFFFFFFF
        ptr.motion_absolute(now, int(x1), int(y1), 1920, 1080); ptr.frame(); d.roundtrip(); time.sleep(0.03)
        ptr.button(now + 20, 0x110, 1); ptr.frame(); d.roundtrip(); time.sleep(0.03)
        for s in range(1, steps + 1):
            ix = x1 + (x2 - x1) * s / steps
            iy = y1 + (y2 - y1) * s / steps
            ptr.motion_absolute(now + 20 + s * 15, int(ix), int(iy), 1920, 1080); ptr.frame(); d.roundtrip(); time.sleep(0.02)
        ptr.button(now + 20 + (steps + 1) * 15, 0x110, 0); ptr.frame(); d.roundtrip()

    def ipc(*a):
        return subprocess.check_output(["/usr/bin/quickshell", "ipc", "--any-display", "-p", "{t / 'driver.qml'}", "call", "testProbe", *a], text=True).strip()

    # 1a. Drag (< 70px dismiss threshold) across Gmail card in Notification Center -> must NOT launch mail client
    ipc("setCenterOpen", "true"); time.sleep(0.25)
    st = json.loads(ipc("dumpState"))
    gm = next(i for i in st["items"] if i["appName"] == "Gmail")
    gx, gy = 30 + gm["x"] + gm["w"]/2, 30 + gm["y"] + gm["h"]/2
    drag(gx - 20, gy, gx + 20, gy); time.sleep(0.35)
    log_path = Path("{launched_log}")
    assert not log_path.exists() or log_path.read_text().strip() == "", "Drag unexpectedly launched app: " + log_path.read_text()

    # 1b. Click Gmail card in Notification Center -> launches default mail client
    click(gx, gy); time.sleep(0.4)
    launches = [json.loads(l) for l in log_path.read_text().splitlines()]
    assert any("quickmail" in " ".join(l["argv"]).lower() for l in launches), launches

    # 2. Focus OTP TextInput, send live OTP popup, click [Insert code] pill button on top-right popup
    ipc("setCenterOpen", "false"); time.sleep(0.2)
    click(650, 280); time.sleep(0.15)
    subprocess.run(["notify-send", "Gmail", "Google: Your verification code is 918273"], check=True)
    time.sleep(0.4)
    assert len(json.loads(ipc("dumpState"))["popupNames"]) == 1
    click(1835, 34); time.sleep(0.5)
    assert ipc("getOtpText") == "918273", "Expected 918273 from pill click, got " + ipc("getOtpText")
    assert subprocess.check_output(["wl-paste", "--no-newline"], text=True) == "918273"

    # 3. Open Notification Center, send 2nd OTP, click OTP card body -> closes center & appends 554433
    subprocess.run(["notify-send", "Steam", "Your Steam Guard code is: 554433"], check=True)
    time.sleep(0.3)
    ipc("setCenterOpen", "true"); time.sleep(0.3)
    otp_row = json.loads(ipc("dumpState"))["items"][0]
    click(30 + otp_row["x"] + 110, 30 + otp_row["y"] + otp_row["h"]/2); time.sleep(0.6)
    assert ipc("getOtpText") == "918273554433", "Expected 918273554433 from body click, got " + ipc("getOtpText")
    print("WAYLAND_POINTER_E2E_OK")
    d.disconnect(); qs.terminate()
finally:
    sway.terminate()
""")

        env = os.environ.copy()
        env.update({
            "PATH": f"{bin_dir}:{env.get('PATH', '')}",
            "XDG_RUNTIME_DIR": str(runtime_dir),
            "XDG_CACHE_HOME": str(cache_dir),
            "XDG_STATE_HOME": str(state_dir),
            "WLR_BACKENDS": "headless",
            "WLR_RENDERER": "pixman",
            "WLR_HEADLESS_OUTPUTS": "1",
            "QT_QUICK_BACKEND": "software",
            "QT_QPA_PLATFORM": "wayland",
            "QS_NO_RELOAD_POPUP": "1",
            "QML2_IMPORT_PATH": f"{t}:{Path.home() / '.local/lib/qt6/qml'}",
            "QML_IMPORT_PATH": f"{t}:{Path.home() / '.local/lib/qt6/qml'}",
        })
        env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
        res = subprocess.run(["dbus-run-session", "--", "python3", str(inner)], env=env, capture_output=True, text=True, timeout=25)
        output = res.stdout + res.stderr
        assert res.returncode == 0 and "WAYLAND_POINTER_E2E_OK" in output, output
