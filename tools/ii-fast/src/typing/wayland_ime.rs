//! Wayland `zwp_input_method_v2` client with 2D popup surface caret probing and idle backoff.

use std::collections::{HashMap, VecDeque};
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd};
use std::time::{Duration, Instant};

use wayland_client::protocol::{wl_buffer, wl_callback, wl_compositor, wl_registry, wl_seat, wl_shm, wl_shm_pool, wl_surface};
use wayland_client::{Connection, Dispatch, EventQueue, QueueHandle};
use wayland_protocols::ext::idle_notify::v1::client::{ext_idle_notification_v1, ext_idle_notifier_v1};

use super::ime::{is_browser, DoneEvent, InputState, Sample};

pub mod im_v2 {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::backend as wayland_backend;
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("./protocols/input-method-unstable-v2.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("./protocols/input-method-unstable-v2.xml");
}

use im_v2::{zwp_input_method_manager_v2, zwp_input_method_v2, zwp_input_popup_surface_v2};

#[derive(Clone, Copy, PartialEq, Eq)]
enum BatchMode {
    Bracket,
    Coarse,
    Fine,
}

struct YBatch {
    id: u64,
    mode: BatchMode,
    pending: VecDeque<i32>,
    results: Vec<(i32, bool)>,
    base_hi: i32,
    _cb: wl_callback::WlCallback,
}

pub enum WaylandEvent {
    Changed(Sample),
    Reset,
    GeometryChanged,
}

#[derive(Clone)]
pub struct PendingApply {
    pub ticket: u64,
    pub due: Instant,
    pub pos: usize,
    pub size: usize,
    pub old: String,
    pub new: String,
}

pub struct WaylandIme {
    pub conn: Connection,
    pub queue: EventQueue<WaylandState>,
    pub qh: QueueHandle<WaylandState>,
    pub state: WaylandState,
}

pub struct WaylandState {
    pub input: InputState,
    pub seat: Option<wl_seat::WlSeat>,
    pub manager: Option<zwp_input_method_manager_v2::ZwpInputMethodManagerV2>,
    pub compositor: Option<wl_compositor::WlCompositor>,
    pub shm: Option<wl_shm::WlShm>,
    pub notifier: Option<ext_idle_notifier_v1::ExtIdleNotifierV1>,
    pub idle_version: u32,
    pub idle_notif: Option<ext_idle_notification_v1::ExtIdleNotificationV1>,
    pub method: Option<zwp_input_method_v2::ZwpInputMethodV2>,
    pub unavailable: bool,

    pub has_caret: bool,
    pub dist_right: i32,
    pub dist_bottom: i32,
    pub caret_width: i32,
    pub caret_height: i32,
    known_y: Option<i32>,
    reported_caret: Option<(bool, i32, i32, i32, i32)>,
    last_probe: Option<Instant>,
    awaiting_cursor_rect: bool,
    await_since: Option<Instant>,
    probe_due: Option<Instant>,
    probe_retries: u32,
    probe_exhausted: bool,
    last_text_change: Instant,
    refresh_due: Option<Instant>,
    refresh_ms: u64,
    expiry_due: Option<Instant>,
    awake: bool,

    _shm_fd: Option<OwnedFd>,
    shm_pool: Option<wl_shm_pool::WlShmPool>,
    x_surface: Option<wl_surface::WlSurface>,
    _x_popup: Option<zwp_input_popup_surface_v2::ZwpInputPopupSurfaceV2>,
    x_buf: Option<wl_buffer::WlBuffer>,
    y_surface: Option<wl_surface::WlSurface>,
    _y_popup: Option<zwp_input_popup_surface_v2::ZwpInputPopupSurfaceV2>,
    y_bufs: HashMap<i32, wl_buffer::WlBuffer>,
    y_batch: Option<YBatch>,
    y_batch_seq: u64,

