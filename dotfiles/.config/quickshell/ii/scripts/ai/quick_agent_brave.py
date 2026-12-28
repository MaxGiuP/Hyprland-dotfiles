#!/usr/bin/env python3
"""Python client helper connecting Quick Agent & Live Voice to ii-brave-bridge."""

from __future__ import annotations

import json
import os
from pathlib import Path
import socket
from typing import Any
import urllib.parse


def default_socket_path() -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return Path(runtime) / "ii-brave-bridge.sock"


def bridge_call(
    cmd: str,
    args: dict[str, Any] | None = None,
    timeout_s: float = 6.0,
    sock_path: Path | None = None,
) -> dict[str, Any]:
    sp = sock_path or default_socket_path()
    if not sp.exists():
        return {"ok": False, "error": f"Brave bridge socket not found: {sp}"}
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(max(0.8, timeout_s + 1.0))
            s.connect(str(sp))
            req = json.dumps({"cmd": cmd, "args": args or {}, "timeout": timeout_s}, ensure_ascii=False) + "\n"
            s.sendall(req.encode("utf-8"))
            chunks: list[bytes] = []
            while True:
                data = s.recv(65536)
                if not data:
                    break
                chunks.append(data)
                if b"\n" in data:
                    break
        raw = b"".join(chunks).split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
        if not raw:
            return {"ok": False, "error": "Empty response from Brave bridge."}
        parsed = json.loads(raw)
        return parsed if isinstance(parsed, dict) else {"ok": False, "error": "Malformed bridge response."}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def is_bridge_connected(timeout_s: float = 0.5) -> bool:
    res = bridge_call("bridge_status", timeout_s=timeout_s)
    return bool(res.get("ok") and res.get("extension_connected"))


