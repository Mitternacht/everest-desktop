// The sidebar's pane list, its search, and the names `everest.settings open`
// accepts. Plain JavaScript so Node can test it.

// Groups are drawn with a gap between them, as in a Mac sidebar. A pane without
// a `page` has no backend yet and shows "Coming soon". `opens` names a window of
// its own that picking the pane brings up, where that plugin is installed. Glyphs are code points,
// since editing tools strip the raw characters.
var PANES = [
  { id: "wifi", group: 0, glyph: 0xF05A9, tint: "#2f80ed", page: "WifiPane" },
  { id: "bluetooth", group: 0, glyph: 0xF00AF, tint: "#2f80ed", page: "BluetoothPane" },
  { id: "notifications", group: 1, glyph: 0xF009A, tint: "#e5484d", page: "NotificationsPane" },
  { id: "sound", group: 1, glyph: 0xF057E, tint: "#e5487a", page: "SoundPane" },
  { id: "general", group: 2, glyph: 0xF0493, tint: "#8e8e93", page: "" },
  { id: "appearance", group: 2, glyph: 0xF03D8, tint: "#5e5ce6", page: "AppearancePane" },
  { id: "accessibility", group: 2, glyph: 0xF05A8, tint: "#2f80ed", page: "" },
  { id: "desktop-dock", group: 2, glyph: 0xF10A9, tint: "#3a3a3c", page: "DockPane" },
  { id: "windows", group: 2, glyph: 0xF05AF, tint: "#3478e5", page: "WindowsPane" },
  { id: "displays", group: 2, glyph: 0xF0379, tint: "#2f80ed", page: "DisplaysPane" },
  { id: "privacy", group: 3, glyph: 0xF0498, tint: "#2f80ed", page: "" },
  { id: "users", group: 3, glyph: 0xF0849, tint: "#2f80ed", page: "" },
  { id: "software-update", group: 3, glyph: 0xF06B0, tint: "#8e8e93", page: "SoftwareUpdatePane", opens: "everest.software-update" },
  { id: "battery", group: 4, glyph: 0xF0079, tint: "#30a46c", page: "BatteryPane" },
  { id: "keyboard", group: 4, glyph: 0xF030C, tint: "#8e8e93", page: "KeyboardPane" },
  { id: "trackpad", group: 4, glyph: 0xF0741, tint: "#8e8e93", page: "TrackpadPane" }
]

// Other names people type for a pane, from the bar panels and from macOS.
var ALIASES = {
  "network": "wifi",
  "wi-fi": "wifi",
  "audio": "sound",
  "display": "displays",
  "monitor": "displays",
  "monitors": "displays",
  "theme": "appearance",
  "wallpaper": "appearance",
  "window-management": "windows",
  "tiling": "windows",
  "dock": "desktop-dock",
  "desktop": "desktop-dock",
  "power": "battery",
  "touchpad": "trackpad"
}

var DEFAULT_PANE = "wifi"

function paneById(id) {
  for (var i = 0; i < PANES.length; i++)
    if (PANES[i].id === id) return PANES[i]
  return null
}

// The pane a requested name means, or "" when it means none.
function resolvePane(name) {
  var wanted = String(name || "").trim().toLowerCase().replace(/[_ ]+/g, "-")
  if (!wanted) return ""
  if (paneById(wanted)) return wanted
  return Object.prototype.hasOwnProperty.call(ALIASES, wanted) ? ALIASES[wanted] : ""
}

function translator(tr) {
  return tr || function(key, english) { return english }
}

