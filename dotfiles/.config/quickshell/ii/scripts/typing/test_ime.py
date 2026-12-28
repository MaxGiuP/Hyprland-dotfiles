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
        self.feed('teh')
        self.feed('teh ')
        self.assertFalse(self.sent)
        self.feed('I am typing teh')
        self.feed('I am typing teh ')
        self.assertEqual(self.sent, [(4,4,'the ')])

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
        self.feed('teh')
        self.feed('teh ')
        self.assertFalse(self.sent)
        self.feed('I am typing teh')
        self.feed('I am typing teh ')
        self.assertEqual(len(self.sent), 1)
        self.feed('I am typing the ')
        self.feed('I am typing the  ')
        self.assertEqual(len(self.sent), 2)
        self.assertEqual(self.sent[-1][1:], (2, '. '))
        self.state.activate()
        self.state.content(0, 0)
        self.feed('I am typing teh')
        self.feed('I am typing teh.')
        self.assertEqual(len(self.sent), 3)
        self.assertEqual(self.sent[-1][1:], (4, 'the.'))
