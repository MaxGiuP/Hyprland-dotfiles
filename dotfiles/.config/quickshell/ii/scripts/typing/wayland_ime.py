"""Minimal input-method-v2 client for the desktop's default seat.

PyWayland ships the core and idle bindings but omits the wlroots input-method
protocol. Declare just the client opcodes needed here, in protocol order.
https://wayland.app/protocols/input-method-unstable-v2
"""
from collections import deque
import os
import time
from gi.repository import GLib
from pywayland.client import Display
from pywayland.protocol.wayland import WlCompositor, WlSeat, WlShm, WlSurface
from pywayland.protocol.ext_idle_notify_v1 import ExtIdleNotifierV1
from pywayland.protocol_core import Argument, ArgumentType, Interface, Proxy
from ime import BROWSERS, InputState

UINT = Argument(ArgumentType.Uint)
INT = Argument(ArgumentType.Int)
STRING = Argument(ArgumentType.String)


class PopupSurface(Interface):
    name = "zwp_input_popup_surface_v2"
    version = 1


class PopupSurfaceProxy(Proxy):
    interface = PopupSurface

    @PopupSurface.request()
    def destroy(self):
        self._marshal(0)

    @PopupSurface.event(INT, INT, INT, INT)
    def text_input_rectangle(self, x, y, width, height): ...


PopupSurface._gen_c()
PopupSurface.proxy_class = PopupSurfaceProxy


class Method(Interface):
    name = "zwp_input_method_v2"
    version = 1


class Manager(Interface):
    name = "zwp_input_method_manager_v2"
    version = 1


class MethodProxy(Proxy):
    interface = Method

    @Method.request(STRING)
    def commit_string(self, text):
        self._marshal(0, text)

    @Method.request(STRING, INT, INT)
    def set_preedit_string(self, text, begin, end):
        self._marshal(1, text, begin, end)

    @Method.request(UINT, UINT)
    def delete_surrounding_text(self, before, after):
        self._marshal(2, before, after)

    @Method.request(UINT)
    def commit(self, serial):
        self._marshal(3, serial)

    @Method.request(Argument(ArgumentType.NewId, interface=PopupSurface),
                    Argument(ArgumentType.Object, interface=WlSurface))
    def get_input_popup_surface(self, surface):
        return self._marshal_constructor(4, PopupSurface, surface)

    @Method.event()
    def activate(self): ...

    @Method.event()
    def deactivate(self): ...

    @Method.event(STRING, UINT, UINT)
    def surrounding_text(self, text, cursor, anchor): ...

    @Method.event(UINT)
    def text_change_cause(self, cause): ...

    @Method.event(UINT, UINT)
    def content_type(self, hint, purpose): ...

    @Method.event()
    def done(self): ...

    @Method.event()
    def unavailable(self): ...


class ManagerProxy(Proxy):
    interface = Manager

    @Manager.request(Argument(ArgumentType.Object, interface=WlSeat),
                     Argument(ArgumentType.NewId, interface=Method))
    def get_input_method(self, seat):
        return self._marshal_constructor(0, Method, seat)


Method._gen_c()
Method.proxy_class = MethodProxy
Manager._gen_c()
Manager.proxy_class = ManagerProxy


