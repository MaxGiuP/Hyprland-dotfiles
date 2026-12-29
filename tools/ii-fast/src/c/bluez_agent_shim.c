#include <gio/gio.h>
#include <glib.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static const char *AGENT_PATH = "/org/quickshell/bt_agent";
static const char *AGENT_XML =
    "<node>"
    "  <interface name='org.bluez.Agent1'>"
    "    <method name='Release'/>"
    "    <method name='RequestPinCode'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='s' name='pincode' direction='out'/>"
    "    </method>"
    "    <method name='DisplayPinCode'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='s' name='pincode' direction='in'/>"
    "    </method>"
    "    <method name='RequestPasskey'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='u' name='passkey' direction='out'/>"
    "    </method>"
    "    <method name='DisplayPasskey'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='u' name='passkey' direction='in'/>"
    "      <arg type='q' name='entered' direction='in'/>"
    "    </method>"
    "    <method name='RequestConfirmation'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='u' name='passkey' direction='in'/>"
    "    </method>"
    "    <method name='RequestAuthorization'>"
    "      <arg type='o' name='device' direction='in'/>"
    "    </method>"
    "    <method name='AuthorizeService'>"
    "      <arg type='o' name='device' direction='in'/>"
    "      <arg type='s' name='uuid' direction='in'/>"
    "    </method>"
    "    <method name='Cancel'/>"
    "  </interface>"
    "</node>";

typedef struct {
    GDBusConnection *conn;
    int wake_fd;
    guint reg_id;
    guint sub_owner;
    guint sub_props;
    guint sub_added;
    guint sub_removed;
    GMainLoop *loop;
} BtAgentCtx;

static void signal_wake(int wake_fd) {
    if (wake_fd < 0) {
        return;
    }
    uint64_t one = 1;
    ssize_t ignored = write(wake_fd, &one, sizeof(one));
    (void)ignored;
}

static void trust_device_async(GDBusConnection *conn, const char *dev_path) {
    if (!conn || !dev_path || !dev_path[0]) {
        return;
    }
    GVariant *params = g_variant_new(
        "(ssv)",
        "org.bluez.Device1",
        "Trusted",
        g_variant_new_boolean(TRUE)
    );
    g_dbus_connection_call(
        conn,
        "org.bluez",
        dev_path,
        "org.freedesktop.DBus.Properties",
        "Set",
        params,
        NULL,
        G_DBUS_CALL_FLAGS_NONE,
        3000,
        NULL,
        NULL,
        NULL
    );
}

static void handle_method_call(
    GDBusConnection *conn,
    const gchar *sender,
    const gchar *object_path,
    const gchar *interface_name,
    const gchar *method_name,
    GVariant *parameters,
    GDBusMethodInvocation *invocation,
    gpointer user_data
) {
    (void)sender;
    (void)object_path;
    (void)interface_name;
    (void)user_data;

    if (strcmp(method_name, "Release") == 0) {
        fprintf(stdout, "[bt-audio-guard] bluez agent released\n");
        fflush(stdout);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "RequestPinCode") == 0) {
        const gchar *device = "";
        g_variant_get(parameters, "(&o)", &device);
        fprintf(stdout, "[bt-audio-guard] bluez agent RequestPinCode -> 0000 for %s\n", device);
        fflush(stdout);
        trust_device_async(conn, device);
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", "0000"));
    } else if (strcmp(method_name, "DisplayPinCode") == 0) {
        const gchar *device = "", *pin = "";
        g_variant_get(parameters, "(&o&s)", &device, &pin);
        fprintf(stdout, "[bt-audio-guard] bluez agent DisplayPinCode %s for %s\n", pin, device);
        fflush(stdout);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "RequestPasskey") == 0) {
        const gchar *device = "";
        g_variant_get(parameters, "(&o)", &device);
        fprintf(stdout, "[bt-audio-guard] bluez agent RequestPasskey -> 0 for %s\n", device);
        fflush(stdout);
        trust_device_async(conn, device);
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(u)", (guint32)0));
    } else if (strcmp(method_name, "DisplayPasskey") == 0) {
        const gchar *device = "";
        guint32 passkey = 0;
        guint16 entered = 0;
        g_variant_get(parameters, "(&ouq)", &device, &passkey, &entered);
        fprintf(stdout, "[bt-audio-guard] bluez agent DisplayPasskey %06u (entered=%u) for %s\n", passkey, (unsigned)entered, device);
        fflush(stdout);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "RequestConfirmation") == 0) {
        const gchar *device = "";
        guint32 passkey = 0;
        g_variant_get(parameters, "(&ou)", &device, &passkey);
        fprintf(stdout, "[bt-audio-guard] bluez agent auto-confirmed passkey %06u for %s\n", passkey, device);
        fflush(stdout);
        trust_device_async(conn, device);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "RequestAuthorization") == 0) {
        const gchar *device = "";
        g_variant_get(parameters, "(&o)", &device);
        fprintf(stdout, "[bt-audio-guard] bluez agent auto-authorized %s\n", device);
        fflush(stdout);
        trust_device_async(conn, device);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "AuthorizeService") == 0) {
        const gchar *device = "", *uuid = "";
        g_variant_get(parameters, "(&o&s)", &device, &uuid);
        fprintf(stdout, "[bt-audio-guard] bluez agent auto-authorized service %s for %s\n", uuid, device);
        fflush(stdout);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method_name, "Cancel") == 0) {
        fprintf(stdout, "[bt-audio-guard] bluez agent pairing request canceled\n");
        fflush(stdout);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else {
        g_dbus_method_invocation_return_error(
            invocation, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD,
            "Unknown method: %s", method_name
        );
    }
}

