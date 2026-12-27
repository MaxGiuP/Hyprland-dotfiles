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


def test_evaluate_wake_speaker_gate_boosts_enrolled_user_and_rejects_impostor():
    prof = qa_memory.empty_profile()
    t = np.linspace(0, 1.0, 16000, dtype=np.float32)
    user_voice = (
        0.25 * np.sin(2 * np.pi * 165 * t)
        + 0.16 * np.sin(2 * np.pi * 510 * t)
        + 0.09 * np.sin(2 * np.pi * 1080 * t)
    ).astype(np.float32)
    tv_impostor = (0.20 * np.sin(2 * np.pi * 3900 * t)).astype(np.float32)

    # Before enrollment (<5 samples), never hard-reject an unknown clip.
    pre = qa_memory.evaluate_wake_speaker_gate(tv_impostor, prof, peak_rms=0.018)
    assert pre["enrolled"] is False
    assert pre["accepted"] is True

    # Enroll user across 6 turns so adaptive thresholds lock in.
    for _ in range(6):
        assert qa_memory.update_speaker_profile(user_voice, prof, force=True)

    enrolled_hit = qa_memory.evaluate_wake_speaker_gate(user_voice, prof, peak_rms=0.04)
    assert enrolled_hit["enrolled"] is True
    assert enrolled_hit["accepted"] is True
    assert enrolled_hit["conf_delta"] < 0.0  # Relaxes confidence bar slightly for verified user

    impostor_hit = qa_memory.evaluate_wake_speaker_gate(tv_impostor, prof, peak_rms=0.018)
    assert impostor_hit["enrolled"] is True
    assert impostor_hit["accepted"] is False


def test_cli_learn_correction_relabels_last_saved_training_clip(tmp_path):
    import subprocess
    import sys

    prof_path = tmp_path / "voice_profile.json"
    samples_dir = tmp_path / "voice_samples"
    prof = qa_memory.load_profile(prof_path)

    t = np.linspace(0, 0.8, int(16000 * 0.8), dtype=np.float32)
    clip = (0.15 * np.sin(2 * np.pi * 210 * t)).astype(np.float32)
    saved = qa_memory.save_training_sample(
        clip,
        "open nord drive",
        lang="en",
        source="wake",
        samples_dir=samples_dir,
        profile=prof,
    )
    assert saved is not None
    qa_memory.save_profile(prof, prof_path)

    res = subprocess.run(
        [
            sys.executable,
            str(MEMORY_PATH),
            "--profile-file",
            str(prof_path),
            "--samples-dir",
            str(samples_dir),
            "--learn-correction",
            "open nord drive",
            "open NORDCON",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert '"ok": true' in res.stdout.lower()

    rows = qa_memory._load_manifest(samples_dir)
    assert len(rows) == 1
    assert rows[0]["corrected"] is True
    assert rows[0]["text"] == "open NORDCON"
    assert rows[0]["original_text"] == "open nord drive"


def test_finetune_corpus_preparation_oversamples_corrected_clips_and_atomic_ct2_swap(tmp_path):
    finetune_path = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_finetune.py"
    assert finetune_path.is_file(), "quick_agent_finetune.py must exist"
    ft_spec = importlib.util.spec_from_file_location("quick_agent_finetune", finetune_path)
    qa_ft = importlib.util.module_from_spec(ft_spec)
    assert ft_spec.loader is not None
    ft_spec.loader.exec_module(qa_ft)

    samples_dir = tmp_path / "samples"
    t = np.linspace(0, 0.7, int(16000 * 0.7), dtype=np.float32)
    audio = (0.18 * np.sin(2 * np.pi * 200 * t)).astype(np.float32)

    qa_memory.save_training_sample(audio, "open Brave browser", lang="en", corrected=False, samples_dir=samples_dir)
    qa_memory.save_training_sample(audio, "open NORDCON studio", lang="en", corrected=True, samples_dir=samples_dir)

    readiness = qa_ft.check_finetune_readiness(samples_dir, min_clips=2)
    assert readiness["total_clips"] == 2
    assert readiness["corrected_clips"] == 1
    assert readiness["enough_data"] is True

    records = qa_ft.build_weighted_training_records(samples_dir, corrected_weight=3)
    # 1 normal clip + 3x oversampled corrected clip = 4 records
    assert len(records) == 4
    assert sum(1 for r in records if r["text"] == "open NORDCON studio") == 3

    staging = tmp_path / "staging_ct2"
    staging.mkdir()
    (staging / "model.bin").write_bytes(b"ct2-weights")
    (staging / "config.json").write_text('{"model": "whisper"}', encoding="utf-8")

    target_ct2 = tmp_path / "finetuned-whisper-ct2"
    qa_ft.install_converted_ct2_model(staging, target_ct2)
    assert (target_ct2 / "model.bin").read_bytes() == b"ct2-weights"
    assert (target_ct2 / "finetune_meta.json").is_file()

    # Rollback moves the model aside cleanly without deleting it.
    rb = qa_ft.rollback_finetuned_model(target_ct2)
    assert rb["ok"] is True and rb["rolled_back"] is True
    assert not target_ct2.exists()
    assert Path(rb["moved_to"]).is_dir()

    # Dry-run succeeds with readiness metadata even before training deps are installed.
    dry = qa_ft.run_lora_finetune(samples_dir=samples_dir, target_ct2_dir=target_ct2, min_clips=2, dry_run=True)
    assert dry["ok"] is True and dry["dry_run"] is True
    assert dry["weighted_record_count"] == 4


def test_recalibrate_filters_outliers_and_export_dataset(tmp_path):
    samples_dir = tmp_path / "samples"
    out_dir = tmp_path / "export"
    t = np.linspace(0, 0.8, int(16000 * 0.8), dtype=np.float32)
    user_clip = (
        0.22 * np.sin(2 * np.pi * 175 * t)
        + 0.12 * np.sin(2 * np.pi * 525 * t)
    ).astype(np.float32)
    outlier_clip = (0.20 * np.sin(2 * np.pi * 4300 * t)).astype(np.float32)

    for idx in range(4):
        qa_memory.save_training_sample(user_clip, f"open Brave {idx}", lang="en", samples_dir=samples_dir)
    qa_memory.save_training_sample(outlier_clip, "noise burst", lang="en", samples_dir=samples_dir)

    # Punctuation-insensitive relabeling matches the intended clip and ignores unrelated ones.
    assert qa_memory.update_last_sample_transcript("open Dolphin", expected_text="unrelated text", samples_dir=samples_dir) is False
    assert qa_memory.update_last_sample_transcript("open Dolphin", expected_text="open brave 3.", samples_dir=samples_dir) is True

    prof = qa_memory.empty_profile()
    summary = qa_memory.recalibrate_from_samples(prof, samples_dir=samples_dir)
    assert summary["clips_scanned"] == 5
    assert summary["spectral_kept"] == 4
    assert prof["speaker_samples"] == 4

    report = qa_memory.export_finetune_dataset(out_dir, samples_dir=samples_dir)
    assert report["exported_clips"] == 5
    assert report["corrected_clips"] == 1
    assert (out_dir / "metadata.jsonl").is_file()
