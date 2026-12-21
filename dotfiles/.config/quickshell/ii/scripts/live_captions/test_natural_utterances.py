"""Whole-utterance translation checks using synthetic ASR and offline providers."""

from collections import Counter
import threading
import time
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import numpy as np

import live_captions as captions


def wait_for(predicate, timeout=2):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.003)
    raise AssertionError("Timed out waiting for synthetic translation")


class UtteranceBoundaryTests(unittest.TestCase):
    def test_punctuation_keeps_full_context_until_an_actual_final_boundary(self):
        buffer = captions.UtteranceBuffer()
        source = "Er hat das Buch gelesen, weil er es mag. Und das ist gut!"
        active = buffer.snapshot(source)
        self.assertEqual(len(active), 1)
        self.assertEqual(active[0]["source"], source)
        self.assertFalse(active[0]["final"])
        buffer.finalize(source)
        closed = buffer.snapshot()
        self.assertEqual(closed[0]["id"], active[0]["id"])
        self.assertTrue(closed[0]["final"])
        next_line = buffer.snapshot("Eine neue Zeile")
        self.assertNotEqual(next_line[-1]["id"], closed[0]["id"])
        self.assertEqual(next_line[0], closed[0])

    def test_temporary_empty_partial_does_not_remove_active_utterance(self):
        buffer = captions.UtteranceBuffer()
        first = buffer.snapshot("A still active utterance")
        self.assertEqual(buffer.snapshot(""), first)
        buffer.finalize("A still active utterance")
        self.assertEqual(len(buffer.snapshot("")), 1)
        self.assertTrue(buffer.snapshot()[0]["final"])

    def test_history_is_bounded_and_repeated_utterances_remain_distinct(self):
        buffer = captions.UtteranceBuffer(limit=3)
        for _ in range(5):
            buffer.finalize("yes")
        lines = buffer.snapshot("yes")
        self.assertEqual(len(lines), 4)
        self.assertEqual(len({line["id"] for line in lines}), 4)
        self.assertEqual([line["source"] for line in lines], ["yes"] * 4)

    def test_vosk_final_results_create_real_boundaries_even_without_punctuation(self):
        transcriber = object.__new__(captions.VoskStreamingTranscriber)
        transcriber.committed_segments = []
        transcriber.partial_text = ""
        transcriber.recent_audio = np.zeros(0, dtype=np.float32)
        transcriber.utterances = captions.UtteranceBuffer()
        transcriber.recognizer = Mock()
        transcriber.recognizer.AcceptWaveform.side_effect = [False, True, False, True]
        transcriber.recognizer.PartialResult.return_value = '{"partial": "yes"}'
        transcriber.recognizer.Result.return_value = '{"text": "yes"}'
        transcriber.feed(b"\0\0")
        first_id = transcriber.translation_units()[0]["id"]
        self.assertFalse(transcriber.translation_units()[0]["final"])
        transcriber.feed(b"\0\0")
        self.assertTrue(transcriber.translation_units()[0]["final"])
        self.assertEqual(transcriber.translation_units()[0]["id"], first_id)
        transcriber.feed(b"\0\0")
        self.assertEqual(len(transcriber.translation_units()), 2)
        transcriber.feed(b"\0\0")
        lines = transcriber.translation_units()
        self.assertEqual([line["source"] for line in lines], ["yes", "yes"])
        self.assertTrue(all(line["final"] for line in lines))
        self.assertNotEqual(lines[0]["id"], lines[1]["id"])

    def test_whisper_final_audio_flush_closes_full_utterance_once(self):
        words = ["Er", "hat", "gestern", "das", "Buch", "gelesen."]
        model = Mock()

        def decode(audio, **kwargs):
            timestamps = [SimpleNamespace(start=index * .2, end=(index + 1) * .2, word=word)
                          for index, word in enumerate(words)]
            return iter([SimpleNamespace(words=timestamps)]), SimpleNamespace(language="de")

        model.transcribe.side_effect = decode
        transcriber = captions.StreamingTranscriber(model, "de", commit_ratio=.24, min_buffer_seconds=.09)
        transcriber.feed(np.concatenate([np.full(round(1.2 * captions.SAMPLE_RATE), .5, dtype=np.float32),
                                        np.zeros(round(.8 * captions.SAMPLE_RATE), dtype=np.float32)]))
        transcriber.stabilize()
        active = transcriber.translation_units("das Buch gelesen.")
        self.assertEqual(len(active), 1)
        self.assertFalse(active[0]["final"])
        transcriber.finalize_phrase("das Buch gelesen.")
        closed = transcriber.translation_units()
        self.assertEqual(closed, [{"id": active[0]["id"], "source": " ".join(words), "final": True}])
        transcriber.finalize_phrase("stale partial")
        self.assertEqual(transcriber.translation_units(), closed)
        next_line = transcriber.translation_units("Neue Worte")
        self.assertEqual(next_line[0], closed[0])
        self.assertNotEqual(next_line[1]["id"], closed[0]["id"])
        transcriber.reset()
        self.assertEqual(transcriber.translation_units(), [])

    def test_german_pause_before_final_verb_keeps_sentence_open_for_correction(self):
        model = Mock()
        decoded_words = [["Er", "hat", "das", "Buch"], ["gelesen."]]

        def decode(audio, **kwargs):
            words = decoded_words.pop(0)
            timestamps = [SimpleNamespace(start=index * .2, end=(index + 1) * .2, word=word)
                          for index, word in enumerate(words)]
            return iter([SimpleNamespace(words=timestamps)]), SimpleNamespace(language="de")

        model.transcribe.side_effect = decode
        transcriber = captions.StreamingTranscriber(model, "de", min_buffer_seconds=.09)
        for speech_seconds in (.8, .2):
            transcriber.feed(np.concatenate([
                np.full(round(speech_seconds * captions.SAMPLE_RATE), .5, dtype=np.float32),
                np.zeros(round(.8 * captions.SAMPLE_RATE), dtype=np.float32)]))
            transcriber.finalize_phrase()
            if speech_seconds == .8:
                unfinished = transcriber.translation_units()
                self.assertEqual(unfinished, [{"id": "utterance-1", "source": "Er hat das Buch", "final": False}])
                self.assertEqual(len(transcriber.audio_buffer), 0)
        self.assertEqual(transcriber.translation_units(), [
            {"id": "utterance-1", "source": "Er hat das Buch gelesen.", "final": True}])

    def test_whisper_sentence_end_with_closing_quote_can_freeze(self):
        buffer = captions.UtteranceBuffer()
        buffer.append(["Er", "sagte:", "„Guten", "Tag!“"])
        buffer.finalize(require_sentence_end=True)
        self.assertTrue(buffer.snapshot()[0]["final"])