def run_browser_page_action(
    action: str,
    query: str = "",
    text: str = "",
    urls: list[str] | None = None,
    refs: list[int] | None = None,
    tab_id: int | None = None,
    count: int = 1,
    new_tab: bool = False,
    focus_new: bool | None = None,
    submit: bool = False,
    all_matches: bool = False,
    only_profiles: bool = False,
    direction: str = "down",
    amount: str = "normal",
    steps: int = 1,
    media_action: str = "toggle",
    sort_by: str = "metric_desc",
    open_top: bool = False,
    url_pattern: str = "",
    activate_tab: bool = True,
) -> dict[str, Any]:
    """Dispatch a high-level `browser_page` tool call directly to the Brave MV3 extension."""
    act = (action or "").strip().lower().replace("-", "_").replace(" ", "_")
    base_args: dict[str, Any] = {}
    if tab_id is not None and int(tab_id) > 0:
        base_args["tab_id"] = int(tab_id)

    if act == "list_tabs":
        return bridge_call("list_tabs", base_args)
    if act in ("wait_for_load", "wait"):
        return bridge_call("wait_for_load", base_args, timeout_s=12.0)
    if act == "read_page":
        if query:
            base_args["query"] = query
        if only_profiles:
            base_args["only_profiles"] = True
        return bridge_call("read_page", base_args, timeout_s=12.0)
    if act in ("get_links", "links"):
        if query:
            base_args["query"] = query
        if only_profiles:
            base_args["only_profiles"] = True
        if count and count > 1:
            base_args["limit"] = min(60, max(10, int(count)))
        return bridge_call("get_links", base_args, timeout_s=12.0)
    if act in ("crawl_page", "crawl", "scan_page", "scan_all", "find_top_items"):
        base_args["count"] = max(1, min(25, int(count or 3)))
        base_args["sort_by"] = (sort_by or "metric_desc").strip().lower()
        base_args["open_top"] = bool(open_top)
        base_args["activate_tab"] = bool(activate_tab)
        if query:
            base_args["query"] = query
        if url_pattern:
            base_args["url_pattern"] = url_pattern
        if focus_new is not None:
            base_args["focus_new"] = bool(focus_new)
        return bridge_call("crawl_page", base_args, timeout_s=180.0)
    if act in ("open_links_in_tabs", "open_links"):
        if urls:
            base_args["urls"] = [str(u) for u in urls if str(u).strip()]
        if refs:
            base_args["refs"] = [int(r) for r in refs]
        if query:
            base_args["query"] = query
        if only_profiles:
            base_args["only_profiles"] = True
        base_args["count"] = max(1, min(15, int(count or (len(refs or urls or []) or 1))))
        if focus_new is not None:
            base_args["focus_new"] = bool(focus_new)
        return bridge_call("open_links_in_tabs", base_args, timeout_s=10.0)
    if act in ("open_tabs", "open_tab", "new_tab"):
        target_urls = [str(u) for u in (urls or []) if str(u).strip()]
        if not target_urls and query:
            target_urls = [query]
        elif not target_urls and text:
            target_urls = [text]
        base_args["urls"] = target_urls
        if focus_new is not None:
            base_args["focus_new"] = bool(focus_new)
        return bridge_call("open_tabs", base_args, timeout_s=8.0)
    if act in ("close_tabs", "close_tab"):
        if query:
            base_args["query"] = query
        if all_matches:
            base_args["all_matches"] = True
        return bridge_call("close_tabs", base_args)
    if act == "reopen_tab":
        return bridge_call("reopen_tab", base_args)
    if act in ("switch_tab", "activate_tab"):
        if query:
            base_args["query"] = query
        return bridge_call("activate_tab", base_args)
    if act == "detach_tab":
        if query:
            base_args["tab_query"] = query
        return bridge_call("detach_tab", base_args)
    if act == "click":
        if refs:
            base_args["ref"] = int(refs[0])
        if query:
            if query.startswith(("#", ".", "[")) or " > " in query:
                base_args["selector"] = query
            else:
                base_args["query"] = query
        base_args["new_tab"] = bool(new_tab)
        if focus_new is not None:
            base_args["focus_new"] = bool(focus_new)
        return bridge_call("click", base_args, timeout_s=8.0)
    if act in ("type", "type_text"):
        if refs:
            base_args["ref"] = int(refs[0])
        if query:
            base_args["query"] = query
        base_args["text"] = text or ""
        base_args["submit"] = bool(submit)
        return bridge_call("type_text", base_args, timeout_s=8.0)
    if act == "scroll":
        base_args["direction"] = direction or query or "down"
        base_args["amount"] = amount or "normal"
        base_args["steps"] = max(1, min(8, int(steps or 1)))
        if refs:
            base_args["to_ref"] = int(refs[0])
        return bridge_call("scroll", base_args)
    if act == "navigate":
        if urls:
            base_args["url"] = str(urls[0])
        elif query in ("back", "forward", "reload", "duplicate", "pin", "unpin", "mute", "unmute", "zoom_in", "zoom_out", "zoom_reset"):
            base_args["action"] = query
        elif query:
            base_args["url"] = query
        elif text:
            base_args["url"] = text
        return bridge_call("navigate", base_args)
    if act == "media":
        base_args["action"] = media_action or query or "toggle"
        return bridge_call("media", base_args)
    if act == "search_web":
        q = (text or query or "").strip()
        if not q:
            return {"ok": False, "error": "Missing search query."}
        search_url = "https://www.google.com/search?q=" + urllib.parse.quote_plus(q)
        base_args["urls"] = [search_url]
        base_args["focus_new"] = True if focus_new is None else bool(focus_new)
        return bridge_call("open_tabs", base_args)
    if act == "search_history":
        base_args["query"] = query or text or ""
        base_args["limit"] = max(1, min(50, int(count or 15)))
        return bridge_call("search_history", base_args)
    if act == "eval_js":
        base_args["code"] = text or query or ""
        return bridge_call("eval_js", base_args, timeout_s=8.0)

    return {"ok": False, "error": f"Unsupported browser_page action: {action}"}
