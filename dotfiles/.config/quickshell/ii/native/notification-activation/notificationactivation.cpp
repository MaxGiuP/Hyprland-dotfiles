#include <QDateTime>
#include "notificationactivation.hpp"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QMetaObject>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTimer>
#include <QVariant>
#include <QWindow>
#include <qguiapplication_platform.h>
#include <cerrno>
#include <cstring>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>
#include <wayland-client-core.h>

#if QT_CONFIG(wayland)
#include <QtGui/qpa/qplatformwindow_p.h>
#include "xdg-activation-v1-client-protocol.h"
#endif

namespace {

QWindow* windowForSource(QObject* source) {
    if (auto* window = qobject_cast<QWindow*>(source))
        return window;

    if (auto* item = qobject_cast<QQuickItem*>(source))
        return item->window();

    // Also accept a Quickshell proxy window when one is passed directly.
    if (source) {
        const auto backingWindow = source->property("_backingWindow");
        if (auto* object = backingWindow.value<QObject*>())
            return qobject_cast<QWindow*>(object);
    }

    return nullptr;
}

bool sendHyprlandSocketCommand(const QByteArray& payload) {
    const QByteArray runtimeDir = qgetenv("XDG_RUNTIME_DIR");
    const QByteArray signature = qgetenv("HYPRLAND_INSTANCE_SIGNATURE");
    if (runtimeDir.isEmpty() || signature.isEmpty() || payload.isEmpty())
        return false;

    const QByteArray socketPath = runtimeDir + "/hypr/" + signature + "/.socket.sock";
    if (socketPath.size() >= static_cast<qsizetype>(sizeof(sockaddr_un::sun_path)))
        return false;

    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return false;

    timeval timeout {};
    timeout.tv_sec = 0;
    timeout.tv_usec = 150000; // 150 ms safety cap
    ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));

    sockaddr_un addr {};
    addr.sun_family = AF_UNIX;
    std::memcpy(addr.sun_path, socketPath.constData(), static_cast<size_t>(socketPath.size()));

    if (::connect(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) < 0) {
        ::close(fd);
        return false;
    }

    qsizetype offset = 0;
    while (offset < payload.size()) {
        const ssize_t written = ::send(
            fd,
            payload.constData() + offset,
            static_cast<size_t>(payload.size() - offset),
            MSG_NOSIGNAL
        );
        if (written < 0) {
            if (errno == EINTR)
                continue;
            ::close(fd);
            return false;
        }
        offset += static_cast<qsizetype>(written);
    }

    char reply[256] {};
    ssize_t received = 0;
    do {
        received = ::recv(fd, reply, sizeof(reply) - 1, 0);
    } while (received < 0 && errno == EINTR);

    ::close(fd);
    return received >= 0;
}

bool isValidHexAddress(const QString& address) {
    static const QRegularExpression hexRe(QStringLiteral("^0x[0-9a-fA-F]+$"));
    return hexRe.match(address).hasMatch();
}

} // namespace

NotificationActivation::NotificationActivation(QObject* parent)
    : QObject(parent) {
    this->initializeWayland();
}

NotificationActivation::~NotificationActivation() {
    this->clearPendingRequests(false);

#if QT_CONFIG(wayland)
    if (this->activation)
        xdg_activation_v1_destroy(this->activation);
    if (this->registry)
        wl_registry_destroy(this->registry);
#endif
}

void NotificationActivation::initializeWayland() {
#if QT_CONFIG(wayland)
    auto* application = qGuiApp
        ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()
        : nullptr;
    auto* display = application ? application->display() : nullptr;
    if (!display || this->registry)
        return;

    static const wl_registry_listener listener {
        .global = &NotificationActivation::registryGlobal,
        .global_remove = &NotificationActivation::registryGlobalRemove,
    };

    // Qt's token helper returns an empty token for Quickshell's layer-shell
    // windows. Bind the protocol directly and make one local startup roundtrip
    // so the first notification click is ready without a fallback path.
    this->registry = wl_display_get_registry(display);
    if (!this->registry) {
        qWarning("NotificationActivation: failed to obtain the Wayland registry");
        return;
    }

    if (wl_registry_add_listener(this->registry, &listener, this) < 0) {
        qWarning("NotificationActivation: failed to listen to the Wayland registry");
        wl_registry_destroy(this->registry);
        this->registry = nullptr;
        return;
    }

    if (wl_display_roundtrip(display) < 0)
        qWarning("NotificationActivation: Wayland registry roundtrip failed");
#endif
}

