#include <atomic>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <string>

#include <EGL/egl.h>
#include <QtGui/QOpenGLContext>
#include <QtGui/qopenglcontext_platform.h>

namespace {

using ResolveInterfaceFn = void* (*)(const QOpenGLContext*, const char*, int);

std::atomic<EGLDisplay> g_lastEglDisplay{EGL_NO_DISPLAY};

struct FallbackQEGLContext final : QNativeInterface::QEGLContext {
    EGLContext nativeContext() const override { return EGL_NO_CONTEXT; }
    EGLConfig config() const override { return nullptr; }
    EGLDisplay display() const override {
        EGLDisplay dpy = g_lastEglDisplay.load(std::memory_order_relaxed);
        if (dpy == EGL_NO_DISPLAY) {
            dpy = eglGetCurrentDisplay();
        }
        return dpy;
    }
    void invalidateContext() override {}
};

FallbackQEGLContext g_fallbackEglContext;

// Strip this library from LD_PRELOAD immediately once loaded into Quickshell so
// child applications spawned by the shell (browsers, terminals, Java apps, etc.)
// never inherit LD_PRELOAD.
__attribute__((constructor))
void stripSelfFromLdPreload() {
    const char* preload = std::getenv("LD_PRELOAD");
    if (!preload || !*preload) {
        return;
    }

    Dl_info info{};
    if (!dladdr(reinterpret_cast<void*>(&stripSelfFromLdPreload), &info) || !info.dli_fname) {
        return;
    }

    const char* selfPath = info.dli_fname;
    const char* selfBase = std::strrchr(selfPath, '/');
    selfBase = selfBase ? (selfBase + 1) : selfPath;

    std::string remaining;
    const char* cursor = preload;
    while (*cursor) {
        while (*cursor == ':' || *cursor == ' ') {
            ++cursor;
        }
        if (!*cursor) {
            break;
        }
        const char* end = cursor;
        while (*end && *end != ':' && *end != ' ') {
            ++end;
        }

        std::string entry(cursor, static_cast<std::size_t>(end - cursor));
        const char* entryBase = std::strrchr(entry.c_str(), '/');
        entryBase = entryBase ? (entryBase + 1) : entry.c_str();

        if (entry != selfPath && std::strcmp(entryBase, selfBase) != 0) {
            if (!remaining.empty()) {
                remaining.push_back(':');
            }
            remaining += entry;
        }
        cursor = end;
    }

    if (remaining.empty()) {
        unsetenv("LD_PRELOAD");
    } else {
        setenv("LD_PRELOAD", remaining.c_str(), 1);
    }
}

ResolveInterfaceFn resolveRealFn() {
    void* sym = dlvsym(RTLD_NEXT, "_ZNK14QOpenGLContext16resolveInterfaceEPKci", "Qt_6");
    if (!sym) {
        sym = dlsym(RTLD_NEXT, "_ZNK14QOpenGLContext16resolveInterfaceEPKci");
    }
    return reinterpret_cast<ResolveInterfaceFn>(sym);
}

} // namespace

// Quickshell's WlDmaBufferQSGTexture::~WlDmaBufferQSGTexture() invokes
// QOpenGLContext::currentContext()->nativeInterface<QNativeInterface::QEGLContext>()
// without checking whether currentContext() is nullptr. Under QSG_RENDER_LOOP=basic
// on Wayland, hiding a PanelWindow/PopupWindow unmaps its wl_surface and tears down
// its scene-graph nodes when no QOpenGLContext is current on the GUI thread.
// Returning FallbackQEGLContext supplies the active EGLDisplay so eglDestroyImage()
// releases the DMA-BUF EGLImage cleanly while avoiding cross-context glDeleteTextures
// collisions (the window's own unshared QRhi QOpenGLContext is torn down alongside it).
extern "C" Q_DECL_EXPORT void* _ZNK14QOpenGLContext16resolveInterfaceEPKci(
    const QOpenGLContext* self, const char* name, int revision)
{
    static ResolveInterfaceFn realFn = resolveRealFn();

    if (self != nullptr) {
        void* result = realFn ? realFn(self, name, revision) : nullptr;
        if (result != nullptr && name != nullptr && revision == 1 &&
            std::strcmp(name, "QEGLContext") == 0) {
            auto* eglIf = static_cast<QNativeInterface::QEGLContext*>(result);
            EGLDisplay dpy = eglIf->display();
            if (dpy != EGL_NO_DISPLAY) {
                g_lastEglDisplay.store(dpy, std::memory_order_relaxed);
            }
        }
        return result;
    }

    if (name != nullptr && revision == 1 && std::strcmp(name, "QEGLContext") == 0) {
        return static_cast<QNativeInterface::QEGLContext*>(&g_fallbackEglContext);
    }

    return nullptr;
}
