// The panes' own logic: reading command output and deciding what to offer.
// Plain JavaScript so Node can test it.

function parseJson(text, fallback) {
  try {
    var value = JSON.parse(String(text || ""))
    return value === null || typeof value !== "object" ? fallback : value
  } catch (error) {
    return fallback
  }
}

// The connected network first, then saved ones, each by signal.
function sortNetworks(list) {
  if (!Array.isArray(list)) return []
  function rank(network) { return network.connected ? 0 : network.known ? 1 : 2 }
  return list.filter(function(network) { return network && network.ssid }).sort(function(a, b) {
    return rank(a) - rank(b) || (Number(b.signal) || 0) - (Number(a.signal) || 0) || String(a.ssid).localeCompare(String(b.ssid))
  })
}

// A network anyone may join. OWE encrypts without a password.
function isOpen(network) {
  var security = String(network && network.security || "").trim().toUpperCase()
  return security === "" || security === "--" || security === "OPEN" || security.indexOf("OWE") !== -1
}

// Whether joining asks for a password first: a secured network with no saved
// profile.
function needsPassword(network) {
  return !(network && network.known) && !isOpen(network)
}

// Enterprise (802.1X) networks take a user name with the password.
function needsIdentity(network) {
  return /802\.1X|EAP/i.test(String(network && network.security || ""))
}

// omarchy-monitor-state prints one value per line; the displays are the JSON on
// the eighth.
function monitorStateDisplays(text) {
  var lines = String(text || "").split("\n")
  var displays = parseJson(lines[7], [])
  return Array.isArray(displays) ? displays.filter(function(display) { return display && display.name }) : []
}

// A display change on trial: applied without saving, then kept or taken back.
// Each step returns the trial that remains, or null, and the command to run.
var TRIAL_SECONDS = 15

// A reload brings back what is saved and configured, whatever was tried.
function trialRevertCommand() {
  return ["omarchy-restart-hyprctl"]
}

function trialStart(command) {
  return {
    trial: { command: command.slice(), left: TRIAL_SECONDS },
    run: ["env", "OMARCHY_MONITOR_NO_SAVE=1"].concat(command)
  }
}

function trialTick(trial) {
  if (!trial) return { trial: null, run: null }
  if (trial.left <= 1) return trialRevert(trial)
  return { trial: { command: trial.command, left: trial.left - 1 }, run: null }
}

// Running the same command again, this time saving, keeps exactly what is shown.
function trialKeep(trial) {
  return { trial: null, run: trial ? trial.command : null }
}

function trialRevert(trial) {
  return { trial: null, run: trial ? trialRevertCommand() : null }
}

// The charge limit switch reads on whenever any battery is limited, and a flip
// always asks for the opposite of what it shows.
function chargeLimitOn(state) {
  return state === "on" || state === "mixed"
}

function chargeLimitRequest(state) {
  return chargeLimitOn(state) ? "off" : "on"
}

// By SSID alone: a bare name would also match a profile's UUID or name.
function forgetNetworkCommand(ssid) {
  return ["omarchy-network-wifi", "forget", "--ssid", "--", String(ssid)]
}

// The Dock's icon size and the square slot around it, which keeps the margin
// the current settings use.
function dockSize(dock, iconSize) {
  var current = Number(dock && dock.iconSize)
  var slot = Number(dock && dock.slotSize)
  var margin = current > 0 && slot >= current ? slot - current : 16
  var size = Math.max(16, Math.min(96, Math.round(Number(iconSize))))
  return slot > 0 ? { iconSize: size, slotSize: size + margin } : { iconSize: size }
}

// The visibility the Dock reads, including the older autohide switch.
function dockVisibility(dock) {
  var value = String(dock && dock.visibility || "")
  if (["always", "first-app", "hidden", "off"].indexOf(value) !== -1) return value
  return dock && dock.autohide === true ? "hidden" : "first-app"
}

function dockBackground(dock) {
  var value = String(dock && dock.background || "")
  if (["auto", "glassy", "none"].indexOf(value) !== -1) return value
  if (dock && dock.backdrop === false) return "none"
  if (dock && dock.backdrop === true) return "glassy"
  return "auto"
}

// The image files among a listing, one path per line, named for display.
function wallpapers(text) {
  var seen = {}
  return String(text || "").split("\n").filter(function(path) {
    if (!/\.(jpe?g|png|webp|gif|bmp)$/i.test(path) || seen[path]) return false
    seen[path] = true
    return true
  }).sort()
}

// Key repeat is offered as a few speeds, as on a Mac; a value from the user's
// own configuration joins them so it still shows as selected.
function choices(presets, current) {
  var list = presets.slice()
  var value = Number(current)
  if (isFinite(value) && list.indexOf(value) === -1) list.push(value)
  return list.sort(function(a, b) { return a - b })
}

if (typeof module !== "undefined") {
  module.exports = {
    parseJson: parseJson,
    sortNetworks: sortNetworks,
    isOpen: isOpen,
    needsPassword: needsPassword,
    needsIdentity: needsIdentity,
    monitorStateDisplays: monitorStateDisplays,
    TRIAL_SECONDS: TRIAL_SECONDS,
    trialRevertCommand: trialRevertCommand,
    trialStart: trialStart,
    trialTick: trialTick,
    trialKeep: trialKeep,
    trialRevert: trialRevert,
    chargeLimitOn: chargeLimitOn,
    chargeLimitRequest: chargeLimitRequest,
    forgetNetworkCommand: forgetNetworkCommand,
    dockSize: dockSize,
    dockVisibility: dockVisibility,
    dockBackground: dockBackground,
    wallpapers: wallpapers,
    choices: choices
  }
}
