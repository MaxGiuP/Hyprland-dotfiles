"""Speaker continuity and Whisper timing tests without audio services or model downloads."""
from types import SimpleNamespace
import unittest
from unittest.mock import Mock

import numpy as np

from live_captions import SAMPLE_RATE, StreamingTranscriber, paired_translations
from speaker_diarization import SpeakerLabels, SpeakerTurn, TimedWord, group_words
from translation_segments import SegmentTracker


class SpeakerDiarizationTests(unittest.TestCase):
    def test_cluster_ids_can_swap_and_a_voice_can_return_after_a_gap(self):
        labels = SpeakerLabels()

        def embedding(turn):
            return np.array([1.0, 0.0]) if turn.speaker == 4 else np.array([0.0, 1.0])

        first = labels.update([SpeakerTurn(0, 2, 4), SpeakerTurn(2, 4, 5)], embedding)
        self.assertEqual([turn.speaker for turn in first], [1, 2])
        shifted = labels.update([SpeakerTurn(1, 2, 0), SpeakerTurn(2, 5, 1)])
        self.assertEqual([turn.speaker for turn in shifted], [1, 2])
        labels.update([])
        returned = labels.update([SpeakerTurn(20, 22, 4)], embedding)
        self.assertEqual(returned[0].speaker, 1)

    def test_turn_embeddings_correct_a_cluster_that_merges_two_voices(self):
        labels = SpeakerLabels()
        first = SpeakerTurn(0, 2, 0)
        second = SpeakerTurn(5, 6.4, 0)

        def embedding(turn):
            return np.array([1.0, 0.0]) if turn.start < 3 else np.array([0.0, 1.0])

        labels.update([first], embedding)
        grouped = labels.update([first, second], embedding)
        self.assertEqual([turn.speaker for turn in grouped], [1, 2])
        continued = labels.update([first, SpeakerTurn(5.13, 6.8, 0)], embedding)
        self.assertEqual([turn.speaker for turn in continued], [1, 2])

    def test_overlapping_voices_remain_unlabelled_without_clear_ownership(self):
        word = TimedWord(1, 1.2, "unclear")
        turns = (SpeakerTurn(0, 2, 1), SpeakerTurn(0.8, 2, 2))
        self.assertEqual(group_words([word], [], (turns, 3), str.strip), [(None, "unclear")])

    def test_whisper_words_split_at_voice_change_and_translate_separately(self):
        model = Mock()
        result = [SimpleNamespace(start=0.3, end=0.7, word="Guten"),
                  SimpleNamespace(start=0.8, end=1.1, word="Morgen"),
                  SimpleNamespace(start=1.3, end=1.6, word="Hallo"),
                  SimpleNamespace(start=1.65, end=1.9, word="zurück")]
        model.transcribe.return_value = ([SimpleNamespace(words=result)], SimpleNamespace(language="de"))
        transcriber = StreamingTranscriber(model, "de", commit_ratio=0.4, min_buffer_seconds=0.09)
        timeline = ((SpeakerTurn(0.2, 1.2, 1), SpeakerTurn(1.21, 2.1, 2)), 2.5)
        transcriber.diarizer = Mock(stopping=False)
        transcriber.diarizer.snapshot.return_value = timeline
        transcriber.feed(np.full(round(2.5 * SAMPLE_RATE), 0.2, dtype=np.float32))
        transcriber.stabilize()
        turns = transcriber.speaker_turns()
        self.assertEqual(turns, [(1, "Guten Morgen"), (2, "Hallo zurück")])

        translator = Mock()
        translations = {"Guten Morgen": "Good morning", "Hallo zurück": "Hello back"}
        translator.request_caption_snapshot.side_effect = (
            lambda source, *args, **kwargs: {"source": source, "translated": translations[source], "complete": True}
        )
        _, _, _, rows = paired_translations(translator, SegmentTracker(), "", "", "en", "de", speaker_turns=turns)
        self.assertEqual([(row["speaker"], row["translated"]) for row in rows],
                         [(1, "Good morning"), (2, "Hello back")])
        self.assertEqual(rows[1]["separator"], "\n")

    def test_repeated_words_from_different_speakers_keep_distinct_row_ids(self):
        tracker = SegmentTracker()
        first, second = tracker.update_turns([(1, "Ja"), (2, "Ja")])
        self.assertNotEqual(first["id"], second["id"])
        self.assertEqual(tracker.update_turns([(2, "Ja")])[0]["id"], second["id"])
