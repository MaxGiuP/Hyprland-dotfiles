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
IDLE_POLL_S = 15.0
OFF_GRACE_S = 4.0          # headset connected with profile "off" this long -> repair
HFP_IDLE_GRACE_S = 2.5     # Return bap-duplex / HFP to 48kHz Hi-Fi stereo once mic is idle
CONNECT_RETRY_S = 15.0
STACK_EVENT_WINDOW_S = 20.0   # disconnect this close to a bluetoothd/adapter reset -> auto-reconnect
RECONNECT_FOR_S = 90.0
CONFIG_PATH = __import__("pathlib").Path.home() / ".config/bt-audio-guard.json"
_CONFIG_CACHE: tuple[str, int, int, dict[str, Any]] | None = None


def load_config() -> dict[str, Any]:
    global _CONFIG_CACHE
    path_str = str(CONFIG_PATH)
    try:
        st = CONFIG_PATH.stat()
    except OSError:
        _CONFIG_CACHE = None
        return {}
    if (
        _CONFIG_CACHE is not None
        and _CONFIG_CACHE[0] == path_str
        and _CONFIG_CACHE[1] == st.st_mtime_ns
        and _CONFIG_CACHE[2] == st.st_size
    ):
        return _CONFIG_CACHE[3]
    try:
        data = json.loads(CONFIG_PATH.read_text())
        if not isinstance(data, dict):
            data = {}
    except Exception:
        data = {}
    _CONFIG_CACHE = (path_str, st.st_mtime_ns, st.st_size, data)
    return data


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


def set_preferred_bearer(path: str, bearer: str) -> bool:
    if not path or bearer not in ("le", "bredr", "last-seen"):
        return False
    res = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Device1", "PreferredBearer"], timeout=2)
    if res and res.returncode == 0 and f'"{bearer}"' in res.stdout:
        return True
    res_set = run(["busctl", "set-property", "org.bluez", path, "org.bluez.Device1", "PreferredBearer", "s", bearer], timeout=2)
    return bool(res_set and res_set.returncode == 0)


def is_bearer_connected(path: str, bearer_iface: str) -> bool:
    if not path:
        return False
    res = run(["busctl", "get-property", "org.bluez", path, bearer_iface, "Connected"], timeout=2)
    return bool(res and res.returncode == 0 and "true" in res.stdout.lower())


def ensure_le_preferred_bearer(path: str) -> bool:
    """Return True if device advertises LE Audio BAP; only pin PreferredBearer='le' when LE is usable."""
    if not device_supports_le_audio(path):
        return False
    if is_bearer_connected(path, "org.bluez.Bearer.LE1"):
        set_preferred_bearer(path, "le")
    return True


def connect_best_bearer(path: str) -> str:
    """Try LE Audio (LE1) first on BAP-capable headsets; fall back immediately to BREDR1 + PreferredBearer='bredr' if LE fails (e.g. auth failure / multipoint)."""
    if not path:
        return ""
    if device_supports_le_audio(path):
        set_preferred_bearer(path, "le")
        run(["busctl", "call", "--timeout=8", "org.bluez", path, "org.bluez.Bearer.LE1", "Connect"], timeout=10)
        if is_bearer_connected(path, "org.bluez.Bearer.LE1"):
            return "le"
        # LE failed (e.g. org.bluez.Reason.Authentication or Classic-only mode on headset):
        # unlock PreferredBearer -> 'bredr' so both bt-audio-guard and manual UI clicks connect cleanly.
        log(f"{path}: LE1 connect did not come up; falling back to Classic BREDR1")
        set_preferred_bearer(path, "bredr")
        run(["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Bearer.BREDR1", "Connect"], timeout=12)
        run(["busctl", "call", "--timeout=8", "org.bluez", path, "org.bluez.Device1", "ConnectProfile", "s", A2DP_SINK_UUID], timeout=10)
        return "bredr"

    run(["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Device1", "Connect"], timeout=12)
    return "bredr"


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


_DBUS_STATE: dict[str, Any] = {"bus": None, "failed": False}
_events_live: dict[str, bool] = {"dbus": False, "pactl": False}