    pub events: Vec<WaylandEvent>,
    pub pending_apply: Option<PendingApply>,
    qh: Option<QueueHandle<WaylandState>>,
}

impl WaylandState {
    fn new() -> Self {
        Self {
            input: InputState::new(),
            seat: None,
            manager: None,
            compositor: None,
            shm: None,
            notifier: None,
            idle_version: 0,
            idle_notif: None,
            method: None,
            unavailable: false,
            has_caret: false,
            dist_right: 0,
            dist_bottom: 0,
            caret_width: 0,
            caret_height: 0,
            known_y: None,
            reported_caret: None,
            last_probe: None,
            awaiting_cursor_rect: false,
            await_since: None,
            probe_due: None,
            probe_retries: 0,
            probe_exhausted: false,
            last_text_change: Instant::now(),
            refresh_due: None,
            refresh_ms: 0,
            expiry_due: None,
            awake: true,
            _shm_fd: None,
            shm_pool: None,
            x_surface: None,
            _x_popup: None,
            x_buf: None,
            y_surface: None,
            _y_popup: None,
            y_bufs: HashMap::new(),
            y_batch: None,
            y_batch_seq: 0,
            events: Vec::new(),
            pending_apply: None,
            qh: None,
        }
    }

    fn reset_caret(&mut self) {
        self.probe_due = None;
        self.has_caret = false;
        self.dist_right = 0;
        self.dist_bottom = 0;
        self.caret_width = 0;
        self.caret_height = 0;
        self.known_y = None;
        self.reported_caret = None;
        self.y_batch = None;
        self.last_probe = None;
        self.awaiting_cursor_rect = false;
        self.await_since = None;
        self.probe_retries = 0;
        self.probe_exhausted = false;
    }

    fn init_popup_probe(&mut self, qh: &QueueHandle<WaylandState>) {
        let (Some(method), Some(comp), Some(shm)) =
            (self.method.as_ref(), self.compositor.as_ref(), self.shm.as_ref())
        else {
            return;
        };
        let raw_fd = unsafe {
            let name = c"ii-typing-probe";
            libc::memfd_create(name.as_ptr(), libc::MFD_CLOEXEC)
        };
        if raw_fd < 0 {
            return;
        }
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };
        if unsafe { libc::ftruncate(fd.as_raw_fd(), 16384) } != 0 {
            return;
        }
        let pool = shm.create_pool(fd.as_fd(), 16384, qh, ());
        let region = comp.create_region(qh, ());
        let x_surf = comp.create_surface(qh, ());
        x_surf.set_input_region(Some(&region));
        let x_pop = method.get_input_popup_surface(&x_surf, qh, true);
        let x_buf = pool.create_buffer(0, 3840, 1, 3840 * 4, wl_shm::Format::Argb8888, qh, ());

        let y_surf = comp.create_surface(qh, ());
        y_surf.set_input_region(Some(&region));
        let y_pop = method.get_input_popup_surface(&y_surf, qh, false);
        region.destroy();

        self._shm_fd = Some(fd);
        self.shm_pool = Some(pool);
        self.x_surface = Some(x_surf);
        self._x_popup = Some(x_pop);
        self.x_buf = Some(x_buf);
        self.y_surface = Some(y_surf);
        self._y_popup = Some(y_pop);
    }

    fn get_y_buf(&mut self, height: i32, qh: &QueueHandle<WaylandState>) -> Option<wl_buffer::WlBuffer> {
        let h = height.clamp(8, 2240);
        if let Some(b) = self.y_bufs.get(&h) {
            return Some(b.clone());
        }
        let pool = self.shm_pool.as_ref()?;
        let b = pool.create_buffer(0, 1, h, 4, wl_shm::Format::Argb8888, qh, ());
        self.y_bufs.insert(h, b.clone());
        Some(b)
    }