// Each pane's title and search keywords, in the language `tr` speaks.
function paneStrings(tr) {
  var t = translator(tr)
  return {
    "wifi": {
      title: t("settings.pane.wifi", "Wi-Fi"),
      keywords: t("settings.keywords.wifi", "network wireless internet password")
    },
    "bluetooth": {
      title: t("settings.pane.bluetooth", "Bluetooth"),
      keywords: t("settings.keywords.bluetooth", "pair devices headphones mouse")
    },
    "notifications": {
      title: t("settings.pane.notifications", "Notifications"),
      keywords: t("settings.keywords.notifications", "do not disturb banners alerts focus")
    },
    "sound": {
      title: t("settings.pane.sound", "Sound"),
      keywords: t("settings.keywords.sound", "audio volume speakers microphone output input mute")
    },
    "general": {
      title: t("settings.pane.general", "General"),
      keywords: t("settings.keywords.general", "about language date time storage")
    },
    "appearance": {
      title: t("settings.pane.appearance", "Appearance"),
      keywords: t("settings.keywords.appearance", "theme light dark accent wallpaper background glass motion animations")
    },
    "accessibility": {
      title: t("settings.pane.accessibility", "Accessibility"),
      keywords: t("settings.keywords.accessibility", "zoom contrast voiceover")
    },
    "windows": {
      title: t("settings.pane.windows", "Window Management"),
      keywords: t("settings.keywords.windows", "tiling shortcuts snap layouts halves quarters thirds grid split")
    },
    "desktop-dock": {
      title: t("settings.pane.desktopDock", "Desktop & Dock"),
      keywords: t("settings.keywords.desktopDock", "dock size position auto-hide magnification hot corners")
    },
    "displays": {
      title: t("settings.pane.displays", "Displays"),
      keywords: t("settings.keywords.displays", "monitor screen resolution scale refresh rate night light brightness")
    },
    "privacy": {
      title: t("settings.pane.privacy", "Privacy & Security"),
      keywords: t("settings.keywords.privacy", "permissions firewall fingerprint passwords")
    },
    "users": {
      title: t("settings.pane.users", "Users & Groups"),
      keywords: t("settings.keywords.users", "account login password")
    },
    "software-update": {
      title: t("settings.pane.softwareUpdate", "Software Update"),
      keywords: t("settings.keywords.softwareUpdate", "upgrade version packages")
    },
    "battery": {
      title: t("settings.pane.battery", "Battery"),
      keywords: t("settings.keywords.battery", "power profile charge limit energy")
    },
    "keyboard": {
      title: t("settings.pane.keyboard", "Keyboard"),
      keywords: t("settings.keywords.keyboard", "layout language key repeat delay input")
    },
    "trackpad": {
      title: t("settings.pane.trackpad", "Trackpad"),
      keywords: t("settings.keywords.trackpad", "touchpad tap click natural scrolling speed pointer mouse")
    }
  }
}

function paneTitle(id, tr) {
  var strings = paneStrings(tr)[id]
  return strings ? strings.title : ""
}

// Panes matching every word of the query, in the translated title or keywords
// or the English ones, so an English search works in every language. Panes
// whose title matches come before keyword-only matches.
function filterPanes(query, tr) {
  var words = String(query || "").toLowerCase().split(/\s+/).filter(function(word) { return word.length > 0 })
  if (words.length === 0) return PANES.slice()

  var translated = paneStrings(tr)
  var english = paneStrings()
  var titled = []
  var other = []
  PANES.forEach(function(pane) {
    var titles = (translated[pane.id].title + " " + english[pane.id].title).toLowerCase()
    var all = titles + " " + (translated[pane.id].keywords + " " + english[pane.id].keywords).toLowerCase()
    if (!words.every(function(word) { return all.indexOf(word) !== -1 })) return
    if (words.every(function(word) { return titles.indexOf(word) !== -1 })) titled.push(pane)
    else other.push(pane)
  })
  return titled.concat(other)
}

// The pane `step` rows from the current one in the list shown, clamped to its
// ends; the first row when the current pane is filtered out.
function neighbourPane(panes, currentId, step) {
  if (panes.length === 0) return currentId
  for (var i = 0; i < panes.length; i++) {
    if (panes[i].id === currentId)
      return panes[Math.max(0, Math.min(panes.length - 1, i + step))].id
  }
  return panes[0].id
}

if (typeof module !== "undefined") {
  module.exports = {
    PANES: PANES,
    DEFAULT_PANE: DEFAULT_PANE,
    paneById: paneById,
    resolvePane: resolvePane,
    paneStrings: paneStrings,
    paneTitle: paneTitle,
    filterPanes: filterPanes,
    neighbourPane: neighbourPane
  }
}
