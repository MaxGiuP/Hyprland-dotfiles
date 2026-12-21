"""Offline regressions: synthetic OCR/processes only, with no screen capture or network."""
from __future__ import annotations

import argparse
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import Mock, patch


SCRIPT = Path(__file__).resolve().parents[1] / "live_screen_translation.py"
SPEC = importlib.util.spec_from_file_location("live_screen_translation", SCRIPT)
backend = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(backend)


def wait_for(predicate, timeout=2):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.005)
    raise AssertionError("Background worker did not finish")


class GeometryTests(unittest.TestCase):
    def test_regions_on_monitors_left_of_and_above_primary(self):
        self.assertEqual(backend.normalize_geometry(" -1920,-1080  640x240 "), "-1920,-1080 640x240")
        self.assertEqual(backend.normalize_geometry("-10.4,20.7 640.2x240.8"), "-10,21 640x241")
        self.assertEqual(backend.normalize_geometry("+10,+20 640x240"), "10,20 640x240")

    def test_invalid_regions_are_rejected(self):
        for region in ("0,0 0x20", "0,0 20x0", "0,0 -20x10", "0,0 2..0x10", "nan,0 20x10"):
            with self.subTest(region=region), self.assertRaises(ValueError):
                backend.normalize_geometry(region)


class TranslationStyleCliTests(unittest.TestCase):
    def test_default_style_is_natural_and_literal_is_explicit(self):
        arguments = [str(SCRIPT), "--state-file", "synthetic.json", "--region=0,0 100x40"]
        with patch.object(sys, "argv", arguments):
            self.assertEqual(backend.parse_args().translation_style, "natural")
            self.assertEqual(backend.parse_args().translation_granularity, "sentence")
        with patch.object(sys, "argv", arguments + ["--translation-style", "literal"]):
            self.assertEqual(backend.parse_args().translation_style, "literal")
        with patch.object(sys, "argv", arguments + ["--translation-style", "unknown"]), \
             patch.object(sys, "stderr", io.StringIO()), self.assertRaises(SystemExit):
            backend.parse_args()


