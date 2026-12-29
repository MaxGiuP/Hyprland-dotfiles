"""Private line-delimited IPC with the shell, limited to the current writing field."""
import json
import os
import sys

from gi.repository import GLib

from session import Writing

_GTK_KINDS = ('gtk', 'gtk-entry')


class Assistant:
    def __init__(self):
        self.writer = Writing(self.replace)
        self.watcher = None
        self.scope = None
        self.revision = 0
        self.serial = 0
        self.kind = ''
        self._focus_key = None
        self.ime = None
        if os.getenv('WAYLAND_DISPLAY'):
            try:
                from wayland_ime import Wayland
                self.ime = Wayland(self.changed, self.native_reset, self.geometry_changed)
            except (ImportError, OSError, RuntimeError):
                print('Native text input unavailable', file=sys.stderr)

    def geometry_changed(self):
        if self.scope is not None and self.kind:
            self.show()

    def native_reset(self):
        if self.kind not in ('shell', *_GTK_KINDS, '') and self.writer.span:
            self.reset()

    def send(self, **payload):
        print(json.dumps(dict(payload, scope=self.scope, revision=self.revision)), flush=True)

    def show(self):
        self.serial += 1
        self.send(suggestions=self.writer.options, undo=self.writer.can_undo, serial=self.serial,
                  autofill=bool(self.writer.automatic and self.writer.correction),
                  native=bool(self.ime and self.ime.method),
                  waylandCaret=([self.ime.dist_right, self.ime.dist_bottom, self.ime.caret_width, self.ime.caret_height]
                                if (self.ime and self.ime.has_caret) else None),
                  windowCaret=(self.watcher.caret_rect if self.watcher else None))

    def reset(self):
        self.writer.clear()
        self.show()

    def replace(self, source, pos, size, old, new):
        if self.watcher:
            return self.watcher.replace(source, pos, size, old, new)
        if self.ime and source is self.ime.state:
            return self.ime.replace(source, pos, size, old, new)
        if source != 'shell':
            return False
        self.send(edit=True, pos=pos, size=size, old=old, new=new)
        return True

    def changed(self, *args):
        self.writer.update(*args)
        self.show()

    def receive(self, request):
        op = request['op']
        if op == 'focus':
            self.scope = request['scope']
            self.writer.automatic = request.get('automatic', False)
            focus_key = (request['kind'], request['pid'], request.get('target', ''))
            if focus_key == self._focus_key and (request['kind'] not in _GTK_KINDS or self.watcher is not None):
                self.show()
                return
            self._focus_key = focus_key
            if self.watcher:
                self.watcher.close()
                self.watcher = None
            self.kind = request['kind']
            if self.ime:
                self.ime.focus(self.kind)
            self.revision = 0
            self.reset()
            if request['kind'] in _GTK_KINDS and request['pid'] > 0:
                from fields import Watcher
                self.watcher = Watcher(request['pid'], request['kind'], self.changed, self.reset)
            return
        if self.scope != request['scope']:
            return
        if op == 'input' and self.kind == 'shell':
            self.revision = request['revision']
            self.changed('shell', request['pos'], request['size'], request['before'][-140:], request['after'][:1])
        elif op == 'clear':
            if self.ime:
                self.ime.state.invalidate()
            self.reset()
        elif request.get('serial') == self.serial:
            if op == 'choose':
                self.writer.choose(request['index'])
            elif op == 'undo':
                self.writer.undo()
            self.show()


def main():
    loop = GLib.MainLoop()
    assistant = Assistant()
    pending = bytearray()

    def read_input(fd, status):
        data = os.read(fd, 16384)
        if not data:
            loop.quit()
            return False
        pending.extend(data)
        while b'\n' in pending:
            raw, _, rest = pending.partition(b'\n')
            pending[:] = rest
            try:
                assistant.receive(json.loads(raw))
            except (ValueError, KeyError, TypeError, ImportError, GLib.Error, RuntimeError):
                assistant.reset()
        if len(pending) > 16384:
            pending.clear()
            assistant.reset()
        return True

    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_HIGH, GLib.IO_IN | GLib.IO_HUP, read_input)
    loop.run()


if __name__ == '__main__':
    main()