    fn start_y_batch(&mut self, mode: BatchMode, heights: Vec<i32>, base_hi: i32, conn: &Connection, qh: &QueueHandle<WaylandState>) {
        if self.y_surface.is_none() || self.shm_pool.is_none() {
            return;
        }
        let mut bufs = Vec::with_capacity(heights.len());
        for &h in &heights {
            if let Some(b) = self.get_y_buf(h, qh) {
                bufs.push(b);
            } else {
                return;
            }
        }
        let Some(y_surf) = self.y_surface.as_ref() else { return };
        for b in &bufs {
            y_surf.attach(Some(b), 0, 0);
            y_surf.commit();
        }
        y_surf.attach(None, 0, 0);
        y_surf.commit();
        self.y_batch_seq = self.y_batch_seq.wrapping_add(1);
        let bid = self.y_batch_seq;
        let cb = conn.display().sync(qh, bid);
        self.y_batch = Some(YBatch {
            id: bid,
            mode,
            pending: heights.into_iter().collect(),
            results: Vec::new(),
            base_hi,
            _cb: cb,
        });
        let _ = conn.flush();
    }

    fn schedule_followup_probe(&mut self, delay_ms: u64) {
        if self.probe_due.is_some()
            || self.method.is_none()
            || !self.input.active
            || !self.input.allowed()
            || self.probe_exhausted
        {
            return;
        }
        self.probe_due = Some(Instant::now() + Duration::from_millis(delay_ms));
    }

    fn probe_caret(&mut self, force: bool, conn: &Connection, qh: &QueueHandle<WaylandState>) {
        if self.method.is_none()
            || self.x_surface.is_none()
            || self.y_surface.is_none()
            || self.shm_pool.is_none()
            || !self.input.active
            || !self.input.allowed()
        {
            return;
        }
        if self.probe_exhausted && !force {
            return;
        }
        if !force && self.has_caret {
            if let Some(lp) = self.last_probe {
                if lp.elapsed() < Duration::from_millis(60) {
                    return;
                }
            }
        }
        if let (Some(x_surf), Some(x_buf)) = (self.x_surface.as_ref(), self.x_buf.as_ref()) {
            x_surf.attach(Some(x_buf), 0, 0);
            x_surf.commit();
            x_surf.attach(None, 0, 0);
            x_surf.commit();
        }
        if self.has_caret {
            if let Some(ky) = self.known_y {
                let lo_h = (((ky - 20) / 8) * 8).max(8);
                let mut hi_h = (((ky + 20 + 7) / 8) * 8).min(2240);
                if hi_h <= lo_h {
                    hi_h = (lo_h + 8).min(2240);
                }
                self.start_y_batch(BatchMode::Bracket, vec![lo_h, hi_h], 0, conn, qh);
            }
        }
        let _ = conn.flush();
    }

    fn maybe_emit_geometry(&mut self) {
        let snap = (
            self.has_caret,
            self.dist_right,
            self.dist_bottom,
            self.caret_width,
            self.caret_height,
        );
        let emit = match self.reported_caret {
            None => true,
            Some(prev) => {
                prev.0 != snap.0
                    || (snap.1 - prev.1).abs() >= 24
                    || (snap.2 - prev.2).abs() >= 8
                    || (snap.4 - prev.4).abs() >= 6
            }
        };
        if emit {
            self.reported_caret = Some(snap);
            self.events.push(WaylandEvent::GeometryChanged);
        }
    }

    fn desired_refresh_ms(&self) -> u64 {
        if self.last_text_change.elapsed() < Duration::from_millis(1500) {
            60
        } else {
            300
        }
    }

    fn schedule(&mut self, conn: &Connection, qh: &QueueHandle<WaylandState>) {
        let typing = self.method.is_some()
            && self.input.active
            && self.input.allowed()
            && is_browser(&self.input.kind);
        if typing && self.idle_notif.is_none() {
            if let (Some(notifier), Some(seat)) = (self.notifier.as_ref(), self.seat.as_ref()) {
                let n = if self.idle_version >= 2 {
                    notifier.get_input_idle_notification(1200, seat, qh, ())
                } else {
                    notifier.get_idle_notification(1200, seat, qh, ())
                };
                self.idle_notif = Some(n);
                let _ = conn.flush();
            }
        }
        if typing && self.awake {
            let want_ms = self.desired_refresh_ms();
            if self.refresh_due.is_none() || self.refresh_ms != want_ms {
                self.refresh_ms = want_ms;
                self.refresh_due = Some(Instant::now() + Duration::from_millis(want_ms));
            }
        } else {
            self.refresh_due = None;
            self.refresh_ms = 0;
        }
    }

