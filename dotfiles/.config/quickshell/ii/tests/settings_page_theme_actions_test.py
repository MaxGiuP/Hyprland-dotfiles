"""Keep the real audio/clipboard action regression under Basic controls style."""
import os
from unittest.mock import patch
import unittest

import expansion_audio_clipboard_ui_test as actions


class ThemeActions(unittest.TestCase):
    def test_basic_style_preserves_audio_clipboard_actions(self):
        with patch.dict(os.environ, QT_QUICK_CONTROLS_STYLE='Basic'):
            actions.Pages('test_real_pages_controls_queue_scenes_and_pin_safe_wipe').test_real_pages_controls_queue_scenes_and_pin_safe_wipe()


if __name__ == '__main__':
    unittest.main()
