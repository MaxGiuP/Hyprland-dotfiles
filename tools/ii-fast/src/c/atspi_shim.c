#include <atspi/atspi.h>
#include <glib.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void (*IiAtspiCallback)(
    void *user_data,
    int32_t kind,      /* 0 = clear, 1 = caret text sample */
    int32_t pos,
    int32_t size,
    const char *before_utf8,
    const char *after_utf8,
    int32_t has_rect,
    int32_t rect_x,
    int32_t rect_y,
    int32_t rect_w,
    int32_t rect_h
);

typedef struct {
    int32_t pid;
    int32_t is_entry;
    int32_t closed;
    int32_t registered_count;
    int32_t attempts;
    AtspiAccessible *app;
    AtspiAccessible *source;
    AtspiEventListener *listener;
    IiAtspiCallback cb;
    void *user_data;
} IiAtspiWatcher;

static gboolean g_atspi_initialized = FALSE;

static int ensure_atspi_init(void) {
    if (!g_atspi_initialized) {
        if (atspi_init() != 0 && !atspi_is_initialized()) {
            return 0;
        }
        atspi_set_timeout(250, 500);
        g_atspi_initialized = TRUE;
    }
    return 1;
}

void ii_atspi_pump_glib(void) {
    if (!g_atspi_initialized) {
        return;
    }
    GMainContext *ctx = g_main_context_default();
    while (g_main_context_iteration(ctx, FALSE)) {
    }
}

static int name_allowed(const char *name, int32_t is_entry) {
    if (!name) {
        return 0;
    }
    if (is_entry) {
        return strcmp(name, "lunar") == 0 || strcmp(name, "org.lunar.Lunar") == 0;
    }
    return strcmp(name, "org.xfce.mousepad") == 0
        || strcmp(name, "mousepad") == 0
        || strcmp(name, "org.gnome.gedit") == 0
        || strcmp(name, "gedit") == 0;
}

static int check_eligible(IiAtspiWatcher *w, AtspiAccessible *src) {
    if (!w || w->closed || !src || !w->app) {
        return 0;
    }
    GError *err = NULL;
    AtspiAccessible *src_app = atspi_accessible_get_application(src, &err);
    g_clear_error(&err);
    int same_app = (src_app == w->app);
    if (src_app) {
        g_object_unref(src_app);
    }
    if (!same_app) {
        return 0;
    }
    AtspiRole role = atspi_accessible_get_role(src, &err);
    if (err || role != ATSPI_ROLE_TEXT) {
        g_clear_error(&err);
        return 0;
    }
    if (!atspi_accessible_is_editable_text(src)) {
        return 0;
    }
    AtspiStateSet *states = atspi_accessible_get_state_set(src);
    if (!states) {
        return 0;
    }
    int ok = atspi_state_set_contains(states, ATSPI_STATE_FOCUSED)
        && atspi_state_set_contains(states, ATSPI_STATE_EDITABLE)
        && atspi_state_set_contains(states, ATSPI_STATE_SHOWING)
        && atspi_state_set_contains(states, ATSPI_STATE_VISIBLE)
        && atspi_state_set_contains(states, ATSPI_STATE_ENABLED)
        && !atspi_state_set_contains(states, ATSPI_STATE_READ_ONLY)
        && !atspi_state_set_contains(states, ATSPI_STATE_DEFUNCT);
    if (ok) {
        if (w->is_entry) {
            ok = atspi_state_set_contains(states, ATSPI_STATE_SINGLE_LINE)
                || atspi_state_set_contains(states, ATSPI_STATE_MULTI_LINE);
        } else {
            ok = atspi_state_set_contains(states, ATSPI_STATE_MULTI_LINE);
        }
    }
    g_object_unref(states);
    if (!ok) {
        return 0;
    }
    AtspiText *text_iface = atspi_accessible_get_text_iface(src);
    if (!text_iface) {
        return 0;
    }
    gint n_sel = atspi_text_get_n_selections(text_iface, &err);
    g_object_unref(text_iface);
    if (err || n_sel != 0) {
        g_clear_error(&err);
        return 0;
    }
    return 1;
}

static void emit_clear(IiAtspiWatcher *w) {
    if (w->source) {
        g_object_unref(w->source);
        w->source = NULL;
    }
    if (w->cb) {
        w->cb(w->user_data, 0, 0, 0, "", "", 0, 0, 0, 0, 0);
    }
}

