#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>

struct wl_registry;
struct xdg_activation_token_v1;
struct xdg_activation_v1;

class NotificationActivation final : public QObject {
    Q_OBJECT

public:
    explicit NotificationActivation(QObject* parent = nullptr);
    ~NotificationActivation() override;

    // Requests a token from the surface that received the click, then invokes
    // the original Quickshell NotificationAction. Returns false only when the
    // supplied action cannot be invoked.
    Q_INVOKABLE bool invokeAction(
        quint32 notificationId,
        QObject* action,
        QObject* source,
        const QString& appId = QString()
    );

    // Synchronously arms Hyprland's intentional-activation window over its IPC
    // socket so fast clients cannot race ahead of a forked hyprctl process.
    Q_INVOKABLE QString grantHyprlandActivation(int seconds = 3);
    Q_INVOKABLE bool focusHyprlandWindow(const QString& address) const;
    Q_INVOKABLE bool focusHyprlandWindowFallback(const QString& grantToken, const QString& address) const;

signals:
    void actionDispatched(quint32 notificationId);

private:
    struct PendingRequest {
        quint32 notificationId = 0;
        QPointer<QObject> action;
    };

    void initializeWayland();
    void clearPendingRequests(bool invokeActions);
    void completePendingRequest(xdg_activation_token_v1* activationToken, const QString& token);
    void queueInvocation(QObject* action) const;

    static void registryGlobal(
        void* data,
        wl_registry* registry,
        quint32 name,
        const char* interface,
        quint32 version
    );
    static void registryGlobalRemove(void* data, wl_registry* registry, quint32 name);
    static void tokenDone(
        void* data,
        xdg_activation_token_v1* activationToken,
        const char* token
    );

    quint32 activationGlobalName = 0;
    quint64 nextGrantId = 0;
    wl_registry* registry = nullptr;
    xdg_activation_v1* activation = nullptr;
    QHash<xdg_activation_token_v1*, PendingRequest> pendingRequests;
};
