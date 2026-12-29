//! Live bridges into Max's signed-in Google web surfaces.
//!
//! - Find Hub      -> battery %, charging, network, device name, last-seen status, Ring
//! - Messages      -> recent conversations + connection state
//! - YouTube Music -> now playing, play/pause/next/prev/volume
//!
//! Everything runs inside the existing embedded WebKit session (same cookies),
//! so there is no extra login, no ADB and no Bluetooth Classic requirement.

use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::time::Duration;

use gtk4::glib;
use gtk4::prelude::*;
use gtk4::Stack;
use libadwaita as adw;
use phonelink_core::{Request, SmsConversationItem};
use serde_json::Value;
use webkit6::prelude::*;

use crate::client::rpc_async;
use crate::google_web::GoogleSurfaceView;

const FIND_POLL_SECS: u32 = 6;
const FIND_SOFT_REFRESH_TICKS: u32 = 15; // 15 * 6s = 90s
const BG_FIND_CYCLE_TICKS: u32 = 30; // 30 * 6s = 180s (3 min)
const BG_FIND_MAX_AWAKE_TICKS: u32 = 5; // 5 * 6s = 30s max awake window in background
const MESSAGES_POLL_SECS: u32 = 8;

fn eval_string(
    view: &GoogleSurfaceView,
    script: &str,
    cb: impl FnOnce(Option<String>) + 'static,
) {
    let mut cb_opt = Some(cb);
    let dispatched = view
        .with_webview(|wv| {
            let f = cb_opt.take().unwrap();
            wv.evaluate_javascript(
                script,
                None,
                None,
                webkit6::gio::Cancellable::NONE,
                move |res| match res {
                    Ok(val) if val.is_string() => f(Some(val.to_str().to_string())),
                    _ => f(None),
                },
            );
        })
        .is_some();
    if !dispatched {
        if let Some(f) = cb_opt.take() {
            f(None);
        }
    }
}

fn eval_json(view: &GoogleSurfaceView, script: &str, cb: impl FnOnce(Value) + 'static) {
    eval_string(view, script, move |s| {
        if let Some(v) = s.and_then(|s| serde_json::from_str::<Value>(&s).ok()) {
            cb(v);
        }
    });
}

// ── Find Hub ────────────────────────────────────────────────────────────────