class LiteralTranslatorTests(unittest.TestCase):
    def setUp(self):
        backend.STOP_REQUESTED.clear()
        self.cache = Mock()
        self.cache.snapshot.return_value = None
        cache_factory = patch.object(backend, "create_literal_cache", return_value=self.cache)
        cache_factory.start()
        self.addCleanup(cache_factory.stop)

    def test_literal_word_order_is_preserved_without_assuming_english_ocr_source(self):
        with patch.object(backend, "translate_literal", return_value="I have twenty years.") as literal, \
             patch.object(backend, "translate_text") as natural:
            worker = backend.AsyncTranslator("en", translation_style="literal")
            try:
                worker.submit("Ho venti anni.")
                wait_for(lambda: worker._thread is None)
                translated, error, segments = worker.snapshot_segments()
                self.assertEqual(translated, "I have twenty years.")
                self.assertEqual(error, "")
                self.assertEqual(segments[0]["source"], "Ho venti anni.")
                self.assertEqual(segments[0]["translated_source"], "Ho venti anni.")
                self.assertEqual(segments[0]["translated"], "I have twenty years.")
                self.assertFalse(segments[0]["pending"])
                self.assertEqual(literal.call_count, 1)
                self.assertEqual(literal.call_args.args, ("Ho venti anni.", "en"))
                self.assertEqual(literal.call_args.kwargs["source_language"], "")
                self.assertIsInstance(literal.call_args.kwargs["stop_event"], threading.Event)
                self.assertIs(literal.call_args.kwargs["cache"], self.cache)
                self.assertTrue(callable(literal.call_args.kwargs["on_progress"]))
                self.cache.snapshot.assert_called_with("Ho venti anni.", "en", "")
                natural.assert_not_called()
            finally:
                worker.close()

    def test_literal_pending_and_errors_never_fall_back_to_natural_text(self):
        started, release = threading.Event(), threading.Event()

        def translate(*_, **__):
            started.set()
            release.wait(2)
            raise RuntimeError("The local model is unavailable.")

        with patch.object(backend, "translate_literal", side_effect=translate) as literal, \
             patch.object(backend, "translate_text", return_value="A fluent fallback") as natural:
            worker = backend.AsyncTranslator("en", translation_style="literal")
            try:
                worker.submit("Ho venti anni.")
                self.assertTrue(started.wait(1))
                pending = worker.snapshot_segments()[2][0]
                self.assertEqual(pending["translated"], "")
                self.assertTrue(pending["pending"])
                release.set()
                wait_for(lambda: worker._thread is None)
                translated, error, failed = worker.snapshot_segments()
                self.assertEqual(translated, "")
                self.assertIn("Literal translation unavailable", error)
                self.assertEqual(failed[0]["id"], pending["id"])
                self.assertTrue(failed[0]["pending"])
                worker.submit("Ho venti anni.")
                self.assertEqual(literal.call_count, 1, "failed literal requests keep retry backoff")
                natural.assert_not_called()
            finally:
                release.set()
                worker.close()

    def test_style_caches_are_isolated_and_natural_mode_keeps_existing_call(self):
        with patch.object(backend, "translate_literal", return_value="I have twenty years.") as literal, \
             patch.object(backend, "translate_text", return_value="I am twenty years old.") as natural:
            normal_worker = backend.AsyncTranslator("en")
            literal_worker = backend.AsyncTranslator("en", translation_style="literal")
            try:
                for worker in (normal_worker, literal_worker):
                    worker.submit("Ho venti anni.")
                    wait_for(lambda: worker._thread is None)
                    worker.submit("Ho venti anni.")
                self.assertEqual(normal_worker.result(), "I am twenty years old.")
                self.assertEqual(literal_worker.result(), "I have twenty years.")
                natural.assert_called_once_with("Ho venti anni.", "en", normal_worker._closed)
                self.assertEqual(literal.call_count, 1)
            finally:
                normal_worker.close()
                literal_worker.close()

    def test_literal_model_requests_are_serial_even_with_multiple_pending_groups(self):
        started, second_started, release = threading.Event(), threading.Event(), threading.Event()
        calls = []

        def translate(text, *_, **__):
            calls.append(text)
            if len(calls) == 1:
                started.set()
                release.wait(2)
            else:
                second_started.set()
            return text.upper()

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("en", translation_style="literal")
            try:
                worker.submit("First sentence. Second sentence. Third sentence.")
                self.assertTrue(started.wait(1))
                self.assertFalse(second_started.wait(0.05), "only one local inference runs at a time")
                release.set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(len(calls), 3)
                self.assertEqual(worker.result(), "FIRST SENTENCE.\nSECOND SENTENCE.\nTHIRD SENTENCE.")
            finally:
                release.set()
                worker.close()

    def test_literal_close_signals_active_request_and_empty_results_are_errors(self):
        started = threading.Event()

        def translate(text, target_language, source_language, stop_event, **kwargs):
            started.set()
            stop_event.wait(2)
            raise RuntimeError("Literal translation cancelled.")

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("en", translation_style="literal")
            worker.submit("Synthetic source.")
            self.assertTrue(started.wait(1))
            worker.close()
            self.assertIsNone(worker._thread)
            self.assertEqual(worker.snapshot_segments(), ("", "", []))
        with patch.object(backend, "translate_literal", return_value=""), \
             patch.object(backend, "translate_text") as natural:
            worker = backend.AsyncTranslator("en", translation_style="literal")
            try:
                worker.submit("Synthetic source.")
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), "")
                self.assertIn("Literal translation", worker.snapshot()[1])
                natural.assert_not_called()
            finally:
                worker.close()
        with self.assertRaises(ValueError):
            backend.AsyncTranslator("en", translation_style="unknown")

    def test_streamed_prefix_stays_visible_across_successive_source_growth(self):
        first, latest = "I have read the book", "I have read the book today with you"
        callbacks, calls = {}, []
        release_first, release_latest = threading.Event(), threading.Event()
        self.cache.snapshot.side_effect = lambda source, *_: (
            {"source": "I have", "translated": "Ich habe", "complete": False}
            if source != first else None)

        def translate(text, *_, on_progress, **kwargs):
            calls.append(text)
            callbacks[text] = on_progress
            (release_first if text == first else release_latest).wait(2)
            return "Ich habe gelesen das Buch" if text == first else "Ich habe gelesen das Buch heute mit dir"

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                worker.submit(first)
                wait_for(lambda: first in callbacks)
                callbacks[first]({"source": "I", "translated": "Ich", "complete": False})
                original = worker.snapshot_segments()[2][0]
                self.assertEqual(original["translated_source"], "I")
                self.assertEqual(worker.result(), "Ich")
                for source in (first + " today", first + " today with", latest):
                    worker.submit(source)
                    callbacks[first]({"source": first, "translated": "Ich habe gelesen das Buch", "complete": True})
                    translated, error, segments = worker.snapshot_segments()
                    self.assertEqual(translated, "Ich habe")
                    self.assertEqual(error, "")
                    self.assertEqual(len(segments), 1, "progress keeps one logical color identity")
                    self.assertEqual(segments[0]["id"], original["id"])
                    self.assertEqual(segments[0]["source"], source)
                    self.assertEqual(segments[0]["translated_source"], "I have",
                                     "append growth honors the cache's revisable three-word buffer")
                    self.assertTrue(segments[0]["pending"])
                release_first.set()
                wait_for(lambda: latest in callbacks)
                self.assertEqual(calls, [first, latest], "obsolete intermediate requests are dropped")
                callbacks[latest]({"source": "I have read", "translated": "Ich habe gelesen", "complete": False})
                self.assertEqual(worker.result(), "Ich habe gelesen")
                current = worker.snapshot_segments()[2][0]
                self.assertEqual(current["translated_source"], "I have read")
                self.assertEqual(current["source"], latest)
                self.assertEqual(current["id"], original["id"])
                callbacks[latest]({"source": "I", "translated": "Ich", "complete": False})
                self.assertEqual(worker.result(), "Ich habe gelesen", "late shorter updates cannot rewind progress")
                release_latest.set()
                wait_for(lambda: worker._thread is None)
                final = worker.snapshot_segments()[2][0]
                self.assertFalse(final["pending"])
                self.assertEqual(final["translated_source"], latest)
            finally:
                release_first.set()
                release_latest.set()
                worker.close()

    def test_late_progress_cannot_survive_source_correction_reset_or_stop(self):
        callbacks = []

        def translate(text, *_, on_progress, stop_event, **kwargs):
            callbacks.append(on_progress)
            stop_event.wait(2)
            on_progress({"source": text, "translated": "Late translation", "complete": True})
            return "Late translation"

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                worker.submit("Old source words")
                wait_for(lambda: callbacks)
                progress = {"source": "Old", "translated": "Alt", "complete": False}
                callbacks[0](progress)
                self.assertEqual(worker.result(), "Alt")
                worker.submit("Old corrected words")
                self.assertEqual(worker.result(), "", "progress from corrected source is removed immediately")
                callbacks[0](progress)
                self.assertEqual(worker.result(), "")
                worker.reset()
                worker.submit("Old source words")
                callbacks[0](progress)
                self.assertEqual(worker.result(), "", "the previous reset epoch cannot publish again")
                worker.close()
                callbacks[0](progress)
                self.assertEqual(worker.snapshot_segments(), ("", "", []))
                self.assertEqual(worker._progress, {})
            finally:
                worker.close()

    def test_cached_literal_progress_is_visible_before_next_request_returns(self):
        started, release = threading.Event(), threading.Event()
        self.cache.snapshot.return_value = {"source": "I have", "translated": "Ich habe", "complete": False}

        def translate(*_, **kwargs):
            started.set()
            release.wait(2)
            return "Ich habe gelesen"

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                worker.submit("I have read")
                self.assertTrue(started.wait(1))
                translated, error, segments = worker.snapshot_segments()
                self.assertEqual(translated, "Ich habe")
                self.assertEqual(error, "")
                self.assertEqual(segments[0]["translated_source"], "I have")
                self.assertTrue(segments[0]["pending"])
            finally:
                release.set()
                worker.close()

    def test_obsolete_error_keeps_valid_progress_and_does_not_mark_current_source_failed(self):
        callbacks = {}
        release_old, release_current = threading.Event(), threading.Event()
        self.cache.snapshot.side_effect = lambda source, *_: (
            {"source": "I have", "translated": "Ich habe", "complete": False}
            if source == "I have read" else None)

        def translate(text, *_, on_progress, **kwargs):
            callbacks[text] = on_progress
            if text == "I have":
                release_old.wait(2)
                raise RuntimeError("Obsolete inference failed")
            release_current.wait(2)
            return "Ich habe gelesen"

        with patch.object(backend, "translate_literal", side_effect=translate):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                worker.submit("I have")
                wait_for(lambda: "I have" in callbacks)
                worker.submit("I have read")
                callbacks["I have"]({"source": "I have", "translated": "Ich habe", "complete": False})
                release_old.set()
                wait_for(lambda: "I have read" in callbacks)
                self.assertEqual(worker.snapshot(), ("Ich habe", ""))
                self.assertTrue(worker.snapshot_segments()[2][0]["pending"])
            finally:
                release_old.set()
                release_current.set()
                worker.close()

    def test_unrelated_edit_reset_and_scroll_out_cancel_literal_work_before_next_request(self):
        for change in ("edit", "reset", "scroll"):
            with self.subTest(change=change):
                old_started, old_cancelled, new_started = (threading.Event() for _ in range(3))

                def translate(text, *_, stop_event, **kwargs):
                    if text == "Old sentence.":
                        old_started.set()
                        if stop_event.wait(1):
                            old_cancelled.set()
                        return "Stale result from cancelled request"
                    new_started.set()
                    return text.upper()

                with patch.object(backend, "translate_literal", side_effect=translate):
                    worker = backend.AsyncTranslator("de", translation_style="literal")
                    try:
                        worker.submit("Old sentence.")
                        self.assertTrue(old_started.wait(1))
                        if change == "reset":
                            worker.reset()
                        source = ("Old sentence. " + " ".join(f"Sentence {index}." for index in range(12))
                                  if change == "scroll" else "New sentence.")
                        worker.submit(source)
                        self.assertTrue(old_cancelled.wait(0.5), "obsolete model work must release capacity promptly")
                        self.assertTrue(new_started.wait(0.5))
                        wait_for(lambda: worker._thread is None)
                        self.assertNotIn("Old sentence.", worker._cache)
                        self.assertNotIn("Stale result", worker.result())
                        self.assertEqual(worker.snapshot()[1], "")
                    finally:
                        worker.close()

    def test_shared_streaming_cache_revises_tail_and_requests_only_missing_words(self):
        import literal_translation as literal

        first, latest = "I have read the book", "I have read the book today"
        first_started, latest_started = threading.Event(), threading.Event()
        release_first, release_latest = threading.Event(), threading.Event()
        requests = []
        glosses = {"0": "Ich", "1": "habe", "2": "gelesen", "3": "das", "4": "Buch", "5": "heute"}

        def request(path, payload, *, on_content, **kwargs):
            data = json.loads(payload["messages"][-1]["content"])
            requests.append(data)
            content = json.dumps({key: glosses[key] for key in data["words"]})
            if data["context"] == first:
                on_content(content)
                first_started.set()
                release_first.wait(2)
            else:
                latest_started.set()
                release_latest.wait(2)
                on_content(content)
            return {"done": True, "message": {"content": content}}

        with patch.object(backend, "create_literal_cache", return_value=literal.LiteralCache()), \
             patch.object(literal, "_installed_model", return_value="synthetic-model"), \
             patch.object(literal, "_request_json", side_effect=request):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                worker.submit(first)
                self.assertTrue(first_started.wait(1))
                self.assertEqual(worker.result(), "Ich habe gelesen das Buch")
                worker.submit(latest)
                self.assertEqual(worker.result(), "Ich habe", "three context-sensitive words must be revised")
                self.assertEqual(worker.snapshot_segments()[2][0]["translated_source"], "I have")
                release_first.set()
                self.assertTrue(latest_started.wait(1))
                self.assertEqual(worker.result(), "Ich habe")
                self.assertEqual(requests[-1]["context"], latest, "missing words retain complete sentence context")
                self.assertEqual(set(requests[-1]["words"]), {"2", "3", "4", "5"})
                release_latest.set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), "Ich habe gelesen das Buch heute")
                self.assertFalse(worker.snapshot_segments()[2][0]["pending"])
            finally:
                release_first.set()
                release_latest.set()
                worker.close()

    def test_rapid_tail_revisions_retain_useful_literal_work_and_show_progress(self):
        import literal_translation as literal

        stable = "I have already discussed the important details of this project"
        cancelled, requests = [], []

        def request(path, payload, *, on_content, stop_event, **kwargs):
            data = json.loads(payload["messages"][-1]["content"])
            requests.append(data["context"])
            if stop_event.wait(0.08):
                cancelled.append(data["context"])
                raise RuntimeError("Literal translation cancelled.")
            content = json.dumps({key: "wort" for key in data["words"]})
            on_content(content)
            return {"done": True, "message": {"content": content}}

        with patch.object(backend, "create_literal_cache", return_value=literal.LiteralCache()), \
             patch.object(literal, "_installed_model", return_value="synthetic-model"), \
             patch.object(literal, "_request_json", side_effect=request):
            worker = backend.AsyncTranslator("de", translation_style="literal")
            try:
                visible = []
                for revision in range(30):
                    source = stable + (" tonight" if revision % 2 else " tomorrow")
                    worker.submit(source)
                    time.sleep(0.015)
                    translated, error, segments = worker.snapshot_segments()
                    self.assertEqual(error, "")
                    if translated:
                        visible.append(revision)
                        self.assertEqual(segments[0]["source"], source)
                        self.assertTrue(source.startswith(segments[0]["translated_source"]))
                        if segments[0]["translated_source"] != source:
                            self.assertLessEqual(len(segments[0]["translated_source"].split()),
                                                 len(stable.split()) - literal.LiteralCache.REVISABLE_WORDS)
                self.assertTrue(visible, "ongoing tail revisions must not keep the pane empty")
                self.assertLess(visible[0], 15, "useful first inference must survive rapid OCR revisions")
                self.assertEqual(cancelled, [], "unchanged source prefix keeps in-flight work useful")
                self.assertLessEqual(len(requests), 3, "cached alternating revisions avoid repeated inference")
            finally:
                worker.close()