    fn refresh(&mut self, conn: &Connection) {
        if self.method.is_none()
            || !self.input.active
            || !self.input.allowed()
            || !is_browser(&self.input.kind)
        {
            self.refresh_due = None;
            self.refresh_ms = 0;
            return;
        }
        let awaiting_fresh = self.awaiting_cursor_rect
            && self
                .await_since
                .is_some_and(|t| t.elapsed() < Duration::from_millis(35));
        if self.input.waiting || self.y_batch.is_some() || awaiting_fresh {
            self.refresh_due = Some(Instant::now() + Duration::from_millis(self.refresh_ms.max(60)));
            return;
        }
        if let Some(m) = self.method.as_ref() {
            m.commit(self.input.serial);
            let _ = conn.flush();
        }
        let want_ms = self.desired_refresh_ms();
        self.refresh_ms = want_ms;
        self.refresh_due = Some(Instant::now() + Duration::from_millis(want_ms));
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for WaylandState {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global { name, interface, version } = event {
            match interface.as_str() {
                "wl_seat" if state.seat.is_none() => {
                    state.seat = Some(registry.bind::<wl_seat::WlSeat, _, _>(name, 1, qh, ()));
                }
                "zwp_input_method_manager_v2" if state.manager.is_none() => {
                    state.manager = Some(registry.bind::<zwp_input_method_manager_v2::ZwpInputMethodManagerV2, _, _>(name, 1, qh, ()));
                }
                "wl_compositor" if state.compositor.is_none() => {
                    state.compositor = Some(registry.bind::<wl_compositor::WlCompositor, _, _>(name, version.min(4), qh, ()));
                }
                "wl_shm" if state.shm.is_none() => {
                    state.shm = Some(registry.bind::<wl_shm::WlShm, _, _>(name, 1, qh, ()));
                }
                "ext_idle_notifier_v1" if state.notifier.is_none() => {
                    state.idle_version = version;
                    state.notifier = Some(registry.bind::<ext_idle_notifier_v1::ExtIdleNotifierV1, _, _>(name, version.min(2), qh, ()));
                }
                _ => {}
            }
        }
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_seat::WlSeat, _: wl_seat::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_compositor::WlCompositor, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_compositor::WlCompositor, _: wl_compositor::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_region::WlRegion, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_region::WlRegion, _: wl_region::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_shm::WlShm, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_shm::WlShm, _: wl_shm::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_shm_pool::WlShmPool, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_shm_pool::WlShmPool, _: wl_shm_pool::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_buffer::WlBuffer, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_buffer::WlBuffer, _: wl_buffer::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_surface::WlSurface, ()> for WaylandState {
    fn event(_: &mut Self, _: &wl_surface::WlSurface, _: wl_surface::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<ext_idle_notifier_v1::ExtIdleNotifierV1, ()> for WaylandState {
    fn event(_: &mut Self, _: &ext_idle_notifier_v1::ExtIdleNotifierV1, _: ext_idle_notifier_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<zwp_input_method_manager_v2::ZwpInputMethodManagerV2, ()> for WaylandState {
    fn event(_: &mut Self, _: &zwp_input_method_manager_v2::ZwpInputMethodManagerV2, _: zwp_input_method_manager_v2::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}

use wayland_client::protocol::wl_region;

impl Dispatch<ext_idle_notification_v1::ExtIdleNotificationV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &ext_idle_notification_v1::ExtIdleNotificationV1,
        event: ext_idle_notification_v1::Event,
        _: &(),
        conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_idle_notification_v1::Event::Idled => {
                state.awake = false;
                state.schedule(conn, qh);
            }
            ext_idle_notification_v1::Event::Resumed => {
                state.awake = true;
                state.schedule(conn, qh);
            }
            _ => {}
        }
    }
}

impl Dispatch<zwp_input_method_v2::ZwpInputMethodV2, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &zwp_input_method_v2::ZwpInputMethodV2,
        event: zwp_input_method_v2::Event,
        _: &(),
        conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            zwp_input_method_v2::Event::Activate => {
                state.reset_caret();
                state.awaiting_cursor_rect = true;
                let now = Instant::now();
                state.await_since = Some(now);
                state.last_text_change = now;
                state.input.activate();
                state.events.push(WaylandEvent::Reset);
            }
            zwp_input_method_v2::Event::Deactivate => {
                state.probe_due = None;
                state.y_batch = None;
                state.awaiting_cursor_rect = false;
                state.input.deactivate();
                state.events.push(WaylandEvent::Reset);
            }
            zwp_input_method_v2::Event::ContentType { hint, purpose } => {
                if state.input.content(hint, purpose) {
                    state.events.push(WaylandEvent::Reset);
                }
            }
            zwp_input_method_v2::Event::SurroundingText { text, cursor, anchor } => {
                state.input.surrounding(&text, cursor, anchor);
            }
            zwp_input_method_v2::Event::Done => {
                let prev_gen = state.input.generation;
                match state.input.done() {
                    DoneEvent::Invalidate => state.events.push(WaylandEvent::Reset),
                    DoneEvent::Changed(s) => state.events.push(WaylandEvent::Changed(s)),
                    DoneEvent::None => {}
                }
                if prev_gen != state.input.generation {
                    let now = Instant::now();
                    state.last_text_change = now;
                    state.probe_exhausted = false;
                    state.expiry_due = state
                        .input
                        .current
                        .as_ref()
                        .map(|_| now + Duration::from_millis(6200));
                    state.awaiting_cursor_rect = true;
                    state.await_since = Some(now);
                    state.probe_retries = 0;
                    if state.input.current.is_some() {
                        state.probe_caret(false, conn, qh);
                        state.schedule_followup_probe(25);
                    }
                } else if state.input.active
                    && state.input.allowed()
                    && !state.probe_exhausted
                    && state.probe_due.is_none()
                    && (state.awaiting_cursor_rect || !state.has_caret)
                {
                    state.schedule_followup_probe(25);
                }
                state.schedule(conn, qh);
            }
            zwp_input_method_v2::Event::Unavailable => {
                state.unavailable = true;
                state.method = None;
                state.reset_caret();
                state.input.deactivate();
                state.events.push(WaylandEvent::Reset);
                state.schedule(conn, qh);
            }
            _ => {}
        }
    }
}

impl Dispatch<zwp_input_popup_surface_v2::ZwpInputPopupSurfaceV2, bool> for WaylandState {
    fn event(
        state: &mut Self,
        _: &zwp_input_popup_surface_v2::ZwpInputPopupSurfaceV2,
        event: zwp_input_popup_surface_v2::Event,
        is_x: &bool,
        conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        let zwp_input_popup_surface_v2::Event::TextInputRectangle { x, y, width, height } = event;
        if *is_x {
            if (width, height) == (500, 500) || height <= 0 {
                state.y_batch = None;
                state.last_probe = None;
                if state.probe_retries >= 2 {
                    state.probe_exhausted = true;
                    state.awaiting_cursor_rect = false;
                } else {
                    state.awaiting_cursor_rect = true;
                    state.schedule_followup_probe(25);
                }
                return;
            }
            let need_coarse_y =
                (!state.has_caret || state.known_y.is_none()) && state.y_batch.is_none();
            state.has_caret = true;
            state.probe_exhausted = false;
            state.probe_retries = 0;
            state.last_probe = Some(Instant::now());
            state.dist_right = (3840 - x).max(0);
            state.caret_width = width.clamp(1, 200);
            state.caret_height = height.clamp(14, 120);
            if need_coarse_y {
                let heights: Vec<i32> = (160..=2080).step_by(160).collect();
                state.start_y_batch(BatchMode::Coarse, heights, 0, conn, qh);
            }
        } else {
            let Some(batch) = state.y_batch.as_mut() else { return };
            let Some(h) = batch.pending.pop_front() else { return };
            if (width, height) == (500, 500) || height <= 0 {
                state.y_batch = None;
                state.last_probe = None;
                state.awaiting_cursor_rect = true;
                return;
            }
            batch.results.push((h, y > 0));
        }
    }
}

impl Dispatch<wl_callback::WlCallback, u64> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        event: wl_callback::Event,
        bid: &u64,
        conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if !matches!(event, wl_callback::Event::Done { .. }) {
            return;
        }
        let Some(batch) = state.y_batch.take() else { return };
        if batch.id != *bid {
            state.y_batch = Some(batch);
            return;
        }
        if !batch.pending.is_empty() || !state.has_caret {
            return;
        }
        match batch.mode {
            BatchMode::Bracket => {
                if batch.results.len() != 2 {
                    return;
                }
                let (lo_h, lo_over) = batch.results[0];
                let (_hi_h, hi_over) = batch.results[1];
                let ky = state.known_y.unwrap_or(0);
                let still_in = (!lo_over && hi_over)
                    || (lo_h == 8 && lo_over && hi_over && ky <= 8);
                if still_in {
                    state.dist_bottom = ky;
                    state.awaiting_cursor_rect = false;
                    state.probe_retries = 0;
                    state.maybe_emit_geometry();
                } else {
                    let heights: Vec<i32> = (160..=2080).step_by(160).collect();
                    state.start_y_batch(BatchMode::Coarse, heights, 0, conn, qh);
                }
            }
            BatchMode::Coarse => {
                let (mut lo, mut hi) = (2080, 2240);
                for (h, over) in &batch.results {
                    if *over {
                        lo = h - 160;
                        hi = *h;
                        break;
                    }
                }
                let fine_hs: Vec<i32> = ((lo + 8).max(8)..hi).step_by(8).collect();
                if !fine_hs.is_empty() {
                    state.start_y_batch(BatchMode::Fine, fine_hs, hi, conn, qh);
                } else {
                    let est = (lo + hi) / 2;
                    state.known_y = Some(est);
                    state.dist_bottom = est;
                    state.awaiting_cursor_rect = false;
                    state.probe_retries = 0;
                    state.maybe_emit_geometry();
                }
            }
            BatchMode::Fine => {
                let mut est = batch.base_hi - 4;
                for (h, over) in &batch.results {
                    if *over {
                        est = h - 4;
                        break;
                    }
                }
                let est = est.max(0);
                state.known_y = Some(est);
                state.dist_bottom = est;
                state.awaiting_cursor_rect = false;
                state.probe_retries = 0;
                state.maybe_emit_geometry();
            }
        }
    }
}

