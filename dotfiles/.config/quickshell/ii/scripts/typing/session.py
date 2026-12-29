"""Bounded writing state. No keystroke hooks, clipboard access or learned text."""
import re
from dataclasses import dataclass

import words

TOKEN = re.compile(r"(?:^|[\s“‘«\"(])([A-Za-zÄÖÜẞäöüßÀ-ÖØ-öø-ÿ'’]{1,32})$")
LITERAL = re.compile(
    r"[`{}<>\\=/\[\]@#$|_~]|\w\(|://|^\s*[-:!>]|"
    r"^\s*(?:git|python\d*|sudo|cd|ssh|pacman|npm|curl|rm|export|var|let|const|"
    r"function|def|class|import|from \w+ import|return|public static|async def|SELECT .+ FROM|#include)\b|"
    r"\b(?:pass(?:word|phrase|wort|code)|otp|2fa|token|secret|pin|api[ _-]?key|password|kennwort)\b", re.I)
_DELIMS = (' ', '\xa0', '.', ',', '!', '?', ';', ':')
_ABSORB_PUNCT = ('.', ',', '!', '?', ';', ':')
_ABBREVS = {
    'etc', 'vs', 'cf', 'ca', 'usw', 'bzw', 'approx', 'fig', 'eq', 'vol',
    'no', 'nr', 'mr', 'mrs', 'ms', 'dr', 'prof', 'st',
}
_SENTENCE_END = re.compile(r'(?:^|[\s"“‘(])([A-Za-zÄÖÜẞäöüßÀ-ÖØ-öø-ÿ]{2,})[.!?…]+["”’)\]]*\s+$')
_ITALIAN_BEFORE_I = re.compile(
    r'\b(?:con|per|tutti|tutte|tra|fra|anche|sono|ed?|o|ma|da|su|contro|verso|'
    r'senza|dentro|sotto|sopra|dietro|oltre|presso)\s+$', re.I)
_EN_HINTS = re.compile(
    r'\b(?:the|and|that|this|with|have|from|what|when|your|will|just|like|'
    r'would|could|should|about|because|really|think|know|want|going|good|not|are|was|were|yes|no|am|is|it|we|you|they)\b', re.I)
_DE_HINTS = re.compile(
    r'\b(?:der|das|und|ich|ist|nicht|sie|ein|eine|einen|einem|einer|mit|für|auf|dass|auch|'
    r'aber|oder|kann|können|schon|wenn|wir|noch|haben|sind|heute|hier|jetzt|immer|gerade|'
    r'morgen|vielleicht|eigentlich|natürlich|bitte|danke|guten|warum|weil|etwas|nichts|alles|'
    r'mein|meine|dein|deine|über|zurück|möchte)\b', re.I)
_IT_HINTS = re.compile(
    r'\b(?:che|una|sono|anche|più|questo|questa|questi|queste|grazie|ciao|bene|tutto|tutti|'
    r'molto|sempre|perché|ancora|oggi|domani|ieri|quando|cosa|fare|siamo|davvero|essere|'
    r'nella|della|delle|degli|allora|quindi|però|così|già|può|buongiorno|buonasera|vorrei|'
    r'voglio|posso|hanno|abbiamo)\b', re.I)


def _after_sentence(prefix):
    match = _SENTENCE_END.search(prefix)
    return bool(match and match.group(1).lower() not in _ABBREVS)


def _at_clause_start(before_word):
    return not before_word.strip() or _after_sentence(before_word)


def _context_lang(before_word):
    has_en = bool(_EN_HINTS.search(before_word))
    has_de = bool(_DE_HINTS.search(before_word))
    has_it = bool(_IT_HINTS.search(before_word))
    if has_en and not has_de and not has_it:
        return 'en'
    if has_de and not has_en and not has_it:
        return 'de'
    if has_it and not has_en and not has_de:
        return 'it'
    return ''


