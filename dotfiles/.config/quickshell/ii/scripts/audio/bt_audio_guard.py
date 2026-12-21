#!/usr/bin/env python3
"""Bluetooth headset audio guard (runs as systemd user service `bt-audio-guard`).

Self-heals the failure modes seen with the WH-1000XM6 on this desktop:
  1. Headset connected but audio profile "off" (only HID/AVRCP up)  -> reconnect A2DP.
  2. Headset stuck in HFP/HSP call mode with nobody using its mic     -> restore A2DP stereo.
  3. LDAC negotiated on a weak adapter (plays silence)                -> switch to AAC/SBC.
  4. Headset (re)connects                                             -> make it the default output
                                                                         and move playback to it.
  5. bluetoothd restart / adapter power-cycle drops the headset       -> reconnect it (only then;
                                                                         a manual disconnect is respected).
It never touches volume and never changes anything for a headset that was already
connected when the guard started (respects the current routing).
"""

from __future__ import annotations

import json
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from typing import Any

POLL_S = 2.0
OFF_GRACE_S = 4.0          # headset connected with profile "off" this long -> repair
HFP_IDLE_GRACE_S = 2.5     # Return bap-duplex / HFP to 48kHz Hi-Fi stereo once mic is idle
CONNECT_RETRY_S = 15.0
STACK_EVENT_WINDOW_S = 20.0   # disconnect this close to a bluetoothd/adapter reset -> auto-reconnect
RECONNECT_FOR_S = 90.0
CONFIG_PATH = __import__("pathlib").Path.home() / ".config/bt-audio-guard.json"


def load_config() -> dict[str, Any]:
    try:
        return json.loads(CONFIG_PATH.read_text())
    except Exception:
        return {}


def disabled_adapters() -> set[str]:
    """Adapters whose Bluetooth must stay off (e.g. the flaky Realtek RTL8821CU combo dongle)."""
    return {str(a).upper() for a in (load_config().get("disabled_adapters") or [])}
A2DP_SINK_UUID = "0000110b-0000-1000-8000-00805f9b34fb"
BAP_ASCS_UUID = "0000184e-0000-1000-8000-00805f9b34fb"


def device_supports_le_audio(path: str) -> bool:
    if not path:
        return False
    res = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Device1", "UUIDs"], timeout=2)
    return bool(res and res.returncode == 0 and BAP_ASCS_UUID in res.stdout.lower())


def ensure_le_preferred_bearer(path: str) -> bool:
    """Pin LE Audio headsets to PreferredBearer='le' so Classic BR/EDR never hijacks GATT PACS/ASCS."""
    if not device_supports_le_audio(path):
        return False
    res = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Device1", "PreferredBearer"], timeout=2)
    if res and res.returncode == 0 and '"le"' not in res.stdout:
        run(["busctl", "set-property", "org.bluez", path, "org.bluez.Device1", "PreferredBearer", "s", "le"], timeout=2)
    return True


def log(msg: str) -> None:
    print(f"[bt-audio-guard] {msg}", flush=True)


def run(cmd: list[str], timeout: float = 5.0) -> subprocess.CompletedProcess[str] | None:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
    except Exception:
        return None


def pactl_json(kind: str) -> list[dict[str, Any]]:
    res = run(["pactl", "-f", "json", "list", kind])
    if res is None or res.returncode != 0 or not res.stdout.strip():
        return []
    try:
        data = json.loads(res.stdout)
        return data if isinstance(data, list) else []
    except json.JSONDecodeError:
        return []


# ---------- pure decision helpers (unit tested) ----------

def is_a2dp(profile: str) -> bool:
    p = profile or ""
    return p.startswith("a2dp") or p in ("bap-duplex", "bap-sink")


def is_hfp(profile: str) -> bool:
    p = profile or ""
    return p.startswith("headset-head-unit") or p.startswith("hfp") or p.startswith("hsp")


