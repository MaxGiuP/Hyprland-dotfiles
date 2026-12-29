"""Synthetic examples for the local typing engine. No desktop session required."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import words


class WordTest(unittest.TestCase):
    def test_common_typos(self):
        for typo, expected in {
            'teh': 'the', 'waht': 'what', 'keybaord': 'keyboard',
            'recieve': 'receive', 'androdi': 'android', 'andoird': 'android',
            'somethign': 'something', 'conenct': 'connect',
            'especialyl': 'especially', 'especailly': 'especially',
            'happneing': 'happening', 'wierd': 'weird', 'definately': 'definitely',
            'becuase': 'because', 'seperate': 'separate', 'freind': 'friend',
        }.items():
            with self.subTest(typo=typo):
                correction, options = words.suggest(typo)
                self.assertEqual(correction, expected)
                self.assertEqual(options[0], expected)

    def test_case_and_contractions(self):
        for typo, expected in [('Teh', 'The'), ('Dont', "Don't"), ('ive', "I've"),
                               ('isnt', "isn't"), ('Wouldnt', "Wouldn't")]:
            self.assertEqual(words.suggest(typo)[0], expected)
        self.assertEqual(words.suggest('im', 'en_GB.UTF-8')[0], "I'm")
        self.assertEqual(words.suggest('im')[0], "I'm")
        self.assertEqual(words.suggest('Im')[0], "I'm")
        self.assertEqual(words.suggest('im', 'de')[0], '')
        self.assertEqual(words.suggest('im', 'it')[0], '')
        self.assertIn("I'm", words.suggest('im')[1])
        self.assertNotIn("I'm", words.suggest('im', 'de')[1])
        self.assertEqual(words.suggest('dont', 'it')[0], '')

    def test_shared_corrections(self):
        fixes = words.corrections()
        self.assertEqual(fixes['teh'], 'the')
        self.assertEqual(fixes['nciht'], 'nicht')
        self.assertEqual(fixes['perche'], 'perché')
        self.assertEqual(fixes['im'], "I'm")
        self.assertEqual(words.corrections('en-GB')['im'], "I'm")
        self.assertNotIn('im', words.corrections('de_DE'))
        self.assertNotIn('im', words.corrections('it_IT'))
        self.assertNotIn('dont', words.corrections('de_DE'))
        for typo, replacement in fixes.items():
            self.assertEqual(words.suggest(typo)[0], replacement)
            self.assertNotIn(replacement.lower(), fixes)
        fixes.clear()
        self.assertEqual(words.suggest('teh')[0], 'the')

    def test_languages(self):
        for typo, expected, lang in [('nciht', 'nicht', 'de-DE'), ('Dnkae', 'Danke', 'de'),
                                      ('grusse', 'grüße', 'de'), ('perche', 'perché', 'it_IT'),
                                      ('piu', 'più', 'it'), ('Cioa', 'Ciao', 'it')]:
            with self.subTest(typo=typo):
                self.assertEqual(words.suggest(typo, lang)[0], expected)
                self.assertIn(expected, words.suggest(typo)[1])

    def test_no_silent_changes_to_names_valid_or_ambiguous_words(self):
        for token in ('Arianna', 'David', 'Marcos', 'Hans', 'Eliza', 'Jon',
                      'its', 'then', 'from', 'form', 'were',
                      'ill', 'shell', 'hell', 'well', 'lets', 'id', 'i',
                      'schon', 'schön', 'ich', 'Grüße', 'für', 'das', 'also',
                      'pero', 'è', 'casa', 'ciao', 'android', 'somber'):
            with self.subTest(token=token):
                self.assertEqual(words.suggest(token)[0], '')

    def test_no_nonwords_or_code(self):
        for token in ('', 'TEH', 'CLI', 'PSU', 'IM', 'gpu_v2', 'myName',
                      'https://teh.test', 'teh@site.com', 'teh.io', './teh',
                      '-teh', 'teh ', 'teh\n', '12345', 'a1b', 'a' * 1000,
                      'Δοκιμή', '🔥', 'a.b', 'foo()', "'teh", 'a\x00b'):
            with self.subTest(token=token):
                self.assertEqual(words.suggest(token), ('', []))

    def test_partial_and_uncertain_words(self):
        for partial, expected, language in [('keybo', 'keyboard', ''), ('Th', 'The', 'en'),
                                             ('tasta', 'tastatur', 'de'), ('cia', 'ciao', 'it')]:
            with self.subTest(partial=partial):
                fix, options = words.suggest(partial, language)
                self.assertEqual(fix, '')
                self.assertIn(expected, options)
        self.assertIn('keyboard', words.suggest('keyboarr')[1])
        for word in ('th', 'teh', 'ive', 'key', 'hell', 'wo', 'dont', 'togeth', 'and', 'ha', 'immer'):
            _, options = words.suggest(word)
            self.assertLessEqual(len(options), 3)
            self.assertEqual(len(options), len(set(s.lower() for s in options)))
            self.assertNotIn(word, options)

    def test_optional_dictionary(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'en.txt').write_text('telescope 400\ntelescopic 300\ntelegraph 100\ntelevision 50\n'
                                         'illegal! 123\ninvalid missing\n', encoding='utf-8')
            with patch.object(words, '_DATA', root):
                words._lexicon.cache_clear()
                try:
                    self.assertEqual(words.suggest('teles', 'en')[1][:2], ['telescope', 'telescopic'])
                    self.assertIn('telescope', words.suggest('telescpoe')[1])
                    self.assertEqual(words.suggest('telescpoe')[0], 'telescope')
                    self.assertEqual(words.suggest('Telescpoe')[0], '')
                    self.assertNotIn('illegal!', words.suggest('illeg')[1])
                    self.assertNotIn('invalid', words.suggest('inval')[1])
                    self.assertIn('keyboard', words.suggest('keybo')[1])
                    self.assertIn('ciao', words.suggest('cia', 'it')[1])
                finally:
                    words._lexicon.cache_clear()


    def test_mobile_typos_contractions_and_accents(self):
        for typo, expected in {
            'jsut': 'just', 'liek': 'like', 'midn': 'mind', 'iwth': 'with',
            'cna': 'can', 'hwo': 'how', 'ginished': 'finished', 'fuily': 'fully',
            'hyorland': 'hyprland', 'thibk': 'think', 'aboyt': 'about',
            'keyboarr': 'keyboard', 'changin': 'changing', 'wallpaer': 'wallpaper',
            'instyead': 'instead', 'sopawning': 'spawning', 'swtihc': 'switch',
            'resrouces': 'resources', 'gojgn': 'going', 'canyou': 'can you',
            'cnayou': 'can you', 'thats': "that's", 'whats': "what's",
            'theres': "there's", 'cant': "can't", 'wont': "won't",
            "dn't": "don't", "i'm": "I'm", "i'ts": "it's", "I'ts": "It's",
            'alot': 'a lot', 'bvut': 'but', 'repalces': 'replaces',
            'automjatically': 'automatically', "e'": 'è', "perche'": 'perché',
            "piu'": 'più', "gia'": 'già', "cosi'": 'così',
            'workspcae': 'workspace', 'sideabr': 'sidebar',
        }.items():
            with self.subTest(typo=typo):
                correction, options = words.suggest(typo)
                self.assertEqual(correction, expected)
                self.assertEqual(options[0], expected)
        # Already correctly cased contractions should not re-correct themselves.
        self.assertEqual(words.suggest("I'm")[0], '')
        self.assertEqual(words.suggest("I've")[0], '')
        # Prefix completion stays non-autofill for short partial words.
        self.assertEqual(words.suggest('keybo')[0], '')
        self.assertIn('keyboard', words.suggest('keybo')[1])
        # Tech/desktop words stay intact.
        for known in ('hyprland', 'quickshell', 'wayland', 'sidebar', 'workspace', 'dotfiles',
                      'rofi', 'dunst', 'anki', 'systemd', 'antigravity', 'lunar', 'phonelink',
                      'tailscale', 'typesafe'):
            with self.subTest(known=known):
                self.assertTrue(words.is_known_word(known))
                self.assertEqual(words.suggest(known)[0], '')

    def test_german_umlauts_digraphs_and_eszett(self):
        for typo, expected in {
            'koennte': 'könnte', 'moechte': 'möchte', 'muesste': 'müsste',
            'muessen': 'müssen', 'mussen': 'müssen', 'natuerlich': 'natürlich',
            'naturlich': 'natürlich', 'ueber': 'über', 'ueberhaupt': 'überhaupt',
            'uberhaupt': 'überhaupt', 'oeffentlich': 'öffentlich',
            'offentlich': 'öffentlich', 'zurueck': 'zurück', 'zuruck': 'zurück',
            'stueck': 'stück', 'glueck': 'glück', 'gluck': 'glück',
            'grussen': 'grüßen', 'gruessen': 'grüßen', 'heisst': 'heißt',
            'weisst': 'weißt', 'strasse': 'Straße', 'Strasse': 'Straße',
            'ausserdem': 'außerdem', 'schliesslich': 'schließlich',
            'warscheinlich': 'wahrscheinlich',
        }.items():
            with self.subTest(typo=typo):
                self.assertEqual(words.suggest(typo)[0], expected)
        self.assertEqual(words.suggest('fur', 'de')[0], 'für')
        for valid in ('Straße', 'weißt', 'grüßen', 'groß', 'größer', 'Spaß',
                      'Fuß', 'außerdem', 'schließlich', 'regelmäßig'):
            with self.subTest(valid=valid):
                self.assertTrue(words.is_known_word(valid))
                self.assertEqual(words.suggest(valid, sentence_start=True)[0], '')
        for homograph in ('gross', 'fur', 'stuck', 'blue', 'true'):
            with self.subTest(homograph=homograph):
                self.assertEqual(words.suggest(homograph)[0], '')

    def test_italian_accents_apostrophes_and_elisions(self):
        for typo, expected in {
            'universita': 'università', "universita'": 'università',
            'velocita': 'velocità', 'opportunita': 'opportunità',
            'capacita': 'capacità', 'poiche': 'poiché', "poiche'": 'poiché',
            'anziche': 'anziché', 'cioe': 'cioè', "cioe'": 'cioè',
            'finche': 'finché', "finche'": 'finché', 'affinche': 'affinché',
            'benche': 'benché', 'dopodiche': 'dopodiché', 'caffe': 'caffè',
            "caffe'": 'caffè', "c'e": "c'è", "c'e'": "c'è", "C'e'": "C'è",
            'pò': "po'", "qual'è": 'qual è', "qual'e": 'qual è',
            "un'altro": 'un altro', 'sopratutto': 'soprattutto',
            'purtoppo': 'purtroppo', 'propio': 'proprio',
            "dell'universita": "dell'università",
            "dell'universita'": "dell'università",
            "un'opportunita": "un'opportunità",
            "l'attivita": "l'attività", 'alreadu': 'already',
        }.items():
            with self.subTest(typo=typo):
                self.assertEqual(words.suggest(typo)[0], expected)
        for valid in ("po'", "va'", "fa'", "sta'", "c'era", "l'altro",
                      "un'altra", "d'accordo", "anch'io", "dell'anno", "l'ho"):
            with self.subTest(valid=valid):
                self.assertTrue(words.is_known_word(valid))
                self.assertEqual(words.suggest(valid)[0], '')


if __name__ == '__main__':
    unittest.main()
