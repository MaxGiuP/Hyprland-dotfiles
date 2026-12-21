import importlib.util
from pathlib import Path

SCRIPT_PATH = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent.py"
spec = importlib.util.spec_from_file_location("quick_agent", SCRIPT_PATH)
quick_agent = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(quick_agent)


def test_build_fallback_chain_auto_orders_priority_then_ollama():
    discovered_agy = [
        {"id": "gemini-4-hydrogen-low", "label": "Gemini Hydrogen (Low)", "provider": "agy"},
        {"id": "gemini-4-neon-medium", "label": "Gemini Neon (Medium)", "provider": "agy"},
        {"id": "custom-extra", "label": "Custom Extra", "provider": "agy"},
    ]
    discovered_ollama = [
        {"id": "ollama:qwen2.5:7b", "label": "Ollama · qwen2.5:7b", "provider": "ollama"},
    ]
    chain = quick_agent.build_fallback_chain("auto", discovered_agy, discovered_ollama)
    ids = [m["id"] for m in chain]
    assert ids[0] == "gemini-4-neon-medium"
    assert ids[1] == "gemini-4-hydrogen-low"
    assert "custom-extra" in ids
    assert ids[-1] == "ollama:qwen2.5:7b"


def test_build_fallback_chain_preferred_first_then_fallbacks():
    discovered_agy = [
        {"id": "gemini-4-neon-medium", "label": "Gemini Neon (Medium)", "provider": "agy"},
        {"id": "gemini-4-carbon-medium", "label": "Gemini Carbon (Medium)", "provider": "agy"},
    ]
    chain = quick_agent.build_fallback_chain("nonexistent-model-xyz", discovered_agy, [])
    ids = [m["id"] for m in chain]
    assert ids == ["nonexistent-model-xyz", "gemini-4-neon-medium", "gemini-4-carbon-medium"]


def test_retryable_error_and_summary():
    assert quick_agent.is_retryable_model_error("HTTP 429 rate limit exceeded", 1)
    assert quick_agent.is_retryable_model_error("5-hour usage limit reached", 1)
    assert quick_agent.is_retryable_model_error("unknown model foo", 1)
    assert quick_agent.summarize_error("5-hour usage limit reached") == "quota limit reached"
    assert quick_agent.summarize_error("HTTP 429 Too Many Requests") == "rate limited"
    assert quick_agent.summarize_error("unknown model: foo") == "model unavailable"


def test_state_persistence_and_stale_job_reconciliation(tmp_path):
    state_file = tmp_path / "state.json"
    st = quick_agent.empty_state()
    st["conversationId"] = "conv-123"
    st["selectedModel"] = "gemini-4-carbon-medium"
    st["running"] = True
    st["activePid"] = 999999999  # non-existent PID
    st["activeJobId"] = "job-1"
    st["updatedAt"] = 1.0  # older than grace window
    st["messages"] = [
        {"role": "user", "text": "hello", "streaming": False},
        {"role": "assistant", "text": "partial answer", "streaming": True, "error": False},
    ]
    quick_agent.save_state(state_file, st)

    # Simulate old timestamp so reconcile detects dead PID
    raw = state_file.read_text(encoding="utf-8").replace(f'"updatedAt": {st["updatedAt"]}', '"updatedAt": 1.0')
    state_file.write_text(raw, encoding="utf-8")

    restored = quick_agent.reconcile_state(state_file)
    assert restored["conversationId"] == "conv-123"
    assert restored["selectedModel"] == "gemini-4-carbon-medium"
    assert restored["running"] is False
    assert restored["messages"][-1]["streaming"] is False
    assert restored["messages"][-1]["text"] == "partial answer"

    # Reset via new_chat
    quick_agent.cmd_new_chat(state_file)
    cleared = quick_agent.load_state(state_file)
    assert cleared["conversationId"] == ""
    assert cleared["messages"] == []
    assert cleared["selectedModel"] == "gemini-4-carbon-medium"


def test_start_job_records_voice_and_live_transcript_flags(tmp_path, monkeypatch):
    import argparse

    state_file = tmp_path / "state.json"
    spawned = []

    class DummyProc:
        pid = 424242

    def fake_popen(cmd, **kwargs):
        spawned.append(cmd)
        return DummyProc()

    monkeypatch.setattr(quick_agent.subprocess, "Popen", fake_popen)
    args = argparse.Namespace(
        prompt="Check my GPU temperature",
        model="auto",
        cwd="~",
        timeout=120,
        max_fallbacks=2,
        from_voice=True,
        live_voice=True,
    )
    rc = quick_agent.cmd_start_job(args, state_file)
    assert rc == 0
    assert spawned and "--from-voice" in spawned[0] and "--live-voice" in spawned[0]
    saved = quick_agent.load_state(state_file)
    assert len(saved["messages"]) == 2
    assert saved["messages"][0]["role"] == "user"
    assert saved["messages"][0]["text"] == "Check my GPU temperature"
    assert saved["messages"][0]["fromVoice"] is True
    assert saved["messages"][0]["liveVoice"] is True
