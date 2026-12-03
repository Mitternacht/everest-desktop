// Pure helpers for the everest.actions IPC target: argument checks against the
// catalog in default/everest/actions.json, the JSON envelope every transport
// answers with, and the shapes of notifications and apps. The compositor's
// Lua side (default/hypr/everest-actions.lua) checks arguments the same way.

function envelope(name, result) {
  return { ok: true, action: name, result: result === undefined ? null : result }
}

function failure(name, code, message) {
  return { ok: false, action: name, error: { code: code, message: message } }
}

function ActionError(code, message) {
  this.code = code
  this.message = message
}

function raise(code, message) {
  throw new ActionError(code, message)
}

function isActionError(error) {
  return error instanceof ActionError
}

function index(catalog) {
  var byName = {}
  var actions = catalog && Array.isArray(catalog.actions) ? catalog.actions : []
  for (var i = 0; i < actions.length; i++) byName[actions[i].name] = actions[i]
  return byName
}

function parseArgs(text) {
  if (text === undefined || text === null || text === "") return {}
  var value
  try {
    value = JSON.parse(String(text))
  } catch (error) {
    raise("invalid_args", "Arguments must be a JSON object: " + error.message)
  }
  if (value === null || typeof value !== "object" || Array.isArray(value))
    raise("invalid_args", "Arguments must be a JSON object")
  return value
}

// Checks and normalizes args in place: unknown keys, types, enums, required.
function validate(spec, args) {
  var fields = (spec && spec.args) || {}
  var keys = Object.keys(args)
  for (var i = 0; i < keys.length; i++) {
    var key = keys[i]
    var field = fields[key]
    if (!field) raise("invalid_args", "unknown argument " + key + " for " + spec.name)
    var value = args[key]
    if (field.type === "integer") {
      if (typeof value === "string" && /^-?\d+$/.test(value)) value = Number(value)
      if (typeof value !== "number" || !Number.isInteger(value)) raise("invalid_args", key + " must be a whole number")
    } else if (field.type === "boolean") {
      if (value === "true" || value === "false") value = value === "true"
      if (typeof value !== "boolean") raise("invalid_args", key + " must be true or false")
    } else if (field.type === "string") {
      if (typeof value !== "string") raise("invalid_args", key + " must be text")
    }
    if (Array.isArray(field.enum) && field.enum.indexOf(value) === -1)
      raise("invalid_args", key + " must be one of: " + field.enum.join(", "))
    args[key] = value
  }
  var names = Object.keys(fields)
  for (var j = 0; j < names.length; j++) {
    if (fields[names[j]].required && args[names[j]] === undefined) raise("invalid_args", spec.name + " needs " + names[j])
  }
  return args
}

// A Lua long string holding text verbatim: no escapes to get wrong, at a level
// whose closing bracket the text does not contain.
function luaString(text) {
  var value = String(text)
  var level = ""
  while (value.indexOf("]" + level + "]") !== -1) level += "="
  // A long string drops a newline right after its opening bracket.
  return "[" + level + "[\n" + value + "]" + level + "]"
}

var URGENCY = ["low", "normal", "critical"]

function isoTime(seconds) {
  var value = Number(seconds)
  if (!isFinite(value) || value <= 0) return null
  return new Date(value * 1000).toISOString()
}

// What an agent may read of a stored notification: never its click command or
// buttons. Stored rows already carry a verification code only redacted.
function notificationJson(row, onScreen) {
  return {
    id: String(row.key || ""),
    app: String(row.app || ""),
    summary: String(row.summary || ""),
    body: String(row.body || ""),
    urgency: URGENCY[Number(row.urgency)] || "normal",
    time: isoTime(row.ts),
    on_screen: onScreen === true,
    closed: onScreen ? null : (isoTime(row.closed_ts)),
    closed_reason: onScreen ? null : (String(row.closed_reason || "") || null)
  }
}

// On screen first (newest first), then history (already newest first).
function recentNotifications(live, history, limit) {
  var count = Math.max(1, Math.min(100, Number(limit) || 20))
  var out = []
  var onScreen = (live || []).slice().reverse()
  for (var i = 0; i < onScreen.length && out.length < count; i++) out.push(notificationJson(onScreen[i], true))
  for (var j = 0; j < (history || []).length && out.length < count; j++) out.push(notificationJson(history[j], false))
  return out
}

// The keys notifications.clear acts on: the named one, or with all: true every
// card on screen and every stored row. Never everything by omission.
function clearTargets(live, history, cardKeys, args) {
  var named = typeof args.id === "string" && args.id !== ""
  if (named === (args.all === true)) raise("invalid_args", "notifications.clear needs id, or all: true")
  var known = []
  var rows = (live || []).concat(history || [])
  for (var i = 0; i < rows.length; i++) known.push(String(rows[i].key))
  known = known.concat((cardKeys || []).map(String))
  var unique = known.filter(function(key, index) { return key && known.indexOf(key) === index })
  if (!named) return unique
  if (unique.indexOf(args.id) === -1) raise("not_found", "No notification " + args.id)
  return [args.id]
}

// The only panels an action may open: Everest's own and the system panels that
// show state and wait for the user (Bluetooth and network are not among them:
// they start scanning as they open). Anything else, including every
// third-party plugin, stays closed until it is added here.
var OPENABLE = ["everest.control-center", "everest.notification-center", "omarchy.audio", "omarchy.clock",
  "omarchy.menu", "omarchy.monitor", "omarchy.power"]

// How a summon opens an allowed first-party plugin: as a panel, overlay or
// menu, or as a bar widget the bar shows.
function openableKind(id, kinds, inBar, firstParty) {
  if (!firstParty || OPENABLE.indexOf(id) === -1) return ""
  var list = Array.isArray(kinds) ? kinds : []
  var loaderKinds = ["panel", "overlay", "menu"]
  for (var i = 0; i < loaderKinds.length; i++) {
    if (list.indexOf(loaderKinds[i]) !== -1) return loaderKinds[i]
  }
  if (list.indexOf("bar-widget") !== -1 && inBar) return "bar-widget"
  return ""
}

if (typeof module !== "undefined") {
  module.exports = { envelope: envelope, failure: failure, raise: raise, isActionError: isActionError, index: index,
    parseArgs: parseArgs, validate: validate, luaString: luaString, notificationJson: notificationJson,
    recentNotifications: recentNotifications, clearTargets: clearTargets, openableKind: openableKind }
}