const FIND_EXTRACT_JS_TEMPLATE: &str = r#"
(function(){
  try {
    var out = {};
    if (location.hostname.indexOf('accounts.google.com') !== -1) {
      out.needs_attention = true;
      return JSON.stringify(out);
    }
    var nodes = [];
    (function walk(root, depth){
      if (!root || depth > 12 || !root.querySelectorAll) return;
      var els = root.querySelectorAll('*');
      for (var i = 0; i < els.length; i++) {
        nodes.push(els[i]);
        if (els[i].shadowRoot) walk(els[i].shadowRoot, depth + 1);
      }
    })(document, 0);

    var pixelRe = /\b(?:Google\s+)?Pixel\s*\d+(?:\s*(?:Pro\s*XL|Pro\s*Fold|Pro|XL|a|Fold))?\b/i;
    var pctRe = /(^|[^\d])(100|[1-9]?\d)\s*%/;
    var battWords = /batter|akku|batteria|charg|lade|carica/i;
    var chargingRe = /(charging|wird geladen|l\u00e4dt|in carica|carica in corso|battery_charging|bolt)/i;
    var notChargingRe = /(not charging|nicht geladen|wird nicht geladen|non in carica)/i;
    var actionRe = /(play sound|ton abspielen|fai squillare|riproduci suono|secure|sichern|blocca|proteggi|contrassegna|smarrito|erase|l\u00f6schen|inizializza|ripristina|cancella|reset|directions|route|indicazioni|refresh|aktualisieren|aggiorna|sign out|abmelden|esci|google|privacy|datenschutz|terms|nutzungsbedingungen|help|hilfe|blocco remoto|dispositivi|persone|mappa|satellite)/i;
    var statusRe = /(last seen|zuletzt|ultimo accesso|ultimo rilevamento|ultima posizione|online|connected|verbunden|connesso|in verbindung|just now|gerade eben|adesso|\bago\b|minuti fa|minuto fa|ora fa|ore fa|vor\s+\d|\d+\s*(?:min|h|std)\b)/i;
    var iconWordRe = /^(?:wifi|network_wifi|wifi_[a-z0-9_]+|signal_wifi[a-z0-9_]*|battery_[a-z0-9_]+|bolt|settings|refresh|arrow_back|lock|devices_other|group|close|menu|search|check|info)$/i;
    var wifiRe = /^(?:wi-?fi|wlan)\s*[:\u00b7-]?\s*(.+)$/i;

    var target = __TARGET__;
    var targetLc = String(target || '').toLowerCase();
    var targetEls = [], fallbackName = '';
    var deviceName = '', battery = null, charging = null, battScore = 0, battEl = null;
    var status = '', wifi = '';
    for (var n = 0; n < nodes.length; n++) {
      var el = nodes[n];
      var tag = el.tagName;
      if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'NOSCRIPT') continue;
      var aria = (el.getAttribute && el.getAttribute('aria-label')) || '';
      var own = el.childElementCount === 0 ? String(el.textContent || '').trim() : '';

      if (own && own.toLowerCase() === targetLc) { deviceName = target; targetEls.push(el); }
      if (!fallbackName) {
        var src = own.length && own.length < 60 ? own : (aria.length < 60 ? aria : '');
        var dm = src.match(pixelRe);
        if (dm) fallbackName = dm[0].replace(/^Google\s+/i, '').trim();
      }

      var cands = [aria, own];
      for (var c = 0; c < cands.length; c++) {
        var t = cands[c];
        if (!t || t.length > 80) continue;
        var m = t.match(pctRe);
        if (!m) continue;
        var parent = el.parentElement;
        var ctx = t + ' ';
        if (parent) {
          ctx += ((parent.getAttribute && parent.getAttribute('aria-label')) || '') + ' ';
          ctx += String(parent.textContent || '').slice(0, 160);
          if (parent.parentElement) ctx += ' ' + String(parent.parentElement.textContent || '').slice(0, 160);
        }
        var score = 0;
        if (battWords.test(t)) score += 3;
        if (battWords.test(ctx)) score += 2;
        if (/^\s*\d{1,3}\s*%\s*$/.test(t)) score += 1;
        if (score > battScore) {
          battScore = score;
          battery = parseInt(m[2], 10);
          charging = chargingRe.test(ctx) && !notChargingRe.test(ctx);
          battEl = el;
        }
      }

      if (own && own.length >= 3 && own.length <= 64 && !actionRe.test(own)) {
        var wm = own.match(wifiRe);
        if (wm && !wifi) wifi = wm[1].trim();
        if (!status && statusRe.test(own) && !pctRe.test(own)) status = own;
      }
      if (!wifi && own && /^(wifi|network_wifi|wifi_[a-z0-9_]+|signal_wifi[a-z0-9_]*)$/.test(own) && el.parentElement) {
        var sibText = String(el.parentElement.textContent || '').replace(own, '').trim();
        if (sibText && sibText.length <= 48 && !pctRe.test(sibText) && !actionRe.test(sibText)) wifi = sibText;
      }
    }

    if (!wifi && battEl) {
      var anc = battEl.parentElement;
      for (var d = 0; d < 3 && anc && !wifi; d++, anc = anc.parentElement) {
        var leaves = anc.querySelectorAll('*');
        for (var j = 0; j < leaves.length; j++) {
          var lf = leaves[j];
          if (lf.childElementCount !== 0) continue;
          var lt = String(lf.textContent || '').trim();
          if (!lt || lt.length < 2 || lt.length > 36) continue;
          if (pctRe.test(lt) || statusRe.test(lt) || actionRe.test(lt) || iconWordRe.test(lt)) continue;
          if (pixelRe.test(lt) || lt.toLowerCase() === targetLc) continue;
          wifi = lt;
          break;
        }
      }
    }

    if (battery === null && targetEls.length && (!window.__plSelAt || Date.now() - window.__plSelAt > 20000)) {
      window.__plSelAt = Date.now();
      try { targetEls[0].click(); } catch (_) {}
    }
    if (!deviceName && !targetLc) deviceName = fallbackName;

    var body = String((document.body && document.body.innerText) || '').slice(0, 4000);
    var needs = battery === null && !deviceName &&
      /(verify it'?s you|best\u00e4tige|verifica che sei tu|confirm it'?s you|sign in to continue)/i.test(body);

    out.device_name = deviceName;
    out.battery = battery;
    out.charging = charging;
    out.status = status;
    out.wifi = wifi;
    out.needs_attention = needs;
    return JSON.stringify(out);
  } catch (err) {
    return JSON.stringify({ error: String(err) });
  }
})()
"#;

