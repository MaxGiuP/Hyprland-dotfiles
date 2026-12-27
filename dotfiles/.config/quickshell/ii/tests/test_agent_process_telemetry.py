"""Unit and integration tests for agent_process_telemetry.py."""

from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import time

SCRIPT_PATH = Path(__file__).resolve().parents[1] / "scripts/desktop_expansion/agent_process_telemetry.py"
spec = importlib.util.spec_from_file_location("agent_process_telemetry", SCRIPT_PATH)
assert spec is not None and spec.loader is not None
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def _write_transcript(tmp_path: Path, entries: list[dict]) -> Path:
    tr = tmp_path / ".system_generated/logs/transcript.jsonl"
    tr.parent.mkdir(parents=True, exist_ok=True)
    tr.write_text("\n".join(json.dumps(e) for e in entries) + "\n", encoding="utf-8")
    return tr


def test_working_agent_early_step_not_nearly_finished(tmp_path: Path):
    now = time.time()
    tr = _write_transcript(
        tmp_path,
        [
            {"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"},
            {
                "type": "PLANNER_RESPONSE",
                "status": "DONE",
                "model": "gemini-4-carbon-high",
                "created_at": "2026-12-22T02:30:05Z",
                "tool_calls": [
                    {
                        "name": "update_steps",
                        "args": {
                            "steps": json.dumps(
                                [
                                    {"status": "in_progress", "title": "Inspect codebase"},
                                    {"status": "pending", "title": "Implement UI"},
                                    {"status": "pending", "title": "Run tests"},
                                    {"status": "pending", "title": "Reload and push"},
                                ]
                            )
                        },
                    },
                    {"name": "read_file", "args": {"Path": '"/home/linmax/foo.qml"'}},
                ],
            },
        ],
    )
    res = mod.analyze_brain_transcript("11111111-2222-3333-4444-555555555555", tr, now, has_live_owner=True)
    assert res is not None
    assert res["state"] == "working"
    assert res["stepText"] == "0/4"
    assert res["nearlyFinished"] is False
    assert res["statusText"] == "Reading foo.qml"
    assert res["model"] == "Carbon High"
    assert res["turnElapsedSec"] > 0


def test_working_agent_final_step_marks_nearly_finished(tmp_path: Path):
    now = time.time()
    tr = _write_transcript(
        tmp_path,
        [
            {"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:35:00Z"},
            {
                "type": "PLANNER_RESPONSE",
                "status": "DONE",
                "model": "gemini-4-neon-medium",
                "created_at": "2026-12-22T02:37:00Z",
                "tool_calls": [
                    {
                        "name": "update_steps",
                        "args": {
                            "steps": [
                                {"status": "done", "title": "Inspect codebase"},
                                {"status": "done", "title": "Implement UI"},
                                {"status": "done", "title": "Run tests"},
                                {"status": "in_progress", "title": "Reload and push"},
                            ]
                        },
                    },
                    {"name": "run_command", "args": {"toolSummary": "Reload shell and push"}},
                ],
            },
        ],
    )
    res = mod.analyze_brain_transcript("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", tr, now, has_live_owner=True)
    assert res is not None
    assert res["state"] == "working"
    assert res["stepText"] == "3/4"
    assert res["nearlyFinished"] is True
    assert res["progress"] >= 0.85
    assert res["statusText"] == "Running: Reload shell and push"


def test_finished_and_canceled_turns_are_waiting(tmp_path: Path):
    now = time.time()
    tr_done = _write_transcript(
        tmp_path / "done",
        [
            {"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"},
            {"type": "PLANNER_RESPONSE", "status": "DONE", "created_at": "2026-12-22T02:31:00Z", "tool_calls": [], "content": "All set."},
        ],
    )
    res_done = mod.analyze_brain_transcript("12345678-1234-1234-1234-1234567890ab", tr_done, now, has_live_owner=True)
    assert res_done is not None
    assert res_done["state"] == "waiting"
    assert res_done["nearlyFinished"] is False

    tr_cancel = _write_transcript(
        tmp_path / "cancel",
        [
            {"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"},
            {"type": "GENERIC", "status": "CANCELED", "created_at": "2026-12-22T02:30:10Z", "tool_calls": []},
        ],
    )
    res_cancel = mod.analyze_brain_transcript("87654321-1234-1234-1234-1234567890ab", tr_cancel, now, has_live_owner=True)
    assert res_cancel is not None
    assert res_cancel["state"] == "waiting"
    assert res_cancel["statusText"] == "Canceled"