void NotificationActivation::clearPendingRequests(bool invokeActions) {
#if QT_CONFIG(wayland)
    while (!this->pendingRequests.isEmpty()) {
        auto request = this->pendingRequests.begin();
        auto* activationToken = request.key();
        const auto action = request->action;
        const auto notificationId = request->notificationId;
        this->pendingRequests.erase(request);

        if (activationToken)
            xdg_activation_token_v1_destroy(activationToken);
        if (invokeActions && action) {
            this->queueInvocation(action);
            emit this->actionDispatched(notificationId);
        }
    }
#else
    Q_UNUSED(invokeActions);
#endif
}

void NotificationActivation::completePendingRequest(
    xdg_activation_token_v1* activationToken,
    const QString& token
) {
#if QT_CONFIG(wayland)
    const auto requestIterator = this->pendingRequests.find(activationToken);
    if (requestIterator == this->pendingRequests.end())
        return;

    const auto request = requestIterator.value();
    this->pendingRequests.erase(requestIterator);
    xdg_activation_token_v1_destroy(activationToken);

    if (!request.action)
        return;

    if (!token.isEmpty()) {
        auto message = QDBusMessage::createSignal(
            QStringLiteral("/org/freedesktop/Notifications"),
            QStringLiteral("org.freedesktop.Notifications"),
            QStringLiteral("ActivationToken")
        );
        message << QVariant::fromValue(request.notificationId) << QVariant::fromValue(token);
        if (!QDBusConnection::sessionBus().send(message))
            qWarning("NotificationActivation: failed to send ActivationToken");
    } else {
        qWarning("NotificationActivation: compositor returned an empty activation token");
    }

    this->queueInvocation(request.action);
    emit this->actionDispatched(request.notificationId);
#else
    Q_UNUSED(activationToken);
    Q_UNUSED(token);
#endif
}

void NotificationActivation::registryGlobal(
    void* data,
    wl_registry* registry,
    quint32 name,
    const char* interface,
    quint32 version
) {
#if QT_CONFIG(wayland)
    auto* self = static_cast<NotificationActivation*>(data);
    if (self->activation || std::strcmp(interface, xdg_activation_v1_interface.name) != 0)
        return;

    self->activationGlobalName = name;
    self->activation = static_cast<xdg_activation_v1*>(wl_registry_bind(
        registry,
        name,
        &xdg_activation_v1_interface,
        qMin(version, 1U)
    ));
#else
    Q_UNUSED(data);
    Q_UNUSED(registry);
    Q_UNUSED(name);
    Q_UNUSED(interface);
    Q_UNUSED(version);
#endif
}

void NotificationActivation::registryGlobalRemove(
    void* data,
    wl_registry* registry,
    quint32 name
) {
    Q_UNUSED(registry);

#if QT_CONFIG(wayland)
    auto* self = static_cast<NotificationActivation*>(data);
    if (name != self->activationGlobalName)
        return;

    if (!self->pendingRequests.isEmpty()) {
        qWarning("NotificationActivation: xdg-activation-v1 disappeared; invoking pending actions without tokens");
        self->clearPendingRequests(true);
    }
    if (self->activation)
        xdg_activation_v1_destroy(self->activation);
    self->activation = nullptr;
    self->activationGlobalName = 0;
#else
    Q_UNUSED(data);
    Q_UNUSED(name);
#endif
}

void NotificationActivation::tokenDone(
    void* data,
    xdg_activation_token_v1* activationToken,
    const char* token
) {
#if QT_CONFIG(wayland)
    auto* self = static_cast<NotificationActivation*>(data);
    self->completePendingRequest(activationToken, QString::fromUtf8(token));
#else
    Q_UNUSED(data);
    Q_UNUSED(activationToken);
    Q_UNUSED(token);
#endif
}

void NotificationActivation::queueInvocation(QObject* action) const {
    const QPointer<QObject> guardedAction(action);
    QTimer::singleShot(0, this, [guardedAction]() {
        if (!guardedAction)
            return;

        if (!QMetaObject::invokeMethod(guardedAction, "invoke", Qt::DirectConnection))
            qWarning("NotificationActivation: action has no invokable invoke() method");
    });
}

