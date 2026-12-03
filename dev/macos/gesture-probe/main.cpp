// VM acceptance helper, derived from Hyprland's hyprtester gesture injection.
// Never load this test surface into a daily session.
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/managers/input/trackpad/TrackpadGestures.hpp>

#include <chrono>
#include <cmath>
#include <stdexcept>
#include <string>

extern "C" {
#include <lauxlib.h>
#include <lua.h>
}

static constexpr auto BASELINE_COMMIT = "efb50993780079460b0cbed1363e2166a2de1d9f";
static constexpr auto MATERIAL_COMMIT = "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947";
static bool           active          = false;
static uint32_t       fingers         = 3;

static uint32_t timestamp() {
    const auto now = std::chrono::steady_clock::now().time_since_epoch();
    return static_cast<uint32_t>(std::chrono::duration_cast<std::chrono::milliseconds>(now).count());
}

static int begin(lua_State* lua) {
    if (active)
        return luaL_error(lua, "macos_probe: end the active gesture first");

    const auto count = luaL_checkinteger(lua, 1);
    if (count < 2 || count > 9)
        return luaL_error(lua, "macos_probe: fingers must be between 2 and 9");

    fingers = static_cast<uint32_t>(count);
    g_pTrackpadGestures->gestureBegin(IPointer::SSwipeBeginEvent{.timeMs = timestamp(), .fingers = fingers});
    active = true;
    return 0;
}

static int update(lua_State* lua) {
    if (!active)
        return luaL_error(lua, "macos_probe: begin a gesture first");

    const double dx = luaL_checknumber(lua, 1);
    const double dy = luaL_checknumber(lua, 2);
    if (!std::isfinite(dx) || !std::isfinite(dy) || std::abs(dx) > 2000 || std::abs(dy) > 2000)
        return luaL_error(lua, "macos_probe: deltas must be finite and at most 2000 pixels per update");

    g_pTrackpadGestures->gestureUpdate(IPointer::SSwipeUpdateEvent{.timeMs = timestamp(), .fingers = fingers, .delta = {dx, dy}});
    return 0;
}

static int finish(lua_State* lua) {
    if (!active)
        return luaL_error(lua, "macos_probe: begin a gesture first");

    const bool cancelled = lua_toboolean(lua, 1);
    g_pTrackpadGestures->gestureEnd(IPointer::SSwipeEndEvent{.timeMs = timestamp(), .cancelled = cancelled});
    active = false;
    return 0;
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    const std::string server = __hyprland_api_get_hash();
    const std::string client = __hyprland_api_get_client_hash();
    const bool supported = server.starts_with(std::string(BASELINE_COMMIT) + "_aq_") || server.starts_with(std::string(MATERIAL_COMMIT) + "_aq_");
    if (!supported || client != server)
        throw std::runtime_error("macos_probe: requires the exact selected Hyprland 0.56.2 or 0.57.2 header/runtime ABI");

    if (!HyprlandAPI::addLuaFunction(handle, "macos_probe", "begin", begin) ||
        !HyprlandAPI::addLuaFunction(handle, "macos_probe", "update", update) ||
        !HyprlandAPI::addLuaFunction(handle, "macos_probe", "finish", finish))
        throw std::runtime_error("macos_probe: could not register Lua functions");

    return {.name = "macos-gesture-probe", .description = "VM-only begin/update/end gesture acceptance helper", .author = "Omarchy", .version = "0.1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    if (active)
        g_pTrackpadGestures->gestureEnd(IPointer::SSwipeEndEvent{.timeMs = timestamp(), .cancelled = true});
    active = false;
}
