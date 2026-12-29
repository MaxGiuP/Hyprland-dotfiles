"""The IME consumes committed document snapshots only. No actual seat in unit tests."""
import unittest
from session import Writing
from ime import InputState


class InputTest(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self.writer = Writing(self.replace)
        self.state = InputState(self.writer.update, self.writer.clear)
        self.state.focus('native')
        self.state.activate()
        self.state.content(3, 0)

    def replace(self, *args):
        edit = self.state.replace(*args)
        if edit:
            self.sent.append(edit)
            return True
        return False

    def feed(self, text, pos=None, anchor=None):
        if pos is None:
            pos = len(text.encode())
        self.state.surrounding(text, pos, pos if anchor is None else anchor)
        self.state.done()

    def test_correct_undo_preserve(self):
        for text in ('teh', 'teh', 'teh ', 'teh ', '', 'the ', 'the '):
            self.feed(text)
        self.assertEqual(self.sent, [(3, 4, 'the ')])
        self.assertTrue(self.writer.can_undo)
        for text in ('the', '', 'teh', 'teh ', 'teh '):
            self.feed(text)
        self.assertEqual(self.sent, [(3, 4, 'the '), (8, 3, 'teh')])

    def test_no_edits_on_selections_or_invalid_utf8_offsets(self):
        self.feed('teh')
        self.feed('teh ', 4, 1)
        for pos in (-1, 1, 2, 90):
            self.feed('😄 teh', pos)
            self.assertFalse(self.writer.options)
        self.feed('teh ')
        self.assertFalse(self.sent)

    def test_multibyte_before_and_inside_word(self):
        for text in ('è 👍 perche', 'è 👍 perche ', 'è 👍 perché ', 'è 👍 perché'):
            self.feed(text)
        self.assertEqual(self.sent, [(2,7,'perché '), (4,7,'perche')])

    def test_no_undo_after_interleaved_user_edit(self):
        for text in ('teh', 'teh ', 'other', 'the'):
            self.feed(text)
        self.assertEqual(len(self.sent), 1)

    def test_focus_selection_or_deactivate_cancels(self):
        for reset in ('deactivate', 'focus', 'activate'):
            self.setUp()
            self.feed('teh')
            self.assertIn('the', self.writer.options)
            if reset == 'focus':
                self.state.focus('')
            else:
                getattr(self.state, reset)()
            self.feed('teh ')
            self.writer.choose(0)
            self.assertFalse(self.sent)

    def test_sensitive_late_content_in_same_batch(self):
        for hints, purpose in ((64,0),(128,0),(515,8),(6,9),(3,13),(3,6),(3,5),(3,2),(3,7)):
            self.setUp()
            self.state.surrounding('teh', 3, 3)
            self.state.content(hints, purpose)
            self.state.done()
            self.assertFalse(self.writer.options)
            self.feed('teh ')
            self.assertFalse(self.sent)

    def test_guarded_suggestion_action(self):
        self.feed('teh')
        self.state.surrounding('tehx', 4, 4)
        self.writer.choose(0)
        self.assertFalse(self.sent)
        self.state.done()
        self.feed('teh')
        self.writer.choose(0)
        self.assertEqual(self.sent, [(3,3,'the ')])

    def test_no_proposals_in_other_clients(self):
        for kind in ('', 'gtk', 'shell'):
            self.state.focus(kind)
            self.state.activate()
            self.state.content(3,0)
            self.feed('teh')
            self.assertFalse(self.writer.options)
            self.feed('teh ')
            self.assertFalse(self.sent)

    def test_disallow_unknown_purpose_and_code(self):
        self.state.activate()
        self.feed('teh')
        self.assertFalse(self.writer.options)
        self.state.content(3,0)
        self.feed('let value = teh')
        self.assertFalse(self.writer.options)

    def test_no_action_after_deactivated_popup(self):
        self.feed('teh')
        self.state.deactivate()
        self.writer.choose(0)
        self.assertFalse(self.sent)

    def test_same_suffix_different_context(self):
        self.feed("A teh")
        self.feed("B teh ")
        self.assertFalse(self.sent)

    def test_changed_hints_cancel_previous_suggestion(self):
        self.feed('teh')
        self.state.content(6, 0)
        self.feed('teh ')
        self.assertFalse(self.sent)

    def test_private_state_does_not_stage_any_sample(self):
        self.state.content(192,8)
        self.state.surrounding('teh',3,3)
        self.assertIsNone(self.state.pending)

    def test_nbsp_counts_as_two_bytes_in_rich_text(self):
        for text in ('teh', 'teh\xa0', 'teh\xa0', 'the\xa0', 'the'):
            self.feed(text)
        self.assertEqual(self.sent, [(2,5,'the '), (5,3,'teh')])

    def test_protect_code_blocks(self):
        for prefix in ('\x60\x60\x60js\n', 'function fn() {\n    ', 'let x = 1;\n    ', 'from os import ',
                       'const ', 'public static ', 'sudo ', 'return '):
            self.feed(prefix + 'teh')
            self.feed(prefix + 'teh ')
            self.assertFalse(self.sent, prefix)

    def test_generic_web_without_writing_context(self):
        self.state.focus('chromium')
        self.state.content(4,0)
        self.feed('Arianna')
        self.feed('Arianna ')
        self.assertFalse(self.sent)
        self.feed('im')
        self.feed('im ')
        self.assertEqual(self.sent, [(4,3,"I'm ")])
        self.feed('I am typing teh')
        self.feed('I am typing teh ')
        self.assertEqual(self.sent[-1], (6,4,'the '))

    def test_defer_browser_edit_across_immediate_focus_switch(self):
        from wayland_ime import Wayland
        from gi.repository import GLib
        from unittest.mock import Mock
        import time
        for change in ('deactivate', 'focus', 'selection', 'continue', 'stable'):
            adapter = Wayland.__new__(Wayland)
            adapter.method, adapter.display = Mock(), Mock()
            writer = Writing(adapter.replace)
            state = adapter.state = InputState(writer.update, writer.clear)
            state.focus('chromium-writing')
            state.activate()
            state.content(4,0)
            for word in ('teh', 'teh '):
                state.surrounding(word, len(word), len(word))
                state.done()
            self.assertFalse(adapter.method.commit_string.called)
            if change == 'deactivate':
                state.deactivate()
            if change == 'focus':
                state.focus('chromium-writing')
            if change == 'selection':
                state.surrounding('teh ',4,1)
                state.done()
            if change == 'continue':
                state.surrounding('teh a',5,5)
                state.done()
            time.sleep(.026)
            while GLib.MainContext.default().iteration(False):
                pass
            self.assertEqual(adapter.method.commit_string.called, change == 'stable')

    def test_gecko_reports_temporary_break_after_undo(self):
        self.state.focus('firefox-writing')
        self.state.content(0, 0)
        for text in ('teh','teh ', 'teh ', 'the', 'the', '\n', 'teh', 'teh '):
            self.feed(text)
        self.assertEqual(self.sent, [(2,4,'the '),(4,3,'teh')])

    def test_unlabelled_address_bar_stays_excluded(self):
        self.state.focus('firefox-writing')
        self.state.content(0,0)
        for text in ('https://example.org', '', 'teh', 'teh '):
            self.feed(text)
        self.assertFalse(self.sent)
        self.state.activate()
        self.state.content(0,0)
        self.feed('teh')
        self.feed('teh ')
        self.assertEqual(len(self.sent), 1)

    def test_chromium_zero_hints_writing_and_address_bar(self):
        self.state.focus('chromium-writing')
        self.state.activate()
        self.state.content(0, 0)
        for text in ('https://example.org', '', 'teh', 'teh '):
            self.feed(text)
        self.assertFalse(self.sent)
        self.state.activate()
        self.state.content(0, 0)
        self.feed('teh')
        self.assertIn('the', self.writer.options)
        self.feed('teh ')
        self.assertEqual(len(self.sent), 1)

    def test_chromium_zero_hints_generic_requires_phrase(self):
        self.state.focus('chromium')
        self.state.activate()
        self.state.content(0, 0)
        self.feed('Arianna')
        self.feed('Arianna ')
        self.assertFalse(self.sent)
        self.feed('teh')
        self.feed('teh ')
        self.assertEqual(len(self.sent), 1)
        self.assertEqual(self.sent[-1][1:], (4, 'the '))
        self.feed('I am typing teh')
        self.feed('I am typing teh ')
        self.assertEqual(len(self.sent), 2)
        self.feed('I am typing the ')
        self.feed('I am typing the  ')
        self.assertEqual(len(self.sent), 3)
        self.assertEqual(self.sent[-1][1:], (2, '. '))
        self.state.activate()
        self.state.content(0, 0)
        self.feed('I am typing teh')
        self.feed('I am typing teh.')
        self.assertEqual(len(self.sent), 4)
        self.assertEqual(self.sent[-1][1:], (4, 'the.'))

    def test_activate_without_content_type_defaults_to_normal_on_done(self):
        for kind in ('chromium-writing', 'prose'):
            self.sent.clear()
            self.state.focus(kind)
            self.state.activate()
            self.state.done()
            self.assertTrue(self.state.allowed, kind)
            self.assertEqual(self.state.content_type, (0, 0), kind)
            self.state.focus(kind)
            self.state.activate()
            self.feed('teh')
            self.assertIn('the', self.writer.options, kind)
            self.feed('teh ')
            self.assertEqual(self.sent[-1][1:], (4, 'the '), kind)
        self.state.focus('native')
        self.state.activate()
        self.state.done()
        self.assertFalse(self.state.allowed)

    def test_focus_dedup_preserves_state(self):
        from assistant import Assistant
        from unittest.mock import patch
        assistant = Assistant.__new__(Assistant)
        assistant.writer = Writing(lambda *args: True)
        assistant.watcher = None
        assistant.scope = 1
        assistant.revision = 0
        assistant.serial = 0
        assistant.kind = ''
        assistant._focus_key = None
        assistant.ime = None
        with patch.object(assistant, 'send'):
            assistant.receive({'op': 'focus', 'kind': 'chromium-writing', 'pid': 123, 'target': 'chromium-writing:123@aa11', 'scope': 1, 'automatic': True})
            assistant.changed('shell', 3, 3, 'teh', '')
            saved_span = assistant.writer.span
            saved_options = list(assistant.writer.options)
            self.assertIsNotNone(saved_span)
            self.assertIn('the', saved_options)
            assistant.receive({'op': 'focus', 'kind': 'chromium-writing', 'pid': 123, 'target': 'chromium-writing:123@aa11', 'scope': 2, 'automatic': True})
            self.assertEqual(assistant.scope, 2)
            self.assertEqual(assistant.writer.span, saved_span)
            self.assertEqual(assistant.writer.options, saved_options)
            assistant.receive({'op': 'focus', 'kind': 'chromium-writing', 'pid': 456, 'target': 'chromium-writing:456@bb22', 'scope': 3, 'automatic': True})
            self.assertIsNone(assistant.writer.span)
            self.assertEqual(assistant.writer.options, [])

    def test_2d_popup_probe_measures_caret_and_ignores_fallback(self):
        from wayland_ime import Wayland
        from unittest.mock import Mock

        adapter = Wayland.__new__(Wayland)
        adapter._probe_timer = 0
        adapter._reset_caret()
        adapter.method = None
        adapter.geometry_changed = Mock()
        adapter._y_surface = Mock()
        adapter._y_bufs = {h: Mock() for h in range(8, 2241, 8)}
        adapter.display = Mock()
        adapter._y_batch_seq = 0
        sync_cbs = []

        def fake_sync():
            cb = Mock()
            cb.dispatcher = {}
            sync_cbs.append(cb)
            return cb

        adapter.display.sync.side_effect = fake_sync

        # Helper to drive pending Y batch against a simulated dist_bottom.
        def run_y_batch(true_dist_bottom):
            while adapter._y_batch is not None:
                batch = adapter._y_batch
                cb = sync_cbs[-1]
                for h in list(batch['pending']):
                    ry = h if true_dist_bottom < h else -22
                    adapter._on_y_rect(None, 0, ry, 2, 22)
                cb.dispatcher['done'](cb, 0)

        # Fallback 500x500 placeholder from Hyprland is ignored before any valid caret.
        adapter._on_x_rect(None, 0, -500, 500, 500)
        self.assertFalse(adapter.has_caret)
        self.assertEqual(adapter.geometry_changed.call_count, 0)

        # Exact X probe (dist_right = 3840 - rx) + coarse/fine 8px Y probe (±4px accuracy).
        true_dist_bottom = 612
        adapter._on_x_rect(None, 2940, 0, 2, 24)
        self.assertTrue(adapter.has_caret)
        self.assertEqual(adapter.dist_right, 900)
        self.assertEqual(adapter.caret_width, 2)
        self.assertEqual(adapter.caret_height, 24)

        adapter._start_y_batch('coarse', list(range(160, 2081, 160)), flush=False)
        run_y_batch(true_dist_bottom)
        self.assertLessEqual(abs(adapter.dist_bottom - true_dist_bottom), 4)
        self.assertEqual(adapter.geometry_changed.call_count, 1)

        # Fast bracket confirmation when caret stays on the same line.
        lo_h = max(8, ((adapter._known_y - 20) // 8) * 8)
        hi_h = min(2240, ((adapter._known_y + 20 + 7) // 8) * 8)
        prev_y = adapter.dist_bottom
        adapter._start_y_batch('bracket', [lo_h, hi_h], flush=False)
        run_y_batch(true_dist_bottom + 4)
        self.assertEqual(adapter.dist_bottom, prev_y)
        self.assertEqual(adapter.geometry_changed.call_count, 1)

        # Transient (500, 500) / rh==0 preserves the last known caret during an active session.
        adapter._on_x_rect(None, 0, -500, 500, 500)
        adapter._on_y_rect(None, 0, -500, 500, 500)
        adapter._on_x_rect(None, 0, 0, 0, 0)
        self.assertTrue(adapter.has_caret)
        self.assertEqual(adapter.dist_right, 900)
        self.assertEqual(adapter.dist_bottom, prev_y)
        self.assertEqual(adapter.geometry_changed.call_count, 1)

        # Bracket miss triggers fresh coarse+fine search to a bottom-of-screen caret.
        new_dist_bottom = 42
        adapter._start_y_batch('bracket', [lo_h, hi_h], flush=False)
        run_y_batch(new_dist_bottom)
        self.assertLessEqual(abs(adapter.dist_bottom - new_dist_bottom), 4)
        self.assertEqual(adapter.geometry_changed.call_count, 2)

        # _reset_caret() (called on focus/deactivate) clears cached caret.
        adapter._reset_caret()
        self.assertFalse(adapter.has_caret)
        self.assertEqual(adapter.dist_right, 0)
        self.assertEqual(adapter.dist_bottom, 0)
