// Passive, bounded output-presentation observation for the isolated 0.57 VM.
// No surface, frame request, timer, repaint, subprocess, or configuration edit.
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <aquamarine/output/Output.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <sstream>
#include <stdexcept>
#include <vector>

extern "C" {
#include <lauxlib.h>
#include <lua.h>
}

static constexpr auto COMMIT = "0aa6745f705f2c4b0a5004eb019ef76e5bbdb426";
static constexpr size_t CAPACITY = 20000;
using Clock = std::chrono::steady_clock;
struct Sample {
  int64_t arrivalNs;
  int64_t presentationNs;
  bool validTimestamp;
  bool presented;
  unsigned int sequence;
  int refreshNs;
  uint32_t flags;
  uint64_t commit;
};

static Hyprutils::Signal::CHyprSignalListener listener;
static std::vector<Sample> samples;
static Clock::time_point started, deadline;
static int64_t startedNs = 0;
static bool running = false, truncated = false;
static float refreshHz = 0;

static int64_t nowNs() {
  return std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now().time_since_epoch()).count();
}

static int start(lua_State* lua) {
  if (running)
    return luaL_error(lua, "everest_motion_probe: finish the current observation first");
  lua_getglobal(lua, "omarchy_macos_desktop");
  const bool profile = lua_toboolean(lua, -1);
  lua_pop(lua, 1);
  if (!profile)
    return luaL_error(lua, "everest_motion_probe: the isolated macOS source profile must be active");
  const double seconds = luaL_optnumber(lua, 1, 5);
  if (!std::isfinite(seconds) || seconds < 0.1 || seconds > 120)
    return luaL_error(lua, "everest_motion_probe: duration must be 0.1 through 120 seconds");
  const auto monitor = Desktop::focusState()->monitor();
  if (!monitor || !monitor->m_output)
    return luaL_error(lua, "everest_motion_probe: no focused output");

  listener.reset();
  samples.clear();
  samples.reserve(CAPACITY);
  truncated = false;
  refreshHz = monitor->m_refreshRate;
  started = Clock::now();
  startedNs = nowNs();
  deadline = started + std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(seconds));
  running = true;
  listener = monitor->m_output->events.present.listen([](const Aquamarine::IOutput::SPresentEvent& event) {
    if (!running || Clock::now() > deadline)
      return;
    if (samples.size() == CAPACITY) {
      truncated = true;
      return;
    }
    // The compositor uses the same >2s validity test before protocol delivery.
    const bool valid = event.when && event.when->tv_sec > 2;
    const int64_t timestamp = valid ? static_cast<int64_t>(event.when->tv_sec) * 1000000000LL + event.when->tv_nsec : 0;
    samples.push_back({nowNs(), timestamp, valid, event.presented, event.seq, event.refresh, event.flags, event.commitID});
  });
  return 0;
}

static int finish(lua_State* lua) {
  if (!running)
    return luaL_error(lua, "everest_motion_probe: start an observation first");
  running = false;
  listener.reset();
  const auto end = std::min(Clock::now(), deadline);
  const auto elapsed = std::chrono::duration_cast<std::chrono::nanoseconds>(end - started).count();
  std::ostringstream out;
  out << "{\"schema\":1,\"source\":\"aquamarine-output-present\",\"refresh_hz\":" << refreshHz
      << ",\"started_monotonic_ns\":" << startedNs << ",\"observed_ns\":" << elapsed
      << ",\"truncated\":" << (truncated ? "true" : "false") << ",\"events\":[";
  bool first = true;
  for (const auto& event : samples) {
    if (!first)
      out << ',';
    first = false;
    out << "{\"arrival_ns\":" << event.arrivalNs << ",\"presentation_ns\":" << event.presentationNs
        << ",\"valid_timestamp\":" << (event.validTimestamp ? "true" : "false")
        << ",\"presented\":" << (event.presented ? "true" : "false") << ",\"sequence\":" << event.sequence
        << ",\"refresh_ns\":" << event.refreshNs << ",\"flags\":" << event.flags << ",\"commit_id\":" << event.commit << '}';
  }
  out << "]}";
  const auto json = out.str();
  lua_pushlstring(lua, json.data(), json.size());
  return 1;
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
  return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
  const std::string server = __hyprland_api_get_hash();
  const std::string client = __hyprland_api_get_client_hash();
  if (!server.starts_with(std::string(COMMIT) + "_aq_") || client != server)
    throw std::runtime_error("everest_motion_probe: exact selected 0.57 header/runtime ABI required");
  if (!HyprlandAPI::addLuaFunction(handle, "everest_motion_probe", "start", start) ||
      !HyprlandAPI::addLuaFunction(handle, "everest_motion_probe", "finish", finish))
    throw std::runtime_error("everest_motion_probe: could not register observation API");
  return {.name = "everest-motion-probe", .description = "VM-only passive presentation observer", .author = "Omarchy", .version = "0.1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
  running = false;
  listener.reset();
  samples.clear();
}
