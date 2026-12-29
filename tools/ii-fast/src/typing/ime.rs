//! Bounded text-input-v2 state machine. No keyboard capture, preedit, or synthetic keys.

use std::sync::OnceLock;
use std::time::{Duration, Instant};

use regex::Regex;

use super::session::tail_chars;

pub const PRIVATE: u32 = 0x40 | 0x80; // hidden_text | sensitive_data
pub const PROSE: u32 = 0x01 | 0x02 | 0x200; // completion | spellchecking | multiline

pub fn is_browser(kind: &str) -> bool {
    matches!(kind, "chromium-writing" | "chromium" | "firefox-writing" | "firefox")
}

fn is_mozilla(kind: &str) -> bool {
    matches!(kind, "firefox-writing" | "firefox")
}

fn is_client(kind: &str) -> bool {
    matches!(kind, "native" | "prose") || is_browser(kind)
}

fn phrase_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?:^|\s)[^\W\d_]{1,30}[,.:!?]?\s+[^\W\d_’']*['’]?[^\W\d_]*(?:[ \u{a0}]{1,2}|[.,!?;:][ \u{a0}]?)?$").unwrap()
    })
}

fn first_lower_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^[a-zäöüßàèéìòù'’]{1,32}[ \u{a0}.,!?;:]?$").unwrap())
}

fn url_bar_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)^(?:[a-z-]+:|(?:[\w-]+\.)+[a-z]{2,}(?:/|$))").unwrap())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Sample {
    pub pos: usize,
    pub size: usize,
    pub before: String,
    pub after: String,
}

#[derive(Clone, Debug)]
struct Deletion {
    transient: Sample,
    prior: Sample,
    expiry: Instant,
}

pub enum DoneEvent {
    None,
    Invalidate,
    Changed(Sample),
}

pub struct InputState {
    pub address: bool,
    pub serial: u32,
    pub kind: String,
    pub active: bool,
    pub content_type: Option<(u32, u32)>,
    pub generation: u64,
    pub pending: Option<Sample>,
    pub current: Option<Sample>,
    deletion: Option<Deletion>,
    pub waiting: bool,
}

impl InputState {
    pub fn new() -> Self {
        Self {
            address: false,
            serial: 0,
            kind: String::new(),
            active: false,
            content_type: None,
            generation: 1,
            pending: None,
            current: None,
            deletion: None,
            waiting: false,
        }
    }

    fn clear_raw(&mut self) {
        self.generation = self.generation.wrapping_add(1);
        self.pending = None;
        self.current = None;
        self.deletion = None;
        self.waiting = false;
    }

    pub fn invalidate(&mut self) {
        self.clear_raw();
    }

    pub fn focus(&mut self, kind: &str) {
        self.kind = kind.to_string();
        self.clear_raw();
    }

    pub fn activate(&mut self) {
        self.address = false;
        self.active = true;
        self.content_type = None;
        self.clear_raw();
    }

    pub fn deactivate(&mut self) {
        self.active = false;
        self.content_type = None;
        self.clear_raw();
    }

    pub fn allowed(&self) -> bool {
        if self.address || !self.active {
            return false;
        }
        let Some((hints, purpose)) = self.content_type else {
            return false;
        };
        if purpose != 0 || (hints & PRIVATE) != 0 {
            return false;
        }
        if self.kind == "prose" || is_browser(&self.kind) {
            return true;
        }
        self.kind == "native" && (hints & PROSE) != 0
    }

    /// Returns true if the caller should reset downstream writing state.
    pub fn content(&mut self, hints: u32, purpose: u32) -> bool {
        let mut reset = false;
        if self.content_type.is_some() && self.content_type != Some((hints, purpose)) {
            let pending = self.pending.take();
            let waiting = self.waiting;
            self.clear_raw();
            self.pending = pending;
            self.waiting = waiting;
            reset = true;
        }
        self.content_type = Some((hints, purpose));
        if !self.allowed() {
            self.clear_raw();
            reset = true;
        }
        reset
    }

    pub fn surrounding(&mut self, text: &str, cursor: u32, anchor: u32) {
        if is_browser(&self.kind) && url_bar_re().is_match(text) {
            self.address = true;
        }
        self.waiting = true;
        self.pending = None;
        if !self.active
            || !is_client(&self.kind)
            || cursor != anchor
            || (self.content_type.is_some() && !self.allowed())
        {
            return;
        }
        let cur = cursor as usize;
        if cur > text.len() || text.len() > 4000 || !text.is_char_boundary(cur) {
            return;
        }
        let prefix = &text[..cur];
        let pos = prefix.chars().count();
        let size = text.chars().count();
        let before = tail_chars(prefix, 140).to_string();
        let after = text[cur..].chars().next().map(|c| c.to_string()).unwrap_or_default();
        self.pending = Some(Sample {
            pos,
            size,
            before,
            after,
        });
    }

