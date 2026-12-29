"""Watch only the selected GTK writing app, without intercepting keystrokes."""
import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

_APPS = {"org.xfce.mousepad", "mousepad", "org.gnome.gedit", "gedit"}
_ENTRY_APPS = {"lunar", "org.lunar.Lunar"}
_CARET = "object:text-caret-moved"
_FOCUS = "object:state-changed:focused"
_REQUIRED_BASE = (Atspi.StateType.FOCUSED, Atspi.StateType.EDITABLE,
                  Atspi.StateType.SHOWING, Atspi.StateType.VISIBLE, Atspi.StateType.ENABLED)
_REQUIRED = (Atspi.StateType.FOCUSED, Atspi.StateType.EDITABLE, Atspi.StateType.MULTI_LINE,
             Atspi.StateType.SHOWING, Atspi.StateType.VISIBLE, Atspi.StateType.ENABLED)
_ERRORS = (GLib.Error, RuntimeError, TypeError, ValueError)


class Watcher:
    """The shell supplies a PID only for an active plain-text document."""

    def __init__(self, pid, kind, changed, reset):
        self._pid = pid
        self._kind = kind
        self._changed = changed
        self._reset = reset
        self._closed = False
        self._source = self._app = self._listener = None
        self._registered = []
        self._retry = self._attempts = 0
        self._caret_rect = None
        if kind in ("gtk", "gtk-entry") and pid > 0:
            Atspi.init()
            Atspi.set_timeout(250, 500)
            self._listener = Atspi.EventListener.new(self._event)
            # An app can acquire focus before its accessibility bridge registers.
            if self._attach():
                self._retry = GLib.timeout_add(300, self._attach)

    def _attach(self):
        self._attempts += 1
        allowed_apps = _ENTRY_APPS if self._kind == "gtk-entry" else _APPS
        try:
            desktop = Atspi.get_desktop(0)
            for i in range(desktop.get_child_count()):
                app = desktop.get_child_at_index(i)
                if not app or app.get_process_id() != self._pid or app.get_name() not in allowed_apps:
                    continue
                self._app = app
                for event in (_CARET, _FOCUS):
                    if not self._listener.register_with_app(event, [], app):
                        break
                    self._registered.append(event)
                if len(self._registered) == 2:
                    self._retry = 0
                    return False
                break
        except _ERRORS:
            pass
        self._detach()
        if self._attempts >= 12 or self._closed:
            self._retry = 0
            return False
        return True

    def _detach(self):
        for event in self._registered:
            try:
                self._listener.deregister(event)
            except _ERRORS:
                pass
        self._registered.clear()
        self._app = None

    @property
    def caret_rect(self):
        return self._caret_rect

    def close(self):
        self._closed = True
        if self._retry:
            GLib.source_remove(self._retry)
            self._retry = 0
        self._detach()
        self._listener = self._source = self._caret_rect = None

    def _eligible(self, source):
        if (self._closed or not source or not self._app or source.get_application() != self._app
                or source.get_role() != Atspi.Role.TEXT or not source.is_editable_text()):
            return False
        states = source.get_state_set()
        if self._kind == "gtk-entry":
            required_ok = (all(states.contains(state) for state in _REQUIRED_BASE)
                           and (states.contains(Atspi.StateType.SINGLE_LINE)
                                or states.contains(Atspi.StateType.MULTI_LINE)))
        else:
            required_ok = all(states.contains(state) for state in _REQUIRED)
        return (required_ok
                and not states.contains(Atspi.StateType.READ_ONLY)
                and not states.contains(Atspi.StateType.DEFUNCT)
                and Atspi.Text.get_n_selections(source) == 0)

    def _clear(self):
        self._source = self._caret_rect = None
        self._reset()

    def _event(self, event):
        if self._closed:
            return
        source = event.source
        try:
            if event.type != _CARET or not self._eligible(source):
                self._clear()
                return
            pos = Atspi.Text.get_caret_offset(source)
            if event.detail1 != pos:
                return  # A newer caret event superseded this one.
            size = Atspi.Text.get_character_count(source)
            if not 0 <= pos <= size:
                self._clear()
                return
            start = max(0, pos - 140)
            end = min(pos + 1, size)
            sample = Atspi.Text.get_text(source, start, end)
            if len(sample) != end - start:
                self._clear()
                return
            self._source = source
            rect = None
            try:
                ext = Atspi.Text.get_character_extents(source, max(0, pos - 1), Atspi.CoordType.WINDOW)
                if ext.height <= 0:
                    ext = Atspi.Component.get_extents(source, Atspi.CoordType.WINDOW)
                if ext.height > 0:
                    rect = [int(ext.x), int(ext.y), max(1, int(ext.width)), max(1, int(ext.height))]
            except _ERRORS:
                rect = None
            self._caret_rect = rect
        except _ERRORS:
            self._clear()
            return
        self._changed(source, pos, size, sample[:pos-start], sample[pos-start:])

    def replace(self, source, pos, size, old, new):
        """Use character offsets for AT-SPI ranges and byte length for insertion."""
        if (self._closed or self._source != source or not old or not new
                or not len(old) <= pos <= size):
            return False
        start = pos - len(old)
        mid = start + len(new)
        end = pos + len(new)
        try:
            source.clear_cache()
            if (not self._eligible(source) or Atspi.Text.get_caret_offset(source) != pos
                    or Atspi.Text.get_character_count(source) != size
                    or Atspi.Text.get_text(source, start, pos) != old):
                return False
            # Keep the original intact until the insertion is confirmed.
            if not Atspi.EditableText.insert_text(source, start, new, len(new.encode("utf-8"))):
                return False
            if Atspi.Text.get_text(source, start, end) != new + old:
                return False
            if not Atspi.EditableText.delete_text(source, mid, end):
                # Undo only the exact insertion we just confirmed.
                if Atspi.Text.get_text(source, start, end) == new + old:
                    Atspi.EditableText.delete_text(source, start, mid)
                return False
            if Atspi.Text.get_character_count(source) != size + len(new) - len(old):
                return False  # More typing already moved the caret.
            if Atspi.Text.get_caret_offset(source) != mid:
                return Atspi.Text.set_caret_offset(source, mid)
            return True
        except _ERRORS:
            return False
