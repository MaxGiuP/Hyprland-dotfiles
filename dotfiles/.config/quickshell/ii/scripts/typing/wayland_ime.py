"""Minimal input-method-v2 client for the desktop's default seat.

PyWayland ships the core and idle bindings but omits the wlroots input-method
protocol. Declare just the client opcodes needed here, in protocol order.
https://wayland.app/protocols/input-method-unstable-v2
"""
from gi.repository import GLib
from pywayland.client import Display
from pywayland.protocol.wayland import WlSeat
from pywayland.protocol.ext_idle_notify_v1 import ExtIdleNotifierV1
from pywayland.protocol_core import Argument, ArgumentType, Interface, Proxy
from ime import BROWSERS, InputState

UINT = Argument(ArgumentType.Uint)
INT = Argument(ArgumentType.Int)
STRING = Argument(ArgumentType.String)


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
    def __init__(self, changed, reset):
        self.state = InputState(changed, reset)
        self.display = Display()
        self.display.connect()
        self.seat = self.manager = self.idle = self.notifier = self.method = None
        self.timer = self.watch = self.expiry = 0
        self.awake = True
        self.registry = self.display.get_registry()
        self.registry.dispatcher['global'] = self._global
        self.display.roundtrip()
        if not self.seat or not self.manager:
            self.display.disconnect()
            return
        self.method = self.manager.get_input_method(self.seat)
        events = self.method.dispatcher
        events['activate'] = lambda _: self.state.activate()
        events['deactivate'] = lambda _: self.state.deactivate()
        events['content_type'] = lambda _, hints, purpose: self.state.content(hints, purpose)
        events['surrounding_text'] = lambda _, *args: self.state.surrounding(*args)
        events['done'] = self._done
        events['unavailable'] = self._unavailable
        # Confirm the seat is available before reporting readiness to the shell.
        self.display.roundtrip()
        self.watch = GLib.io_add_watch(self.display.get_fd(), GLib.PRIORITY_DEFAULT,
                                      GLib.IO_IN | GLib.IO_ERR | GLib.IO_HUP, self._dispatch)

    def _global(self, registry, name, interface, version):
        if interface == WlSeat.name and not self.seat:
            self.seat = registry.bind(name, WlSeat, 1)
        elif interface == Manager.name:
            self.manager = registry.bind(name, Manager, 1)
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
        self.state.deactivate()
        self._schedule()

    def focus(self, kind):
        self.state.focus(kind)
        self._schedule()

    def _done(self, _):
        previous = self.state.generation
        self.state.done()
        if previous != self.state.generation:
            if self.expiry:
                GLib.source_remove(self.expiry)
            self.expiry = GLib.timeout_add(6200, self._expire) if self.state.current else 0
        self._schedule()

    def _expire(self):
        self.expiry = 0
        self.state.invalidate()
        return False

    def _awake(self, awake):
        self.awake = awake
        self._schedule()

    def _schedule(self):
        typing = self.method and self.state.allowed and self.state.kind in BROWSERS
        if typing and self.notifier and not self.idle:
            factory = (self.notifier.get_input_idle_notification if self.idle_version >= 2
                       else self.notifier.get_idle_notification)
            self.idle = factory(1200, self.seat)
            self.idle.dispatcher['idled'] = lambda _: self._awake(False)
            self.idle.dispatcher['resumed'] = lambda _: self._awake(True)
            self.display.flush()
        if typing and self.awake:
            if not self.timer:
                self.timer = GLib.timeout_add(36, self._refresh)
        elif self.timer:
            GLib.source_remove(self.timer)
            self.timer = 0

    def _refresh(self):
        # Refresh browser context without sending any text or keystrokes.
        # An empty commit leaves the document and composition unchanged.
        if not self.method or not self.state.allowed or self.state.kind not in BROWSERS:
            self.timer = 0
            return False
        if self.state.waiting:
            return True
        self.method.commit(self.state.serial)
        self.display.flush()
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
