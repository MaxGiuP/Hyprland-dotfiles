"""Check the same app and title rules that run in Quickshell, without a display."""
import json
from pathlib import Path
import unittest

from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine


class ScopeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])
        cls.js = QJSEngine()
        code = Path(__file__).with_name('scope.js').read_text()
        result = cls.js.evaluate(code.removeprefix('.pragma library'))
        if result.isError():
            raise AssertionError(result.toString())

    def scope(self, app, title='Draft.txt'):
        return self.js.evaluate(f'classify({json.dumps(app)}, {json.dumps(title)})').toString()

    def test_terminal_code_game_and_credentials(self):
        for app in ('org.kde.konsole','xterm','foot','kitty','com.mitchellh.ghostty','org.gnome.Ptyxis',
                    'Code','Code - OSS','VSCodium','dev.zed.Zed','jetbrains-idea','org.kde.kate',
                    'steam_app_489830','Game.exe','gamescope','steam','org.keepassxc.KeePassXC',
                    'polkit','bitwarden','libreoffice-writer','virt-manager',''):
            self.assertEqual(self.scope(app), '', app)

    def test_code_titles_override_writing_context(self):
        for name in ('prettier.json','note.txt.py','Start.ps1','Dockerfile','Makefile','a.py (~/)',
                     'script.lua','notes.rs - Editor','README.md — GitHub Codespaces','CodePen — Chat',
                     'Verification code','Sign in to Gmail','Jupyter Notebook','DevTools - Messages'):
            self.assertEqual(self.scope('brave-browser', name), '', name)
            self.assertEqual(self.scope('org.gnome.TextEditor', name), '', name)

    def test_desktop_writing_fields(self):
        self.assertEqual(self.scope('org.xfce.mousepad','*Untitled 1 - Mousepad'), 'gtk')
        self.assertEqual(self.scope('gedit','untitled document 1 - gedit'), 'gtk')
        self.assertEqual(self.scope('gedit','script.unknown'), '')
        self.assertEqual(self.scope('org.gnome.TextEditor','New Document (Draft)'), 'prose')
        self.assertEqual(self.scope('org.example.Drawing','New image'), 'native')

    def test_distinguish_writing_and_ambiguous_web_contexts(self):
        self.assertEqual(self.scope('brave-browser','ChatGPT - Brave'), 'chromium-writing')
        self.assertEqual(self.scope('org.chromium.Chromium','Search'), 'chromium')
        self.assertEqual(self.scope('firefox','Nachrichten'), 'firefox-writing')
        self.assertEqual(self.scope('org.mozilla.firefox','Unknown page'), 'firefox')
        self.assertEqual(self.scope('crx_hnpfjngllnobngcgfapefoaidbinmjnm','WhatsApp'), 'chromium-writing')
        self.assertEqual(self.scope('crx_hnpfjngllnobngcgfapefoaidbinmjnm','Search'), 'chromium')
        self.assertEqual(self.scope('brave-hnpfjngllnobngcgfapefoaidbinmjnm-Default','DeepL Translate'), 'chromium-writing')
        self.assertEqual(self.scope('brave-hnpfjngllnobngcgfapefoaidbinmjnm-Default','Home'), 'chromium')
        self.assertEqual(self.scope('io.linmax.phonelink', 'Phone Link'), 'chromium-writing')
        self.assertEqual(self.scope('mailspring', 'Inbox - Mailspring'), 'chromium-writing')
        self.assertEqual(self.scope('antigravity', 'Keep Utility Buttons Visi...'), 'chromium-writing')
        self.assertEqual(self.scope('antigravity', 'Keep Utility Buttons Visi...c'), 'chromium-writing')
        self.assertEqual(self.scope('antigravity', 'BarContent.qml — Antigravity'), '')
        self.assertEqual(self.scope('lunar', 'lunar'), 'gtk-entry')
        self.assertEqual(self.scope('org.lunar.Lunar', 'Rename'), 'gtk-entry')