class TranslatorTests(unittest.TestCase):
    def setUp(self):
        backend.STOP_REQUESTED.clear()

    def test_latest_queued_text_runs_without_another_submit(self):
        started, release = threading.Event(), threading.Event()
        calls = []

        def translate(text, language, stop_event):
            calls.append(text)
            if text == "first":
                started.set()
                release.wait(2)
            return text.upper()

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("en")
            try:
                worker.submit("first")
                self.assertTrue(started.wait(1))
                worker.submit("discarded intermediate")
                worker.submit("latest")
                release.set()
                wait_for(lambda: worker.result() == "LATEST")
                self.assertEqual(calls, ["first", "latest"])
            finally:
                release.set()
                worker.close()

    def test_previous_completed_source_and_translation_stay_paired_while_new_text_waits(self):
        started, release = threading.Event(), threading.Event()

        def translate(text, *_):
            if text == "new source":
                started.set()
                release.wait(2)
            return text.upper()

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("de")
            try:
                worker.submit("old source")
                wait_for(lambda: worker._thread is None)
                completed = worker.snapshot_segments()[2][0]
                worker.submit("new source")
                self.assertTrue(started.wait(1))
                result, error, segments = worker.snapshot_segments()
                self.assertEqual(result, "OLD SOURCE")
                self.assertEqual(error, "")
                self.assertEqual(segments, [completed])
                self.assertEqual(segments[0]["source"], "old source")
                self.assertEqual(segments[0]["translated_source"], "old source")
                self.assertFalse(segments[0]["pending"])
                release.set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.snapshot_segments()[2][0]["source"], "new source")
                self.assertEqual(worker.result(), "NEW SOURCE")
            finally:
                release.set()
                worker.close()

    def test_growing_blocks_retain_completed_output_and_publish_each_finished_request(self):
        first, latest = "I have read", "I have read the complete book"
        releases = {first: threading.Event(), latest: threading.Event()}
        calls = []

        def translate(text, *_):
            calls.append(text)
            if text in releases:
                releases[text].wait(2)
            return text.upper()

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("de")
            try:
                worker.submit("I have")
                wait_for(lambda: worker._thread is None)
                worker.submit(first)
                wait_for(lambda: first in calls)
                for source in ("I have read the", "I have read the complete", latest):
                    worker.submit(source)
                    self.assertEqual(worker.result(), "I HAVE")
                    self.assertEqual(worker.snapshot_segments()[2][0]["source"], "I have")
                self.assertNotIn(latest, calls, "natural requests are serial")
                releases[first].set()
                wait_for(lambda: latest in calls)
                self.assertEqual(worker.result(), "I HAVE READ")
                self.assertEqual(worker.snapshot_segments()[2][0]["source"], first)
                releases[latest].set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), latest.upper())
                self.assertEqual(calls, ["I have", first, latest])
            finally:
                for release in releases.values():
                    release.set()
                worker.close()

    def test_full_ocr_context_is_one_request_regardless_of_grouping_setting(self):
        text = "Alice met Bob. She gave him her notes.\nHe thanked her, and he read them."
        for grouping in ("sentence", "phrase"):
            with self.subTest(grouping=grouping), \
                 patch.object(backend, "translate_text", return_value="Complete contextual translation") as translate, \
                 patch.object(backend, "translate_literal") as literal, \
                 patch.object(backend, "create_literal_cache") as literal_cache:
                worker = backend.AsyncTranslator("de", granularity=grouping)
                try:
                    worker.submit(text)
                    wait_for(lambda: worker._thread is None)
                    translate.assert_called_once_with(text, "de", worker._closed)
                    literal.assert_not_called()
                    literal_cache.assert_not_called()
                    result, _, segments = worker.snapshot_segments()
                    self.assertEqual(result, "Complete contextual translation")
                    self.assertEqual(len(segments), 1)
                    self.assertEqual(segments[0]["source"], text)
                    self.assertEqual(segments[0]["translated_source"], text)
                    self.assertFalse(segments[0]["pending"])
                finally:
                    worker.close()

    def test_different_target_punctuation_does_not_invent_smaller_source_pairs(self):
        with patch.object(backend, "translate_text", return_value="Bonjour ! Salut ! Et maintenant"):
            worker = backend.AsyncTranslator("fr")
            try:
                worker.submit("Hello there. What now?")
                wait_for(lambda: worker._thread is None)
                _, _, segments = worker.snapshot_segments()
                self.assertEqual(len(segments), 1)
                self.assertEqual(segments[0]["source"], "Hello there. What now?")
                self.assertEqual(segments[0]["translated"], "Bonjour ! Salut ! Et maintenant")
            finally:
                worker.close()

    def test_long_ocr_block_is_not_truncated_to_twelve_sentences(self):
        text = " ".join(f"Sentence {index}." for index in range(20))
        with patch.object(backend, "translate_text", return_value="All twenty sentences") as translate:
            worker = backend.AsyncTranslator("fr")
            try:
                worker.submit(text)
                wait_for(lambda: worker._thread is None)
                translate.assert_called_once_with(text, "fr", worker._closed)
                self.assertEqual(worker.snapshot_segments()[2][0]["source"], text)
                self.assertEqual(worker.result(), "All twenty sentences")
            finally:
                worker.close()

    def test_failure_retains_completed_pair_and_same_text_retries_after_backoff(self):
        with patch.object(backend, "translate_text", side_effect=["Previous translation", RuntimeError("Offline"), "Recovered"]) as translate:
            worker = backend.AsyncTranslator("de")
            try:
                worker.submit("previous source")
                wait_for(lambda: worker._thread is None)
                previous = worker.snapshot_segments()[2][0]
                worker.submit("new source")
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.snapshot(), ("Previous translation", "Offline"))
                self.assertEqual(worker.snapshot_segments()[2], [previous])
                worker.submit("new source")
                self.assertEqual(translate.call_count, 2)
                with worker._lock:
                    worker._retry_after = 0
                worker.submit("new source")
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.snapshot(), ("Recovered", ""))
                self.assertEqual(worker.snapshot_segments()[2][0]["source"], "new source")
                worker.submit("new source")
                self.assertEqual(translate.call_count, 3)
            finally:
                worker.close()

    def test_reset_discards_in_flight_result_and_completed_pair(self):
        started, release = threading.Event(), threading.Event()

        def translate(text, *_):
            if text == "old":
                started.set()
                release.wait(2)
            return text.upper()

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("de")
            try:
                worker.submit("completed")
                wait_for(lambda: worker._thread is None)
                worker.submit("old")
                self.assertTrue(started.wait(1))
                worker.reset()
                self.assertEqual(worker.snapshot_segments(), ("", "", []))
                release.set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.snapshot_segments(), ("", "", []))
                self.assertNotIn("old", worker._cache)
                worker.submit("fresh")
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), "FRESH")
            finally:
                release.set()
                worker.close()

    def test_cache_is_bounded_and_identical_full_blocks_do_not_repeat_requests(self):
        with patch.object(backend, "translate_text", side_effect=lambda text, *_: text.upper()) as translate:
            worker = backend.AsyncTranslator("de")
            worker.CACHE_LIMIT = 6
            try:
                for index in range(10):
                    worker.submit(f"Unique block {index}.")
                    wait_for(lambda: worker._thread is None)
                self.assertEqual(len(worker._cache), 6)
                worker.submit("Unique block 8.")
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), "UNIQUE BLOCK 8.")
                self.assertEqual(translate.call_count, 10)
            finally:
                worker.close()

    def test_late_request_cannot_overwrite_newer_cached_completed_pair(self):
        started, release = threading.Event(), threading.Event()

        def translate(text, *_):
            if text == "slow":
                started.set()
                release.wait(2)
            return text.upper()

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("de")
            try:
                worker.submit("cached")
                wait_for(lambda: worker._thread is None)
                worker.submit("slow")
                self.assertTrue(started.wait(1))
                worker.submit("cached")
                self.assertEqual(worker.result(), "CACHED")
                release.set()
                wait_for(lambda: worker._thread is None)
                self.assertEqual(worker.result(), "CACHED")
                self.assertEqual(worker.snapshot_segments()[2][0]["source"], "cached")
            finally:
                release.set()
                worker.close()

    def test_close_interrupts_active_natural_request_and_discards_pending(self):
        started, calls = threading.Event(), []

        def translate(text, language, stop_event):
            calls.append(text)
            started.set()
            stop_event.wait(2)
            return ""

        with patch.object(backend, "translate_text", side_effect=translate):
            worker = backend.AsyncTranslator("de")
            worker.submit("First sentence. Second sentence.")
            self.assertTrue(started.wait(1))
            worker.submit("Pending source")
            worker.close()
            self.assertIsNone(worker._thread)
            self.assertEqual(calls, ["First sentence. Second sentence."])
            self.assertEqual(worker.snapshot_segments(), ("", "", []))

    def test_input_is_literal_and_diagnostics_are_not_a_translation(self):
        with patch.object(backend, "run_command", return_value=subprocess.CompletedProcess([], 0, "hello\n", "")) as run:
            for text in ("-help", "file:///private-example", "https://example.invalid"):
                self.assertEqual(backend.translate_text(text, "en"), "hello")
                command = run.call_args.args[0]
                self.assertEqual(command[-2:], ["--", " " + text])
                for flag in ("-no-init", "-no-bidi", "-no-play", "-no-browser"):
                    self.assertIn(flag, command)
        with patch.object(backend, "run_command", return_value=subprocess.CompletedProcess([], 0, "", "Network failure")):
            with self.assertRaisesRegex(RuntimeError, "Translation unavailable"):
                backend.translate_text("hello", "en")

    def test_literal_prefix_boundary_rule_stays_exact(self):
        cases = (("read", "reading", False), ("can", "can't", False),
                 ("can", "can’t", False), ("under", "under_score", False),
                 ("long", "long-term", False), ("long", "long‐term", False),
                 ("long", "long‑term", False), ("Hello", "hello world", False),
                 ("Hello", "Hello, world", True), ("Hello", "Hello world", True))
        for previous, current, accepted in cases:
            with self.subTest(previous=previous, current=current):
                self.assertEqual(backend.AsyncTranslator._source_prefix(previous, current), accepted)