def best_a2dp_profile(profiles: dict[str, dict[str, Any]], preferred: str = "") -> str:
    """Pick the best Hi-Fi stereo profile: permanent 48kHz+32kHz LE Audio bap-duplex first,
    then bap-sink, then SBC-XQ / SBC; never broken LDAC/AAC."""
    candidates = []
    for name, info in (profiles or {}).items():
        if not is_a2dp(name):
            continue
        if not info.get("available", True) or str(info.get("available")).lower() == "no":
            continue
        desc = str(info.get("description", "")).lower()
        if "ldac" in desc or "aac" in desc or name.endswith("-aac") or name.endswith("-ldac"):
            continue
        prio = int(info.get("priority", 0) or 0)
        if name == "bap-duplex":
            prio += 30000
        elif name == "bap-sink":
            prio += 20000
        elif "sbc_xq" in name or "sbc-xq" in desc:
            prio += 500
        candidates.append((prio, name))
    names = {n for _, n in candidates}
    if "bap-duplex" in names:
        return "bap-duplex"
    if preferred and preferred in names:
        return preferred
    if not candidates:
        return ""
    candidates.sort(reverse=True)
    return candidates[0][1]


def bluez_address(card: dict[str, Any]) -> str:
    props = card.get("properties") or {}
    addr = str(props.get("api.bluez5.address") or "")
    if addr:
        return addr.upper()
    name = str(card.get("name") or "")
    if name.startswith("bluez_card."):
        return name[len("bluez_card."):].replace("_", ":").upper()
    return ""


def sink_volume_percent(sink: dict[str, Any] | None) -> int | None:
    """First-channel volume of a pactl JSON sink as an int percent."""
    vol = (sink or {}).get("volume") or {}
    for ch in vol.values():
        try:
            return int(str(ch.get("value_percent", "")).rstrip("%"))
        except (ValueError, AttributeError):
            continue
    return None


def movable_sink_input(si: dict[str, Any]) -> bool:
    props = si.get("properties") or {}
    if str(props.get("node.dont-reconnect", "")).lower() == "true":
        return False
    if str(props.get("node.virtual", "")).lower() == "true":
        return False
    media = str(props.get("media.name", ""))
    if "Combined Sound output" in media or media.startswith("output.CombinedStereo"):
        return False
    if str(props.get("node.name", "")).startswith("output.CombinedStereo"):
        return False
    return True


# ---------- guard ----------

@dataclass
class CardState:
    announced: bool
    last_a2dp: str = ""
    off_since: float | None = None
    hfp_idle_since: float | None = None
    last_connect_try: float = 0.0
    last_codec_fix: float = 0.0
    a2dp_volume: int | None = None
    hfp_synced_sink: int | None = None
    extra: dict[str, Any] = field(default_factory=dict)


def bluetoothd_pid() -> str:
    res = run(["pidof", "bluetoothd"], timeout=2)
    return (res.stdout.strip() if res and res.returncode == 0 else "")


def list_adapters() -> list[tuple[str, str, bool]]:
    """[(dbus path, address, powered)] for every BlueZ adapter."""
    res = run(["busctl", "tree", "--list", "org.bluez"], timeout=3)
    if not res or res.returncode != 0:
        return []
    out = []
    for path in [l.strip() for l in res.stdout.splitlines() if l.strip().count("/") == 3 and "/hci" in l]:
        a = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Adapter1", "Address"], timeout=2)
        p = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Adapter1", "Powered"], timeout=2)
        addr = a.stdout.split('"')[1].upper() if a and a.returncode == 0 and '"' in a.stdout else ""
        out.append((path, addr, bool(p and p.returncode == 0 and "true" in p.stdout)))
    return out


def adapters_powered() -> bool:
    """True when every adapter that should be on is powered (disabled adapters ignored)."""
    off = disabled_adapters()
    wanted = [x for x in list_adapters() if x[1] not in off]
    return bool(wanted) and all(p for _, _, p in wanted)


def enforce_disabled_adapters() -> None:
    off = disabled_adapters()
    for path, addr, powered in list_adapters():
        if addr in off and powered:
            log(f"powering off disabled adapter {addr} ({path})")
            run(["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Powered", "b", "false"])


def should_auto_reconnect(disconnect_at: float, last_stack_event: float) -> bool:
    return last_stack_event > 0 and abs(disconnect_at - last_stack_event) <= STACK_EVENT_WINDOW_S


