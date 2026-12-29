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

    def test_punctuation_commit_and_undo(self):
        for prefix, word, punct, expected in [
            ('This is ', 'teh', '.', 'the.'),
            ('', 'perche', '?', 'perché?'),
            ('Yes ', 'i', '.', 'I.'),
            ('Wait ', 'thats', ',', "that's,"),
        ]:
            self.setUp()
            self.feed(prefix + word)
            self.feed(prefix + word + punct)
            self.assertEqual(self.edits, [('a', len(prefix) + len(word) + 1, len(prefix) + len(word) + 1,
                                           word + punct, expected)])
            self.assertTrue(self.model.can_undo)

    def test_double_space_full_stop_and_undo(self):
        self.feed('hello')
        self.feed('hello ')
        self.feed('hello  ')
        self.assertEqual(self.edits, [('a', 7, 7, '  ', '. ')])
        self.feed('hello. ')
        self.assertTrue(self.model.can_undo)
        self.feed('hello.')
        self.assertEqual(self.edits[-1][-2:], ('.', ' '))

        # After auto-correcting "teh " -> "the ", a second space becomes ". ".
        self.setUp()
        self.feed('teh')
        self.feed('teh ')
        self.feed('the  ')
        self.assertEqual(self.edits[-1][-2:], ('  ', '. '))

    def test_auto_capitalization_and_abbreviations(self):
        self.feed('Done. now')
        self.feed('Done. now ')
        self.assertEqual(self.edits[-1][-2:], ('now ', 'Now '))

        self.setUp()
        self.feed('Done. teh')
        self.feed('Done. teh ')
        self.assertEqual(self.edits[-1][-2:], ('teh ', 'The '))

        # Abbreviations and numbered items must not trigger auto-cap.
        for prefix in ('e.g. ', 'etc. ', 'vs. ', '1. '):
            self.setUp()
            self.feed(prefix + 'now')
            self.feed(prefix + 'now ')
            self.assertFalse(self.edits, prefix)

    def test_standalone_i_respects_italian_context(self):
        self.feed('i')
        self.feed('i ')
        self.assertEqual(self.edits[-1][-2:], ('i ', 'I '))

        self.setUp()
        self.feed('and i')
        self.feed('and i ')
        self.assertEqual(self.edits[-1][-2:], ('i ', 'I '))

        self.setUp()
        self.feed('con i')
        self.feed('con i ')
        self.assertFalse(self.edits)

    def test_chip_autospace_absorption_and_swapped_punct(self):
        self.feed('keybo')
        self.assertIn('keyboard', self.model.options)
        self.model.choose(0)
        self.assertEqual(self.edits[-1][-2:], ('keybo', 'keyboard '))
        self.feed('keyboard .')
        self.assertEqual(self.edits[-1][-2:], (' .', '.'))

        self.setUp()
        self.feed('hello')
        self.feed('hello ')
        self.feed('hello .')
        self.feed('hello . ')
        self.assertEqual(self.edits[-1][-2:], (' . ', '. '))

    def test_fast_typing_catchup_and_prose_parens(self):
        self.feed('t')
        self.feed('teh ')
        self.assertEqual(self.edits, [('a', 4, 4, 'teh ', 'the ')])

        self.setUp()
        self.feed('Wait (really) teh')
        self.feed('Wait (really) teh ')
        self.assertEqual(self.edits[-1][-2:], ('teh ', 'the '))

        self.setUp()
        self.feed('First; teh')
        self.feed('First; teh ')
        self.assertEqual(self.edits[-1][-2:], ('teh ', 'the '))

    def test_im_replaces_on_space_except_in_german_context(self):
        self.feed('im')
        self.feed('im ')
        self.assertEqual(self.edits, [('a', 3, 3, 'im ', "I'm ")])

        self.setUp()
        self.feed('hello im')
        self.feed('hello im ')
        self.assertEqual(self.edits, [('a', 9, 9, 'im ', "I'm ")])

        self.setUp()
        self.feed('ich bin im')
        self.feed('ich bin im ')
        self.assertFalse(self.edits)

    def test_fast_cross_space_catchup(self):
        self.feed('im')
        self.feed('im g')
        self.assertEqual(self.edits, [('a', 4, 4, 'im g', "I'm g")])
        self.assertTrue(self.model.can_undo)

    def test_multilingual_italian_and_german_sentences(self):
        self.feed("ciao, vado all'universita")
        self.feed("ciao, vado all'universita ")
        self.assertEqual(self.edits[-1][-2:], ("all'universita ", "all'università "))

        self.setUp()
        self.feed("non c'e")
        self.feed("non c'e ")
        self.assertEqual(self.edits[-1][-2:], ("c'e ", "c'è "))

        self.setUp()
        self.feed("ciao, oggi ho visto i")
        self.feed("ciao, oggi ho visto i ")
        self.assertFalse(self.edits)

        self.setUp()
        self.feed("ich moechte")
        self.feed("ich moechte ")
        self.assertEqual(self.edits[-1][-2:], ("moechte ", "möchte "))

        self.setUp()
        self.feed("ich möchte natuerlich")
        self.feed("ich möchte natuerlich ")
        self.assertEqual(self.edits[-1][-2:], ("natuerlich ", "natürlich "))

        self.setUp()
        self.feed("in der Strasse")
        self.feed("in der Strasse ")
        self.assertEqual(self.edits[-1][-2:], ("Strasse ", "Straße "))

        self.setUp()
        self.feed("du weißt")
        self.feed("du weißt ")
        self.assertFalse(self.edits)

        self.setUp()
        self.feed("come on im")
        self.feed("come on im ")
        self.assertEqual(self.edits[-1][-2:], ("im ", "I'm "))


if __name__ == '__main__':
    unittest.main()