@dataclass(frozen=True)
class Span:
    source: object
    pos: int
    size: int
    text: str
    context: tuple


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
        self.backspace_original = ''
        self.keep = None
        self.auto_spaced = False
        self.word_space = None
        self.punct_after_space = None

    @property
    def can_undo(self):
        return bool(self.original)

    def _apply(self, span, new, original='', backspace_original=None, auto_spaced=False):
        self.clear()
        if self.replace(span.source, span.pos, span.size, span.text, new):
            diff = len(new) - len(span.text)
            self.span = Span(span.source, span.pos + diff, span.size + diff, new, span.context)
            self.original = original
            self.backspace_original = original if backspace_original is None else backspace_original
            self.auto_spaced = auto_spaced
            if not original:
                # Do not correct the same spelling a second time after undo.
                self.keep = self.span
            return True
        return False

    def choose(self, index):
        if self.span and 0 <= index < len(self.options):
            self._apply(self.span, self.options[index] + ' ', self.span.text, auto_spaced=True)

    def undo(self):
        if self.original:
            self._apply(self.span, self.original)

    def _evaluate(self, word, before_word):
        after_sent = _after_sentence(before_word)
        clause_start = _at_clause_start(before_word)
        lang_hint = _context_lang(before_word)

        if word == 'i':
            if after_sent or (lang_hint != 'it' and (clause_start or lang_hint == 'en' or not _ITALIAN_BEFORE_I.search(before_word))):
                return 'I', ['I']
            return '', []
        if len(word) == 1:
            return '', []

        if word.lower() == 'lets' and clause_start:
            fixed = "Let's" if (after_sent or word[0].isupper()) else "let's"
            return fixed, [fixed]

        correction, options = words.suggest(word, language=lang_hint, sentence_start=clause_start)
        if after_sent and word[0].islower():
            if correction:
                correction = correction[:1].upper() + correction[1:]
                if options:
                    options = [correction, *[item for item in options if item.lower() != correction.lower()]][:3]
                else:
                    options = [correction]
            elif len(word) >= 2 and words.is_known_word(word, language=lang_hint):
                correction = word[:1].upper() + word[1:]
                options = [correction, *[item for item in options if item.lower() != correction.lower()]][:3]
        return correction, options

    def update(self, source, pos, size, before, after):
        line = before.rsplit('\n', 1)[-1]
        previous = before[:len(before) - len(line)].rstrip()
        if ((after and not after.isspace()) or LITERAL.search(line)
                or before.count('\x60\x60\x60') % 2 or previous.endswith(('{', '}', ';'))):
            self.clear()
            return

        # 0. Ignore compositor echo of the exact snapshot produced by our own last edit.
        if (self.original and self.span and source == self.span.source
                and pos == self.span.pos and size == self.span.size
                and self.span.context[1] == after and line.endswith(self.span.text)):
            return

        # 1. Backspace immediately after an auto-edit reverts it.
        if (self.original and self.span and source == self.span.source
                and pos == self.span.pos - 1 and size == self.span.size - 1
                and self.span.context[1] == after):
            prefix_text = self.span.text[:-1]
            if prefix_text and line.endswith(prefix_text):
                undo_span = Span(source, pos, size, prefix_text, self.span.context)
                self._apply(undo_span, self.backspace_original)
                return

        # 2. Tapping a suggestion chip adds ' '; absorb it before closing punctuation.
        if (self.auto_spaced and self.span and source == self.span.source
                and pos == self.span.pos + 1 and size == self.span.size + 1
                and len(line) >= 2 and line[-1] in _ABSORB_PUNCT and line[-2] in (' ', '\xa0')):
            old = line[-2:]
            absorb_span = Span(source, pos, size, old, self.span.context)
            self._apply(absorb_span, line[-1], old, backspace_original=old[:-1])
            return

        # 3. Double-space full stop: "word  " -> "word. ".
        if (self.automatic and self.word_space == (source, pos - 1, size - 1)
                and len(line) >= 3 and line[-1] in (' ', '\xa0') and line[-2] in (' ', '\xa0')
                and line[-3].isalnum()):
            old = line[-2:]
            ds_span = Span(source, pos, size, old, ('', after))
            self._apply(ds_span, '. ', old, backspace_original=' ')
            return

        # 4. Swapped space + period/comma: "word . " / "word , " -> "word. " / "word, ".
        if (self.word_space == (source, pos - 1, size - 1)
                and len(line) >= 2 and line[-1] in ('.', ',') and line[-2] in (' ', '\xa0')):
            self.punct_after_space = (source, pos, size)
            return
        if (self.automatic and self.punct_after_space == (source, pos - 1, size - 1)
                and len(line) >= 3 and line[-1] in (' ', '\xa0') and line[-2] in ('.', ',')
                and line[-3] in (' ', '\xa0')):
            old = line[-3:]
            sw_span = Span(source, pos, size, old, ('', after))
            self._apply(sw_span, line[-2] + ' ', old, backspace_original=old[:-1])
            return

        # 5. Word extraction with optional trailing commit delimiter (space or punctuation).
        delim = line[-1] if line.endswith(_DELIMS) else ''
        current = line[:-1] if delim else line
        match = TOKEN.search(current)
        if not match or (match.start() == 0 and len(line) == 140 and pos > 140 and not current[0].isspace()):
            self.clear()
            return
        word = match.group(1)
        before_word = current[:match.start(1)]
        context = (before_word[-48:], after)
        delim_text = (' ' if delim in (' ', '\xa0') else delim) if delim else ''
        span = Span(source, pos, size, word + delim_text, context)
        if span == self.span:
            return

        if delim:
            prior = Span(source, pos - 1, size - 1, word, context)
            fast_catchup = (
                self.span is not None
                and self.span.source == source
                and self.span.context == context
                and word.startswith(self.span.text)
                and pos - self.span.pos == size - self.span.size
                and 1 <= pos - self.span.pos <= 4
            )
            eligible = prior != self.keep and (prior == self.span or fast_catchup)
            correction = self.correction if prior == self.span else ''
            if eligible and fast_catchup:
                correction, _ = self._evaluate(word, before_word)
            out_delim = ' ' if delim in (' ', '\xa0') else delim
            if self.automatic and correction and eligible:
                applied = self._apply(span, correction + out_delim, word)
                if applied and out_delim == ' ':
                    self.word_space = (source, self.span.pos, self.span.size)
            else:
                self.clear()
                if out_delim == ' ' and eligible:
                    self.word_space = (source, pos, size)
            return

        if (self.automatic and self.span is not None and not self.original
                and self.span.source == source and 1 <= len(word) <= 3
                and len(before_word) >= 2 and before_word[-1] in (' ', '\xa0')):
            prev_match = TOKEN.search(before_word[:-1])
            if prev_match:
                prev_word = prev_match.group(1)
                prev_before = before_word[:-1][:prev_match.start(1)]
                prev_context = (prev_before[-48:], after)
                prev_end_pos = pos - 1 - len(word)
                prev_end_size = size - 1 - len(word)
                prev_prior = Span(source, prev_end_pos, prev_end_size, prev_word, prev_context)
                if (prev_prior != self.keep and self.span.context == prev_context
                        and prev_word.startswith(self.span.text)
                        and prev_end_pos - self.span.pos == prev_end_size - self.span.size
                        and 0 <= prev_end_pos - self.span.pos <= 4):
                    prev_corr = (self.correction if prev_prior == self.span
                                 else self._evaluate(prev_word, prev_before)[0])
                    if prev_corr:
                        old_combined = prev_word + before_word[-1] + word
                        new_combined = prev_corr + ' ' + word
                        combined_span = Span(source, pos, size, old_combined, prev_context)
                        if self._apply(combined_span, new_combined, old_combined):
                            return

        self.clear()
        self.span = span
        self.correction, self.options = self._evaluate(word, before_word)
