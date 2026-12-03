.pragma library

var CORNERS = ["top-left", "top-right", "bottom-left", "bottom-right"]
var ACTIONS = ["mission-control", "show-desktop", "notification-center", "lock", "screensaver"]
var DEFAULT_DELAY = 250

// The corners with an action. Everything else, a missing or unknown value
// included, is off and gets no surface.
function activeCorners(config) {
  var out = []
  for (var i = 0; i < CORNERS.length; i++) {
    var action = config ? config[CORNERS[i]] : undefined
    if (ACTIONS.indexOf(action) >= 0) out.push({ corner: CORNERS[i], action: action })
  }
  return out
}

function dwellDelay(config) {
  var delay = config ? Number(config.delay) : NaN
  if (!isFinite(delay) || delay < 0) return DEFAULT_DELAY
  return Math.min(2000, Math.round(delay))
}

// The command behind an action. Mission Control is a Hyprland dispatch and
// has none.
function command(action, screenName) {
  if (action === "show-desktop") return ["omarchy-hyprland-show-desktop", screenName]
  if (action === "notification-center") return ["omarchy-shell", "everest.notification-center", "toggle"]
  if (action === "lock") return ["omarchy-system-lock"]
  if (action === "screensaver") return ["omarchy-launch-screensaver", "force"]
  return []
}

// Hymission toggles Mission Control from Lua; without it, say so.
function missionControlDispatch(unavailable) {
  return "function() local m = hl.plugin and hl.plugin.hymission; "
    + "if m and m.toggle then m.toggle(\"onlycurrentworkspace\") "
    + "else hl.notification.create({ text = " + JSON.stringify(unavailable) + ", timeout = 5000, icon = 0 }) end end"
}