impl WaylandIme {
    pub fn connect() -> Option<Self> {
        let conn = Connection::connect_to_env().ok()?;
        let display = conn.display();
        let mut queue = conn.new_event_queue::<WaylandState>();
        let qh = queue.handle();
        let _registry = display.get_registry(&qh, ());
        let mut state = WaylandState::new();
        state.qh = Some(qh.clone());
        queue.roundtrip(&mut state).ok()?;
        let (seat, manager) = (state.seat.clone()?, state.manager.clone()?);
        let method = manager.get_input_method(&seat, &qh, ());
        state.method = Some(method);
        state.init_popup_probe(&qh);
        queue.roundtrip(&mut state).ok()?;
        if state.unavailable {
            state.method = None;
        }
        Some(Self {
            conn,
            queue,
            qh,
            state,
        })
    }

    pub fn has_method(&self) -> bool {
        self.state.method.is_some()
    }

    pub fn focus(&mut self, kind: &str) {
        self.state.reset_caret();
        self.state.last_text_change = Instant::now();
        self.state.input.focus(kind);
        self.state.events.push(WaylandEvent::Reset);
        if self.state.input.active && self.state.input.allowed() {
            self.state.awaiting_cursor_rect = true;
            self.state.await_since = Some(Instant::now());
            self.state.probe_caret(true, &self.conn, &self.qh);
            self.state.schedule_followup_probe(25);
        }
        self.state.schedule(&self.conn, &self.qh);
    }