class OcrTests(unittest.TestCase):
    def test_quotes_and_malformed_rows_do_not_corrupt_other_words(self):
        tsv = ("level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tconf\ttext\n"
               '5\t1\t1\t1\t1\t1\t95\t"Hello\n'
               '5\t1\t1\t1\t1\t2\t85\tworld"\n'
               "5\t1\t1\t1\t1\t3\tnan\tbad\n"
               "5\t1\tbad\t1\t1\t3\t90\tmalformed\n"
               "5\t1\t1\t1\t1\t4\t101\timpossible\n")
        with patch.object(backend, "run_command", return_value=subprocess.CompletedProcess([], 0, tsv.encode(), b"")):
            self.assertEqual(backend.ocr_image(b"synthetic", "eng"), ('"Hello world"', 90.0))

    def test_wrapped_lines_rejoin_in_reading_order_with_paragraph_boundaries(self):
        tsv = ("level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tconf\ttext\n"
               "5\t1\t1\t1\t2\t1\t90\tcontext.\n"
               "5\t1\t1\t1\t1\t2\t90\tsentence\n"
               "5\t1\t1\t1\t1\t1\t90\tFull\n"
               "5\t1\t1\t2\t1\t1\t90\tNext.\n"
               "5\t1\t2\t1\t1\t1\t90\tSeparate.\n")
        with patch.object(backend, "run_command", return_value=subprocess.CompletedProcess([], 0, tsv.encode(), b"")):
            self.assertEqual(backend.ocr_image(b"synthetic", "eng"),
                             ("Full sentence context.\nNext.\nSeparate.", 90.0))

    def test_identical_capture_reuses_ocr_but_image_or_language_change_reprocesses(self):
        cache = backend.OcrFrameCache()
        with tempfile.TemporaryDirectory() as temp, \
             patch.object(backend, "preprocess_image", return_value=b"processed") as preprocess, \
             patch.object(backend, "ocr_image", side_effect=[("first", 90), ("changed", 80), ("French", 95)]) as ocr:
            image = Path(temp) / "capture.png"
            image.write_bytes(b"first PNG")
            self.assertEqual(cache.read(image, "eng"), ("first", 90))
            self.assertEqual(cache.read(image, "eng"), ("first", 90))
            self.assertEqual(ocr.call_count, 1)
            image.write_bytes(b"changed PNG")
            self.assertEqual(cache.read(image, "eng"), ("changed", 80))
            self.assertEqual(cache.read(image, "fra"), ("French", 95))
            self.assertEqual(preprocess.call_count, 3)

    def test_failed_ocr_retries_an_unchanged_capture(self):
        cache = backend.OcrFrameCache()
        with tempfile.TemporaryDirectory() as temp, \
             patch.object(backend, "preprocess_image", return_value=b"processed"), \
             patch.object(backend, "ocr_image", side_effect=[RuntimeError("temporary"), ("recovered", 90)]) as ocr:
            image = Path(temp) / "capture.png"
            image.write_bytes(b"same PNG")
            with self.assertRaisesRegex(RuntimeError, "temporary"):
                cache.read(image, "eng")
            self.assertEqual(cache.read(image, "eng"), ("recovered", 90))
            self.assertEqual(ocr.call_count, 2)

    def test_capture_period_accounts_for_processing_and_bounds_failure_retries(self):
        with patch.object(backend.time, "monotonic", return_value=10.4):
            self.assertAlmostEqual(backend.capture_wait_seconds(10.0, 0.6), 0.2)
        with patch.object(backend.time, "monotonic", return_value=10.9):
            self.assertEqual(backend.capture_wait_seconds(10.0, 0.6), 0)
            self.assertEqual(backend.capture_wait_seconds(10.0, 0.6, failed=True), 0.1)