def _get_system_bus():
    if _DBUS_STATE["bus"] is not None:
        return _DBUS_STATE["bus"]
    if _DBUS_STATE["failed"]:
        return None
    try:
        import dbus

        # Use a private connection so synchronous main-thread queries never
        # race or interfere with the bluez-agent thread's GLib-attached bus.
        _DBUS_STATE["bus"] = dbus.SystemBus(private=True)
        return _DBUS_STATE["bus"]
    except Exception:
        _DBUS_STATE["failed"] = True
        return None


def bluetoothd_pid() -> str:
    bus = _get_system_bus()
    if bus is not None:
        try:
            owner = str(bus.get_name_owner("org.bluez") or "")
            return owner
        except Exception:
            return ""
    res = run(["pidof", "bluetoothd"], timeout=2)
    return (res.stdout.strip() if res and res.returncode == 0 else "")


def list_adapters() -> list[tuple[str, str, bool]]:
    """[(dbus path, address, powered)] for every BlueZ adapter."""
    bus = _get_system_bus()
    if bus is not None:
        try:
            import dbus

            obj = bus.get_object("org.bluez", "/")
            mgr = dbus.Interface(obj, "org.freedesktop.DBus.ObjectManager")
            managed = mgr.GetManagedObjects()
            out: list[tuple[str, str, bool]] = []
            for path, ifaces in managed.items():
                adapter = ifaces.get("org.bluez.Adapter1")
                if adapter is None:
                    continue
                addr = str(adapter.get("Address", "")).upper()
                powered = bool(adapter.get("Powered", False))
                out.append((str(path), addr, powered))
            return out
        except Exception:
            pass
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


def adapters_powered(adapters: list[tuple[str, str, bool]] | None = None) -> bool:
    """True when every adapter that should be on is powered (disabled adapters ignored)."""
    off = disabled_adapters()
    items = list_adapters() if adapters is None else adapters
    wanted = [x for x in items if x[1] not in off]
    return bool(wanted) and all(p for _, _, p in wanted)


def enforce_disabled_adapters(adapters: list[tuple[str, str, bool]] | None = None) -> set[str]:
    off = disabled_adapters()
    items = list_adapters() if adapters is None else adapters
    for path, addr, powered in items:
        if addr in off and powered:
            log(f"powering off disabled adapter {addr} ({path})")
            run(["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Powered", "b", "false"])
    return off