static const GDBusInterfaceVTable AGENT_VTABLE = {
    handle_method_call,
    NULL,
    NULL,
    {0}
};

static gboolean register_agent_cb(gpointer user_data) {
    BtAgentCtx *ctx = (BtAgentCtx *)user_data;
    GError *err = NULL;
    GVariant *res = g_dbus_connection_call_sync(
        ctx->conn,
        "org.bluez",
        "/org/bluez",
        "org.bluez.AgentManager1",
        "RegisterAgent",
        g_variant_new("(os)", AGENT_PATH, "DisplayYesNo"),
        NULL,
        G_DBUS_CALL_FLAGS_NONE,
        5000,
        NULL,
        &err
    );
    if (res) {
        g_variant_unref(res);
    } else if (err) {
        gchar *remote = g_dbus_error_get_remote_error(err);
        int already = (remote && strcmp(remote, "org.bluez.Error.AlreadyExists") == 0);
        g_free(remote);
        if (!already) {
            fprintf(stdout, "[bt-audio-guard] bluez agent registration failed: %s\n", err->message);
            fflush(stdout);
            g_clear_error(&err);
            return G_SOURCE_REMOVE;
        }
        g_clear_error(&err);
    }

    res = g_dbus_connection_call_sync(
        ctx->conn,
        "org.bluez",
        "/org/bluez",
        "org.bluez.AgentManager1",
        "RequestDefaultAgent",
        g_variant_new("(o)", AGENT_PATH),
        NULL,
        G_DBUS_CALL_FLAGS_NONE,
        5000,
        NULL,
        &err
    );
    if (res) {
        g_variant_unref(res);
        fprintf(stdout, "[bt-audio-guard] bluez default pairing agent registered at %s\n", AGENT_PATH);
        fflush(stdout);
    } else if (err) {
        fprintf(stdout, "[bt-audio-guard] bluez RequestDefaultAgent failed: %s\n", err->message);
        fflush(stdout);
        g_clear_error(&err);
    }
    return G_SOURCE_REMOVE;
}

static void on_name_owner_changed(
    GDBusConnection *conn,
    const gchar *sender_name,
    const gchar *object_path,
    const gchar *interface_name,
    const gchar *signal_name,
    GVariant *parameters,
    gpointer user_data
) {
    (void)conn;
    (void)sender_name;
    (void)object_path;
    (void)interface_name;
    (void)signal_name;
    BtAgentCtx *ctx = (BtAgentCtx *)user_data;
    const gchar *name = "", *old_owner = "", *new_owner = "";
    g_variant_get(parameters, "(&s&s&s)", &name, &old_owner, &new_owner);
    if (strcmp(name, "org.bluez") == 0 && new_owner && new_owner[0] != '\0') {
        fprintf(stdout, "[bt-audio-guard] org.bluez restarted; re-registering default pairing agent\n");
        fflush(stdout);
        g_timeout_add(500, register_agent_cb, ctx);
        signal_wake(ctx->wake_fd);
    }
}