const FIND_SOFT_REFRESH_JS: &str = r#"
(function(){
  var sel = 'button[aria-label*="refresh" i],button[aria-label*="aktualisieren" i],button[aria-label*="aggiorna" i],[role=button][aria-label*="refresh" i]';
  var b = document.querySelector(sel);
  if (b) { b.click(); return 'clicked'; }
  return 'none';
})()
"#;

const FIND_RING_JS: &str = r#"
(function(){
  var re = /(play sound|ton abspielen|fai squillare|riproduci suono|klingeln lassen|sonar)/i;
  var all = [];
  (function walk(r, d){
    if (!r || d > 12 || !r.querySelectorAll) return;
    var b = r.querySelectorAll('button,[role=button],a');
    for (var i = 0; i < b.length; i++) all.push(b[i]);
    var e = r.querySelectorAll('*');
    for (var j = 0; j < e.length; j++) if (e[j].shadowRoot) walk(e[j].shadowRoot, d + 1);
  })(document, 0);
  for (var k = 0; k < all.length; k++) {
    var t = (((all[k].getAttribute && all[k].getAttribute('aria-label')) || '') + ' ' + (all[k].textContent || '')).trim();
    if (re.test(t)) {
      if (/stop|beenden|ferma/i.test(t)) return 'already';
      all[k].click();
      return 'clicked';
    }
  }
  return 'not-found';
})()
"#;

// ── Messages ────────────────────────────────────────────────────────────────

const MESSAGES_EXTRACT_JS: &str = r#"
(function(){
  try {
    var items = Array.prototype.slice.call(document.querySelectorAll('mws-conversation-list-item'), 0, 5);
    var convs = [];
    for (var i = 0; i < items.length; i++) {
      var it = items[i];
      var a = it.querySelector('a') || it;
      var nameEl = it.querySelector('[data-e2e-conversation-name], .name, h3, h2');
      var snipEl = it.querySelector('[data-e2e-conversation-snippet], mws-conversation-snippet, .snippet-text, .snippet');
      var lines = String(it.innerText || '').split('\n').map(function(s){ return s.trim(); }).filter(Boolean);
      var contact = (nameEl && nameEl.textContent.trim()) || lines[0] || '';
      var body = ((snipEl && snipEl.textContent) || lines[1] || '').replace(/\s+/g, ' ').trim();
      var unread = (a.classList && a.classList.contains('unread')) ||
        !!it.querySelector('.unread') ||
        a.getAttribute('data-e2e-is-unread') === 'true';
      if (contact) convs.push({ contact: contact, body: body, unread: !!unread });
    }
    var pairing = !!document.querySelector('mw-qr-code, mws-qr-code, mw-authentication-container');
    return JSON.stringify({ convs: convs, connected: items.length > 0 && !pairing, pairing: pairing });
  } catch (err) {
    return JSON.stringify({ error: String(err) });
  }
})()
"#;

// ── Bridges ─────────────────────────────────────────────────────────────────

