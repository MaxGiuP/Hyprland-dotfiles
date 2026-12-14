"""Bounded writing state. No keystroke hooks, clipboard access or learned text."""
import re
from dataclasses import dataclass

import words

TOKEN = re.compile(r"(?:^|[\s“‘«])([A-Za-zÄÖÜẞäöüßÀ-ÖØ-öø-ÿ'’]{2,32})$")
LITERAL = re.compile(
    r"[`{}<>\\=/\[\]@#$|_;~()]|://|^\s*[-:!>]|"
    r"^\s*(?:git|python\d*|sudo|cd|ssh|pacman|npm|curl|rm|export|var|let|function|def|class|import)\b|"
    r"\b(?:pass(?:word|phrase|wort|code)|otp|2fa|token|secret|pin|api[ _-]?key|password|kennwort)\b", re.I)


@dataclass(frozen=True)
class Span:
    source: object
    pos: int
    size: int
    text: str


class Writing:
    def __init__(self, replace):
        self.replace = replace
        self.automatic = True
        self.clear()

    def clear(self):
        self.span = None
        self.options = []
        self.correction = ''
        self.original = ''
        self.keep = None

    @property
    def can_undo(self):
        return bool(self.original)

    def _apply(self, span, new, original=''):
        self.clear()
        if self.replace(span.source, span.pos, span.size, span.text, new):
            diff = len(new) - len(span.text)
            self.span = Span(span.source, span.pos + diff, span.size + diff, new)
            self.original = original
            if not original:
                # Do not correct the same spelling a second time after undo.
                self.keep = self.span

    def choose(self, index):
        if self.span and 0 <= index < len(self.options):
            self._apply(self.span, self.options[index] + ' ', self.span.text)

    def undo(self):
        if self.original:
            self._apply(self.span, self.original)

    def update(self, source, pos, size, before, after):
        line = before.rsplit('\n', 1)[-1]
        if (after and not after.isspace()) or LITERAL.search(line):
            self.clear()
            return
        space = line.endswith(' ')
        current = line[:-1] if space else line
        match = TOKEN.search(current)
        if not match or (match.start() == 0 and len(line) == 140 and pos > 140 and not current[0].isspace()):
            self.clear()
            return
        word = match.group(1)
        span = Span(source, pos, size, word + (' ' if space else ''))
        if span == self.span:
            return
        if self.original and not space and self.span == Span(source, pos+1, size+1, word+' '):
            self._apply(span, self.original)
            return
        if space:
            prior = Span(source, pos-1, size-1, word)
            if self.automatic and self.correction and prior == self.span and prior != self.keep:
                self._apply(span, self.correction + ' ', word)
            else:
                self.clear()
            return
        self.clear()
        self.span = span
        self.correction, self.options = words.suggest(word)
