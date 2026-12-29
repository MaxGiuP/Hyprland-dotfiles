"""Bounded text-input state. No keyboard capture, preedit or synthetic key events."""
import re
import time

PRIVATE = 0x40 | 0x80  # hidden_text, sensitive_data
PROSE = 0x01 | 0x02 | 0x200  # completion, spellchecking, multiline
CHROMIUM = ('chromium-writing', 'chromium')
MOZILLA = ('firefox-writing', 'firefox')
BROWSERS = CHROMIUM + MOZILLA
CLIENTS = ('native', 'prose', *BROWSERS)
# Browser fields can claim auto-capitalisation even inside an editor or form.
# In ambiguous contexts require a phrase before offering word completions.
PHRASE = re.compile(r"(?:^|\s)[^\W\d_]{1,30}[,.:!?]?\s+[^\W\d_’']*['’]?[^\W\d_]*(?:[ \xa0]{1,2}|[.,!?;:][ \xa0]?)?$")
_FIRST_LOWER = re.compile(r"^[a-zäöüßàèéìòù'’]{1,32}[ \xa0.,!?;:]?$")


class InputState:
    """Apply the content type and selection from the same Wayland done batch."""

    def __init__(self, changed, reset):
        self.changed = changed
        self.reset = reset
        self.address = False
        self.serial = 0
        self.kind = ''
        self.active = False
        self.content_type = None
        self.generation = 0
        self._clear()

    def _clear(self):
        self.generation += 1
        self.pending = self.current = self.deletion = None
        self.waiting = False

    def invalidate(self):
        self._clear()
        self.reset()

    def focus(self, kind):
        self.kind = kind
        self.invalidate()

    def activate(self):
        self.address = False
        self.active = True
        self.content_type = None
        self.invalidate()

    def deactivate(self):
        self.active = False
        self.content_type = None
        self.invalidate()

    @property
    def allowed(self):
        if self.address or not self.active or self.content_type is None:
            return False
        hints, purpose = self.content_type
        if purpose != 0 or hints & PRIVATE:
            return False
        if self.kind in ('prose', *BROWSERS):
            return True  # Browser and GTK text views often omit all hints in writing apps.
        return self.kind == 'native' and bool(hints & PROSE)

    def content(self, hints, purpose):
        if self.content_type and self.content_type != (hints, purpose):
            pending, waiting = self.pending, self.waiting
            self.invalidate()
            self.pending, self.waiting = pending, waiting
        self.content_type = (hints, purpose)
        if not self.allowed:
            self.invalidate()

    def surrounding(self, text, cursor, anchor):
        # Gecko reports the normal free-text purpose even for its URL bar.
        # Suppress that field until it physically loses input focus.
        if self.kind in BROWSERS and re.match(r'^(?:[a-z-]+:|(?:[\w-]+\.)+[a-z]{2,}(?:/|$))', text, re.I):
            self.address = True
        self.waiting = True
        self.pending = None
        if (not self.active or self.kind not in CLIENTS or cursor != anchor
                or self.content_type is not None and not self.allowed):
            return
        raw = text.encode()
        if not 0 <= cursor <= len(raw) <= 4000:
            return
        try:
            prefix = raw[:cursor].decode()
        except UnicodeDecodeError:
            return
        pos = len(prefix)
        self.pending = (pos, len(text), prefix[-140:], text[pos:pos+1])

    def done(self):
        self.serial = (self.serial + 1) & 0xffffffff
        if self.active and self.content_type is None:
            self.content_type = (0, 0)
        if not self.waiting:
            return
        sample, self.pending, self.waiting = self.pending, None, False
        if not self.allowed or sample is None:
            self.invalidate()
            return
        if self.deletion:
            # GTK can report the temporary deletion before reporting insertion.
            transient, prior, expiry = self.deletion
            # An empty Gecko rich editor contains a placeholder line break.
            placeholder = (self.kind in MOZILLA and transient[1] == 0
                           and sample in ((1, 1, '\n', ''), (0, 1, '', '\n')))
            if (sample in (transient, prior) or placeholder) and time.monotonic() < expiry:
                return
            self.deletion = None
        if (self.kind in ('chromium', 'firefox') and not self.content_type[0] & PROSE
                and not PHRASE.search(sample[2]) and not _FIRST_LOWER.match(sample[2])):
            self.invalidate()
            return
        if sample != self.current:
            self.generation += 1
            self.current = sample
            self.changed(self, *sample)

    def replace(self, source, pos, size, old, new):
        if (source is not self or not self.allowed or self.waiting or not self.current
                or self.current[:2] != (pos, size) or not old or not new):
            return None
        before, after = self.current[2:]
        if old.endswith(' ') and before.endswith('\xa0'):
            old = old[:-1] + '\xa0'
        if not before.endswith(old):
            return None
        start = pos - len(old)
        transient = (start, size - len(old), before[:-len(old)], after)
        self.deletion = (transient, self.current, time.monotonic() + .15)
        self.current = None
        return self.serial, len(old.encode()), new
