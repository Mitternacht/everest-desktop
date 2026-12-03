var CORNERS = ["top-left", "top-right", "bottom-left", "bottom-right"]
var ACTIONS = ["mission-control", "app-expose", "show-desktop", "notification-center", "lock", "screensaver"]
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

// The command behind an action. The overview ones are Hyprland dispatches and
// have none.
function command(action, screenName) {
  if (action === "show-desktop") return ["omarchy-hyprland-show-desktop", screenName]
  if (action === "notification-center") return ["omarchy-shell", "everest.notification-center", "toggle"]
  if (action === "lock") return ["omarchy-system-lock"]
  if (action === "screensaver") return ["omarchy-launch-screensaver", "force"]
  return []
}

// Mission Control and App Exposé are Hymission's overview, toggled from Lua
// with these arguments. Other actions have none.
function overviewArgument(action) {
  if (action === "mission-control") return "onlycurrentworkspace"
  if (action === "app-expose") return "forceall,activeapp"
  return ""
}

// Without Hymission, or with a build that refuses the argument, say so.
function overviewDispatch(argument, unavailable) {
  return "function() local m = hl.plugin and hl.plugin.hymission; "
    + "if not (m and m.toggle and pcall(m.toggle, " + JSON.stringify(argument) + ")) "
    + "then hl.notification.create({ text = " + JSON.stringify(unavailable) + ", timeout = 5000, icon = 0 }) end end"
}

// Whether `hyprctl cursorpos` puts the pointer in this corner of the screen.
// A position that can't be read counts as in it, so nothing re-arms on a guess.
function inCorner(cursorpos, corner, screen) {
  var match = /^\s*(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)/.exec(String(cursorpos))
  if (!match) return true
  var x = corner.indexOf("left") > 0 ? screen.x : screen.x + screen.width - 1
  var y = corner.indexOf("top") === 0 ? screen.y : screen.y + screen.height - 1
  return Math.abs(Number(match[1]) - x) <= 2 && Math.abs(Number(match[2]) - y) <= 2
}

if (typeof module !== "undefined") {
  module.exports = {
    activeCorners: activeCorners,
    dwellDelay: dwellDelay,
    command: command,
    overviewArgument: overviewArgument,
    overviewDispatch: overviewDispatch,
    inCorner: inCorner
  }
}
