#include <cmath>
#include <cstdint>
#include <filesystem>
#include <stdexcept>
#include <string_view>

// Hyprland 0.57 split the X11 and Wayland window backends.
#if __has_include(<hyprland/src/desktop/view/window/Window.hpp>)
#include <hyprland/src/desktop/view/window/Window.hpp>
#else
#include <hyprland/src/desktop/view/Window.hpp>
#endif
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprutils/math/Vector2D.hpp>

class CRelativePointerProtocol;

namespace {
using Hyprutils::Math::Vector2D;
using SendMotion = void (*)(CRelativePointerProtocol*, uint64_t, const Vector2D&, const Vector2D&);

enum class PointerClient { Other, XWayland, WineXWayland };

CFunctionHook* motionHook = nullptr;
CHyprSignalListener pointerFocusListener;
PointerClient pointerClient = PointerClient::Other;
Vector2D remainder;

void updatePointerFocus() {
    remainder = {};
    pointerClient = PointerClient::Other;

    const auto focused = g_pSeatManager->m_state.pointerFocus.lock();
    const auto surface = focused ? Desktop::View::CWLSurface::fromResource(focused) : nullptr;
    const auto view = surface ? surface->view() : nullptr;
    const auto window = dynamic_cast<Desktop::View::CWindow*>(view.get());
#if __has_include(<hyprland/src/desktop/view/window/Window.hpp>)
    if (!window || !window->backend().isX11())
        return;
    const auto pid = window->backend().pid();
#else
    if (!window || !window->m_isX11)
        return;
    const auto pid = window->getPID();
#endif
    pointerClient = PointerClient::XWayland;
    if (pid <= 0)
        return;

    std::error_code error;
    const auto executable = std::filesystem::read_symlink("/proc/" + std::to_string(pid) + "/exe", error).filename().string();
    std::string_view name = executable;
    if (name.ends_with(" (deleted)"))
        name.remove_suffix(std::string_view(" (deleted)").size());
    if (name == "wine" || name == "wine64" || name == "wine-preloader" || name == "wine64-preloader")
        pointerClient = PointerClient::WineXWayland;
}

double wholeCounts(double movement, double& pending) {
    if (movement == 0.0)
        return 0.0;

    const double accumulated = movement + pending;
    const double counts = std::round(accumulated);
    pending = accumulated - counts;
    return counts;
}

void sendDesktopMotion(CRelativePointerProtocol* protocol, uint64_t time, const Vector2D& desktopMotion,
                       const Vector2D& hardwareMotion) {
    // Confinement appends a zero-motion event after the real movement. XWayland
    // retains the last relative event in a frame, so the placeholder erases it.
    if (pointerClient != PointerClient::Other && desktopMotion == Vector2D{} && hardwareMotion == Vector2D{})
        return;

    // Wine's X11 driver rounds each raw event to a Win32 integer. Carry the fraction
    // here so slow motion survives. Native clients can consume the original fractions.
    const Vector2D rawMotion = pointerClient == PointerClient::WineXWayland
        ? Vector2D{wholeCounts(desktopMotion.x, remainder.x), wholeCounts(desktopMotion.y, remainder.y)}
        : desktopMotion;
    reinterpret_cast<SendMotion>(motionHook->m_original)(protocol, time, desktopMotion, rawMotion);
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("relative-pointer-speed requires headers for the running Hyprland build");

    constexpr auto signature = "_ZN24CRelativePointerProtocol18sendRelativeMotionEmRKN9Hyprutils4Math8Vector2DES4_";
    const auto matches = HyprlandAPI::findFunctionsByName(handle, signature);
    if (matches.size() != 1 || matches.front().signature != signature)
        throw std::runtime_error("relative-pointer-speed could not locate Hyprland's relative pointer sender");

    motionHook = HyprlandAPI::createFunctionHook(handle, matches.front().address, reinterpret_cast<void*>(&sendDesktopMotion));
    if (!motionHook || !motionHook->hook())
        throw std::runtime_error("relative-pointer-speed could not install the relative pointer hook");

    pointerFocusListener = g_pSeatManager->m_events.pointerFocusChange.listen(updatePointerFocus);
    updatePointerFocus();
    return {"relative-pointer-speed", "Apply desktop pointer speed to Wayland and XWayland relative input", "Local", "1.4"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    pointerFocusListener.reset();
}
