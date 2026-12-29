// SPDX-License-Identifier: GPL-3.0-only
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/protocols/core/DataDevice.hpp>
#include <linux/input-event-codes.h>
#include <stdexcept>

namespace {
CFunctionHook* startHook = nullptr;
CHyprSignalListener dragKey;
using Start = void (*)(CWLDataDeviceProtocol*, WP<CWLDataSourceResource>, SP<CWLSurfaceResource>, SP<CWLSurfaceResource>);

// The protocol singleton is not exported on all builds. Use the actual instance that
// owns this drag, and keep only a weak reference to its source. No renderer dependency.
void start(CWLDataDeviceProtocol* protocol, WP<CWLDataSourceResource> source, SP<CWLSurfaceResource> icon, SP<CWLSurfaceResource> origin) {
    reinterpret_cast<Start>(startHook->m_original)(protocol, std::move(source), std::move(icon), std::move(origin));
    dragKey.reset();
    if (!protocol->dndActive())
        return;
    dragKey = Event::bus()->m_events.input.keyboard.key.listen([protocol, current = protocol->m_dnd.currentSource](
        const IKeyboard::SKeyEvent& key, Event::SCallbackInfo&) {
        if (key.state != WL_KEYBOARD_KEY_STATE_PRESSED || (key.keycode != KEY_LEFTSHIFT && key.keycode != KEY_RIGHTSHIFT))
            return;
        const auto active = current.lock();
        if (active && protocol->dndActive() && active == protocol->m_dnd.currentSource.lock() && IPC::Socket2::sock())
            IPC::Socket2::sock()->postEvent({"custom", "pentad:drag-ring"});
    });
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Rebuild Pentad Ring for this Hyprland build");
    const auto matches = HyprlandAPI::findFunctionsByName(handle, "initiateDrag");
    if (matches.size() != 1 || !matches.front().demangled.starts_with("CWLDataDeviceProtocol::initiateDrag("))
        throw std::runtime_error("Hyprland drag start unavailable");
    startHook = HyprlandAPI::createFunctionHook(handle, matches.front().address, reinterpret_cast<void*>(&start));
    if (!startHook || !startHook->hook())
        throw std::runtime_error("Cannot attach Pentad Ring");
    return {"pentad-drag-ring", "Open the Ring with Shift during a drag", "Pentad contributors", "0.1"};
}
APICALL EXPORT void PLUGIN_EXIT() { dragKey.reset(); }
