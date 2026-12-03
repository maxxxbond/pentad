// SPDX-License-Identifier: GPL-3.0-only
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/protocols/core/DataDevice.hpp>
#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace {
CFunctionHook* hook = nullptr;
using RenderIcon = void (*)(CWLDataDeviceProtocol*, Render::CRenderContext&, PHLMONITOR, const Time::steady_tp&);

WP<CWLSurfaceResource> source;
Time::steady_tp previousTime;
Vector2D follower;
std::optional<CBox> previousDamage;

// The texture is rotated around its centre. Include all four corners in the
// axis-aligned region used by the pass optimiser and output damage tracking.
CBox bounds(const CBox& box) {
    const double sine = std::abs(std::sin(box.rot)), cosine = std::abs(std::cos(box.rot));
    const Vector2D size{box.w * cosine + box.h * sine, box.w * sine + box.h * cosine};
    return CBox{box.middle() - size / 2, size}.expand(2);
}

class DragTexture final : public CTexPassElement {
  public:
    using CTexPassElement::CTexPassElement;
    std::optional<CBox> boundingBox(Render::CRenderContext& ctx) override {
        return bounds(m_data.box).scale(1.0 / ctx.m_data.pMonitor->m_scale);
    }
};

void clearMotion() {
    if (previousDamage) {
        g_pHyprRenderer->damageBox(*previousDamage);
        previousDamage.reset();
    }
    source.reset();
}

void renderIcon(CWLDataDeviceProtocol* protocol, Render::CRenderContext& ctx, PHLMONITOR monitor, const Time::steady_tp& when) {
    auto& elements = Render::IHyprRenderer::currentPass(ctx).m_passElements;
    const auto count = elements.size();
    reinterpret_cast<RenderIcon>(hook->m_original)(protocol, ctx, monitor, when);
    static const CConfigValue<Config::INTEGER> animations("animations:enabled");
    if (elements.size() != count + 1 || elements.back().element->type() != EK_TEXTURE || !*animations) {
        clearMotion();
        return;
    }
    auto& element = elements.back().element;
    auto& original = static_cast<CTexPassElement&>(*element);
    const auto surface = protocol->m_dnd.dndSurface.lock();
    if (!surface)
        return;

    // Use the unrounded global surface origin, shared by every output.
    const auto target = protocol->m_dnd.touchPos.value_or(g_pInputManager->getMouseCoordsInternal()) + surface->m_current.offset;
    const double dt = std::chrono::duration<double>(when - previousTime).count();
    if (surface != source.lock() || dt > 0.25) {
        clearMotion();
        source = surface;
        follower = target;
        previousTime = when;
    } else if (dt > 0) {
        follower += (target - follower) * -std::expm1(-30.0 * dt);
        previousTime = when;
    }
    auto lag = follower - target;
    const double length = std::hypot(lag.x, lag.y);
    if (length > 24)
        lag = lag * (24 / length);
    const double angle = std::clamp((-lag.x + lag.y * 0.35) * 0.007, -0.15, 0.15);
    auto data = std::move(original.m_data);
    data.box.translate(lag * monitor->m_scale);
    data.box.rot += angle;
    const auto damage = bounds(data.box).scale(1.0 / monitor->m_scale).translate(monitor->m_position);
    element = makeUnique<DragTexture>(std::move(data));
    if (previousDamage)
        g_pHyprRenderer->damageBox(*previousDamage);
    previousDamage = damage;
    g_pHyprRenderer->damageBox(damage);
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Rebuild Pentad drag motion for this Hyprland build");
    const auto matches = HyprlandAPI::findFunctionsByName(handle, "renderDND");
    if (matches.size() != 1)
        throw std::runtime_error("Hyprland drag renderer unavailable");
    hook = HyprlandAPI::createFunctionHook(handle, matches.front().address, reinterpret_cast<void*>(&renderIcon));
    if (!hook || !hook->hook())
        throw std::runtime_error("Cannot attach Pentad drag motion");
    return {"pentad-drag-motion", "Animate native drag previews", "Pentad contributors", "0.1"};
}
APICALL EXPORT void PLUGIN_EXIT() { clearMotion(); }