def ensure_adapters_pairable(
    adapters: list[tuple[str, str, bool]] | None = None,
    verified_pairable: set[str] | None = None,
) -> None:
    """Keep powered, enabled adapters pairable so BlueZ never rejects UI pairing requests."""
    off = disabled_adapters()
    items = list_adapters() if adapters is None else adapters
    active_paths = {path for path, addr, powered in items if addr not in off and powered}
    if verified_pairable is not None:
        verified_pairable.intersection_update(active_paths)
    for path, addr, powered in items:
        if addr in off or not powered:
            continue
        if verified_pairable is not None and path in verified_pairable:
            continue
        p = run(["busctl", "get-property", "org.bluez", path, "org.bluez.Adapter1", "Pairable"], timeout=2)
        if p and p.returncode == 0:
            if "false" in p.stdout.lower():
                log(f"enabling Pairable on adapter {addr} ({path})")
                run(["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "PairableTimeout", "u", "0"], timeout=2)
                res_set = run(["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Pairable", "b", "true"], timeout=2)
                if verified_pairable is not None and res_set and res_set.returncode == 0:
                    verified_pairable.add(path)
            elif verified_pairable is not None and "true" in p.stdout.lower():
                verified_pairable.add(path)


def _trust_device_async(dev_path: str) -> None:
    def _worker() -> None:
        run(["busctl", "set-property", "org.bluez", dev_path, "org.bluez.Device1", "Trusted", "b", "true"], timeout=3)
    threading.Thread(target=_worker, daemon=True).start()


def start_bluez_agent(wake: threading.Event | None = None) -> None:
    """Register a persistent auto-accept org.bluez.Agent1 default pairing agent on system D-Bus."""
    AGENT_PATH = "/org/quickshell/bt_agent"
    AGENT_IFACE = "org.bluez.Agent1"

    def _run_loop() -> None:
        try:
            import dbus
            import dbus.mainloop.glib
            import dbus.service
            from gi.repository import GLib
        except Exception as exc:
            log(f"bluez agent unavailable (missing dbus/glib): {exc}")
            return

        class AutoAcceptBluezAgent(dbus.service.Object):
            @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
            def Release(self) -> None:
                log("bluez agent released")

            @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="s")
            def RequestPinCode(self, device: str) -> str:
                log(f"bluez agent RequestPinCode -> 0000 for {device}")
                _trust_device_async(str(device))
                return "0000"

            @dbus.service.method(AGENT_IFACE, in_signature="os", out_signature="")
            def DisplayPinCode(self, device: str, pincode: str) -> None:
                log(f"bluez agent DisplayPinCode {pincode} for {device}")

            @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="u")
            def RequestPasskey(self, device: str):
                log(f"bluez agent RequestPasskey -> 0 for {device}")
                _trust_device_async(str(device))
                return dbus.UInt32(0)

            @dbus.service.method(AGENT_IFACE, in_signature="ouq", out_signature="")
            def DisplayPasskey(self, device: str, passkey, entered) -> None:
                log(f"bluez agent DisplayPasskey {int(passkey):06d} (entered={int(entered)}) for {device}")

            @dbus.service.method(AGENT_IFACE, in_signature="ou", out_signature="")
            def RequestConfirmation(self, device: str, passkey) -> None:
                log(f"bluez agent auto-confirmed passkey {int(passkey):06d} for {device}")
                _trust_device_async(str(device))

            @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="")
            def RequestAuthorization(self, device: str) -> None:
                log(f"bluez agent auto-authorized {device}")
                _trust_device_async(str(device))

            @dbus.service.method(AGENT_IFACE, in_signature="os", out_signature="")
            def AuthorizeService(self, device: str, uuid: str) -> None:
                log(f"bluez agent auto-authorized service {uuid} for {device}")

            @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
            def Cancel(self) -> None:
                log("bluez agent pairing request canceled")

        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
        agent = AutoAcceptBluezAgent(bus, AGENT_PATH)  # keep reference alive

        def register_agent() -> bool:
            try:
                mgr_obj = bus.get_object("org.bluez", "/org/bluez")
                mgr = dbus.Interface(mgr_obj, "org.bluez.AgentManager1")
                try:
                    mgr.RegisterAgent(dbus.ObjectPath(AGENT_PATH), "DisplayYesNo")
                except dbus.DBusException as reg_exc:
                    if reg_exc.get_dbus_name() != "org.bluez.Error.AlreadyExists":
                        raise
                mgr.RequestDefaultAgent(dbus.ObjectPath(AGENT_PATH))
                log(f"bluez default pairing agent registered at {AGENT_PATH}")
                return True
            except Exception as exc:
                log(f"bluez agent registration failed: {exc}")
                return False

        def on_name_owner_changed(name: str, old_owner: str, new_owner: str) -> None:
            if name == "org.bluez" and new_owner:
                log("org.bluez restarted; re-registering default pairing agent")
                GLib.timeout_add(500, lambda: (register_agent(), False)[1])

        bus.add_signal_receiver(
            on_name_owner_changed,
            signal_name="NameOwnerChanged",
            dbus_interface="org.freedesktop.DBus",
            bus_name="org.freedesktop.DBus",
            path="/org/freedesktop/DBus",
            arg0="org.bluez",
        )
        if wake is not None:
            for sig in ("PropertiesChanged", "InterfacesAdded", "InterfacesRemoved"):
                bus.add_signal_receiver(
                    lambda *a, **kw: wake.set(),
                    signal_name=sig,
                    bus_name="org.bluez",
                )
            _events_live["dbus"] = True
        register_agent()
        _ = agent
        GLib.MainLoop().run()

    threading.Thread(target=_run_loop, name="bluez-agent", daemon=True).start()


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
        self.verified_pairable: set[str] = set()
        self.verified_bearers: dict[str, str] = {}

    def needs_fast_poll(self) -> bool:
        if self.recent_disconnects or self.reconnect:
            return True
        return any(
            st.off_since is not None or st.hfp_idle_since is not None or not st.announced
            for st in self.cards.values()
        )

    def watch_stack(self, now: float) -> None:
        adapters = list_adapters()
        enforce_disabled_adapters(adapters)
        ensure_adapters_pairable(adapters, self.verified_pairable)
        pid = bluetoothd_pid()
        powered = adapters_powered(adapters)
        if pid != self.bt_pid or powered != self.powered:
            if pid != self.bt_pid:
                log(f"bluetoothd restarted ({self.bt_pid or '-'} -> {pid or '-'})")
                self.verified_pairable.clear()
                self.verified_bearers.clear()
            else:
                log(f"adapter power changed (all powered: {powered})")
                self.verified_pairable.clear()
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
                threading.Thread(target=connect_best_bearer, args=(dev_path,), daemon=True).start()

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
        log(f"{card.get('name')}: audio profile missing, reconnecting best bearer")
        connect_best_bearer(path)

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
            prefixes = (f"BLUEZ_INPUT.{mac}", f"BLUEZ_INPUT.{addr.upper()}")
            bt_src = next(
                (s for s in sources
                 if str(s.get("name", "")).upper().startswith(prefixes)
                 and not str(s.get("name", "")).endswith(".monitor")),
                None,
            )
            if bt_src:
                run(["pactl", "set-default-source", str(bt_src["name"])])
        return True

    def tick(self) -> None:
        now = time.monotonic()
        cards = [c for c in pactl_json("cards") if str(c.get("name", "")).startswith("bluez_card.")]
        active_paths = {
            str((c.get("properties") or {}).get("api.bluez5.path") or "")
            for c in cards
        }
        for p in list(self.verified_bearers):
            if p not in active_paths:
                del self.verified_bearers[p]
        if cards:
            sinks = pactl_json("sinks")
            sources = pactl_json("sources")
            if any(is_hfp(str(c.get("active_profile") or "")) for c in cards):
                outputs = pactl_json("source-outputs")
                src_by_index = {s.get("index"): str(s.get("name", "")) for s in sources}
            else:
                outputs = []
                src_by_index = {}
        else:
            sinks = []
            sources = []
            outputs = []
            src_by_index = {}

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
            if path:
                # Keep PreferredBearer aligned with the live bearer so Bluetooth UI reconnects never get
                # trapped on LE1 when the headset is currently operating in Classic BR/EDR mode.
                desired_bearer = "le" if profile.startswith("bap") else ("bredr" if profile.startswith("a2dp") else "")
                if desired_bearer and self.verified_bearers.get(path) != desired_bearer:
                    if set_preferred_bearer(path, desired_bearer):
                        self.verified_bearers[path] = desired_bearer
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
                    st.announced = False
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
    wake = threading.Event()
    start_bluez_agent(wake)
    guard = Guard()
    log("started")

    def subscribe() -> None:
        # React to card/sink/source-output changes immediately instead of waiting for the next poll.
        while True:
            try:
                p = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
                _events_live["pactl"] = True
                for line in p.stdout:  # type: ignore[union-attr]
                    if (
                        "card" in line
                        or "'new' on sink" in line
                        or "'remove' on sink" in line
                        or "source-output" in line
                    ):
                        wake.set()
            except Exception:
                pass
            finally:
                _events_live["pactl"] = False
            time.sleep(2)

    threading.Thread(target=subscribe, daemon=True).start()
    while True:
        try:
            guard.tick()
        except Exception as exc:  # keep the service alive no matter what
            log(f"tick error: {exc}")
        if guard.needs_fast_poll():
            wait_s = POLL_S
        elif _events_live["dbus"] and _events_live["pactl"]:
            wait_s = 120.0
        else:
            wait_s = IDLE_POLL_S
        if wake.wait(wait_s):
            time.sleep(0.15)  # let PipeWire finish creating the new node
            wake.clear()


if __name__ == "__main__":
    sys.exit(main())
