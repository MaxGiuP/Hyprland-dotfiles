//! Safe Rust wrapper over `src/c/atspi_shim.c` (lazy AT-SPI 2 watcher for GTK/Lunar).

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};

#[repr(C)]
struct IiAtspiWatcher {
    _private: [u8; 0],
}

pub enum AtspiEvent {
    Clear,
    Caret {
        pos: usize,
        size: usize,
        before: String,
        after: String,
        rect: Option<[i32; 4]>,
    },
}

extern "C" {
    fn ii_atspi_pump_glib();
    fn ii_atspi_watcher_new(
        pid: i32,
        is_entry: i32,
        cb: extern "C" fn(
            *mut c_void,
            i32,
            i32,
            i32,
            *const c_char,
            *const c_char,
            i32,
            i32,
            i32,
            i32,
            i32,
        ),
        user_data: *mut c_void,
        out_needs_retry: *mut i32,
    ) -> *mut IiAtspiWatcher;
    fn ii_atspi_watcher_try_attach(w: *mut IiAtspiWatcher) -> i32;
    fn ii_atspi_watcher_replace(
        w: *mut IiAtspiWatcher,
        pos: i32,
        size: i32,
        old_utf8: *const c_char,
        old_chars: i32,
        new_utf8: *const c_char,
        new_bytes: i32,
        new_chars: i32,
    ) -> i32;
    fn ii_atspi_watcher_free(w: *mut IiAtspiWatcher);
}

extern "C" fn trampoline(
    user_data: *mut c_void,
    kind: i32,
    pos: i32,
    size: i32,
    before_utf8: *const c_char,
    after_utf8: *const c_char,
    has_rect: i32,
    rx: i32,
    ry: i32,
    rw: i32,
    rh: i32,
) {
    if user_data.is_null() {
        return;
    }
    let queue = unsafe { &mut *(user_data as *mut Vec<AtspiEvent>) };
    if kind == 0 {
        queue.push(AtspiEvent::Clear);
        return;
    }
    let before = if before_utf8.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(before_utf8) }.to_string_lossy().into_owned()
    };
    let after = if after_utf8.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(after_utf8) }.to_string_lossy().into_owned()
    };
    let rect = if has_rect != 0 {
        Some([rx, ry, rw, rh])
    } else {
        None
    };
    queue.push(AtspiEvent::Caret {
        pos: pos.max(0) as usize,
        size: size.max(0) as usize,
        before,
        after,
        rect,
    });
}

pub struct AtspiWatcher {
    raw: *mut IiAtspiWatcher,
    queue: Box<Vec<AtspiEvent>>,
    pub needs_retry: bool,
    pub caret_rect: Option<[i32; 4]>,
}

impl AtspiWatcher {
    pub fn new(pid: i32, is_entry: bool) -> Option<Self> {
        let mut queue = Box::new(Vec::new());
        let mut retry: i32 = 0;
        let ptr = (&mut *queue as *mut Vec<AtspiEvent>) as *mut c_void;
        let raw = unsafe {
            ii_atspi_watcher_new(pid, if is_entry { 1 } else { 0 }, trampoline, ptr, &mut retry)
        };
        if raw.is_null() {
            return None;
        }
        Some(Self {
            raw,
            queue,
            needs_retry: retry != 0,
            caret_rect: None,
        })
    }

    pub fn try_attach(&mut self) {
        if self.needs_retry {
            self.needs_retry = unsafe { ii_atspi_watcher_try_attach(self.raw) } != 0;
        }
    }

    pub fn pump(&mut self) -> Vec<AtspiEvent> {
        unsafe { ii_atspi_pump_glib() };
        std::mem::take(&mut *self.queue)
    }

    pub fn replace(&mut self, pos: usize, size: usize, old: &str, new: &str) -> bool {
        let Ok(c_old) = CString::new(old) else { return false };
        let Ok(c_new) = CString::new(new) else { return false };
        let ok = unsafe {
            ii_atspi_watcher_replace(
                self.raw,
                pos as c_int,
                size as c_int,
                c_old.as_ptr(),
                old.chars().count() as c_int,
                c_new.as_ptr(),
                new.len() as c_int,
                new.chars().count() as c_int,
            )
        };
        ok != 0
    }
}

impl Drop for AtspiWatcher {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe { ii_atspi_watcher_free(self.raw) };
            self.raw = std::ptr::null_mut();
        }
    }
}