static void on_bluez_signal(
    GDBusConnection *conn,
    const gchar *sender_name,
    const gchar *object_path,
    const gchar *interface_name,
    const gchar *signal_name,
    GVariant *parameters,
    gpointer user_data
) {
    (void)conn;
    (void)sender_name;
    (void)object_path;
    (void)interface_name;
    (void)signal_name;
    (void)parameters;
    BtAgentCtx *ctx = (BtAgentCtx *)user_data;
    signal_wake(ctx->wake_fd);
}

/* Blocks forever running the BlueZ Agent1 + signal loop on a dedicated thread.
 * Writes 1 byte to `wake_fd` on any BlueZ PropertiesChanged/InterfacesAdded/InterfacesRemoved.
 * Signals `out_ready` (atomic int) to 1 once subscriptions are active, or -1 on fatal error.
 */
int32_t ii_bluez_agent_run(int32_t wake_fd, volatile int32_t *out_ready) {
    GError *err = NULL;
    GDBusConnection *conn = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &err);
    if (!conn) {
        fprintf(stdout, "[bt-audio-guard] bluez agent unavailable: %s\n", err ? err->message : "dbus error");
        fflush(stdout);
        g_clear_error(&err);
        if (out_ready) *out_ready = -1;
        return -1;
    }

    GDBusNodeInfo *introspection = g_dbus_node_info_new_for_xml(AGENT_XML, &err);
    if (!introspection) {
        fprintf(stdout, "[bt-audio-guard] bluez introspection error: %s\n", err ? err->message : "parse error");
        fflush(stdout);
        g_clear_error(&err);
        g_object_unref(conn);
        if (out_ready) *out_ready = -1;
        return -1;
    }

    BtAgentCtx ctx;
    memset(&ctx, 0, sizeof(ctx));
    ctx.conn = conn;
    ctx.wake_fd = wake_fd;
    ctx.loop = g_main_loop_new(NULL, FALSE);

    ctx.reg_id = g_dbus_connection_register_object(
        conn,
        AGENT_PATH,
        introspection->interfaces[0],
        &AGENT_VTABLE,
        &ctx,
        NULL,
        &err
    );
    g_dbus_node_info_unref(introspection);
    if (ctx.reg_id == 0) {
        fprintf(stdout, "[bt-audio-guard] bluez object registration failed: %s\n", err ? err->message : "error");
        fflush(stdout);
        g_clear_error(&err);
        g_main_loop_unref(ctx.loop);
        g_object_unref(conn);
        if (out_ready) *out_ready = -1;
        return -1;
    }

    ctx.sub_owner = g_dbus_connection_signal_subscribe(
        conn,
        "org.freedesktop.DBus",
        "org.freedesktop.DBus",
        "NameOwnerChanged",
        "/org/freedesktop/DBus",
        "org.bluez",
        G_DBUS_SIGNAL_FLAGS_NONE,
        on_name_owner_changed,
        &ctx,
        NULL
    );
    ctx.sub_props = g_dbus_connection_signal_subscribe(
        conn,
        "org.bluez",
        NULL,
        "PropertiesChanged",
        NULL,
        NULL,
        G_DBUS_SIGNAL_FLAGS_NONE,
        on_bluez_signal,
        &ctx,
        NULL
    );
    ctx.sub_added = g_dbus_connection_signal_subscribe(
        conn,
        "org.bluez",
        NULL,
        "InterfacesAdded",
        NULL,
        NULL,
        G_DBUS_SIGNAL_FLAGS_NONE,
        on_bluez_signal,
        &ctx,
        NULL
    );
    ctx.sub_removed = g_dbus_connection_signal_subscribe(
        conn,
        "org.bluez",
        NULL,
        "InterfacesRemoved",
        NULL,
        NULL,
        G_DBUS_SIGNAL_FLAGS_NONE,
        on_bluez_signal,
        &ctx,
        NULL
    );

    if (out_ready) {
        __atomic_store_n(out_ready, 1, __ATOMIC_RELEASE);
    }
    register_agent_cb(&ctx);
    g_main_loop_run(ctx.loop);

    g_dbus_connection_signal_unsubscribe(conn, ctx.sub_owner);
    g_dbus_connection_signal_unsubscribe(conn, ctx.sub_props);
    g_dbus_connection_signal_unsubscribe(conn, ctx.sub_added);
    g_dbus_connection_signal_unsubscribe(conn, ctx.sub_removed);
    g_dbus_connection_unregister_object(conn, ctx.reg_id);
    g_main_loop_unref(ctx.loop);
    g_object_unref(conn);
    return 0;
}
