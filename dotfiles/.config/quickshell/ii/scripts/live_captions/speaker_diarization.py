"""Rolling local speaker diarization aligned to timestamped Whisper words."""

from collections import defaultdict, deque
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from threading import Condition, Thread
import sys

import numpy as np


@dataclass(frozen=True)
class SpeakerTurn:
    start: float
    end: float
    speaker: int


def intersection(a_start, a_end, b_start, b_end):
    return max(0.0, min(a_end, b_end) - max(a_start, b_start))


class SpeakerLabels:
    """Keep session labels stable as the model reclusters overlapping windows."""

    def __init__(self):
        self.turns = ()
        self.verified = []
        self.next_label = 1
        self.references = {}

    def match_voice(self, vector, excluded):
        ranked = sorted(((float(np.dot(vector, reference)), label)
                         for label, reference in self.references.items() if label not in excluded),
                        reverse=True)
        if ranked and ranked[0][0] >= 0.54 and (len(ranked) == 1 or ranked[0][0] - ranked[1][0] >= 0.08):
            return ranked[0][1]
        return None

    def new_label(self):
        label = self.next_label
        self.next_label += 1
        return label

    def remember_voice(self, label, vector):
        if vector is None:
            return
        reference = self.references.get(label)
        if reference is not None:
            vector = 0.7 * reference + 0.3 * vector
            vector /= np.linalg.norm(vector)
        self.references[label] = vector
        if len(self.references) > 24:
            del self.references[next(iter(self.references))]

    def update(self, turns, voice_embedding=lambda turn: None):
        groups = defaultdict(list)
        for turn in turns:
            groups[turn.speaker].append(turn)

        overlap = defaultdict(float)
        for turn in turns:
            for old in self.turns:
                overlap[turn.speaker, old.speaker] += intersection(turn.start, turn.end, old.start, old.end)

        labels = {}
        used = set()
        ranked = sorted(overlap, key=overlap.get, reverse=True)
        for local, old in ranked:
            if overlap[local, old] >= 0.32 and local not in labels and old not in used:
                labels[local] = old
                used.add(old)

        for local, group in groups.items():
            current = labels.get(local)
            if current in self.references:
                continue
            longest = max(group, key=lambda turn: turn.end - turn.start)
            vector = voice_embedding(longest) if longest.end - longest.start >= 1.0 else None
            if current is None:
                current = self.match_voice(vector, used) if vector is not None else None
                if current is None:
                    current = self.new_label()
                labels[local] = current
                used.add(current)
            self.remember_voice(current, vector)

        resolved, verified = [], []
        for turn in turns:
            current = labels[turn.speaker]
            # Embeddings for individual turns can catch a voice that a short
            # diarization window grouped with somebody else. Validate each
            # run once, then retain its label through overlapping windows.
            preceding = next((item for item in self.verified
                              if abs(item.start - turn.start) <= 0.22
                              and intersection(item.start, item.end, turn.start, turn.end) >= 0.55), None)
            vector = None
            if preceding is not None:
                current = preceding.speaker
            elif turn.end - turn.start >= 1.0 and current in self.references:
                vector = voice_embedding(turn)
                if vector is not None:
                    similarity = float(np.dot(vector, self.references[current]))
                    if similarity < 0.28:
                        current = self.match_voice(vector, {current}) or self.new_label()
                        self.remember_voice(current, vector)
                    elif similarity >= 0.42:
                        self.remember_voice(current, vector)
            attributed = SpeakerTurn(turn.start, turn.end, current)
            resolved.append(attributed)
            if preceding is not None or vector is not None:
                verified.append(attributed)
        self.verified = verified
        self.turns = tuple(resolved)
        return self.turns