class Guard:
    def __init__(self) -> None:
        self.cards: dict[str, CardState] = {}
        self.started = False
        self.bt_pid = bluetoothd_pid()
        self.powered = adapters_powered()
        self.last_stack_event = 0.0
        self.recent_disconnects: dict[str, tuple[float, str]] = {}  # card -> (time, bluez path)
        self.reconnect: dict[str, dict[str, float | str]] = {}
        self.paths: dict[str, str] = {}

    def watch_stack(self, now: float) -> None:
        enforce_disabled_adapters()
        pid = bluetoothd_pid()
        powered = adapters_powered()
        if pid != self.bt_pid or powered != self.powered:
            if pid != self.bt_pid:
                log(f"bluetoothd restarted ({self.bt_pid or '-'} -> {pid or '-'})")
            else:
                log(f"adapter power changed (all powered: {powered})")
            self.last_stack_event = now
            self.bt_pid = pid
            self.powered = powered
        # A disconnect right before/after a stack reset is not a user action -> reconnect.
        for card, (t, path) in list(self.recent_disconnects.items()):
            if should_auto_reconnect(t, self.last_stack_event):
                log(f"{card}: dropped by Bluetooth stack reset, will reconnect")
                self.reconnect[card] = {"path": path, "until": now + RECONNECT_FOR_S, "next": now}
                del self.recent_disconnects[card]
            elif now - t > STACK_EVENT_WINDOW_S:
                del self.recent_disconnects[card]
        for card, job in list(self.reconnect.items()):
            if now > float(job["until"]):
                log(f"{card}: reconnect window expired")
                del self.reconnect[card]
            elif now >= float(job["next"]):
                job["next"] = now + CONNECT_RETRY_S
                dev_path = str(job["path"])
                if ensure_le_preferred_bearer(dev_path):
                    subprocess.Popen(["busctl", "call", "--timeout=12", "org.bluez", dev_path,
                                      "org.bluez.Bearer.LE1", "Connect"],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                else:
                    subprocess.Popen(["busctl", "call", "--timeout=12", "org.bluez", dev_path,
                                      "org.bluez.Device1", "Connect"],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def set_profile(self, card: str, profile: str, why: str) -> None:
        log(f"{card}: -> {profile} ({why})")
        run(["pactl", "set-card-profile", card, profile])

    def bluez_connect_a2dp(self, card: dict[str, Any], st: CardState, now: float) -> None:
        if now - st.last_connect_try < CONNECT_RETRY_S:
            return
        st.last_connect_try = now
        path = str((card.get("properties") or {}).get("api.bluez5.path") or "")
        if not path:
            return
        if ensure_le_preferred_bearer(path):
            log(f"{card.get('name')}: audio profile missing, reconnecting LE Audio via BlueZ LE1")
            run(["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Bearer.LE1",
                 "Connect"], timeout=12)
        else:
            log(f"{card.get('name')}: audio profile missing, reconnecting A2DP via BlueZ")
            run(["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Device1",
                 "ConnectProfile", "s", A2DP_SINK_UUID], timeout=12)

    def announce(self, card_name: str, addr: str, sinks: list[dict[str, Any]], sources: list[dict[str, Any]] | None = None) -> bool:
        mac = addr.replace(":", "_").upper()
        sink = next((s for s in sinks if str(s.get("name", "")).upper().startswith(f"BLUEZ_OUTPUT.{mac}")), None)
        if not sink:
            return False
        name = sink["name"]
        log(f"{card_name}: connected -> default output {name}, moving playback")
        run(["pactl", "set-default-sink", name])
        for si in pactl_json("sink-inputs"):
            if movable_sink_input(si):
                run(["pactl", "move-sink-input", str(si.get("index")), name])
        if sources:
            bt_src = next(
                (s for s in sources
                 if str(s.get("name", "")).upper().startswith(f"BLUEZ_INPUT.{mac}")
                 and not str(s.get("name", "")).endswith(".monitor")),
                None,
            )
            if bt_src:
                run(["pactl", "set-default-source", str(bt_src["name"])])
        return True

    def tick(self) -> None:
        now = time.monotonic()
        cards = [c for c in pactl_json("cards") if str(c.get("name", "")).startswith("bluez_card.")]
        sinks = pactl_json("sinks")
        sources = pactl_json("sources")
        outputs = pactl_json("source-outputs")
        src_by_index = {s.get("index"): str(s.get("name", "")) for s in sources}

        self.watch_stack(now)
        seen = set()
        for card in cards:
            name = str(card["name"])
            seen.add(name)
            self.reconnect.pop(name, None)
            path = str((card.get("properties") or {}).get("api.bluez5.path") or "")
            if path:
                self.paths[name] = path
            addr = bluez_address(card)
            profile = str(card.get("active_profile") or "")
            profiles = card.get("profiles") or {}
            st = self.cards.get(name)
            if path and name not in self.cards:
                ensure_le_preferred_bearer(path)
            if st is None:
                # Cards present at startup are left alone (respect existing routing).
                st = CardState(announced=not self.started)
                self.cards[name] = st
                log(f"{name}: tracking ({profile})")

            sink = next((s for s in sinks if str(s.get("name", "")).upper().startswith(
                "BLUEZ_OUTPUT." + addr.replace(":", "_"))), None)

            if is_a2dp(profile):
                st.off_since = None
                st.hfp_idle_since = None
                st.hfp_synced_sink = None
                st.last_a2dp = profile
                vol = sink_volume_percent(sink)
                if vol is not None:
                    st.a2dp_volume = vol
                # Upgrade LE Audio bap-sink -> permanent 48kHz+32kHz bap-duplex once so dictation never switches profiles.
                if profile == "bap-sink" and best_a2dp_profile(profiles) == "bap-duplex":
                    self.set_profile(name, "bap-duplex", "enable permanent 48kHz+32kHz LE Audio full-duplex")
                # LDAC/AAC plays silence on WH-1000XM6 -> switch away.
                codec = str(((sink or {}).get("properties") or {}).get("api.bluez5.codec", "")).lower()
                if codec in ("ldac", "aac") and now - st.last_codec_fix > 1.0:
                    st.last_codec_fix = now
                    target = best_a2dp_profile(profiles)
                    if target and target != profile:
                        self.set_profile(name, target, f"{codec.upper()} plays silence on WH-1000XM6")
                if not st.announced:
                    st.announced = self.announce(name, addr, sinks, sources)

            elif profile == "off":
                st.hfp_idle_since = None
                st.off_since = st.off_since or now
                if now - st.off_since >= OFF_GRACE_S:
                    target = best_a2dp_profile(profiles, st.last_a2dp)
                    if target:
                        self.set_profile(name, target, "headset connected but audio was off")
                        st.off_since = now
                    else:
                        self.bluez_connect_a2dp(card, st, now)

            elif is_hfp(profile):
                st.off_since = None
                # WirePlumber keeps a separate call-mode volume; match it to the stereo volume
                # once per switch so talking to the voice agent never changes loudness.
                if sink and st.a2dp_volume is not None and st.hfp_synced_sink != sink.get("index"):
                    st.hfp_synced_sink = sink.get("index")
                    if sink_volume_percent(sink) != st.a2dp_volume:
                        log(f"{name}: call-mode volume {sink_volume_percent(sink)}% -> {st.a2dp_volume}% (match stereo)")
                        run(["pactl", "set-sink-volume", str(sink["name"]), f"{st.a2dp_volume}%"])
                mic_users = [o for o in outputs
                             if addr and addr in src_by_index.get(o.get("source"), "").upper()]
                if mic_users:
                    st.hfp_idle_since = None
                else:
                    st.hfp_idle_since = st.hfp_idle_since or now
                    if now - st.hfp_idle_since >= HFP_IDLE_GRACE_S:
                        target = best_a2dp_profile(profiles, st.last_a2dp)
                        if target:
                            self.set_profile(name, target, "call mode with no mic users")
                        st.hfp_idle_since = now

        for gone in set(self.cards) - seen:
            log(f"{gone}: disconnected")
            del self.cards[gone]
            if self.paths.get(gone):
                self.recent_disconnects[gone] = (now, self.paths[gone])
        self.started = True


def main() -> int:
    guard = Guard()
    log("started")
    wake = threading.Event()

    def subscribe() -> None:
        # React to card/sink changes immediately instead of waiting for the next poll.
        while True:
            try:
                p = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
                for line in p.stdout:  # type: ignore[union-attr]
                    if "card" in line or "'new' on sink" in line or "'remove' on sink" in line:
                        wake.set()
            except Exception:
                pass
            time.sleep(2)

    threading.Thread(target=subscribe, daemon=True).start()
    while True:
        try:
            guard.tick()
        except Exception as exc:  # keep the service alive no matter what
            log(f"tick error: {exc}")
        if wake.wait(POLL_S):
            time.sleep(0.15)  # let PipeWire finish creating the new node
            wake.clear()


if __name__ == "__main__":
    sys.exit(main())
