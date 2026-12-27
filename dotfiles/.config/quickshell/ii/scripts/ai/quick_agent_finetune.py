#!/usr/bin/env python3
"""Offline Whisper LoRA fine-tuning, CTranslate2 conversion, and atomic model swap for Quick Agent.

Uses the bounded local audio+transcript corpus collected by `quick_agent_memory.py` at
`~/.local/state/quickshell/user/quick-agent/voice_samples/` (with user-corrected clips
oversampled) to adapt a Whisper checkpoint to the user's voice, microphone acoustics,
and multilingual EN/IT/DE vocabulary, then converts and atomically swaps the resulting
CTranslate2 model into `~/.local/state/quickshell/user/live-captions/models/finetuned-whisper-ct2`.

`quick_agent_voice.py` automatically prefers the fine-tuned CT2 directory when valid
(`model.bin` present) and falls back cleanly to stock `large-v3-turbo` if absent or rolled back.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import importlib.util
import inspect
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quick_agent_memory as qa_memory

DEFAULT_BASE_MODEL = "openai/whisper-large-v3-turbo"
DEFAULT_MIN_CLIPS = 25
DEFAULT_CORRECTED_WEIGHT = 3
DEFAULT_TARGET_CT2_DIR = (
    Path.home() / ".local/state/quickshell/user/live-captions/models/finetuned-whisper-ct2"
)
REQUIRED_TRAINING_MODULES = ("torch", "transformers", "peft", "accelerate", "ctranslate2")


def _module_available(name: str) -> bool:
    try:
        return importlib.util.find_spec(name) is not None
    except Exception:
        return False


def detect_training_deps() -> dict[str, bool]:
    return {name: _module_available(name) for name in REQUIRED_TRAINING_MODULES}


def _detect_cuda_available() -> bool:
    if not _module_available("torch"):
        return False
    try:
        import torch

        return bool(torch.cuda.is_available())
    except Exception:
        return False


def read_finetuned_meta(target_dir: Path | None = None) -> dict[str, Any] | None:
    target = Path(target_dir or DEFAULT_TARGET_CT2_DIR)
    meta_path = target / "finetune_meta.json"
    if not meta_path.is_file():
        return None
    try:
        obj = json.loads(meta_path.read_text(encoding="utf-8"))
        return obj if isinstance(obj, dict) else None
    except Exception:
        return None


def _is_valid_ct2_dir(path: Path) -> bool:
    return path.is_dir() and (path / "model.bin").is_file()


def check_finetune_readiness(
    samples_dir: Path | None = None,
    *,
    min_clips: int = DEFAULT_MIN_CLIPS,
    target_ct2_dir: Path | None = None,
) -> dict[str, Any]:
    """Summarize collected corpus coverage, ML dependencies, and installed fine-tuned model."""
    src_dir = Path(samples_dir or qa_memory.default_samples_dir())
    rows = qa_memory._load_manifest(src_dir)
    valid_clips = 0
    corrected_clips = 0
    total_duration_s = 0.0
    languages: dict[str, int] = {}

    for row in rows:
        fname = str(row.get("file") or "")
        text = str(row.get("text") or "").strip()
        if not fname or not text:
            continue
        wav_path = src_dir / fname
        if not wav_path.is_file():
            continue
        valid_clips += 1
        if row.get("corrected"):
            corrected_clips += 1
        try:
            total_duration_s += max(0.0, float(row.get("duration_s") or 0.0))
        except (TypeError, ValueError):
            pass
        lang = str(row.get("language") or "").strip().lower()[:2] or "auto"
        languages[lang] = int(languages.get(lang, 0)) + 1

    deps = detect_training_deps()
    target = Path(target_ct2_dir or DEFAULT_TARGET_CT2_DIR)
    return {
        "samples_dir": str(src_dir),
        "total_clips": valid_clips,
        "corrected_clips": corrected_clips,
        "total_duration_s": round(total_duration_s, 1),
        "languages": languages,
        "min_clips": int(min_clips),
        "enough_data": valid_clips >= int(min_clips),
        "training_deps": deps,
        "missing_deps": [k for k, ok in deps.items() if not ok],
        "training_ready": all(deps.values()),
        "cuda_available": _detect_cuda_available(),
        "finetuned_model_dir": str(target),
        "finetuned_installed": _is_valid_ct2_dir(target),
        "finetuned_meta": read_finetuned_meta(target),
    }


def build_weighted_training_records(
    samples_dir: Path | None = None,
    *,
    corrected_weight: int = DEFAULT_CORRECTED_WEIGHT,
) -> list[dict[str, Any]]:
    """Build training record list from the local corpus, oversampling user-corrected clips."""
    src_dir = Path(samples_dir or qa_memory.default_samples_dir())
    rows = qa_memory._load_manifest(src_dir)
    weight = max(1, int(corrected_weight))
    records: list[dict[str, Any]] = []

    for row in rows:
        fname = str(row.get("file") or "")
        text = str(row.get("text") or "").strip()
        if not fname or not text:
            continue
        wav_path = src_dir / fname
        if not wav_path.is_file():
            continue
        is_corr = bool(row.get("corrected", False))
        try:
            dur = float(row.get("duration_s") or 0.0)
        except (TypeError, ValueError):
            dur = 0.0
        rec = {
            "path": str(wav_path),
            "text": text,
            "language": str(row.get("language") or "").strip().lower()[:2],
            "corrected": is_corr,
            "duration_s": round(dur, 2),
        }
        repeats = weight if is_corr else 1
        for _ in range(repeats):
            records.append(dict(rec))
    return records


def install_converted_ct2_model(
    staging_dir: Path | str,
    target_dir: Path | str | None = None,
    *,
    metadata: dict[str, Any] | None = None,
) -> Path:
    """Validate and atomically install a converted CTranslate2 Whisper directory."""
    staging = Path(staging_dir).expanduser().resolve()
    target = Path(target_dir or DEFAULT_TARGET_CT2_DIR).expanduser().resolve()

    if not (staging / "model.bin").is_file():
        raise FileNotFoundError(f"Converted CT2 staging directory missing model.bin: {staging}")
    if not (staging / "config.json").is_file():
        raise FileNotFoundError(f"Converted CT2 staging directory missing config.json: {staging}")

    target.parent.mkdir(parents=True, exist_ok=True)
    tmp_next = Path(tempfile.mkdtemp(prefix=f".{target.name}.next.", dir=str(target.parent)))
    backup_dir = target.parent / f".{target.name}.bak.{int(time.time() * 1000)}"

    try:
        # Copy into sibling directory on the target filesystem so rename swap is atomic.
        shutil.copytree(staging, tmp_next, dirs_exist_ok=True)
        meta: dict[str, Any] = {
            "installed_at": round(time.time(), 1),
            "version": 1,
        }
        if metadata:
            meta.update(metadata)
        (tmp_next / "finetune_meta.json").write_text(
            json.dumps(meta, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )

        had_existing = target.exists()
        if had_existing:
            os.replace(target, backup_dir)
        try:
            os.replace(tmp_next, target)
        except Exception:
            if had_existing and backup_dir.exists() and not target.exists():
                os.replace(backup_dir, target)
            raise
        if had_existing and backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
        return target
    finally:
        if tmp_next.exists():
            shutil.rmtree(tmp_next, ignore_errors=True)


def rollback_finetuned_model(target_dir: Path | str | None = None) -> dict[str, Any]:
    """Disable the installed fine-tuned CT2 model so the daemon falls back to stock Whisper."""
    target = Path(target_dir or DEFAULT_TARGET_CT2_DIR).expanduser().resolve()
    if not target.exists():
        return {"ok": True, "rolled_back": False, "message": "No fine-tuned model installed."}
    disabled_dir = target.parent / f"{target.name}.disabled.{int(time.time())}"
    os.replace(target, disabled_dir)
    return {
        "ok": True,
        "rolled_back": True,
        "moved_to": str(disabled_dir),
    }


def _build_hf_whisper_dataset(records: list[dict[str, Any]], processor: Any) -> Any:
    """Load local WAV clips into an in-memory PyTorch dataset for Whisper LoRA training."""
    import torch

    class _LocalWhisperDataset(torch.utils.data.Dataset):
        def __init__(self, items: list[dict[str, Any]]) -> None:
            self.items = items

        def __len__(self) -> int:
            return len(self.items)

        def __getitem__(self, idx: int) -> dict[str, Any]:
            rec = self.items[idx]
            audio_f32, sr = qa_memory._read_wav_f32(Path(rec["path"]))
            if sr != 16000:
                raise ValueError(f"Expected 16kHz WAV clip, got {sr}Hz: {rec['path']}")
            features = processor.feature_extractor(
                audio_f32,
                sampling_rate=16000,
                return_tensors="pt",
            ).input_features[0]
            tokenizer = processor.tokenizer
            lang = rec.get("language") or ""
            if lang in ("en", "it", "de"):
                try:
                    tokenizer.set_prefix_tokens(language=lang, task="transcribe")
                except Exception:
                    pass
            labels = tokenizer(rec["text"]).input_ids
            return {"input_features": features, "labels": labels}

    return _LocalWhisperDataset(records)


def run_lora_finetune(
    *,
    samples_dir: Path | None = None,
    target_ct2_dir: Path | None = None,
    base_model: str = DEFAULT_BASE_MODEL,
    epochs: float = 3.0,
    learning_rate: float = 1e-4,
    batch_size: int = 2,
    grad_accum: int = 4,
    lora_r: int = 16,
    lora_alpha: int = 32,
    corrected_weight: int = DEFAULT_CORRECTED_WEIGHT,
    min_clips: int = DEFAULT_MIN_CLIPS,
    quantization: str = "int8_float16",
    dry_run: bool = False,
) -> dict[str, Any]:
    """Run offline Whisper LoRA fine-tuning, merge weights, convert to CT2, and swap atomically."""
    src_dir = Path(samples_dir or qa_memory.default_samples_dir())
    target = Path(target_ct2_dir or DEFAULT_TARGET_CT2_DIR)
    readiness = check_finetune_readiness(src_dir, min_clips=min_clips, target_ct2_dir=target)
    records = build_weighted_training_records(src_dir, corrected_weight=corrected_weight)

    if dry_run:
        return {
            "ok": True,
            "dry_run": True,
            "readiness": readiness,
            "weighted_record_count": len(records),
            "base_model": base_model,
            "target_ct2_dir": str(target),
        }

    if not readiness["enough_data"]:
        return {
            "ok": False,
            "error": (
                f"Need at least {min_clips} valid audio clips before fine-tuning "
                f"(currently {readiness['total_clips']})."
            ),
            "readiness": readiness,
        }

    if not readiness["training_ready"]:
        missing = " ".join(readiness["missing_deps"])
        return {
            "ok": False,
            "error": f"Missing training packages: {missing}",
            "install_command": f"{sys.executable} -m pip install {missing}",
            "readiness": readiness,
        }

    import ctranslate2
    from peft import LoraConfig, get_peft_model
    import torch
    from transformers import (
        Seq2SeqTrainer,
        Seq2SeqTrainingArguments,
        WhisperForConditionalGeneration,
        WhisperProcessor,
    )

    @dataclass
    class _WhisperDataCollator:
        processor: Any

        def __call__(self, features: list[dict[str, Any]]) -> dict[str, Any]:
            input_features = [{"input_features": f["input_features"]} for f in features]
            batch = self.processor.feature_extractor.pad(input_features, return_tensors="pt")
            label_features = [{"input_ids": f["labels"]} for f in features]
            labels_batch = self.processor.tokenizer.pad(label_features, return_tensors="pt")
            labels = labels_batch["input_ids"].masked_fill(labels_batch.attention_mask.ne(1), -100)
            bos = self.processor.tokenizer.bos_token_id
            if bos is not None and (labels[:, 0] == bos).all().cpu().item():
                labels = labels[:, 1:]
            batch["labels"] = labels
            return batch

    use_cuda = torch.cuda.is_available()
    processor = WhisperProcessor.from_pretrained(base_model, task="transcribe")
    model = WhisperForConditionalGeneration.from_pretrained(
        base_model,
        torch_dtype=torch.float16 if use_cuda else torch.float32,
    )
    model.config.use_cache = False
    model.config.forced_decoder_ids = None
    model.config.suppress_tokens = []

    lora_cfg = LoraConfig(
        r=int(lora_r),
        lora_alpha=int(lora_alpha),
        target_modules=["q_proj", "v_proj"],
        lora_dropout=0.05,
        bias="none",
    )
    model = get_peft_model(model, lora_cfg)

    train_ds = _build_hf_whisper_dataset(records, processor)
    work_root = Path(tempfile.mkdtemp(prefix="qa-whisper-lora-"))
    trainer_out = work_root / "checkpoints"
    merged_dir = work_root / "merged-hf"
    ct2_staging = work_root / "ct2-staging"

    try:
        train_args = Seq2SeqTrainingArguments(
            output_dir=str(trainer_out),
            per_device_train_batch_size=max(1, int(batch_size)),
            gradient_accumulation_steps=max(1, int(grad_accum)),
            learning_rate=float(learning_rate),
            num_train_epochs=float(epochs),
            fp16=use_cuda,
            gradient_checkpointing=use_cuda,
            logging_steps=5,
            save_strategy="no",
            report_to=[],
            remove_unused_columns=False,
        )
        trainer_kwargs: dict[str, Any] = {
            "model": model,
            "args": train_args,
            "train_dataset": train_ds,
            "data_collator": _WhisperDataCollator(processor),
        }
        if "processing_class" in inspect.signature(Seq2SeqTrainer.__init__).parameters:
            trainer_kwargs["processing_class"] = processor.feature_extractor
        else:
            trainer_kwargs["tokenizer"] = processor.feature_extractor
        trainer = Seq2SeqTrainer(**trainer_kwargs)
        train_result = trainer.train()
        merged_model = model.merge_and_unload()
        merged_model.save_pretrained(str(merged_dir))
        processor.save_pretrained(str(merged_dir))

        ct2_quant = quantization if use_cuda else "int8"
        converter = ctranslate2.converters.TransformersConverter(
            str(merged_dir),
            copy_files=["tokenizer.json", "preprocessor_config.json"],
        )
        converter.convert(str(ct2_staging), quantization=ct2_quant, force=True)

        meta = {
            "base_model": base_model,
            "total_clips": readiness["total_clips"],
            "corrected_clips": readiness["corrected_clips"],
            "weighted_records": len(records),
            "epochs": float(epochs),
            "learning_rate": float(learning_rate),
            "lora_r": int(lora_r),
            "quantization": ct2_quant,
            "train_loss": round(float(train_result.training_loss), 5),
        }
        installed_path = install_converted_ct2_model(ct2_staging, target, metadata=meta)
        return {
            "ok": True,
            "installed_model_dir": str(installed_path),
            "metadata": meta,
        }
    finally:
        shutil.rmtree(work_root, ignore_errors=True)


def _ensure_venv_if_needed() -> None:
    venv_py = Path.home() / ".local/state/quickshell/user/live-captions/venv/bin/python"
    if _module_available("ctranslate2") or _module_available("torch"):
        return
    if venv_py.is_file() and os.access(venv_py, os.X_OK):
        if Path(sys.executable).absolute() != venv_py.absolute():
            os.execv(str(venv_py), [str(venv_py), "-u", *sys.argv])


def main() -> int:
    _ensure_venv_if_needed()
    parser = argparse.ArgumentParser(description="Quick Agent Whisper LoRA fine-tuning & adaptation tool")
    parser.add_argument("--samples-dir", default="", help="Override voice_samples directory")
    parser.add_argument("--profile-file", default="", help="Override voice_profile.json path")
    parser.add_argument("--output-dir", default="", help="Override target CT2 model directory")
    parser.add_argument("--status", action="store_true", help="Print fine-tuning readiness JSON")
    parser.add_argument("--recalibrate", action="store_true", help="Rebuild outlier-filtered speaker centroids from saved clips")
    parser.add_argument("--export-dataset", default="", metavar="DIR", help="Export HuggingFace/Whisper dataset to DIR")
    parser.add_argument("--train", action="store_true", help="Run offline Whisper LoRA fine-tuning + CT2 swap")
    parser.add_argument("--dry-run", action="store_true", help="Validate corpus/deps without training")
    parser.add_argument("--rollback", action="store_true", help="Disable fine-tuned model and fall back to stock Whisper")
    parser.add_argument("--base-model", default=DEFAULT_BASE_MODEL)
    parser.add_argument("--epochs", type=float, default=3.0)
    parser.add_argument("--lr", type=float, default=1e-4)
    parser.add_argument("--batch-size", type=int, default=2)
    parser.add_argument("--grad-accum", type=int, default=4)
    parser.add_argument("--lora-r", type=int, default=16)
    parser.add_argument("--corrected-weight", type=int, default=DEFAULT_CORRECTED_WEIGHT)
    parser.add_argument("--min-clips", type=int, default=DEFAULT_MIN_CLIPS)
    parser.add_argument("--quantization", default="int8_float16")
    args = parser.parse_args()

    sdir = Path(args.samples_dir).expanduser() if args.samples_dir else qa_memory.default_samples_dir()
    pfile = Path(args.profile_file).expanduser() if args.profile_file else qa_memory.default_profile_path()
    target_dir = Path(args.output_dir).expanduser() if args.output_dir else DEFAULT_TARGET_CT2_DIR

    if args.rollback:
        print(json.dumps(rollback_finetuned_model(target_dir), ensure_ascii=False, indent=2))
        return 0

    if args.recalibrate:
        prof = qa_memory.load_profile(pfile)
        summary = qa_memory.recalibrate_from_samples(prof, samples_dir=sdir)
        qa_memory.save_profile(prof, pfile)
        print(json.dumps({"ok": True, "recalibration": summary, "stats": qa_memory.profile_stats(prof)}, ensure_ascii=False, indent=2))
        return 0

    if args.export_dataset:
        report = qa_memory.export_finetune_dataset(Path(args.export_dataset), samples_dir=sdir)
        print(json.dumps({"ok": True, **report}, ensure_ascii=False, indent=2))
        return 0

    if args.train:
        result = run_lora_finetune(
            samples_dir=sdir,
            target_ct2_dir=target_dir,
            base_model=args.base_model,
            epochs=args.epochs,
            learning_rate=args.lr,
            batch_size=args.batch_size,
            grad_accum=args.grad_accum,
            lora_r=args.lora_r,
            corrected_weight=args.corrected_weight,
            min_clips=args.min_clips,
            quantization=args.quantization,
            dry_run=args.dry_run,
        )
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0 if result.get("ok") else 1

    print(json.dumps(check_finetune_readiness(sdir, min_clips=args.min_clips, target_ct2_dir=target_dir), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