def test_live_collect_schema():
    payload = mod.collect()
    assert "summary" in payload and "agents" in payload and "processes" in payload
    summary = payload["summary"]
    assert summary["totalProcesses"] > 0
    assert summary["totalAgents"] >= summary["workingAgents"] >= 0
    assert isinstance(payload["agents"], list)
    assert isinstance(payload["processes"], list)
    # Voice call transport daemon/attach bridges must never be counted as working coding agents
    assert not any(str(a.get("id", "")).startswith("gemini-live:") for a in payload["agents"])


def test_transcript_extracts_task_summary_steps_and_verbose_log(tmp_path: Path):
    now = time.time()
    tr = _write_transcript(
        tmp_path,
        [
            {
                "type": "USER_INPUT",
                "status": "DONE",
                "created_at": "2026-12-22T18:10:00Z",
                "content": "<USER_REQUEST>\nFix audio scene switching in Quickshell sidebar\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\ntime\n</ADDITIONAL_METADATA>",
            },
            {
                "type": "PLANNER_RESPONSE",
                "status": "DONE",
                "model": "gemini-4-carbon-high",
                "created_at": "2026-12-22T18:10:04Z",
                "thinking": "Inspect AudioScenes.qml and check where profile switching drops sink state.",
                "tool_calls": [
                    {
                        "name": "update_steps",
                        "args": {
                            "steps": [
                                {"status": "done", "title": "Inspect AudioScenes service"},
                                {"status": "in_progress", "title": "Patch sink switching"},
                                {"status": "pending", "title": "Run pytest suite"},
                            ]
                        },
                    },
                    {"name": "read_file", "args": {"Path": "/home/linmax/.config/quickshell/ii/services/AudioScenes.qml"}},
                ],
            },
            {
                "type": "PLANNER_RESPONSE",
                "status": "DONE",
                "model": "gemini-4-carbon-high",
                "created_at": "2026-12-22T18:10:12Z",
                "thinking": "Found stale sink name lookup; applying patch and running tests.",
                "tool_calls": [
                    {"name": "edit_file", "args": {"Path": "/home/linmax/.config/quickshell/ii/services/AudioScenes.qml"}},
                    {"name": "run_command", "args": {"toolSummary": "Run audio scenes tests", "CommandLine": "pytest -q"}},
                ],
            },
        ],
    )
    res = mod.analyze_brain_transcript("99999999-2222-3333-4444-555555555555", tr, now, has_live_owner=True)
    assert res is not None
    assert res["taskSummary"] == "Fix audio scene switching in Quickshell sidebar"
    assert res["toolCount"] == 4
    assert len(res["steps"]) == 3
    assert res["steps"][0] == {"status": "done", "title": "Inspect AudioScenes service"}
    assert res["steps"][1] == {"status": "in_progress", "title": "Patch sink switching"}
    joined_verbose = "\n".join(res["verboseLog"])
    assert "Reading AudioScenes.qml" in joined_verbose
    assert "Editing AudioScenes.qml" in joined_verbose
    assert "Running: Run audio scenes tests" in joined_verbose
    assert "Inspect AudioScenes.qml" in joined_verbose


def test_live_spawned_ancestor_tagging():
    assert mod.is_spawned_by_live([106024, 101770, 1254, 1], {101770}) is True
    assert mod.is_spawned_by_live([62496, 17279, 1], {101770}) is False

