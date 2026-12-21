import importlib.util
from pathlib import Path
import numpy as np

MEMORY_PATH = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_memory.py"
spec = importlib.util.spec_from_file_location("quick_agent_memory", MEMORY_PATH)
qa_memory = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(qa_memory)


def test_correction_learning_and_application(tmp_path):
    prof_path = tmp_path / "voice_profile.json"
    prof = qa_memory.load_profile(prof_path)

    # Seed corrections work out of the box
    assert qa_memory.apply_corrections("open anti gravity now", prof) == "open Antigravity now"
    assert qa_memory.apply_corrections("restart quick shell", prof) == "restart Quickshell"

    # Learn a new mishearing via diff
    learned = qa_memory.learn_correction("open nord drive studio", "open NORDCON studio", prof)
    assert learned == [("nord drive", "NORDCON")]
    qa_memory.save_profile(prof, prof_path)

    reloaded = qa_memory.load_profile(prof_path)
    assert qa_memory.apply_corrections("launch nord drive please", reloaded) == "launch NORDCON please"
    prompt = qa_memory.build_whisper_prompt(reloaded)
    assert "NORDCON" in prompt


def test_spoken_correction_and_alias_teaching():
    assert qa_memory.extract_spoken_correction("No, I meant open Dolphin.") == "open Dolphin"
    assert qa_memory.extract_spoken_correction("actually I said workspace four") == "workspace four"
    assert qa_memory.extract_spoken_correction("open Brave") is None

    prof = qa_memory.empty_profile()
    taught = qa_memory.parse_teach_command("When I say trading mode mean open Brave")
    assert taught == ("trading mode", "open Brave")
    qa_memory.learn_alias(taught[0], taught[1], prof)

    resolved, matched = qa_memory.resolve_learned_alias("Trading Mode!", prof)
    assert resolved == "open Brave"
    assert matched == "trading mode"
    assert "trading mode" in qa_memory.build_habit_hint(prof)


def test_per_mic_calibration_and_speaker_fingerprint():
    prof = qa_memory.empty_profile()
    for _ in range(4):
        qa_memory.record_mic_sample("alsa_mic", noise_floor=0.006, peak_rms=0.09, profile=prof)
    tuning = qa_memory.get_mic_tuning("alsa_mic", prof)
    assert tuning["samples"] == 4
    assert 0.008 <= tuning["onset_threshold"] <= 0.035

    t = np.linspace(0, 1.0, 16000, dtype=np.float32)
    voice_like = 0.25 * np.sin(2 * np.pi * 180 * t) + 0.15 * np.sin(2 * np.pi * 540 * t) + 0.08 * np.sin(2 * np.pi * 1100 * t)
    high_whine = 0.25 * np.sin(2 * np.pi * 4200 * t)

    for _ in range(4):
        assert qa_memory.update_speaker_profile(voice_like, prof)

    sim_same = qa_memory.speaker_similarity(voice_like, prof)
    sim_diff = qa_memory.speaker_similarity(high_whine, prof)
    assert sim_same is not None and sim_same > 0.95
    assert sim_diff is not None and sim_diff < 0.5
