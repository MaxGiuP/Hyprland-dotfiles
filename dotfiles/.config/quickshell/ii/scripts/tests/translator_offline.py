"""Verify local model selection and bounded chunks without a network or installed model."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'live_captions'))
import translate_phrase


class OfflineTranslator(unittest.TestCase):
    def test_missing_cache_is_never_installed(self):
        with tempfile.TemporaryDirectory() as tmp, patch('local_translation.urlopen') as network:
            self.assertEqual(translate_phrase.translate('Hallo!', tmp), '')
            self.assertEqual(list(Path(tmp).iterdir()), [])
            network.assert_not_called()

    def test_long_input_preserves_all_sentences(self):
        with patch('translate_phrase.LocalSentenceTranslator') as translator:
            model = translator.return_value
            model.translate.side_effect = lambda text: text
            phrase = 'Guten Morgen! ' + 'ein Wort ' * 90 + 'und noch ein Wort.'
            self.assertEqual(translate_phrase.translate(phrase, 'cache'), phrase)
            model.supports.assert_called_once_with('de', 'en')
            self.assertTrue(all(len(call.args[0]) <= 350 for call in model.translate.call_args_list))

    def test_failed_sentence_never_returns_partial_translation(self):
        with patch('translate_phrase.LocalSentenceTranslator') as translator:
            translator.return_value.translate.side_effect = ['Hello!', '']
            self.assertEqual(translate_phrase.translate('Hallo! Wie geht es dir?', 'cache'), '')


if __name__ == '__main__':
    unittest.main()