class MainLoopTests(unittest.TestCase):
    def run_frames(self, frames, images=None, delayed_translation=False, translation_style="natural"):
        backend.STOP_REQUESTED.clear()
        states = []
        with tempfile.TemporaryDirectory() as temp:
            args = argparse.Namespace(state_file=str(Path(temp) / "state.json"), region="-10,0 100x40",
                                      target_language="en", ocr_language="eng", interval_seconds=0.1,
                                      confidence_threshold=60, translation_granularity="phrase",
                                      translation_style=translation_style)
            worker_styles = []
            # Fake translator results make frame/state timing deterministic.
            class Translator:
                def __init__(self, language, granularity="phrase", translation_style="natural"):
                    self.text = ""
                    self.submits = 0
                    worker_styles.append(translation_style)
                def submit(self, text):
                    self.text = text
                    self.submits += 1
                def reset(self): self.text = ""
                def snapshot(self): return self.result(), ""
                def snapshot_segments(self):
                    return self.result(), "", ([{"id": "test", "source": self.text,
                                                     "translated": self.result(), "pending": not bool(self.result())}]
                                                   if self.text else [])
                def result(self): return "" if delayed_translation and self.submits < 2 else self.text.upper()
                def close(self): pass

            waits = 0
            captures = 0

            def capture(region, image_path):
                nonlocal captures
                image_path.write_bytes(images[captures] if images else f"frame {captures}".encode())
                captures += 1

            def wait(_):
                nonlocal waits
                waits += 1
                if waits >= len(frames):
                    backend.STOP_REQUESTED.set()

            with patch.object(backend, "parse_args", return_value=args), \
                 patch.object(backend, "capture_region", side_effect=capture), \
                 patch.object(backend, "preprocess_image", return_value=b"synthetic"), \
                 patch.object(backend, "ocr_image", side_effect=frames) as ocr, \
                 patch.object(backend, "AsyncTranslator", Translator), \
                 patch.object(backend, "write_state", side_effect=lambda path, state: states.append(state.copy())), \
                 patch.object(backend.STOP_REQUESTED, "wait", side_effect=wait):
                self.assertEqual(backend.main(), 0)
                self.ocr_calls = ocr.call_count
                self.assertEqual(worker_styles, [translation_style])
                self.assertTrue(all(state["translation_style"] == translation_style for state in states))
        backend.STOP_REQUESTED.clear()
        return states[2:-1]

    def test_blank_selection_clears_stale_text_after_two_frames(self):
        states = self.run_frames([("hello", 90), ("", 0), ("", 0)])
        self.assertEqual([state["ocr_text"] for state in states], ["hello", "hello", ""])
        self.assertEqual(states[-1]["translated_text"], "")
        self.assertEqual(states[-1]["translation_segments"], [])

    def test_low_confidence_frames_still_publish_current_translation(self):
        states = self.run_frames([("hello", 90), ("noise", 10)])
        self.assertEqual(len(states), 2)
        self.assertEqual(states[-1]["ocr_text"], "hello")
        self.assertEqual(states[-1]["translated_text"], "HELLO")

    def test_unchanged_frames_still_publish_state_and_clear_blank_selection(self):
        states = self.run_frames([("hello", 90), ("", 0), ("unused", 0)],
                                 images=[b"text image", b"blank image", b"blank image"])
        self.assertEqual(self.ocr_calls, 2)
        self.assertEqual(len(states), 3)
        self.assertEqual([state["ocr_text"] for state in states], ["hello", "hello", ""])
        self.assertEqual(states[-1]["translation_segments"], [])

    def test_cached_ocr_still_publishes_newly_completed_translation(self):
        states = self.run_frames([("hello", 90), ("unused", 0)],
                                 images=[b"same image", b"same image"], delayed_translation=True)
        self.assertEqual(self.ocr_calls, 1)
        self.assertEqual([state["translated_text"] for state in states], ["", "HELLO"])
        self.assertFalse(states[-1]["translation_segments"][0]["pending"])

    def test_literal_style_is_reported_in_initial_running_error_and_stopped_states(self):
        states = self.run_frames([("synthetic", 90), RuntimeError("Synthetic OCR failure")],
                                 translation_style="literal")
        self.assertEqual([state["status"] for state in states], ["running", "error"])
        self.assertTrue(all(state["translation_style"] == "literal" for state in states))

    def test_successful_low_confidence_capture_clears_previous_ocr_error(self):
        states = self.run_frames([("hello", 90), RuntimeError("Synthetic OCR failure"), ("noise", 10)])
        self.assertEqual([state["status"] for state in states], ["running", "error", "running"])
        self.assertEqual(states[-1]["ocr_text"], "hello")

    def test_state_file_is_private_and_valid_json(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "state.json"
            backend.write_state(path, {"translated_text": "Café"})
            self.assertEqual(json.loads(path.read_text()), {"translated_text": "Café"})
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(list(path.parent.iterdir()), [path])


class ProcessTests(unittest.TestCase):
    def setUp(self):
        backend.STOP_REQUESTED.clear()

    def test_timeout_reaps_subprocess(self):
        with tempfile.TemporaryDirectory() as temp:
            pid_file = Path(temp) / "pid"
            command = [sys.executable, "-c",
                       "import os, pathlib, sys, time; pathlib.Path(sys.argv[1]).write_text(str(os.getpid())); time.sleep(60)",
                       str(pid_file)]
            with self.assertRaises(subprocess.TimeoutExpired):
                backend.run_command(command, timeout=0.5)
            pid = int(pid_file.read_text())
            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)

    def test_cancellation_interrupts_running_process(self):
        stop = threading.Event()
        errors = []
        with tempfile.TemporaryDirectory() as temp:
            pid_file = Path(temp) / "pid"
            command = [sys.executable, "-c",
                       "import os, pathlib, sys, time; pathlib.Path(sys.argv[1]).write_text(str(os.getpid())); time.sleep(60)",
                       str(pid_file)]
            def run():
                try:
                    backend.run_command(command, timeout=60, stop_event=stop)
                except backend.ProcessCancelled:
                    errors.append("cancelled")
            thread = threading.Thread(target=run)
            thread.start()
            try:
                wait_for(lambda: pid_file.exists() and pid_file.read_text())
            finally:
                stop.set()
                thread.join(2)
            self.assertFalse(thread.is_alive())
            self.assertEqual(errors, ["cancelled"])
            with self.assertRaises(ProcessLookupError):
                os.kill(int(pid_file.read_text()), 0)


if __name__ == "__main__":
    unittest.main()