    pub fn done(&mut self) -> DoneEvent {
        self.serial = self.serial.wrapping_add(1);
        if self.active && self.content_type.is_none() {
            self.content_type = Some((0, 0));
        }
        if !self.waiting {
            return DoneEvent::None;
        }
        let sample = self.pending.take();
        self.waiting = false;
        let Some(sample) = sample else {
            self.clear_raw();
            return DoneEvent::Invalidate;
        };
        if !self.allowed() {
            self.clear_raw();
            return DoneEvent::Invalidate;
        }
        if let Some(del) = self.deletion.clone() {
            let placeholder = is_mozilla(&self.kind)
                && del.transient.size == 0
                && ((sample.pos == 1 && sample.size == 1 && sample.before == "\n" && sample.after.is_empty())
                    || (sample.pos == 0 && sample.size == 1 && sample.before.is_empty() && sample.after == "\n"));
            if (sample == del.transient || sample == del.prior || placeholder)
                && Instant::now() < del.expiry
            {
                return DoneEvent::None;
            }
            self.deletion = None;
        }
        if matches!(self.kind.as_str(), "chromium" | "firefox") {
            let hints = self.content_type.map(|(h, _)| h).unwrap_or(0);
            if (hints & PROSE) == 0
                && !phrase_re().is_match(&sample.before)
                && !first_lower_re().is_match(&sample.before)
            {
                self.clear_raw();
                return DoneEvent::Invalidate;
            }
        }
        if self.current.as_ref() != Some(&sample) {
            self.generation = self.generation.wrapping_add(1);
            self.current = Some(sample.clone());
            return DoneEvent::Changed(sample);
        }
        DoneEvent::None
    }

    /// Returns `(serial, delete_utf8_bytes, insert_text)`.
    pub fn replace(
        &mut self,
        pos: usize,
        size: usize,
        old: &str,
        new: &str,
    ) -> Option<(u32, u32, String)> {
        if !self.allowed() || self.waiting || old.is_empty() || new.is_empty() {
            return None;
        }
        let cur = self.current.clone()?;
        if cur.pos != pos || cur.size != size {
            return None;
        }
        let mut eff_old = old.to_string();
        if eff_old.ends_with(' ') && cur.before.ends_with('\u{a0}') {
            eff_old.pop();
            eff_old.push('\u{a0}');
        }
        if !cur.before.ends_with(&eff_old) {
            return None;
        }
        let old_chars = eff_old.chars().count();
        let before_trimmed = &cur.before[..cur.before.len() - eff_old.len()];
        let transient = Sample {
            pos: pos.saturating_sub(old_chars),
            size: size.saturating_sub(old_chars),
            before: before_trimmed.to_string(),
            after: cur.after.clone(),
        };
        let delete_bytes = eff_old.len() as u32;
        self.deletion = Some(Deletion {
            transient,
            prior: cur,
            expiry: Instant::now() + Duration::from_millis(150),
        });
        self.current = None;
        Some((self.serial, delete_bytes, new.to_string()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feed(st: &mut InputState, text: &str, cursor: Option<u32>, anchor: Option<u32>) -> DoneEvent {
        let c = cursor.unwrap_or(text.len() as u32);
        let a = anchor.unwrap_or(c);
        st.surrounding(text, c, a);
        st.done()
    }

    #[test]
    fn multibyte_offsets_and_nbsp() {
        let mut st = InputState::new();
        st.focus("native");
        st.activate();
        st.content(3, 0);
        let _ = feed(&mut st, "è 👍 perche ", None, None);
        let cur = st.current.clone().unwrap();
        let rep = st.replace(cur.pos, cur.size, "perche ", "perché ").unwrap();
        assert_eq!(rep.1, 7);
        assert_eq!(rep.2, "perché ");

        let mut st2 = InputState::new();
        st2.focus("native");
        st2.activate();
        st2.content(3, 0);
        let _ = feed(&mut st2, "teh\u{a0}", None, None);
        let cur2 = st2.current.clone().unwrap();
        let rep2 = st2.replace(cur2.pos, cur2.size, "teh ", "the ").unwrap();
        assert_eq!(rep2.1, 5); // "teh" (3) + NBSP (2 bytes)
    }

    #[test]
    fn invalid_utf8_and_private_fields_blocked() {
        let mut st = InputState::new();
        st.focus("native");
        st.activate();
        st.content(3, 0);
        assert!(matches!(feed(&mut st, "😄 teh", Some(1), None), DoneEvent::Invalidate));
        assert!(matches!(feed(&mut st, "teh ", Some(4), Some(1)), DoneEvent::Invalidate));

        st.content(0x40, 0);
        st.surrounding("teh", 3, 3);
        assert!(st.pending.is_none());
    }

    #[test]
    fn url_bar_stays_excluded_until_reactivate() {
        let mut st = InputState::new();
        st.focus("chromium-writing");
        st.activate();
        st.content(0, 0);
        let _ = feed(&mut st, "https://example.org", None, None);
        assert!(matches!(feed(&mut st, "teh", None, None), DoneEvent::Invalidate));
        st.activate();
        st.content(0, 0);
        assert!(matches!(feed(&mut st, "teh", None, None), DoneEvent::Changed(_)));
    }
}
