import unittest

from session import Writing


class WritingTest(unittest.TestCase):
    def setUp(self):
        self.edits = []
        self.model = Writing(self.replace)

    def replace(self, source, pos, size, old, new):
        self.edits.append((source, pos, size, old, new))
        return True

    def feed(self, text, source='a', tail=''):
        self.model.update(source, len(text), len(text + tail), text[-140:], tail[:1])

    def test_correct_undo_and_retype_space(self):
        self.feed('This is teh')
        self.assertIn('the', self.model.options)
        self.feed('This is teh ')
        self.assertEqual(self.edits, [('a', 12, 12, 'teh ', 'the ')])
        self.feed('This is the ')
        self.assertTrue(self.model.can_undo)
        self.feed('This is the')
        self.assertEqual(self.edits[-1][-2:], ('the', 'teh'))
        self.feed('This is teh ')
        self.assertEqual(len(self.edits), 2)

    def test_mixed_languages(self):
        for a, b in [('btite', 'bitte'), ('perche', 'perché'), ('especialyl', 'especially')]:
            self.feed(a)
            self.feed(a + ' ')
            self.assertEqual(self.edits[-1][-1], b + ' ')
            self.model.undo()
            self.assertEqual(self.edits[-1][-1], a)

    def test_paste_selection_and_navigation(self):
        self.feed('teh ')
        self.feed('teh', tail=' ')
        self.feed('teh ')
        self.feed('teh', tail='xx')
        self.assertFalse(self.model.options)
        self.assertFalse(self.edits)

    def test_no_changes_after_reset_or_field_switch(self):
        self.feed('teh')
        self.model.clear()
        self.feed('teh ')
        self.feed('teh', 'b')
        self.feed('teh ')
        self.model.choose(0)
        self.assertFalse(self.edits)

    def test_suggestions_only(self):
        self.model.automatic = False
        self.feed('teh')
        self.feed('teh ')
        self.assertFalse(self.edits)
        self.feed('teh')
        self.model.choose(0)
        self.assertEqual(self.edits[-1][-2:], ('teh', 'the '))

    def test_typing_more_invalidates_undo(self):
        self.feed('teh')
        self.feed('teh ')
        self.feed('the b')
        self.model.undo()
        self.assertEqual(len(self.edits), 1)

    def test_literals_and_credentials(self):
        for literal in ('https://site/teh','abc@teh','/cmd teh','git commit teh','file_teh',
                        'let foo = teh','print("teh','def teh','var.teh','user:token/teh',
                        'password: teh','api key teh','\x60teh','--teh','ssh user@ip teh','123teh'):
            with self.subTest(literal):
                self.feed(literal)
                self.assertFalse(self.model.options)
                self.feed(literal+' ')
        self.assertFalse(self.edits)

    def test_reject_failed_write(self):
        self.model = Writing(lambda *args: False)
        self.feed('teh')
        self.feed('teh ')
        self.assertFalse(self.model.options)
        self.assertFalse(self.model.can_undo)


if __name__ == '__main__':
    unittest.main()