pub struct GoogleBridges {
    find: Rc<GoogleSurfaceView>,
    messages: Rc<GoogleSurfaceView>,
    stack: Stack,
    select_tab: Rc<dyn Fn(&str)>,
    window: adw::ApplicationWindow,
    last_find: RefCell<String>,
    last_messages: RefCell<String>,
    find_ticks: Cell<u32>,
    bg_find_div: Cell<u32>,
    bg_find_awake_ticks: Cell<u32>,
    bg_msg_div: Cell<u32>,
    target_js: String,
}

impl GoogleBridges {
    pub fn new(
        find: Rc<GoogleSurfaceView>,
        messages: Rc<GoogleSurfaceView>,
        stack: Stack,
        select_tab: Rc<dyn Fn(&str)>,
        window: adw::ApplicationWindow,
    ) -> Rc<Self> {
        Rc::new(Self {
            find,
            messages,
            stack,
            select_tab,
            window,
            last_find: RefCell::new(String::new()),
            last_messages: RefCell::new(String::new()),
            find_ticks: Cell::new(0),
            bg_find_div: Cell::new(0),
            bg_find_awake_ticks: Cell::new(0),
            bg_msg_div: Cell::new(0),
            target_js: {
                let cfg = phonelink_core::PhoneLinkConfig::load();
                let name = if cfg.device_name.trim().is_empty() {
                    "Pixel 10".to_string()
                } else {
                    cfg.device_name.trim().to_string()
                };
                serde_json::to_string(&name).unwrap_or_else(|_| "\"Pixel 10\"".into())
            },
        })
    }

    pub fn start(self: &Rc<Self>) {
        let me = self.clone();
        glib::timeout_add_seconds_local(FIND_POLL_SECS, move || {
            if !me.window.is_visible() {
                if me.find.is_loaded() {
                    let awake = me.bg_find_awake_ticks.get().saturating_add(1);
                    me.bg_find_awake_ticks.set(awake);
                    me.poll_find();
                    if awake >= BG_FIND_MAX_AWAKE_TICKS
                        && me.stack.visible_child_name().as_deref() != Some("find")
                    {
                        me.find.unload();
                        me.bg_find_awake_ticks.set(0);
                    }
                } else {
                    let d = me.bg_find_div.get().wrapping_add(1);
                    me.bg_find_div.set(d);
                    if d % BG_FIND_CYCLE_TICKS == 0 {
                        me.bg_find_awake_ticks.set(0);
                        me.find.ensure_loaded();
                    }
                }
                return glib::ControlFlow::Continue;
            }
            me.bg_find_awake_ticks.set(0);
            me.poll_find();
            glib::ControlFlow::Continue
        });
        let me = self.clone();
        glib::timeout_add_seconds_local(MESSAGES_POLL_SECS, move || {
            if !me.window.is_visible() {
                let d = me.bg_msg_div.get().wrapping_add(1);
                me.bg_msg_div.set(d);
                if d % 3 != 0 {
                    return glib::ControlFlow::Continue;
                }
            }
            me.poll_messages();
            glib::ControlFlow::Continue
        });
        let me = self.clone();
        self.window.connect_notify_local(Some("visible"), move |win, _| {
            if win.is_visible() {
                me.bg_find_div.set(0);
                me.bg_find_awake_ticks.set(0);
                me.bg_msg_div.set(0);
                me.find.ensure_loaded();
                me.poll_find();
                me.poll_messages();
            }
        });
    }

