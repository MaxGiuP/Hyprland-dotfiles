import asyncio
import base64
import importlib.util
import json
import os
from pathlib import Path
import socket
import struct
import sys
import threading

BRIDGE_PATH = Path.home() / ".local/share/ii-brave-bridge/bridge.py"
AI_DIR = Path.home() / ".config/quickshell/ii/scripts/ai"
sys.path.insert(0, str(AI_DIR))

import quick_agent_brave as qa_brave


def _load_bridge_mod():
    spec = importlib.util.spec_from_file_location("ii_brave_bridge", BRIDGE_PATH)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def _client_masked_frame(payload: bytes, opcode: int = 0x1) -> bytes:
    mask = os.urandom(4)
    hdr = bytearray([0x80 | opcode])
    n = len(payload)
    if n < 126:
        hdr.append(0x80 | n)
    elif n < 65536:
        hdr.append(0x80 | 126)
        hdr.extend(struct.pack("!H", n))
    else:
        hdr.append(0x80 | 127)
        hdr.extend(struct.pack("!Q", n))
    masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
    return bytes(hdr) + mask + masked


def _recv_server_frame(sock: socket.socket) -> str:
    def exact(n: int) -> bytes:
        buf = bytearray()
        while len(buf) < n:
            chunk = sock.recv(n - len(buf))
            if not chunk:
                raise RuntimeError("eof")
            buf.extend(chunk)
        return bytes(buf)

    b0, b1 = exact(2)
    length = b1 & 0x7F
    if length == 126:
        length = struct.unpack("!H", exact(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", exact(8))[0]
    data = exact(length)
    return data.decode("utf-8")


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def test_bridge_origin_check_large_payload_and_rpc_roundtrip(tmp_path):
    mod = _load_bridge_mod()
    port = _free_port()
    sock_path = tmp_path / "test-bridge.sock"
    ext_origin = "chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    srv = mod.BraveBridgeServer(sock_path=sock_path, ws_port=port, expected_origin=ext_origin)

    loop_holder = {}
    ready = threading.Event()

    def run_srv():
        async def runner():
            loop_holder["loop"] = asyncio.get_running_loop()
            ready.set()
            await srv.run()

        asyncio.run(runner())

    t = threading.Thread(target=run_srv, daemon=True)
    t.start()
    assert ready.wait(timeout=3.0)

    import time
    for _ in range(30):
        if sock_path.exists():
            break
        time.sleep(0.05)
    assert sock_path.exists()

    try:
        # 1. Evil origin must be rejected with HTTP 403
        with socket.create_connection(("127.0.0.1", port), timeout=2.0) as bad_s:
            key = base64.b64encode(os.urandom(16)).decode("ascii")
            bad_s.sendall(
                (
                    f"GET /ws HTTP/1.1\r\n"
                    f"Host: 127.0.0.1:{port}\r\n"
                    f"Upgrade: websocket\r\n"
                    f"Connection: Upgrade\r\n"
                    f"Origin: https://evil.example\r\n"
                    f"Sec-WebSocket-Key: {key}\r\n"
                    f"Sec-WebSocket-Version: 13\r\n\r\n"
                ).encode("ascii")
            )
            resp = bad_s.recv(4096)
            assert b"403 Forbidden" in resp, resp

        # 2. Valid extension origin upgrades with 101 and supports >70 KB RPC payloads
        with socket.create_connection(("127.0.0.1", port), timeout=3.0) as ws_s:
            key = base64.b64encode(os.urandom(16)).decode("ascii")
            ws_s.sendall(
                (
                    f"GET /ws HTTP/1.1\r\n"
                    f"Host: 127.0.0.1:{port}\r\n"
                    f"Upgrade: websocket\r\n"
                    f"Connection: Upgrade\r\n"
                    f"Origin: {ext_origin}\r\n"
                    f"Sec-WebSocket-Key: {key}\r\n"
                    f"Sec-WebSocket-Version: 13\r\n\r\n"
                ).encode("ascii")
            )
            hdr = ws_s.recv(4096)
            assert b"101 Switching Protocols" in hdr, hdr

            big_text = "x" * 72_000
            seen_cmds = []

            def fake_ext():
                for _ in range(7):
                    raw_msg = _recv_server_frame(ws_s)
                    req = json.loads(raw_msg)
                    cmd = req["cmd"]
                    seen_cmds.append(cmd)
                    if cmd == "read_page":
                        res = {"text_excerpt": big_text, "links": [{"ref": 1, "href": "https://iana.org"}]}
                    elif cmd == "list_tabs":
                        res = {"tabs": [{"tab_id": 1, "title": "Example"}]}
                    else:
                        res = {"cmd": cmd, "ok": True, "args": req.get("args")}
                    ws_s.sendall(_client_masked_frame(json.dumps({"id": req["id"], "ok": True, "result": res}).encode("utf-8")))

            ext_thread = threading.Thread(target=fake_ext, daemon=True)
            ext_thread.start()

            st = qa_brave.bridge_call("bridge_status", sock_path=sock_path)
            assert st["ok"] is True and st["extension_connected"] is True

            assert qa_brave.bridge_call("list_tabs", sock_path=sock_path)["result"]["tabs"][0]["tab_id"] == 1
            assert qa_brave.bridge_call("open_tabs", {"urls": ["https://example.com"]}, sock_path=sock_path)["ok"] is True
            assert qa_brave.bridge_call("close_tabs", {"query": "example"}, sock_path=sock_path)["ok"] is True
            assert qa_brave.bridge_call("open_links_in_tabs", {"refs": [1]}, sock_path=sock_path)["ok"] is True
            assert qa_brave.bridge_call("click", {"ref": 1}, sock_path=sock_path)["ok"] is True
            assert qa_brave.bridge_call("type_text", {"text": "hello"}, sock_path=sock_path)["ok"] is True
            rp = qa_brave.bridge_call("read_page", sock_path=sock_path)
            assert rp["ok"] is True and len(rp["result"]["text_excerpt"]) == 72_000
            ext_thread.join(timeout=3.0)
            assert seen_cmds == ["list_tabs", "open_tabs", "close_tabs", "open_links_in_tabs", "click", "type_text", "read_page"]
    finally:
        loop_holder["loop"].call_soon_threadsafe(srv.stop_event.set)
        t.join(timeout=3.0)


def test_bridge_long_crawl_timeout_and_forwarding(tmp_path):
    mod = _load_bridge_mod()
    port = _free_port()
    sock_path = tmp_path / "test-crawl-bridge.sock"
    ext_origin = "chrome-extension://bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    srv = mod.BraveBridgeServer(sock_path=sock_path, ws_port=port, expected_origin=ext_origin)

    loop_holder = {}
    ready = threading.Event()

    def run_srv():
        async def runner():
            loop_holder["loop"] = asyncio.get_running_loop()
            ready.set()
            await srv.run()

        asyncio.run(runner())

    t = threading.Thread(target=run_srv, daemon=True)
    t.start()
    assert ready.wait(timeout=3.0)

    import time
    for _ in range(30):
        if sock_path.exists():
            break
        time.sleep(0.05)
    assert sock_path.exists()

    try:
        # Verify call_extension clamp allows >30s timeouts without cutting off large crawls
        import inspect
        src = inspect.getsource(mod.BraveBridgeServer.call_extension)
        assert "240.0" in src and "min(30.0" not in src

        with socket.create_connection(("127.0.0.1", port), timeout=3.0) as ws_s:
            key = base64.b64encode(os.urandom(16)).decode("ascii")
            ws_s.sendall(
                (
                    f"GET /ws HTTP/1.1\r\n"
                    f"Host: 127.0.0.1:{port}\r\n"
                    f"Upgrade: websocket\r\n"
                    f"Connection: Upgrade\r\n"
                    f"Origin: {ext_origin}\r\n"
                    f"Sec-WebSocket-Key: {key}\r\n"
                    f"Sec-WebSocket-Version: 13\r\n\r\n"
                ).encode("ascii")
            )
            assert b"101 Switching Protocols" in ws_s.recv(4096)

            seen = []

            def fake_ext():
                for _ in range(2):
                    req = json.loads(_recv_server_frame(ws_s))
                    seen.append(req)
                    res = {
                        "total_unique_items_scanned": 120,
                        "top_items": [{"href": "https://instagram.com/u/reel/abc/", "metric_value": 581000}],
                    } if req["cmd"] == "crawl_page" else {"dom": {"ready_state": "complete"}}
                    ws_s.sendall(_client_masked_frame(json.dumps({"id": req["id"], "ok": True, "result": res}).encode("utf-8")))

            ext_thread = threading.Thread(target=fake_ext, daemon=True)
            ext_thread.start()

            r_wait = qa_brave.bridge_call("wait_for_load", {"tab_id": 42}, timeout_s=12.0, sock_path=sock_path)
            assert r_wait["ok"] is True
            r_crawl = qa_brave.bridge_call(
                "crawl_page",
                {"tab_id": 42, "count": 3, "sort_by": "metric_desc", "open_top": True, "url_pattern": "/reel/"},
                timeout_s=180.0,
                sock_path=sock_path,
            )
            assert r_crawl["ok"] is True and r_crawl["result"]["total_unique_items_scanned"] == 120
            ext_thread.join(timeout=3.0)
            assert seen[0]["cmd"] == "wait_for_load"
            assert seen[1]["cmd"] == "crawl_page"
            assert seen[1]["args"]["sort_by"] == "metric_desc"
            assert seen[1]["args"]["open_top"] is True
            assert seen[1]["args"]["url_pattern"] == "/reel/"
    finally:
        loop_holder["loop"].call_soon_threadsafe(srv.stop_event.set)
        t.join(timeout=3.0)


def test_run_browser_page_action_wires_crawl_and_wait(monkeypatch):
    calls = []

    def fake_call(cmd, args=None, timeout_s=6.0, sock_path=None):
        calls.append((cmd, args or {}, timeout_s))
        return {"ok": True}

    monkeypatch.setattr(qa_brave, "bridge_call", fake_call)
    qa_brave.run_browser_page_action("wait_for_load", tab_id=7)
    qa_brave.run_browser_page_action(
        "crawl_page",
        tab_id=7,
        count=3,
        sort_by="metric_desc",
        open_top=True,
        url_pattern="/reel/",
        query="workout",
        activate_tab=False,
    )
    assert calls[0][0] == "wait_for_load"
    assert calls[0][1]["tab_id"] == 7
    assert calls[1][0] == "crawl_page"
    assert calls[1][2] == 180.0
    assert calls[1][1] == {
        "tab_id": 7,
        "count": 3,
        "sort_by": "metric_desc",
        "open_top": True,
        "activate_tab": False,
        "query": "workout",
        "url_pattern": "/reel/",
    }


def test_extension_metric_parser_and_syntax():
    import shutil
    import subprocess

    node = shutil.which("node")
    assert node is not None, "node is required to validate background.js syntax and metric parsing"
    bg_path = Path.home() / ".local/share/ii-brave-bridge/extension/background.js"

    # Syntax check entire MV3 service worker
    chk = subprocess.run([node, "--check", str(bg_path)], capture_output=True, text=True, check=False)
    assert chk.returncode == 0, chk.stderr

    # Extract and test parseNumWithSuffix + parseMetricFromCard directly from background.js
    js_src = bg_path.read_text(encoding="utf-8")
    start = js_src.index("  function parseNumWithSuffix(")
    end = js_src.index("  function matchesTarget(")
    fn_block = js_src[start:end]

    harness = f"""
{fn_block}
const cases = [
  ['581K', '', '', 581000],
  ['46,3K', '', '', 46300],
  ['60.500', '', '', 60500],
  ['5.058', '', '', 5058],
  ['5058', '', '', 5058],
  ['1,2 mln', '', '', 1200000],
  ['46,3 mila', '', '', 46300],
  ['1,5 Mio. Aufrufe', '', '', 1500000],
  ['12:34', '', '', null],
  ['0:15\\n60.5K views • 2 years ago', '', '', 60500],
  ['', 'Video title • 1,2M visualizzazioni', '', 1200000],
  ['', '', '£24.99', 24.99],
];
for (const [text, aria, card, expected] of cases) {{
  const res = parseMetricFromCard(null, text, aria, card);
  if (res.metric_value !== expected) {{
    console.error('FAIL:', JSON.stringify({{text, aria, card, expected, got: res}}));
    process.exit(1);
  }}
}}
console.log('METRIC_PARSER_OK');
"""
    res = subprocess.run([node, "-e", harness], capture_output=True, text=True, check=False)
    assert res.returncode == 0 and "METRIC_PARSER_OK" in res.stdout, res.stderr + res.stdout


def test_virtualized_dom_accumulation_and_ranking():
    import shutil
    import subprocess

    node = shutil.which("node")
    assert node is not None, "node is required to test virtualized DOM crawling logic"
    bg_path = Path.home() / ".local/share/ii-brave-bridge/extension/background.js"
    js_src = bg_path.read_text(encoding="utf-8")

    # Extract the real domExtractCrawlBatch function from background.js
    start = js_src.index("function domExtractCrawlBatch(opts) {")
    end = js_src.index("// ---------------------------------------------------------------------------\n// RPC Command Dispatcher")
    fn_block = js_src[start:end]

    harness = f"""
const totalItems = 150;
const specialMetrics = new Map([
  [1, '581K'],
  [5, '46,3K'],
  [18, '51,9K'],
  [105, '60,5K'],
]);

function makeAnchor(idx) {{
  const metric = specialMetrics.get(idx) || String(1000 + idx * 17);
  const href = `https://www.instagram.com/creator/reel/CODE_${{idx}}/`;
  return {{
    getAttribute(name) {{ return name === 'href' ? href : ''; }},
    getBoundingClientRect() {{ return {{ width: 200, height: 320 }}; }},
    innerText: metric,
    querySelector() {{ return null; }},
    querySelectorAll() {{ return []; }},
    parentElement: null,
  }};
}}

let currentWindow = [];
global.location = {{
  href: 'https://www.instagram.com/creator/reels/',
  hostname: 'www.instagram.com',
  pathname: '/creator/reels/',
}};
global.window = {{
  innerHeight: 900,
  scrollY: 0,
  getComputedStyle() {{ return {{ display: 'block', visibility: 'visible', opacity: '1' }}; }},
}};
global.document = {{
  visibilityState: 'visible',
  body: {{ scrollHeight: 5000 }},
  scrollingElement: {{ scrollHeight: 5000, scrollTop: 0 }},
  documentElement: {{ scrollHeight: 5000, scrollTop: 0 }},
  querySelectorAll(sel) {{
    if (sel === 'a[href]') return currentWindow;
    return [];
  }},
}};

{fn_block}

// Simulate 10 virtualized scroll windows (earlier batches unmount from DOM)
const itemsMap = new Map();
let nextOrder = 1;
for (let w = 0; w < 10; w++) {{
  const lo = Math.max(1, w * 15 - 15);
  const hi = Math.min(totalItems, (w + 1) * 15);
  currentWindow = [];
  for (let i = lo; i <= hi; i++) currentWindow.push(makeAnchor(i));
  const batch = domExtractCrawlBatch({{ url_pattern: '' }});
  for (const it of batch.items) {{
    if (!itemsMap.has(it.key)) {{
      itemsMap.set(it.key, {{
        order_index: nextOrder++,
        href: it.href,
        metric_value: it.metric_value,
        metric_raw: it.metric_raw,
      }});
    }}
  }}
}}

if (itemsMap.size !== 150) {{
  console.error('EXPECTED 150 unique items, got', itemsMap.size);
  process.exit(1);
}}
const ranked = Array.from(itemsMap.values()).sort((a, b) => (b.metric_value ?? -1) - (a.metric_value ?? -1));
const top3 = ranked.slice(0, 3).map((x) => x.metric_value);
if (JSON.stringify(top3) !== JSON.stringify([581000, 60500, 51900])) {{
  console.error('WRONG TOP 3:', top3);
  process.exit(1);
}}
console.log('VIRTUALIZED_ACCUMULATION_OK');
"""
    res = subprocess.run([node, "-e", harness], capture_output=True, text=True, check=False)
    assert res.returncode == 0 and "VIRTUALIZED_ACCUMULATION_OK" in res.stdout, res.stderr + res.stdout


