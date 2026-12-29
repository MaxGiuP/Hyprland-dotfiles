//! Bounded writing state machine. No keystroke hooks, clipboard access, or learned text.

use std::sync::OnceLock;

use regex::Regex;

use super::words;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SourceId {
    Shell,
    Wayland,
    Atspi(usize),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Span {
    pub source: SourceId,
    pub pos: usize,
    pub size: usize,
    pub text: String,
    pub context: (String, String),
}

const ABBREVS: &[&str] = &[
    "etc", "vs", "cf", "ca", "usw", "bzw", "approx", "fig", "eq", "vol", "no", "nr", "mr", "mrs",
    "ms", "dr", "prof", "st",
];

fn token_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?:^|[\s“‘«"(])([A-Za-zÄÖÜẞäöüßÀ-ÖØ-öø-ÿ'’]{1,32})$"#).unwrap()
    })
}

fn literal_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(concat!(
            r"(?i)[`{}<>\\=/\[\]@#$|_~]|\w\(|://|^\s*[-:!>]|",
            r"^\s*(?:git|python\d*|sudo|cd|ssh|pacman|npm|curl|rm|export|var|let|const|",
            r"function|def|class|import|from \w+ import|return|public static|async def|SELECT .+ FROM|#include)\b|",
            r"\b(?:pass(?:word|phrase|wort|code)|otp|2fa|token|secret|pin|api[ _-]?key|password|kennwort)\b",
        ))
        .unwrap()
    })
}

fn sentence_end_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?:^|[\s"“‘(])([A-Za-zÄÖÜẞäöüßÀ-ÖØ-öø-ÿ]{2,})[.!?…]+["”’)\]]*\s+$"#).unwrap()
    })
}

fn italian_before_i_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\b(?:con|per|tutti|tutte|tra|fra|anche|sono|ed?|o|ma|da|su|contro|verso|senza|dentro|sotto|sopra|dietro|oltre|presso)\s+$").unwrap()
    })
}

fn en_hints_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\b(?:the|and|that|this|with|have|from|what|when|your|will|just|like|would|could|should|about|because|really|think|know|want|going|good|not|are|was|were|yes|no|am|is|it|we|you|they)\b").unwrap()
    })
}

fn de_hints_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\b(?:der|das|und|ich|ist|nicht|sie|ein|eine|einen|einem|einer|mit|für|auf|dass|auch|aber|oder|kann|können|schon|wenn|wir|noch|haben|sind|heute|hier|jetzt|immer|gerade|morgen|vielleicht|eigentlich|natürlich|bitte|danke|guten|warum|weil|etwas|nichts|alles|mein|meine|dein|deine|über|zurück|möchte)\b").unwrap()
    })
}

fn it_hints_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\b(?:che|una|sono|anche|più|questo|questa|questi|queste|grazie|ciao|bene|tutto|tutti|molto|sempre|perché|ancora|oggi|domani|ieri|quando|cosa|fare|siamo|davvero|essere|nella|della|delle|degli|allora|quindi|però|così|già|può|buongiorno|buonasera|vorrei|voglio|posso|hanno|abbiamo)\b").unwrap()
    })
}

fn is_delim(c: char) -> bool {
    matches!(c, ' ' | '\u{a0}' | '.' | ',' | '!' | '?' | ';' | ':')
}

fn is_absorb_punct(c: char) -> bool {
    matches!(c, '.' | ',' | '!' | '?' | ';' | ':')
}

fn is_space_or_nbsp(c: char) -> bool {
    c == ' ' || c == '\u{a0}'
}

pub fn tail_chars(s: &str, n: usize) -> &str {
    let total = s.chars().count();
    if total <= n {
        return s;
    }
    let skip = total - n;
    let idx = s.char_indices().nth(skip).map(|(i, _)| i).unwrap_or(0);
    &s[idx..]
}

fn after_sentence(prefix: &str) -> bool {
    if let Some(cap) = sentence_end_re().captures(prefix) {
        let w = cap.get(1).map(|m| m.as_str().to_lowercase()).unwrap_or_default();
        return !ABBREVS.contains(&w.as_str());
    }
    false
}

fn at_clause_start(before_word: &str) -> bool {
    before_word.trim().is_empty() || after_sentence(before_word)
}

fn context_lang(before_word: &str) -> &'static str {
    let has_en = en_hints_re().is_match(before_word);
    let has_de = de_hints_re().is_match(before_word);
    let has_it = it_hints_re().is_match(before_word);
    match (has_en, has_de, has_it) {
        (true, false, false) => "en",
        (false, true, false) => "de",
        (false, false, true) => "it",
        _ => "",
    }
}