class NaturalTranslationTests(unittest.TestCase):
    def test_completed_line_freezes_even_after_worker_cache_eviction(self):
        calls = Counter()

        def translate(text, *_):
            calls[text] += 1
            return f"translated {text}"

        with patch.object(captions, "translate_text", side_effect=translate), \
             patch.object(captions, "translate_literal", side_effect=AssertionError("Unexpected literal request")):
            worker = captions.AsyncTranslator()
            buffer = captions.UtteranceBuffer()
            view = captions.NaturalUtteranceTranslations(worker)
            try:
                source = "Full context, with clauses. One whole utterance."
                buffer.finalize(source)

                def update(partial=""):
                    return view.update(buffer.snapshot(partial), "de", "en")

                wait_for(lambda: update()[3][0]["translated"])
                completed = update()[3][0]
                with worker._lock:
                    worker._cache.clear()
                for index in range(12):
                    self.assertEqual(update(f"New speech {index}")[3][0], completed)
                self.assertEqual(calls[source], 1)
                self.assertEqual(completed["source"], source)
                self.assertFalse(completed["pending"])
            finally:
                worker.stop()

    def test_active_translation_keeps_whole_result_and_honest_source_pair_until_success(self):
        revised_started, release = threading.Event(), threading.Event()

        def translate(text, *args):
            if text != "I read":
                revised_started.set()
                release.wait(1)
            return {"I read": "Ich lese", "I read the book": "Ich lese das Buch",
                    "You read the book": "Du liest das Buch"}[text]

        with patch.object(captions, "translate_text", side_effect=translate):
            worker = captions.AsyncTranslator()
            buffer = captions.UtteranceBuffer()
            view = captions.NaturalUtteranceTranslations(worker)
            try:
                def update(text):
                    return view.update(buffer.snapshot(text), "de", "en")[3][0]

                wait_for(lambda: update("I read")["translated"])
                growing = update("I read the book")
                self.assertTrue(revised_started.wait(1))
                self.assertEqual(growing["source"], "I read the book")
                self.assertEqual(growing["translated_source"], "I read")
                self.assertEqual(growing["translated"], "Ich lese")
                self.assertTrue(growing["pending"])
                revised = update("You read the book")
                self.assertEqual(revised["source"], "I read")
                self.assertEqual(revised["translated_source"], "I read")
                self.assertEqual(revised["translated"], "Ich lese")
                self.assertEqual(buffer.snapshot()[-1]["source"], "You read the book")
                release.set()
                wait_for(lambda: update("You read the book")["translated"] == "Du liest das Buch")
            finally:
                release.set()
                worker.stop()

    def test_continuous_revisions_publish_completed_whole_results_without_starvation(self):
        completed, visible = [], []

        def translate(text, *_):
            time.sleep(.035)
            completed.append(text)
            return f"whole translation of [{text}]"

        with patch.object(captions, "translate_text", side_effect=translate):
            worker = captions.AsyncTranslator()
            view = captions.NaturalUtteranceTranslations(worker)
            buffer = captions.UtteranceBuffer()
            try:
                for index in range(35):
                    text = f"Continually revised whole utterance number {index}"
                    segment = view.update(buffer.snapshot(text), "de", "en")[3][0]
                    if segment["translated"]:
                        visible.append(segment)
                        self.assertEqual(segment["translated"], f"whole translation of [{segment['translated_source']}]")
                    time.sleep(.008)
                self.assertGreater(len(visible), 15)
                self.assertGreater(len(completed), 3)
                self.assertLess(len(completed), 25)
            finally:
                worker.stop()

    def test_older_inflight_revision_cannot_replace_newer_whole_snapshot(self):
        starts = {text: threading.Event() for text in ("old", "new", "current")}
        releases = {text: threading.Event() for text in starts}

        def translate(text, *_):
            starts[text].set()
            releases[text].wait(1)
            return f"translated {text}"

        with patch.object(captions, "translate_text", side_effect=translate):
            worker = captions.AsyncTranslator()
            try:
                worker.request_utterance("old", "de", "en", stream="one")
                self.assertTrue(starts["old"].wait(1))
                worker.request_utterance("new", "de", "en", stream="one")
                self.assertTrue(starts["new"].wait(1))
                releases["new"].set()
                wait_for(lambda: worker.request_utterance("new", "de", "en", stream="one")["complete"])
                worker.request_utterance("current", "de", "en", stream="one")
                self.assertTrue(starts["current"].wait(1))
                releases["old"].set()
                wait_for(lambda: ("old", "de", "en") in worker._cache)
                snapshot = worker.request_utterance("current", "de", "en", stream="one")
                self.assertEqual(snapshot, {"source": "new", "translated": "translated new", "complete": False})
            finally:
                for release in releases.values():
                    release.set()
                worker.stop()

    def test_final_boundary_requests_final_source_once_then_leaves_it_fixed(self):
        calls = Counter()
        final_started, release = threading.Event(), threading.Event()

        def translate(text, *_):
            calls[text] += 1
            if text == "He read the whole book.":
                final_started.set()
                release.wait(1)
            return f"translated {text}"

        with patch.object(captions, "translate_text", side_effect=translate):
            worker = captions.AsyncTranslator()
            view = captions.NaturalUtteranceTranslations(worker)
            buffer = captions.UtteranceBuffer()
            try:
                def update(partial=""):
                    return view.update(buffer.snapshot(partial), "de", "en")[3]

                wait_for(lambda: update("He read")[0]["translated"])
                buffer.finalize("He read the whole book.")
                pending = update()[0]
                self.assertTrue(final_started.wait(1))
                self.assertEqual(pending["translated"], "translated He read")
                self.assertTrue(pending["pending"])
                release.set()
                wait_for(lambda: not update()[0]["pending"])
                fixed = update()[0]
                for text in ("Next", "Next utterance", "Corrected next utterance"):
                    self.assertEqual(update(text)[0], fixed)
                self.assertEqual(calls["He read the whole book."], 1)
            finally:
                release.set()
                worker.stop()

    def test_failed_live_result_retains_previous_complete_translation(self):
        with patch.object(captions, "translate_text", side_effect=lambda text, *_: "Bonjour" if text == "Hello" else ""):
            worker = captions.AsyncTranslator()
            view = captions.NaturalUtteranceTranslations(worker)
            buffer = captions.UtteranceBuffer()
            try:
                def update(text):
                    return view.update(buffer.snapshot(text), "fr", "en")[3][0]

                wait_for(lambda: update("Hello")["translated"])
                update("Hello everyone")
                wait_for(lambda: ("Hello everyone", "fr", "en") in worker._retry_after)
                self.assertEqual(update("Hello everyone")["translated"], "Bonjour")
                self.assertEqual(update("Hello everyone")["translated_source"], "Hello")
            finally:
                worker.stop()

    def test_repeated_finished_lines_keep_distinct_ids_and_both_translations(self):
        with patch.object(captions, "translate_text", return_value="ja"):
            worker = captions.AsyncTranslator()
            view = captions.NaturalUtteranceTranslations(worker)
            buffer = captions.UtteranceBuffer()
            try:
                buffer.finalize("yes")
                buffer.finalize("yes")
                wait_for(lambda: view.update(buffer.snapshot(), "de", "en")[0] == "ja\nja")
                full, stable, live, segments = view.update(buffer.snapshot(), "de", "en")
                self.assertEqual((full, stable, live), ("ja\nja", "ja\nja", ""))
                self.assertNotEqual(segments[0]["id"], segments[1]["id"])
            finally:
                worker.stop()

    def test_stopped_worker_does_not_publish_cached_whole_result(self):
        with patch.object(captions, "translate_text", return_value="Bonjour"):
            worker = captions.AsyncTranslator()
            try:
                wait_for(lambda: worker.request_utterance("Hello", "fr", "en")["complete"])
            finally:
                worker.stop()
            self.assertEqual(worker.request_utterance("Hello", "fr", "en"),
                             {"source": "", "translated": "", "complete": False})


if __name__ == "__main__":
    unittest.main()
