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


def test_smart_4_tier_auto_model_routing_and_chains():
    all_agy = [
        {"id": "gemini-helium-low", "label": "Gemini Helium (Low)", "provider": "agy"},
        {"id": "gemini-helium-medium", "label": "Gemini Helium (Medium)", "provider": "agy"},
        {"id": "gemini-helium-high", "label": "Gemini Helium (High)", "provider": "agy"},
        {"id": "gemini-4-hydrogen-low", "label": "Gemini Hydrogen (Low)", "provider": "agy"},
        {"id": "gemini-4-neon-low", "label": "Gemini Neon (Low)", "provider": "agy"},
        {"id": "gemini-4-neon-medium", "label": "Gemini Neon (Medium)", "provider": "agy"},
        {"id": "gemini-4-neon-high", "label": "Gemini Neon (High)", "provider": "agy"},
        {"id": "gemini-4-carbon-low", "label": "Gemini Carbon (Low)", "provider": "agy"},
        {"id": "gemini-4-carbon-medium", "label": "Gemini Carbon (Medium)", "provider": "agy"},
        {"id": "gemini-4-carbon-high", "label": "Gemini Carbon (High)", "provider": "agy"},
        {"id": "claude-sonnet-5-5-medium", "label": "Claude Sonnet 5.5 (Medium)", "provider": "agy"},
        {"id": "claude-opus-5-5-high", "label": "Claude Opus 5.5 (High)", "provider": "agy"},
    ]

    # 1. Basic questions -> Helium Low
    for basic_q in (
        "Hey, how are you?",
        "What is the capital of Italy?",
        "How do you say frequency inverter in German?",
        "What is 15 percent of 340?",
        "Why do leaves change color in autumn?",
    ):
        tier, _ = quick_agent.route_auto_tier(basic_q, allow_jev_network=False)
        assert tier == "basic", f"Expected basic tier for {basic_q!r}, got {tier}"
        chain_no_api = quick_agent.build_fallback_chain("auto", all_agy, [], auto_tier=tier, has_gemini_api=False)
        assert chain_no_api[0]["id"] == "gemini-helium-low"
        chain_with_api = quick_agent.build_fallback_chain("auto", all_agy, [], auto_tier=tier, has_gemini_api=True)
        assert chain_with_api[0]["id"] == "gemini-api:gemini-3.5-flash-lite"
        assert chain_with_api[1]["id"] == "gemini-helium-low"

    # 2. Routine local/system checks -> Neon Low
    tier_std, _ = quick_agent.route_auto_tier("Check my CPU, RAM, and disk space usage", allow_jev_network=False)
    assert tier_std == "standard"
    chain_std = quick_agent.build_fallback_chain("auto", all_agy, [], auto_tier=tier_std)
    assert chain_std[0]["id"] == "gemini-4-neon-low"

    # 3. Coding / config edits / clinical differentials -> Neon Medium
    for coding_q in (
        "Edit VoiceAgentPage.qml and write a pytest unit test for the new button",
        "Give me the pathophysiology and differential diagnosis of acute pulmonary embolism",
    ):
        tier_cod, _ = quick_agent.route_auto_tier(coding_q, allow_jev_network=False)
        assert tier_cod == "coding", f"Expected coding tier for {coding_q!r}, got {tier_cod}"
        chain_cod = quick_agent.build_fallback_chain("auto", all_agy, [], auto_tier=tier_cod)
        assert chain_cod[0]["id"] == "gemini-4-neon-medium"

    # 4. Deep debugging / architecture / kernel patches -> Neon High / Carbon High
    tier_deep, _ = quick_agent.route_auto_tier(
        "Find the root cause of the race condition and invent a patch across our multi-file architecture",
        allow_jev_network=False,
    )
    assert tier_deep == "deep"
    chain_deep = quick_agent.build_fallback_chain("auto", all_agy, [], auto_tier=tier_deep)
    assert chain_deep[0]["id"] == "gemini-4-neon-high"
    assert chain_deep[1]["id"] == "gemini-4-carbon-high"


def test_discover_models_cached_avoids_repeated_agy_spawns(tmp_path, monkeypatch):
    cache_file = tmp_path / "models_cache.json"
    calls = {"agy": 0, "ollama": 0}

    def fake_agy(_bin, timeout=6.0):
        calls["agy"] += 1
        return [{"id": "gemini-helium-low", "label": "Gemini Helium (Low)", "provider": "agy"}]

    def fake_ollama(timeout=1.0):
        calls["ollama"] += 1
        return []

    monkeypatch.setattr(quick_agent, "list_agy_models", fake_agy)
    monkeypatch.setattr(quick_agent, "list_ollama_models", fake_ollama)

    m1, _ = quick_agent.discover_models_cached("/usr/bin/agy", force_refresh=False, cache_path=cache_file)
    m2, _ = quick_agent.discover_models_cached("/usr/bin/agy", force_refresh=False, cache_path=cache_file)
    assert m1 == m2
    assert calls["agy"] == 1
    assert calls["ollama"] == 1