static void on_atspi_event(AtspiEvent *event, void *user_data) {
    IiAtspiWatcher *w = (IiAtspiWatcher *)user_data;
    if (!event) {
        return;
    }
    if (!w || w->closed || !event->source || !event->type) {
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }
    if (strcmp(event->type, "object:text-caret-moved") != 0 || !check_eligible(w, event->source)) {
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }

    AtspiText *text_iface = atspi_accessible_get_text_iface(event->source);
    if (!text_iface) {
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }

    GError *err = NULL;
    gint pos = atspi_text_get_caret_offset(text_iface, &err);
    if (err) {
        g_clear_error(&err);
        g_object_unref(text_iface);
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }
    if (event->detail1 != pos) {
        g_object_unref(text_iface);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }
    gint size = atspi_text_get_character_count(text_iface, &err);
    if (err || pos < 0 || pos > size) {
        g_clear_error(&err);
        g_object_unref(text_iface);
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }

    gint start = pos > 140 ? pos - 140 : 0;
    gint end = (pos + 1 < size) ? (pos + 1) : size;
    gchar *sample = atspi_text_get_text(text_iface, start, end, &err);
    if (err || !sample) {
        g_clear_error(&err);
        g_free(sample);
        g_object_unref(text_iface);
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }
    glong sample_chars = g_utf8_strlen(sample, -1);
    if (sample_chars != (glong)(end - start)) {
        g_free(sample);
        g_object_unref(text_iface);
        emit_clear(w);
        g_boxed_free(ATSPI_TYPE_EVENT, event);
        return;
    }

    if (w->source != event->source) {
        if (w->source) {
            g_object_unref(w->source);
        }
        w->source = g_object_ref(event->source);
    }

    int32_t has_rect = 0, rx = 0, ry = 0, rw = 0, rh = 0;
    gint ext_idx = pos > 0 ? pos - 1 : 0;
    AtspiRect *ext = atspi_text_get_character_extents(text_iface, ext_idx, ATSPI_COORD_TYPE_WINDOW, &err);
    if (err) {
        g_clear_error(&err);
        if (ext) {
            g_free(ext);
            ext = NULL;
        }
    }
    if (!ext || ext->height <= 0) {
        if (ext) {
            g_free(ext);
            ext = NULL;
        }
        AtspiComponent *comp = atspi_accessible_get_component_iface(event->source);
        if (comp) {
            ext = atspi_component_get_extents(comp, ATSPI_COORD_TYPE_WINDOW, &err);
            g_object_unref(comp);
            if (err) {
                g_clear_error(&err);
                if (ext) {
                    g_free(ext);
                    ext = NULL;
                }
            }
        }
    }
    if (ext && ext->height > 0) {
        has_rect = 1;
        rx = ext->x;
        ry = ext->y;
        rw = ext->width > 1 ? ext->width : 1;
        rh = ext->height > 1 ? ext->height : 1;
    }
    if (ext) {
        g_free(ext);
    }
    g_object_unref(text_iface);

    const char *split = g_utf8_offset_to_pointer(sample, pos - start);
    gchar *before = g_strndup(sample, (gsize)(split - sample));
    if (w->cb) {
        w->cb(w->user_data, 1, pos, size, before, split, has_rect, rx, ry, rw, rh);
    }
    g_free(before);
    g_free(sample);
    g_boxed_free(ATSPI_TYPE_EVENT, event);
}

static void detach_listener(IiAtspiWatcher *w) {
    if (w->listener && w->registered_count > 0) {
        GError *err = NULL;
        atspi_event_listener_deregister(w->listener, "object:text-caret-moved", &err);
        g_clear_error(&err);
        if (w->registered_count >= 2) {
            atspi_event_listener_deregister(w->listener, "object:state-changed:focused", &err);
            g_clear_error(&err);
        }
    }
    w->registered_count = 0;
    if (w->app) {
        g_object_unref(w->app);
        w->app = NULL;
    }
}

int32_t ii_atspi_watcher_try_attach(IiAtspiWatcher *w) {
    if (!w || w->closed || !w->listener) {
        return 0; /* stop retrying */
    }
    if (w->registered_count == 2) {
        return 0;
    }
    w->attempts++;
    GError *err = NULL;
    AtspiAccessible *desktop = atspi_get_desktop(0);
    if (desktop) {
        gint count = atspi_accessible_get_child_count(desktop, &err);
        if (err) {
            g_clear_error(&err);
            count = 0;
        }
        for (gint i = 0; i < count; i++) {
            AtspiAccessible *app = atspi_accessible_get_child_at_index(desktop, i, &err);
            if (err || !app) {
                g_clear_error(&err);
                if (app) g_object_unref(app);
                continue;
            }
            guint app_pid = atspi_accessible_get_process_id(app, &err);
            if (err || (int32_t)app_pid != w->pid) {
                g_clear_error(&err);
                g_object_unref(app);
                continue;
            }
            gchar *name = atspi_accessible_get_name(app, &err);
            if (err || !name_allowed(name, w->is_entry)) {
                g_clear_error(&err);
                g_free(name);
                g_object_unref(app);
                continue;
            }
            g_free(name);
            w->app = app;
            if (atspi_event_listener_register_with_app(w->listener, "object:text-caret-moved", NULL, w->app, &err)) {
                w->registered_count = 1;
                if (atspi_event_listener_register_with_app(w->listener, "object:state-changed:focused", NULL, w->app, &err)) {
                    w->registered_count = 2;
                    g_object_unref(desktop);
                    return 0; /* attached */
                }
            }
            g_clear_error(&err);
            break;
        }
        g_object_unref(desktop);
    }
    detach_listener(w);
    return (w->attempts >= 12 || w->closed) ? 0 : 1;
}