class Wayland:
    def __init__(self, changed, reset, geometry_changed=None):
        self.state = InputState(changed, reset)
        self.geometry_changed = geometry_changed
        self.display = Display()
        self.display.connect()
        self.seat = self.manager = self.idle = self.notifier = self.method = None
        self.compositor = self.shm = None
        self.has_caret = False
        self.dist_right = 0
        self.dist_bottom = 0
        self.caret_width = 0
        self.caret_height = 0
        self._known_y = None
        self._reported_caret = None
        self._last_probe = 0.0
        self._probed_since_activate = False
        self._awaiting_cursor_rect = False
        self._await_since = 0.0
        self._probe_timer = 0
        self._probe_retries = 0
        self._probe_exhausted = False
        self._last_text_change = 0.0
        self._shm_pool = None
        self._x_surface = self._x_popup = self._x_buf = None
        self._y_surface = self._y_popup = None
        self._y_bufs = {}
        self._y_batch = None
        self._y_batch_seq = 0
        self.timer = self.watch = self.expiry = 0
        self._timer_ms = 0
        self.awake = True
        self.registry = self.display.get_registry()
        self.registry.dispatcher['global'] = self._global
        self.display.roundtrip()
        if not self.seat or not self.manager:
            self.display.disconnect()
            return
        self.method = self.manager.get_input_method(self.seat)
        events = self.method.dispatcher
        events['activate'] = self._activate
        events['deactivate'] = self._deactivate
        events['content_type'] = lambda _, hints, purpose: self.state.content(hints, purpose)
        events['surrounding_text'] = lambda _, *args: self.state.surrounding(*args)
        events['done'] = self._done
        events['unavailable'] = self._unavailable
        self._init_popup_probe()
        # Confirm the seat is available before reporting readiness to the shell.
        self.display.roundtrip()
        self.watch = GLib.io_add_watch(self.display.get_fd(), GLib.PRIORITY_DEFAULT,
                                      GLib.IO_IN | GLib.IO_ERR | GLib.IO_HUP, self._dispatch)

    def _init_popup_probe(self):
        if not (self.method and self.compositor and self.shm):
            return
        try:
            fd = os.memfd_create('ii-typing-probe')
            try:
                os.ftruncate(fd, 16384)
                self._shm_pool = self.shm.create_pool(fd, 16384)
            finally:
                os.close(fd)
            region = self.compositor.create_region()
            try:
                self._x_surface = self.compositor.create_surface()
                self._x_surface.set_input_region(region)
                self._x_popup = self.method.get_input_popup_surface(self._x_surface)
                self._x_popup.dispatcher['text_input_rectangle'] = self._on_x_rect
                self._x_buf = self._shm_pool.create_buffer(
                    0, 3840, 1, 3840 * 4, int(WlShm.format.argb8888)
                )

                self._y_surface = self.compositor.create_surface()
                self._y_surface.set_input_region(region)
                self._y_popup = self.method.get_input_popup_surface(self._y_surface)
                self._y_popup.dispatcher['text_input_rectangle'] = self._on_y_rect
            finally:
                region.destroy()
        except (OSError, RuntimeError):
            self._shm_pool = None
            self._x_surface = self._x_popup = self._x_buf = None
            self._y_surface = self._y_popup = None
            self._y_bufs = {}

    def _cancel_probe_timer(self):
        if self._probe_timer:
            GLib.source_remove(self._probe_timer)
            self._probe_timer = 0

    def _schedule_followup_probe(self, delay_ms=18):
        if self._probe_timer or not (self.method and self.state.active and self.state.allowed):
            return
        self._probe_timer = GLib.timeout_add(delay_ms, self._run_followup_probe)

    def _run_followup_probe(self):
        self._probe_timer = 0
        if not (self.method and self.state.active and self.state.allowed) or self._probe_exhausted:
            return False
        if not self.has_caret:
            if self._probe_retries >= 2:
                self._probe_exhausted = True
                self._awaiting_cursor_rect = False
                return False
            self._probe_retries += 1
        self._probe_caret(force=True)
        return False

    def _reset_caret(self):
        self._cancel_probe_timer()
        self.has_caret = False
        self.dist_right = 0
        self.dist_bottom = 0
        self.caret_width = 0
        self.caret_height = 0
        self._known_y = None
        self._reported_caret = None
        self._y_batch = None
        self._last_probe = 0.0
        self._probed_since_activate = False
        self._awaiting_cursor_rect = False
        self._await_since = 0.0
        self._probe_retries = 0
        self._probe_exhausted = False

    def _activate(self, _):
        self._reset_caret()
        self._awaiting_cursor_rect = True
        self._await_since = time.monotonic()
        self._last_text_change = self._await_since
        self.state.activate()

    def _deactivate(self, _):
        self._cancel_probe_timer()
        self._y_batch = None
        self._probed_since_activate = False
        self._awaiting_cursor_rect = False
        self.state.deactivate()

    def _get_y_buf(self, height):
        h = max(8, min(2240, int(height)))
        buf = self._y_bufs.get(h)
        if buf is None:
            buf = self._shm_pool.create_buffer(0, 1, h, 4, int(WlShm.format.argb8888))
            self._y_bufs[h] = buf
        return buf

    def _start_y_batch(self, mode, heights, flush=True, base_lo=0, base_hi=0):
        self._y_batch_seq += 1
        bid = self._y_batch_seq
        for h in heights:
            buf = self._get_y_buf(h)
            self._y_surface.attach(buf, 0, 0)
            self._y_surface.commit()
        self._y_surface.attach(None, 0, 0)
        self._y_surface.commit()
        cb = self.display.sync()
        cb.dispatcher['done'] = lambda _cb, _data: self._on_y_batch_done(bid)
        self._y_batch = {
            'id': bid,
            'mode': mode,
            'pending': deque(heights),
            'results': [],
            'base_lo': base_lo,
            'base_hi': base_hi,
            'callback': cb,
        }
        if flush:
            self.display.flush()

    def _probe_caret(self, force=False):
        if not (self.method and self._x_surface and self._y_surface and self._shm_pool
                and self.state.active and self.state.allowed):
            return
        if self._probe_exhausted and not force:
            return
        if not force and self.has_caret and (time.monotonic() - self._last_probe) < 0.06:
            return
        self._probed_since_activate = True
        try:
            self._x_surface.attach(self._x_buf, 0, 0)
            self._x_surface.commit()
            self._x_surface.attach(None, 0, 0)
            self._x_surface.commit()

            if self.has_caret and self._known_y is not None:
                lo_h = max(8, ((self._known_y - 20) // 8) * 8)
                hi_h = min(2240, ((self._known_y + 20 + 7) // 8) * 8)
                if hi_h <= lo_h:
                    hi_h = min(2240, lo_h + 8)
                self._start_y_batch('bracket', [lo_h, hi_h], flush=False)
            self.display.flush()
        except (OSError, RuntimeError):
            self._y_batch = None

    def _maybe_emit_geometry(self):
        snap = (self.has_caret, self.dist_right, self.dist_bottom, self.caret_width, self.caret_height)
        prev = self._reported_caret
        if (prev is None or prev[0] != snap[0]
                or abs(snap[1] - prev[1]) >= 24
                or abs(snap[2] - prev[2]) >= 8
                or abs(snap[4] - prev[4]) >= 6):
            self._reported_caret = snap
            if self.geometry_changed:
                self.geometry_changed()

    def _on_x_rect(self, _, rx, ry, rw, rh):
        if (rw, rh) == (500, 500) or rh <= 0:
            self._y_batch = None
            self._last_probe = 0.0
            if self._probe_retries >= 2:
                self._probe_exhausted = True
                self._awaiting_cursor_rect = False
            else:
                self._awaiting_cursor_rect = True
                self._schedule_followup_probe(25)
            return
        need_coarse_y = (not self.has_caret or self._known_y is None) and self._y_batch is None
        self.has_caret = True
        self._probe_exhausted = False
        self._probe_retries = 0
        self._last_probe = time.monotonic()
        self.dist_right = max(0, 3840 - int(rx))
        self.caret_width = max(1, min(200, int(rw)))
        self.caret_height = max(14, min(120, int(rh)))
        if need_coarse_y:
            try:
                self._start_y_batch('coarse', list(range(160, 2081, 160)), flush=True)
            except (OSError, RuntimeError):
                self._y_batch = None

    def _on_y_rect(self, _, rx, ry, rw, rh):
        batch = self._y_batch
        if not batch or not batch['pending']:
            return
        h = batch['pending'].popleft()
        if (rw, rh) == (500, 500) or rh <= 0:
            self._y_batch = None
            self._last_probe = 0.0
            self._awaiting_cursor_rect = True
            return
        batch['results'].append((h, bool(ry > 0)))

    def _on_y_batch_done(self, bid):
        batch = self._y_batch
        if not batch or batch['id'] != bid:
            return
        self._y_batch = None
        if batch['pending'] or not self.has_caret:
            return
        mode = batch['mode']
        results = batch['results']
        if mode == 'bracket':
            if len(results) != 2:
                return
            (lo_h, lo_over), (hi_h, hi_over) = results
            still_in_bracket = (not lo_over and hi_over) or (
                lo_h == 8 and lo_over and hi_over and (self._known_y or 0) <= 8
            )
            if still_in_bracket:
                self.dist_bottom = int(self._known_y)
                self._awaiting_cursor_rect = False
                self._probe_retries = 0
                self._maybe_emit_geometry()
            else:
                try:
                    self._start_y_batch('coarse', list(range(160, 2081, 160)), flush=True)
                except (OSError, RuntimeError):
                    self._y_batch = None
        elif mode == 'coarse':
            lo, hi = 2080, 2240
            for h, over in results:
                if over:
                    lo, hi = h - 160, h
                    break
            fine_hs = list(range(max(8, lo + 8), hi, 8))
            if fine_hs:
                try:
                    self._start_y_batch('fine', fine_hs, flush=True, base_lo=lo, base_hi=hi)
                except (OSError, RuntimeError):
                    self._y_batch = None
            else:
                self._known_y = self.dist_bottom = (lo + hi) // 2
                self._awaiting_cursor_rect = False
                self._probe_retries = 0
                self._maybe_emit_geometry()
        elif mode == 'fine':
            hi = batch['base_hi']
            est = hi - 4
            for h, over in results:
                if over:
                    est = h - 4
                    break
            self._known_y = self.dist_bottom = max(0, est)
            self._awaiting_cursor_rect = False
            self._probe_retries = 0
            self._maybe_emit_geometry()

    def _global(self, registry, name, interface, version):
        if interface == WlSeat.name and not self.seat:
            self.seat = registry.bind(name, WlSeat, 1)
        elif interface == Manager.name:
            self.manager = registry.bind(name, Manager, 1)
        elif interface == WlCompositor.name and not self.compositor:
            self.compositor = registry.bind(name, WlCompositor, min(4, version))
        elif interface == WlShm.name and not self.shm:
            self.shm = registry.bind(name, WlShm, 1)
        elif interface == ExtIdleNotifierV1.name:
            self.notifier = registry.bind(name, ExtIdleNotifierV1, min(2, version))
            self.idle_version = version

    def _dispatch(self, fd, status):
        if not status & (GLib.IO_HUP | GLib.IO_ERR):
            try:
                self.display.dispatch(block=True)
                self.display.flush()
                return True
            except (RuntimeError, OSError):
                pass
        self.watch = 0
        self._unavailable(None)
        return False

    def _unavailable(self, _):
        # A different IME owns the seat. Leave it alone.
        self.method = None
        self._reset_caret()
        self.state.deactivate()
        self._schedule()

    def focus(self, kind):
        self._reset_caret()
        self._last_text_change = time.monotonic()
        self.state.focus(kind)
        if self.state.active and self.state.allowed:
            self._awaiting_cursor_rect = True
            self._await_since = time.monotonic()
            self._probe_caret(force=True)
            self._schedule_followup_probe(25)
        self._schedule()

    def _done(self, _):
        previous = self.state.generation
        self.state.done()
        if previous != self.state.generation:
            self._last_text_change = time.monotonic()
            self._probe_exhausted = False
            if self.expiry:
                GLib.source_remove(self.expiry)
            self.expiry = GLib.timeout_add(6200, self._expire) if self.state.current else 0
            self._awaiting_cursor_rect = True
            self._await_since = time.monotonic()
            self._probe_retries = 0
            if self.state.current is not None:
                self._probe_caret()
                self._schedule_followup_probe(25)
        elif (
            self.state.active
            and self.state.allowed
            and not self._probe_exhausted
            and not self._probe_timer
            and (self._awaiting_cursor_rect or not self.has_caret)
        ):
            self._schedule_followup_probe(25)
        self._schedule()

    def _expire(self):
        self.expiry = 0
        self.state.invalidate()
        return False

    def _awake(self, awake):
        self.awake = awake
        self._schedule()

    def _desired_refresh_ms(self):
        return 60 if (time.monotonic() - self._last_text_change) < 1.5 else 300

    def _schedule(self):
        typing = bool(self.method and self.state.active and self.state.allowed and self.state.kind in BROWSERS)
        if typing and self.notifier and not self.idle:
            factory = (self.notifier.get_input_idle_notification if self.idle_version >= 2
                       else self.notifier.get_idle_notification)
            self.idle = factory(1200, self.seat)
            self.idle.dispatcher['idled'] = lambda _: self._awake(False)
            self.idle.dispatcher['resumed'] = lambda _: self._awake(True)
            self.display.flush()
        if typing and self.awake:
            want_ms = self._desired_refresh_ms()
            if self.timer and self._timer_ms != want_ms:
                GLib.source_remove(self.timer)
                self.timer = 0
            if not self.timer:
                self._timer_ms = want_ms
                self.timer = GLib.timeout_add(want_ms, self._refresh)
        elif self.timer:
            GLib.source_remove(self.timer)
            self.timer = self._timer_ms = 0

    def _refresh(self):
        # Refresh browser context without sending any text or keystrokes.
        # An empty commit leaves the document and composition unchanged.
        if not (self.method and self.state.active and self.state.allowed and self.state.kind in BROWSERS):
            self.timer = self._timer_ms = 0
            return False
        if self.state.waiting or getattr(self, '_y_batch', None) is not None or (
            getattr(self, '_awaiting_cursor_rect', False) and (time.monotonic() - getattr(self, '_await_since', 0.0)) < 0.035
        ):
            return True
        self.method.commit(self.state.serial)
        self.display.flush()
        if self._desired_refresh_ms() != self._timer_ms:
            self.timer = self._timer_ms = 0
            self._schedule()
            return False
        return True

    def replace(self, *args):
        # Some browsers change focus in the input event itself. Give the
        # compositor time to deliver disable/enable and any selection updates
        # before issuing a write. A newer document snapshot cancels the edit.
        if not self.method or not self.state.current or not self.state.allowed or self.state.waiting:
            return False
        ticket = self.state.generation
        if self.state.kind in BROWSERS:
            self._refresh()
            GLib.timeout_add(12, self._apply, ticket, args, priority=GLib.PRIORITY_DEFAULT_IDLE)
        else:
            GLib.idle_add(self._apply, ticket, args)
        return True

    def _apply(self, ticket, args):
        if ticket != self.state.generation:
            return False
        edit = self.state.replace(*args)
        if not self.method or not edit:
            self.state.invalidate()
            return False
        serial, count, text = edit
        self.method.delete_surrounding_text(count, 0)
        self.method.commit_string(text)
        self.method.commit(serial)
        self.display.flush()
        return False