bool NotificationActivation::invokeAction(
    quint32 notificationId,
    QObject* action,
    QObject* source,
    const QString& appId
) {
    if (!action || action->metaObject()->indexOfMethod("invoke()") < 0)
        return false;

#if QT_CONFIG(wayland)
    auto* window = windowForSource(source);
    auto* application = qGuiApp
        ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()
        : nullptr;
    auto* waylandWindow = window
        ? window->nativeInterface<QNativeInterface::Private::QWaylandWindow>()
        : nullptr;
    const auto serial = application ? application->lastInputSerial() : 0;
    auto* seat = application ? application->lastInputSeat() : nullptr;
    auto* surface = waylandWindow ? waylandWindow->surface() : nullptr;

    if (!this->activation)
        this->initializeWayland();

    if (this->activation && surface && seat && serial != 0) {
        auto* activationToken = xdg_activation_v1_get_activation_token(this->activation);
        if (!activationToken) {
            qWarning("NotificationActivation: failed to allocate an activation token request");
            this->queueInvocation(action);
            emit this->actionDispatched(notificationId);
            return true;
        }

        this->pendingRequests.insert(
            activationToken,
            PendingRequest { notificationId, QPointer<QObject>(action) }
        );

        static const xdg_activation_token_v1_listener listener {
            .done = &NotificationActivation::tokenDone,
        };
        xdg_activation_token_v1_add_listener(activationToken, &listener, this);
        xdg_activation_token_v1_set_serial(activationToken, serial, seat);
        xdg_activation_token_v1_set_surface(activationToken, surface);
        const QString trimmedAppId = appId.trimmed();
        if (!trimmedAppId.isEmpty()) {
            const QByteArray utf8AppId = trimmedAppId.toUtf8();
            xdg_activation_token_v1_set_app_id(activationToken, utf8AppId.constData());
        }
        xdg_activation_token_v1_commit(activationToken);

        wl_display_flush(application->display());
        return true;
    }

    if (!window)
        qWarning("NotificationActivation: click source has no QQuickWindow");
    else if (!application)
        qWarning("NotificationActivation: Qt is not using its Wayland platform integration");
    else if (!this->activation)
        qWarning("NotificationActivation: compositor does not expose xdg-activation-v1");
    else if (!surface)
        qWarning("NotificationActivation: click window has no Wayland surface");
    else if (!seat)
        qWarning("NotificationActivation: click has no Wayland input seat");
    else
        qWarning("NotificationActivation: click has no Wayland input serial");
#else
    Q_UNUSED(source);
    Q_UNUSED(appId);
#endif

    // X11 and headless/non-surface callers retain the existing action path.
    this->queueInvocation(action);
    emit this->actionDispatched(notificationId);
    return true;
}

QString NotificationActivation::grantHyprlandActivation(int seconds) {
    const int clampedSeconds = qBound(1, seconds, 10);
    // Seed from wall-clock time so tokens never repeat across shell restarts
    // (the compositor-side Lua state outlives this process).
    if (this->nextGrantId == 0)
        this->nextGrantId = static_cast<quint64>(QDateTime::currentMSecsSinceEpoch());
    const QString token = QString::number(++this->nextGrantId);
    const QByteArray command = QStringLiteral(
        "/eval if _G.notification_activation_grant then _G.notification_activation_grant(%1, \"%2\") end"
    ).arg(clampedSeconds).arg(token).toUtf8();

    return sendHyprlandSocketCommand(command) ? token : QString();
}

bool NotificationActivation::focusHyprlandWindow(const QString& address) const {
    const QString trimmed = address.trimmed();
    if (!isValidHexAddress(trimmed))
        return false;

    const QByteArray command = QStringLiteral(
        "/eval if _G.notification_focus_window then _G.notification_focus_window(\"%1\") else hl.dispatch(hl.dsp.focus({ window = \"address:%1\" })) end"
    ).arg(trimmed).toUtf8();

    return sendHyprlandSocketCommand(command);
}

bool NotificationActivation::focusHyprlandWindowFallback(
    const QString& grantToken,
    const QString& address
) const {
    static const QRegularExpression tokenRe(QStringLiteral("^[0-9]+$"));
    const QString trimmedToken = grantToken.trimmed();
    const QString trimmedAddr = address.trimmed();
    if (!isValidHexAddress(trimmedAddr))
        return false;

    if (trimmedToken.isEmpty() || !tokenRe.match(trimmedToken).hasMatch())
        return this->focusHyprlandWindow(trimmedAddr);

    const QByteArray command = QStringLiteral(
        "/eval if _G.notification_focus_fallback then _G.notification_focus_fallback(\"%1\", \"%2\") elseif _G.notification_focus_window then _G.notification_focus_window(\"%2\") else hl.dispatch(hl.dsp.focus({ window = \"address:%2\" })) end"
    ).arg(trimmedToken, trimmedAddr).toUtf8();

    return sendHyprlandSocketCommand(command);
}