fn uppercase_first(s: &str) -> String {
    let mut it = s.chars();
    match it.next() {
        Some(c) => {
            let mut out: String = c.to_uppercase().collect();
            out.push_str(it.as_str());
            out
        }
        None => String::new(),
    }
}

pub struct Writing {
    pub automatic: bool,
    pub span: Option<Span>,
    pub options: Vec<String>,
    pub correction: String,
    pub original: String,
    pub backspace_original: String,
    pub keep: Option<Span>,
    pub auto_spaced: bool,
    pub word_space: Option<(SourceId, usize, usize)>,
    pub punct_after_space: Option<(SourceId, usize, usize)>,
}

impl Writing {
    pub fn new() -> Self {
        Self {
            automatic: true,
            span: None,
            options: Vec::new(),
            correction: String::new(),
            original: String::new(),
            backspace_original: String::new(),
            keep: None,
            auto_spaced: false,
            word_space: None,
            punct_after_space: None,
        }
    }

    pub fn clear(&mut self) {
        self.span = None;
        self.options.clear();
        self.correction.clear();
        self.original.clear();
        self.backspace_original.clear();
        self.keep = None;
        self.auto_spaced = false;
        self.word_space = None;
        self.punct_after_space = None;
    }

    pub fn can_undo(&self) -> bool {
        !self.original.is_empty()
    }

    fn apply<F>(
        &mut self,
        replace: &mut F,
        span: Span,
        new: &str,
        original: &str,
        backspace_original: Option<&str>,
        auto_spaced: bool,
    ) -> bool
    where
        F: FnMut(SourceId, usize, usize, &str, &str) -> bool,
    {
        self.clear();
        if replace(span.source, span.pos, span.size, &span.text, new) {
            let new_chars = new.chars().count() as isize;
            let old_chars = span.text.chars().count() as isize;
            let diff = new_chars - old_chars;
            let npos = (span.pos as isize + diff).max(0) as usize;
            let nsize = (span.size as isize + diff).max(0) as usize;
            let new_span = Span {
                source: span.source,
                pos: npos,
                size: nsize,
                text: new.to_string(),
                context: span.context,
            };
            self.original = original.to_string();
            self.backspace_original = backspace_original.unwrap_or(original).to_string();
            self.auto_spaced = auto_spaced;
            if original.is_empty() {
                self.keep = Some(new_span.clone());
            }
            self.span = Some(new_span);
            true
        } else {
            false
        }
    }

    pub fn choose<F>(&mut self, replace: &mut F, index: usize)
    where
        F: FnMut(SourceId, usize, usize, &str, &str) -> bool,
    {
        if let (Some(span), Some(opt)) = (self.span.clone(), self.options.get(index).cloned()) {
            let new_text = format!("{opt} ");
            self.apply(replace, span.clone(), &new_text, &span.text, None, true);
        }
    }

    pub fn undo<F>(&mut self, replace: &mut F)
    where
        F: FnMut(SourceId, usize, usize, &str, &str) -> bool,
    {
        if !self.original.is_empty() {
            if let Some(span) = self.span.clone() {
                let orig = self.original.clone();
                self.apply(replace, span, &orig, "", None, false);
            }
        }
    }

    fn evaluate(&self, word: &str, before_word: &str) -> (String, Vec<String>) {
        let after_sent = after_sentence(before_word);
        let clause_start = at_clause_start(before_word);
        let lang_hint = context_lang(before_word);

        if word == "i" {
            if after_sent
                || (lang_hint != "it"
                    && (clause_start
                        || lang_hint == "en"
                        || !italian_before_i_re().is_match(before_word)))
            {
                return ("I".to_string(), vec!["I".to_string()]);
            }
            return (String::new(), Vec::new());
        }
        if word.chars().count() == 1 {
            return (String::new(), Vec::new());
        }

        if word.eq_ignore_ascii_case("lets") && clause_start {
            let fixed = if after_sent || word.chars().next().is_some_and(char::is_uppercase) {
                "Let's"
            } else {
                "let's"
            };
            return (fixed.to_string(), vec![fixed.to_string()]);
        }

        let (mut correction, mut options) = words::suggest(word, lang_hint, clause_start);
        if after_sent && word.chars().next().is_some_and(char::is_lowercase) {
            if !correction.is_empty() {
                correction = uppercase_first(&correction);
                let mut next = vec![correction.clone()];
                for item in options {
                    if !item.eq_ignore_ascii_case(&correction)
                        && item.to_lowercase() != correction.to_lowercase()
                    {
                        next.push(item);
                    }
                    if next.len() >= 3 {
                        break;
                    }
                }
                options = next;
            } else if word.chars().count() >= 2 && words::is_known_word(word, lang_hint) {
                correction = uppercase_first(word);
                let mut next = vec![correction.clone()];
                for item in options {
                    if item.to_lowercase() != correction.to_lowercase() {
                        next.push(item);
                    }
                    if next.len() >= 3 {
                        break;
                    }
                }
                options = next;
            }
        }
        (correction, options)
    }