    fn poll_find(self: &Rc<Self>) {
        if !self.find.is_loaded() {
            return;
        }
        let ticks = self.find_ticks.get().wrapping_add(1);
        self.find_ticks.set(ticks);
        if ticks % FIND_SOFT_REFRESH_TICKS == 0
            && self.stack.visible_child_name().as_deref() != Some("find")
        {
            eval_string(&self.find, FIND_SOFT_REFRESH_JS, |_| {});
        }

        let me = self.clone();
        let script = FIND_EXTRACT_JS_TEMPLATE.replace("__TARGET__", &self.target_js);
        eval_json(&self.find, &script, move |v| {
            if v.get("error").is_some() {
                return;
            }
            let battery = v
                .get("battery")
                .and_then(Value::as_i64)
                .map(|b| b as i32)
                .filter(|b| (0..=100).contains(b));
            let needs_attention = v.get("needs_attention").and_then(Value::as_bool);
            let key = v.to_string();
            if *me.last_find.borrow() != key {
                *me.last_find.borrow_mut() = key;

                let str_field = |name: &str| {
                    v.get(name)
                        .and_then(Value::as_str)
                        .map(|s| s.trim().to_string())
                        .filter(|s| !s.is_empty())
                };
                let req = Request::IngestGoogleTelemetry {
                    device_name: str_field("device_name"),
                    battery,
                    charging: if battery.is_some() {
                        v.get("charging").and_then(Value::as_bool)
                    } else {
                        None
                    },
                    wifi_ssid: str_field("wifi"),
                    phone_status_text: str_field("status"),
                    find_needs_attention: needs_attention,
                    messages_connected: None,
                    conversations: None,
                    media: None,
                };
                rpc_async(req, |_| {});
            }
            if (battery.is_some() || needs_attention == Some(true))
                && !me.window.is_visible()
                && me.stack.visible_child_name().as_deref() != Some("find")
            {
                me.find.unload();
                me.bg_find_awake_ticks.set(0);
            }
        });
    }

    fn poll_messages(self: &Rc<Self>) {
        if !self.messages.is_loaded() {
            return;
        }
        let me = self.clone();
        eval_json(&self.messages, MESSAGES_EXTRACT_JS, move |v| {
            if v.get("error").is_some() {
                return;
            }
            let key = v.to_string();
            if *me.last_messages.borrow() == key {
                return;
            }
            *me.last_messages.borrow_mut() = key;

            let convs: Vec<SmsConversationItem> = v
                .get("convs")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .enumerate()
                        .filter_map(|(i, c)| {
                            let contact = c.get("contact")?.as_str()?.trim().to_string();
                            if contact.is_empty() {
                                return None;
                            }
                            let body = c
                                .get("body")
                                .and_then(Value::as_str)
                                .unwrap_or("")
                                .trim()
                                .to_string();
                            let unread = c.get("unread").and_then(Value::as_bool).unwrap_or(false);
                            let sent = ["You:", "Ich:", "Tu:", "Du:"]
                                .iter()
                                .any(|p| body.starts_with(p));
                            Some(SmsConversationItem {
                                contact: contact.clone(),
                                address: contact,
                                body,
                                timestamp: 0,
                                thread_id: i as i64,
                                read: !unread,
                                sent,
                            })
                        })
                        .collect()
                })
                .unwrap_or_default();
            let connected = v.get("connected").and_then(Value::as_bool).unwrap_or(false);
            let req = Request::IngestGoogleTelemetry {
                device_name: None,
                battery: None,
                charging: None,
                wifi_ssid: None,
                phone_status_text: None,
                find_needs_attention: None,
                messages_connected: Some(connected),
                conversations: if connected { Some(convs) } else { None },
                media: None,
            };
            rpc_async(req, |_| {});
        });
    }

    fn show_tab(&self, tab: &str) {
        (self.select_tab)(tab);
        self.window.present();
    }

    pub fn ring(self: &Rc<Self>) {
        self.find.ensure_loaded();
        self.show_tab("find");
        self.try_ring(0);
    }

    fn try_ring(self: &Rc<Self>, attempt: u32) {
        let me = self.clone();
        let delay = if attempt == 0 { 400 } else { 1000 };
        glib::timeout_add_local_once(Duration::from_millis(delay), move || {
            let me2 = me.clone();
            eval_string(&me.find, FIND_RING_JS, move |res| {
                if res.as_deref() == Some("not-found") && attempt < 14 {
                    me2.try_ring(attempt + 1);
                }
            });
        });
    }
}