    pub fn replace(&mut self, pos: usize, size: usize, old: &str, new: &str) -> bool {
        if self.state.method.is_none()
            || self.state.input.current.is_none()
            || !self.state.input.allowed()
            || self.state.input.waiting
        {
            return false;
        }
        let ticket = self.state.input.generation;
        let delay = if is_browser(&self.state.input.kind) {
            self.state.refresh(&self.conn);
            Duration::from_millis(12)
        } else {
            Duration::ZERO
        };
        self.state.pending_apply = Some(PendingApply {
            ticket,
            due: Instant::now() + delay,
            pos,
            size,
            old: old.to_string(),
            new: new.to_string(),
        });
        true
    }

    pub fn fd(&self) -> i32 {
        self.conn.as_fd().as_raw_fd()
    }

    pub fn next_deadline(&self) -> Option<Instant> {
        let mut best: Option<Instant> = None;
        let mut consider = |opt: Option<Instant>| {
            if let Some(t) = opt {
                best = Some(match best {
                    Some(b) => b.min(t),
                    None => t,
                });
            }
        };
        consider(self.state.probe_due);
        consider(self.state.refresh_due);
        consider(self.state.expiry_due);
        consider(self.state.pending_apply.as_ref().map(|p| p.due));
        best
    }

    pub fn tick_timers(&mut self) {
        let now = Instant::now();
        if let Some(p) = self.state.pending_apply.take() {
            if now >= p.due {
                if p.ticket == self.state.input.generation {
                    if let Some((serial, del_bytes, text)) =
                        self.state.input.replace(p.pos, p.size, &p.old, &p.new)
                    {
                        if let Some(m) = self.state.method.as_ref() {
                            m.delete_surrounding_text(del_bytes, 0);
                            m.commit_string(text);
                            m.commit(serial);
                            let _ = self.conn.flush();
                        }
                    } else {
                        self.state.input.invalidate();
                        self.state.events.push(WaylandEvent::Reset);
                    }
                }
            } else {
                self.state.pending_apply = Some(p);
            }
        }
        if let Some(t) = self.state.probe_due {
            if now >= t {
                self.state.probe_due = None;
                if self.state.method.is_some()
                    && self.state.input.active
                    && self.state.input.allowed()
                    && !self.state.probe_exhausted
                {
                    if !self.state.has_caret {
                        if self.state.probe_retries >= 2 {
                            self.state.probe_exhausted = true;
                            self.state.awaiting_cursor_rect = false;
                        } else {
                            self.state.probe_retries += 1;
                            self.state.probe_caret(true, &self.conn, &self.qh);
                        }
                    } else {
                        self.state.probe_caret(true, &self.conn, &self.qh);
                    }
                }
            }
        }
        if let Some(t) = self.state.refresh_due {
            if now >= t {
                self.state.refresh_due = None;
                self.state.refresh(&self.conn);
            }
        }
        if let Some(t) = self.state.expiry_due {
            if now >= t {
                self.state.expiry_due = None;
                self.state.input.invalidate();
                self.state.events.push(WaylandEvent::Reset);
            }
        }
    }

    pub fn dispatch(&mut self, readable: bool) -> bool {
        if readable {
            if let Some(guard) = self.conn.prepare_read() {
                if guard.read().is_err() {
                    return false;
                }
            }
        }
        if self.queue.dispatch_pending(&mut self.state).is_err() {
            return false;
        }
        let _ = self.conn.flush();
        !self.state.unavailable
    }
}