    pub fn update<F>(
        &mut self,
        replace: &mut F,
        source: SourceId,
        pos: usize,
        size: usize,
        before: &str,
        after: &str,
    ) where
        F: FnMut(SourceId, usize, usize, &str, &str) -> bool,
    {
        let (previous_raw, line) = match before.rsplit_once('\n') {
            Some((p, l)) => (p, l),
            None => ("", before),
        };
        let previous = previous_raw.trim_end();
        let after_non_ws = !after.is_empty() && !after.chars().all(char::is_whitespace);
        let fence_odd = before.matches("```").count() % 2 == 1;
        let prev_code = previous.ends_with('{') || previous.ends_with('}') || previous.ends_with(';');
        if after_non_ws || literal_re().is_match(line) || fence_odd || prev_code {
            self.clear();
            return;
        }

        // 0. Ignore compositor echo of our own last edit.
        if !self.original.is_empty() {
            if let Some(ref sp) = self.span {
                if source == sp.source
                    && pos == sp.pos
                    && size == sp.size
                    && sp.context.1 == after
                    && line.ends_with(&sp.text)
                {
                    return;
                }
            }
        }

        // 1. Backspace immediately after an auto-edit reverts it.
        if !self.original.is_empty() {
            if let Some(ref sp) = self.span {
                if source == sp.source
                    && sp.pos > 0
                    && sp.size > 0
                    && pos == sp.pos - 1
                    && size == sp.size - 1
                    && sp.context.1 == after
                {
                    let sp_chars = sp.text.chars().count();
                    if sp_chars >= 2 {
                        let end_byte = sp
                            .text
                            .char_indices()
                            .nth(sp_chars - 1)
                            .map(|(i, _)| i)
                            .unwrap_or(0);
                        let prefix_text = &sp.text[..end_byte];
                        if !prefix_text.is_empty() && line.ends_with(prefix_text) {
                            let undo_span = Span {
                                source,
                                pos,
                                size,
                                text: prefix_text.to_string(),
                                context: sp.context.clone(),
                            };
                            let bs_orig = self.backspace_original.clone();
                            self.apply(replace, undo_span, &bs_orig, "", None, false);
                            return;
                        }
                    }
                }
            }
        }

        // 2. Absorb trailing chip space before closing punctuation.
        if self.auto_spaced {
            if let Some(ref sp) = self.span {
                if source == sp.source && pos == sp.pos + 1 && size == sp.size + 1 {
                    let mut rev = line.chars().rev();
                    if let (Some(c1), Some(c2)) = (rev.next(), rev.next()) {
                        if is_absorb_punct(c1) && is_space_or_nbsp(c2) {
                            let old = format!("{c2}{c1}");
                            let new_s = c1.to_string();
                            let bs = c2.to_string();
                            let absorb_span = Span {
                                source,
                                pos,
                                size,
                                text: old.clone(),
                                context: sp.context.clone(),
                            };
                            self.apply(replace, absorb_span, &new_s, &old, Some(&bs), false);
                            return;
                        }
                    }
                }
            }
        }

        // 3. Double-space full stop: "word  " -> "word. ".
        if self.automatic
            && pos > 0
            && size > 0
            && self.word_space == Some((source, pos - 1, size - 1))
        {
            let mut rev = line.chars().rev();
            if let (Some(c1), Some(c2), Some(c3)) = (rev.next(), rev.next(), rev.next()) {
                if is_space_or_nbsp(c1) && is_space_or_nbsp(c2) && c3.is_alphanumeric() {
                    let old = format!("{c2}{c1}");
                    let ds_span = Span {
                        source,
                        pos,
                        size,
                        text: old.clone(),
                        context: (String::new(), after.to_string()),
                    };
                    self.apply(replace, ds_span, ". ", &old, Some(" "), false);
                    return;
                }
            }
        }

        // 4. Swapped space + period/comma: "word . " / "word , " -> "word. " / "word, ".
        if pos > 0 && size > 0 && self.word_space == Some((source, pos - 1, size - 1)) {
            let mut rev = line.chars().rev();
            if let (Some(c1), Some(c2)) = (rev.next(), rev.next()) {
                if matches!(c1, '.' | ',') && is_space_or_nbsp(c2) {
                    self.punct_after_space = Some((source, pos, size));
                    return;
                }
            }
        }
        if self.automatic
            && pos > 0
            && size > 0
            && self.punct_after_space == Some((source, pos - 1, size - 1))
        {
            let mut rev = line.chars().rev();
            if let (Some(c1), Some(c2), Some(c3)) = (rev.next(), rev.next(), rev.next()) {
                if is_space_or_nbsp(c1) && matches!(c2, '.' | ',') && is_space_or_nbsp(c3) {
                    let old = format!("{c3}{c2}{c1}");
                    let bs = format!("{c3}{c2}");
                    let new_s = format!("{c2} ");
                    let sw_span = Span {
                        source,
                        pos,
                        size,
                        text: old.clone(),
                        context: (String::new(), after.to_string()),
                    };
                    self.apply(replace, sw_span, &new_s, &old, Some(&bs), false);
                    return;
                }
            }
        }

        // 5. Word extraction with optional trailing delimiter.
        let delim = line.chars().next_back().filter(|&c| is_delim(c));
        let current = match delim {
            Some(d) => &line[..line.len() - d.len_utf8()],
            None => line,
        };
        let Some(cap) = token_re().captures(current) else {
            self.clear();
            return;
        };
        let full_m = cap.get(0).unwrap();
        let word_m = cap.get(1).unwrap();
        let first_char_is_ws = current.chars().next().is_some_and(char::is_whitespace);
        if full_m.start() == 0 && line.chars().count() == 140 && pos > 140 && !first_char_is_ws {
            self.clear();
            return;
        }
        let word = word_m.as_str();
        let before_word = &current[..word_m.start()];
        let context = (tail_chars(before_word, 48).to_string(), after.to_string());
        let out_delim = match delim {
            Some(d) if is_space_or_nbsp(d) => " ".to_string(),
            Some(d) => d.to_string(),
            None => String::new(),
        };
        let span = Span {
            source,
            pos,
            size,
            text: format!("{word}{out_delim}"),
            context: context.clone(),
        };
        if self.span.as_ref() == Some(&span) {
            return;
        }

        if delim.is_some() {
            let prior = Span {
                source,
                pos: pos.saturating_sub(1),
                size: size.saturating_sub(1),
                text: word.to_string(),
                context: context.clone(),
            };
            let fast_catchup = self.span.as_ref().is_some_and(|sp| {
                sp.source == source
                    && sp.context == context
                    && word.starts_with(&sp.text)
                    && pos >= sp.pos
                    && size >= sp.size
                    && (pos - sp.pos) == (size - sp.size)
                    && (1..=4).contains(&(pos - sp.pos))
            });
            let matches_prior = self.span.as_ref() == Some(&prior);
            let eligible = self.keep.as_ref() != Some(&prior) && (matches_prior || fast_catchup);
            let mut correction = if matches_prior {
                self.correction.clone()
            } else {
                String::new()
            };
            if eligible && fast_catchup {
                correction = self.evaluate(word, before_word).0;
            }
            if self.automatic && !correction.is_empty() && eligible {
                let new_text = format!("{correction}{out_delim}");
                let applied = self.apply(replace, span, &new_text, word, None, false);
                if applied && out_delim == " " {
                    if let Some(ref sp) = self.span {
                        self.word_space = Some((source, sp.pos, sp.size));
                    }
                }
            } else {
                self.clear();
                if out_delim == " " && eligible {
                    self.word_space = Some((source, pos, size));
                }
            }
            return;
        }

        // Cross-space catchup for 1..=3 chars after an uncorrected word.
        if self.automatic && self.original.is_empty() && (1..=3).contains(&word.chars().count()) {
            if let Some(sp) = self.span.clone() {
                if sp.source == source && before_word.chars().count() >= 2 {
                    if let Some(sep) = before_word.chars().next_back() {
                        if is_space_or_nbsp(sep) {
                            let prev_area = &before_word[..before_word.len() - sep.len_utf8()];
                            if let Some(prev_cap) = token_re().captures(prev_area) {
                                let pm = prev_cap.get(1).unwrap();
                                let prev_word = pm.as_str();
                                let prev_before = &prev_area[..pm.start()];
                                let prev_ctx = (
                                    tail_chars(prev_before, 48).to_string(),
                                    after.to_string(),
                                );
                                let wchars = word.chars().count();
                                let prev_end_pos = pos.saturating_sub(1 + wchars);
                                let prev_end_size = size.saturating_sub(1 + wchars);
                                let prev_prior = Span {
                                    source,
                                    pos: prev_end_pos,
                                    size: prev_end_size,
                                    text: prev_word.to_string(),
                                    context: prev_ctx.clone(),
                                };
                                if self.keep.as_ref() != Some(&prev_prior)
                                    && sp.context == prev_ctx
                                    && prev_word.starts_with(&sp.text)
                                    && prev_end_pos >= sp.pos
                                    && prev_end_size >= sp.size
                                    && (prev_end_pos - sp.pos) == (prev_end_size - sp.size)
                                    && (prev_end_pos - sp.pos) <= 4
                                {
                                    let prev_corr = if sp == prev_prior {
                                        self.correction.clone()
                                    } else {
                                        self.evaluate(prev_word, prev_before).0
                                    };
                                    if !prev_corr.is_empty() {
                                        let old_combined = format!("{prev_word}{sep}{word}");
                                        let new_combined = format!("{prev_corr} {word}");
                                        let combined_span = Span {
                                            source,
                                            pos,
                                            size,
                                            text: old_combined.clone(),
                                            context: prev_ctx,
                                        };
                                        if self.apply(
                                            replace,
                                            combined_span,
                                            &new_combined,
                                            &old_combined,
                                            None,
                                            false,
                                        ) {
                                            return;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        self.clear();
        self.span = Some(span);
        let (corr, opts) = self.evaluate(word, before_word);
        self.correction = corr;
        self.options = opts;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feed(w: &mut Writing, edits: &mut Vec<(usize, usize, String, String)>, text: &str, tail: &str) {
        let mut rep = |_s: SourceId, pos: usize, size: usize, old: &str, new: &str| {
            edits.push((pos, size, old.to_string(), new.to_string()));
            true
        };
        let total = text.chars().count() + tail.chars().count();
        let after = tail.chars().next().map(|c| c.to_string()).unwrap_or_default();
        w.update(&mut rep, SourceId::Shell, text.chars().count(), total, tail_chars(text, 140), &after);
    }

    #[test]
    fn correct_undo_and_double_space() {
        let mut w = Writing::new();
        let mut edits = Vec::new();
        feed(&mut w, &mut edits, "This is teh", "");
        assert!(w.options.iter().any(|s| s == "the"));
        feed(&mut w, &mut edits, "This is teh ", "");
        assert_eq!(edits, vec![(12, 12, "teh ".into(), "the ".into())]);
        feed(&mut w, &mut edits, "This is the ", "");
        assert!(w.can_undo());
        feed(&mut w, &mut edits, "This is the", "");
        assert_eq!(edits.last().unwrap().2, "the");
        assert_eq!(edits.last().unwrap().3, "teh");

        let mut w2 = Writing::new();
        let mut edits2 = Vec::new();
        feed(&mut w2, &mut edits2, "hello", "");
        feed(&mut w2, &mut edits2, "hello ", "");
        feed(&mut w2, &mut edits2, "hello  ", "");
        assert_eq!(edits2, vec![(7, 7, "  ".into(), ". ".into())]);
    }

    #[test]
    fn context_rules_and_catchup() {
        let mut w = Writing::new();
        let mut edits = Vec::new();
        feed(&mut w, &mut edits, "ich bin im", "");
        feed(&mut w, &mut edits, "ich bin im ", "");
        assert!(edits.is_empty());

        feed(&mut w, &mut edits, "im", "");
        feed(&mut w, &mut edits, "im g", "");
        assert_eq!(edits, vec![(4, 4, "im g".into(), "I'm g".into())]);

        let mut w2 = Writing::new();
        let mut edits2 = Vec::new();
        feed(&mut w2, &mut edits2, "Done. now", "");
        feed(&mut w2, &mut edits2, "Done. now ", "");
        assert_eq!(edits2.last().unwrap().3, "Now ");

        let mut w3 = Writing::new();
        let mut edits3 = Vec::new();
        feed(&mut w3, &mut edits3, "con i", "");
        feed(&mut w3, &mut edits3, "con i ", "");
        assert!(edits3.is_empty());
    }

    #[test]
    fn literals_are_ignored() {
        for lit in ["https://site/teh", "git commit teh", "password: teh", "let x = teh", "ssh user@ip teh"] {
            let mut w = Writing::new();
            let mut edits = Vec::new();
            feed(&mut w, &mut edits, lit, "");
            assert!(w.options.is_empty(), "{lit}");
            feed(&mut w, &mut edits, &format!("{lit} "), "");
            assert!(edits.is_empty(), "{lit}");
        }
    }
}
