"""Exercise private text-field guards without connecting to the desktop."""
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

import fields


class TestFields(unittest.TestCase):
    def setUp(self):
        patcher = patch("fields.Atspi", Role=fields.Atspi.Role, StateType=fields.Atspi.StateType)
        self.addCleanup(patcher.stop)
        self.api = patcher.start()
        self.app = Mock()
        self.app.get_name.return_value = "org.xfce.mousepad"
        self.app.get_process_id.return_value = 42
        self.desktop = Mock()
        self.api.get_desktop = Mock(return_value=self.desktop)
        self.desktop.get_child_count.return_value = 1
        self.desktop.get_child_at_index.return_value = self.app
        self.api.EventListener = Mock()
        self.listener = self.api.EventListener.new.return_value
        self.api.Text = Mock()
        self.api.Text.get_caret_offset.return_value = 3
        self.api.Text.get_character_count.return_value = 3
        self.api.Text.get_n_selections.return_value = 0
        self.api.Text.get_text.return_value = "teh"
        self.api.Text.get_character_extents.return_value = SimpleNamespace(x=120, y=820, width=10, height=22)
        self.api.Component = Mock()
        self.api.CoordType = fields.Atspi.CoordType
        self.api.EditableText = Mock()
        self.source = Mock()
        self.source.get_application.return_value = self.app
        self.source.get_role.return_value = self.api.Role.TEXT
        self.states = set(fields._REQUIRED)
        self.source.get_state_set.return_value.contains.side_effect = self.states.__contains__
        self.event = SimpleNamespace(type="object:text-caret-moved", source=self.source, detail1=3)
        self.changed, self.reset = Mock(), Mock()
        self.watch = fields.Watcher(42, "gtk", self.changed, self.reset)
        self.addCleanup(self.watch.close)
        self.callback = self.api.EventListener.new.call_args.args[0]

    def test_only_caret_and_focus_for_this_app(self):
        self.listener.register.assert_not_called()
        self.assertEqual([call.args for call in self.listener.register_with_app.call_args_list],
                         [("object:text-caret-moved", [], self.app),
                          ("object:state-changed:focused", [], self.app)])
        self.watch.close()
        self.assertEqual(2, self.listener.deregister.call_count)
        self.callback(self.event)
        self.api.Text.get_text.assert_not_called()

    def test_excluded_fields_are_never_read(self):
        for role in ("PASSWORD_TEXT", "ENTRY", "TERMINAL"):
            self.source.get_role.return_value = getattr(self.api.Role, role)
            self.callback(self.event)
        self.source.get_role.return_value = self.api.Role.TEXT
        for state in fields._REQUIRED:
            self.states.remove(state)
            self.callback(self.event)
            self.states.add(state)
        self.api.Text.get_n_selections.return_value = 1
        self.callback(self.event)
        self.api.Text.get_n_selections.return_value = 0
        self.source.get_application.return_value = Mock()
        self.callback(self.event)
        self.api.Text.get_text.assert_not_called()
        self.changed.assert_not_called()

    def test_context_size_and_focus_loss(self):
        self.api.Text.get_character_count.return_value = 500
        self.api.Text.get_caret_offset.return_value = self.event.detail1 = 350
        self.api.Text.get_text.return_value = "a"*140 + "!"
        self.callback(self.event)
        self.api.Text.get_text.assert_called_once_with(self.source, 210, 351)
        self.changed.assert_called_once_with(self.source, 350, 500, "a"*140, "!")
        self.assertEqual(self.watch.caret_rect, [120, 820, 10, 22])
        self.event.type = "object:state-changed:focused"
        self.callback(self.event)
        self.assertIsNone(self.watch.caret_rect)
        self.reset.assert_called_once()
        self.assertFalse(self.watch.replace(self.source, 350, 500, "aa", "bb"))
        self.api.EditableText.insert_text.assert_not_called()

    def test_failed_insert_never_deletes_original(self):
        self.callback(self.event)
        self.api.EditableText.insert_text.return_value = False
        self.assertFalse(self.watch.replace(self.source, 3, 3, "teh", "the "))
        self.api.EditableText.delete_text.assert_not_called()

    def test_delete_failure_rolls_back_confirmed_insert_only(self):
        self.callback(self.event)
        self.api.Text.get_text.side_effect = ["teh", "caffè teh", "caffè teh"]
        self.api.EditableText.delete_text.side_effect = [False, True]
        self.assertFalse(self.watch.replace(self.source, 3, 3, "teh", "caffè "))
        self.api.EditableText.insert_text.assert_called_once_with(self.source, 0, "caffè ", 7)
        self.assertEqual([call.args for call in self.api.EditableText.delete_text.call_args_list],
                         [(self.source, 6, 9), (self.source, 0, 6)])

    def test_gtk_entry_allows_single_line_for_lunar_only(self):
        lunar_app = Mock()
        lunar_app.get_name.return_value = "lunar"
        lunar_app.get_process_id.return_value = 99
        self.desktop.get_child_at_index.return_value = lunar_app
        watch = fields.Watcher(99, "gtk-entry", self.changed, self.reset)
        self.addCleanup(watch.close)
        callback = self.api.EventListener.new.call_args.args[0]
        entry_source = Mock()
        entry_source.get_application.return_value = lunar_app
        entry_source.get_role.return_value = self.api.Role.TEXT
        entry_states = set(fields._REQUIRED_BASE) | {self.api.StateType.SINGLE_LINE}
        entry_source.get_state_set.return_value.contains.side_effect = entry_states.__contains__
        event = SimpleNamespace(type="object:text-caret-moved", source=entry_source, detail1=3)
        self.changed.reset_mock()
        self.api.Text.get_text.reset_mock()
        self.api.Text.get_text.side_effect = None
        self.api.Text.get_text.return_value = "teh"
        self.api.Text.get_caret_offset.return_value = 3
        self.api.Text.get_character_count.return_value = 3
        self.api.Text.get_character_extents.return_value = SimpleNamespace(x=40, y=900, width=12, height=24)
        callback(event)
        self.changed.assert_called_once_with(entry_source, 3, 3, "teh", "")
        self.assertEqual(watch.caret_rect, [40, 900, 12, 24])
        self.changed.reset_mock()
        for role in ("PASSWORD_TEXT", "SPIN_BUTTON", "TERMINAL"):
            entry_source.get_role.return_value = getattr(self.api.Role, role)
            callback(event)
        self.changed.assert_not_called()
        self.assertEqual(self.api.Text.get_text.call_count, 1)


if __name__ == "__main__":
    unittest.main()