class LiveSpeakerDiarizer:
    WINDOW_SECONDS = 14
    UPDATE_SECONDS = 1
    INITIAL_SECONDS = 2

    @classmethod
    def from_cache(cls, cache_dir: str):
        if not cache_dir:
            return None
        folder = Path(cache_dir) / "speakers"
        if not all((folder / name).is_file() for name in ("segmentation.onnx", "embedding.onnx")):
            return None
        try:
            import sherpa_onnx as sherpa

            embedding = sherpa.SpeakerEmbeddingExtractorConfig(str(folder / "embedding.onnx"), num_threads=2)
            segmentation = sherpa.OfflineSpeakerSegmentationModelConfig(
                pyannote=sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
                    model=str(folder / "segmentation.onnx"), window_shift_ratio=0.2,
                ),
                num_threads=2,
            )
            config = sherpa.OfflineSpeakerDiarizationConfig(
                segmentation=segmentation, embedding=embedding,
                clustering=sherpa.FastClusteringConfig(threshold=0.5),
                min_duration_on=0.25, min_duration_off=0.15,
            )
            if not config.validate():
                raise RuntimeError("invalid speaker model configuration")
            model = sherpa.OfflineSpeakerDiarization(config)
            voice_model = sherpa.SpeakerEmbeddingExtractor(embedding)
            return cls(model, voice_model)
        except (ImportError, RuntimeError, OSError) as error:
            print(f"Speaker detection unavailable: {error}", file=sys.stderr)
            return None

    def __init__(self, model, voice_model):
        self.model = model
        self.voice_model = voice_model
        self.sample_rate = model.sample_rate
        self.chunks = deque()
        self.samples = 0
        self.window_start = 0
        self.submitted = 0
        self.labels = SpeakerLabels()
        self.condition = Condition()
        self.pending = None
        self.result = ((), 0.0)
        self.stopping = False
        self.thread = Thread(target=self._run, name="live-caption-speakers", daemon=True)
        self.thread.start()

    def feed(self, samples):
        self.chunks.append(samples)
        self.samples += len(samples)
        cutoff = self.samples - self.WINDOW_SECONDS * self.sample_rate
        while self.chunks and self.window_start + len(self.chunks[0]) <= cutoff:
            self.window_start += len(self.chunks.popleft())
        if self.samples < self.INITIAL_SECONDS * self.sample_rate:
            return
        if self.samples - self.submitted < self.UPDATE_SECONDS * self.sample_rate:
            return
        self.submitted = self.samples
        with self.condition:
            if not self.stopping:
                self.pending = (np.concatenate(self.chunks), self.window_start / self.sample_rate)
                self.condition.notify()

    def snapshot(self):
        with self.condition:
            return self.result

    def close(self):
        with self.condition:
            self.stopping = True
            self.pending = None
            self.condition.notify()
        self.thread.join(timeout=2)

    def _run(self):
        while True:
            with self.condition:
                self.condition.wait_for(lambda: self.stopping or self.pending is not None)
                if self.stopping:
                    return
                samples, offset = self.pending
                self.pending = None
            try:
                self.analyze(samples, offset)
            except Exception as error:
                print(f"Speaker detection stopped: {error}", file=sys.stderr)
                with self.condition:
                    self.stopping = True
                return

    def analyze(self, samples, offset):
        raw = self.model.process(samples).sort_by_start_time()
        end = offset + len(samples) / self.sample_rate
        turns = [SpeakerTurn(offset + item.start, min(end, offset + item.end), item.speaker)
                 for item in raw if offset + item.start < min(end, offset + item.end)]

        @lru_cache(maxsize=None)
        def embedding(turn):
            start_sample = max(0, int((turn.start - offset) * self.sample_rate))
            end_sample = min(len(samples), int((turn.end - offset) * self.sample_rate))
            stream = self.voice_model.create_stream()
            stream.accept_waveform(self.sample_rate, samples[start_sample:end_sample])
            stream.input_finished()
            if not self.voice_model.is_ready(stream):
                return None
            vector = np.asarray(self.voice_model.compute(stream), dtype=np.float32)
            norm = np.linalg.norm(vector)
            return vector / norm if norm > 0 else None

        turns = self.labels.update(turns, embedding)
        with self.condition:
            self.result = (turns, end)
        return turns


@dataclass
class TimedWord:
    start: float
    end: float
    text: str
    speaker: int | None = None
    resolved: bool = False


def speaker_for_word(word, turns):
    overlaps = defaultdict(float)
    for turn in turns:
        overlaps[turn.speaker] += intersection(word.start, word.end, turn.start, turn.end)
    ranked = sorted(overlaps.items(), key=lambda hit: hit[1], reverse=True)
    if not ranked:
        return None
    duration = max(0.04, word.end - word.start)
    speaker, amount = ranked[0]
    runner_up = ranked[1][1] if len(ranked) > 1 else 0.0
    if amount >= duration * 0.55 and amount - runner_up >= duration * 0.25:
        return speaker
    return None


def group_words(committed, preview, timeline, clean):
    turns, covered = timeline
    grouped = []
    for word in (*committed, *preview):
        if not word.resolved and word.end > word.start:
            word.speaker = speaker_for_word(word, turns)
            # Leave the model's trailing edge revisable. Overlapping voices
            # can remain unlabelled instead of guessing one of them.
            word.resolved = word.end + 0.75 <= covered
        if not grouped or grouped[-1][0] != word.speaker:
            grouped.append((word.speaker, []))
        grouped[-1][1].append(word.text)

    cleaned = [(speaker, clean(" ".join(words))) for speaker, words in grouped]
    return [(speaker, source) for speaker, source in cleaned if source]


def install(cache_dir: Path):
    """Install the released speaker models used by the caption worker."""
    import shutil
    import tarfile
    import tempfile
    from urllib.request import urlopen

    folder = cache_dir / "speakers"
    folder.mkdir(parents=True, exist_ok=True)
    if all((folder / name).is_file() for name in ("segmentation.onnx", "embedding.onnx")):
        return

    release = "https://github.com/k2-fsa/sherpa-onnx/releases/download"
    segmentation = f"{release}/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2"
    embedding = f"{release}/speaker-recongition-models/3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx"
    with tempfile.TemporaryDirectory(prefix=".speaker-models-", dir=folder) as temporary:
        stage = Path(temporary)
        for url, name in ((segmentation, "segmentation.tar.bz2"), (embedding, "embedding.onnx")):
            with urlopen(url, timeout=45) as response, (stage / name).open("wb") as output:
                shutil.copyfileobj(response, output)
        with tarfile.open(stage / "segmentation.tar.bz2", "r:bz2") as archive:
            member = archive.getmember("sherpa-onnx-pyannote-segmentation-3-0/model.int8.onnx")
            with archive.extractfile(member) as source, (stage / "segmentation.onnx").open("wb") as output:
                shutil.copyfileobj(source, output)
        for name in ("segmentation.onnx", "embedding.onnx"):
            (stage / name).replace(folder / name)


if __name__ == "__main__":
    install(Path(sys.argv[1]))