IiAtspiWatcher *ii_atspi_watcher_new(
    int32_t pid,
    int32_t is_entry,
    IiAtspiCallback cb,
    void *user_data,
    int32_t *out_needs_retry
) {
    if (out_needs_retry) {
        *out_needs_retry = 0;
    }
    if (pid <= 0 || !ensure_atspi_init()) {
        return NULL;
    }
    IiAtspiWatcher *w = g_new0(IiAtspiWatcher, 1);
    w->pid = pid;
    w->is_entry = is_entry ? 1 : 0;
    w->cb = cb;
    w->user_data = user_data;
    w->listener = atspi_event_listener_new(on_atspi_event, w, NULL);
    int32_t retry = ii_atspi_watcher_try_attach(w);
    if (out_needs_retry) {
        *out_needs_retry = retry;
    }
    return w;
}

int32_t ii_atspi_watcher_replace(
    IiAtspiWatcher *w,
    int32_t pos,
    int32_t size,
    const char *old_utf8,
    int32_t old_chars,
    const char *new_utf8,
    int32_t new_bytes,
    int32_t new_chars
) {
    if (!w || w->closed || !w->source || !old_utf8 || !new_utf8 || old_chars <= 0 || new_chars <= 0) {
        return 0;
    }
    if (old_chars > pos || pos > size) {
        return 0;
    }
    int32_t start = pos - old_chars;
    int32_t mid = start + new_chars;
    int32_t end = pos + new_chars;
    AtspiAccessible *src = w->source;
    atspi_accessible_clear_cache(src);
    if (!check_eligible(w, src)) {
        return 0;
    }
    AtspiText *text_iface = atspi_accessible_get_text_iface(src);
    AtspiEditableText *edit_iface = atspi_accessible_get_editable_text_iface(src);
    if (!text_iface || !edit_iface) {
        if (text_iface) g_object_unref(text_iface);
        if (edit_iface) g_object_unref(edit_iface);
        return 0;
    }

    int32_t ok = 0;
    GError *err = NULL;
    gint cur_pos = atspi_text_get_caret_offset(text_iface, &err);
    if (err || cur_pos != pos) goto done;
    gint cur_size = atspi_text_get_character_count(text_iface, &err);
    if (err || cur_size != size) goto done;

    gchar *cur_old = atspi_text_get_text(text_iface, start, pos, &err);
    int match_old = (!err && cur_old && strcmp(cur_old, old_utf8) == 0);
    g_free(cur_old);
    if (!match_old) goto done;

    if (!atspi_editable_text_insert_text(edit_iface, start, new_utf8, new_bytes, &err) || err) {
        goto done;
    }
    gchar *expected = g_strconcat(new_utf8, old_utf8, NULL);
    gchar *after_ins = atspi_text_get_text(text_iface, start, end, &err);
    int match_ins = (!err && after_ins && strcmp(after_ins, expected) == 0);
    g_free(after_ins);
    if (!match_ins) {
        g_free(expected);
        goto done;
    }

    if (!atspi_editable_text_delete_text(edit_iface, mid, end, &err) || err) {
        g_clear_error(&err);
        gchar *check = atspi_text_get_text(text_iface, start, end, &err);
        if (!err && check && strcmp(check, expected) == 0) {
            atspi_editable_text_delete_text(edit_iface, start, mid, &err);
            g_clear_error(&err);
        }
        g_free(check);
        g_free(expected);
        goto done;
    }
    g_free(expected);

    gint final_size = atspi_text_get_character_count(text_iface, &err);
    if (err || final_size != size + new_chars - old_chars) goto done;
    gint final_pos = atspi_text_get_caret_offset(text_iface, &err);
    if (err) goto done;
    if (final_pos != mid) {
        ok = atspi_text_set_caret_offset(text_iface, mid, &err) && !err ? 1 : 0;
    } else {
        ok = 1;
    }

done:
    g_clear_error(&err);
    g_object_unref(edit_iface);
    g_object_unref(text_iface);
    return ok;
}

void ii_atspi_watcher_free(IiAtspiWatcher *w) {
    if (!w) {
        return;
    }
    w->closed = 1;
    detach_listener(w);
    if (w->source) {
        g_object_unref(w->source);
        w->source = NULL;
    }
    if (w->listener) {
        g_object_unref(w->listener);
        w->listener = NULL;
    }
    g_free(w);
}
