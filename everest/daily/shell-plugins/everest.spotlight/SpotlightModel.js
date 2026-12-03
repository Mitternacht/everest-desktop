// Pure helpers for the Everest Spotlight plugin: ranking, the calculator, the
// Omarchy menu (JSONC) reader and file-search output parsing. No QML here, so
// `node` can exercise it (see the bottom of the file).

// How well `query` matches `text`: 0 for no match, higher is better.
// Whole-name prefix beats word prefix beats substring beats in-order letters.
function score(query, text) {
  var q = String(query || "").toLowerCase().trim()
  var t = String(text || "").toLowerCase()
  if (!q || !t) return 0
  if (t === q) return 100
  if (t.indexOf(q) === 0) return 90 - Math.min(20, t.length - q.length) / 2
  var words = t.split(/[\s\-_.\/]+/)
  for (var i = 0; i < words.length; i++) {
    if (words[i].indexOf(q) === 0) return 70 - i
  }
  // Several query words, each starting a word of the text ("spot window"
  // finds "Everest Spot Window"); in order scores a little higher.
  var parts = q.split(/\s+/)
  if (parts.length > 1) {
    var last = -1, inOrder = true, all = true
    for (var k = 0; k < parts.length && all; k++) {
      var found = -1
      for (var w = 0; w < words.length; w++) {
        if (words[w].indexOf(parts[k]) === 0) { found = w; if (w > last) break }
      }
      if (found < 0) all = false
      else { if (found <= last) inOrder = false; last = found }
    }
    if (all) return inOrder ? 68 : 62
  }
  var at = t.indexOf(q)
  if (at >= 0) return 50 - Math.min(20, at)
  // Letters in order (e.g. "gcr" finds "Google Chrome"), only for 2+ letters.
  if (q.length < 2) return 0
  var pos = 0
  for (var j = 0; j < q.length; j++) {
    pos = t.indexOf(q[j], pos)
    if (pos < 0) return 0
    pos++
  }
  return 20
}

// Best score across several fields, with optional weights.
function bestScore(query, fields) {
  var best = 0
  for (var i = 0; i < fields.length; i++) {
    var field = fields[i]
    var value = field && typeof field === "object" && !Array.isArray(field) ? field.text : field
    var weight = field && typeof field === "object" && !Array.isArray(field) ? field.weight : 1
    var values = Array.isArray(value) ? value : [value]
    for (var j = 0; j < values.length; j++) best = Math.max(best, score(query, values[j]) * weight)
  }
  return best
}

// ---------------------------------------------------------------------------
// Calculator: + - * / % ^, parentheses, unary minus, sqrt/sin/cos/tan/ln/log/
// abs/round, pi and e. Both "." and "," are decimal points (German layout).
// Returns null for anything that is not a calculation.

function calculate(input) {
  var text = String(input || "").trim().replace(/×/g, "*").replace(/÷/g, "/").replace(/π/g, "pi")
  if (!text || !/[0-9]/.test(text) && !/\b(pi|e)\b/.test(text)) return null
  // A bare number is not a calculation.
  if (/^[+-]?\d+([.,]\d+)?$/.test(text)) return null
  if (!/[+\-*\/%^()]|sqrt|sin|cos|tan|ln|log|abs|round/.test(text)) return null
  var tokens = tokenize(text)
  if (!tokens) return null
  var state = { tokens: tokens, i: 0 }
  try {
    var value = parseSum(state)
    if (state.i !== tokens.length) return null
    if (typeof value !== "number" || !isFinite(value)) return null
    return value
  } catch (error) {
    return null
  }
}

function tokenize(text) {
  var out = []
  var i = 0
  while (i < text.length) {
    var c = text[i]
    if (/\s/.test(c)) { i++; continue }
    var number = /^(\d+([.,]\d+)?|[.,]\d+)/.exec(text.slice(i))
    if (number) {
      out.push({ type: "num", value: parseFloat(number[0].replace(",", ".")) })
      i += number[0].length
      continue
    }
    var word = /^[a-z]+/i.exec(text.slice(i))
    if (word) {
      out.push({ type: "word", value: word[0].toLowerCase() })
      i += word[0].length
      continue
    }
    if ("+-*/%^()".indexOf(c) >= 0) {
      out.push({ type: "op", value: c })
      i++
      continue
    }
    return null
  }
  return out
}

function peek(state) { return state.tokens[state.i] }
function take(state) { return state.tokens[state.i++] }

function parseSum(state) {
  var value = parseProduct(state)
  while (peek(state) && peek(state).type === "op" && (peek(state).value === "+" || peek(state).value === "-")) {
    var op = take(state).value
    var right = parseProduct(state)
    value = op === "+" ? value + right : value - right
  }
  return value
}

function parseProduct(state) {
  var value = parsePower(state)
  while (peek(state) && peek(state).type === "op" && "*/%".indexOf(peek(state).value) >= 0) {
    var op = take(state).value
    var right = parsePower(state)
    if (op === "*") value *= right
    else if (op === "/") value /= right
    else value = value % right
  }
  return value
}

function parsePower(state) {
  var base = parseUnary(state)
  if (peek(state) && peek(state).type === "op" && peek(state).value === "^") {
    take(state)
    return Math.pow(base, parsePower(state))
  }
  return base
}

function parseUnary(state) {
  var token = peek(state)
  if (token && token.type === "op" && (token.value === "-" || token.value === "+")) {
    take(state)
    var value = parseUnary(state)
    return token.value === "-" ? -value : value
  }
  return parseAtom(state)
}

var FUNCTIONS = {
  sqrt: Math.sqrt, sin: Math.sin, cos: Math.cos, tan: Math.tan,
  ln: Math.log, log: function(x) { return Math.log(x) / Math.LN10 }, abs: Math.abs, round: Math.round
}

function parseAtom(state) {
  var token = take(state)
  if (!token) throw new Error("end")
  if (token.type === "num") return token.value
  if (token.type === "word") {
    if (token.value === "pi") return Math.PI
    if (token.value === "e") return Math.E
    var fn = FUNCTIONS[token.value]
    if (!fn) throw new Error("word")
    var open = take(state)
    if (!open || open.value !== "(") throw new Error("paren")
    var arg = parseSum(state)
    var close = take(state)
    if (!close || close.value !== ")") throw new Error("paren")
    return fn(arg)
  }
  if (token.value === "(") {
    var inner = parseSum(state)
    var end = take(state)
    if (!end || end.value !== ")") throw new Error("paren")
    return inner
  }
  throw new Error("token")
}

function formatNumber(value) {
  if (Math.abs(value) >= 1e15 || (Math.abs(value) < 1e-6 && value !== 0)) return value.toExponential(6).replace(/\.?0+e/, "e")
  var rounded = Math.round(value * 1e10) / 1e10
  return String(rounded)
}

// ---------------------------------------------------------------------------
// Omarchy menu: JSONC with comments and trailing commas, ids as keys.

function stripJsonc(text) {
  var out = ""
  var inString = false
  for (var i = 0; i < text.length; i++) {
    var c = text[i]
    var next = text[i + 1]
    if (inString) {
      out += c
      if (c === "\\") { out += next || ""; i++ }
      else if (c === "\"") inString = false
      continue
    }
    if (c === "\"") { inString = true; out += c; continue }
    if (c === "/" && next === "/") {
      while (i < text.length && text[i] !== "\n") i++
      out += "\n"
      continue
    }
    if (c === "/" && next === "*") {
      i += 2
      while (i < text.length && !(text[i] === "*" && text[i + 1] === "/")) i++
      i++
      continue
    }
    out += c
  }
  // Trailing commas before } or ].
  return out.replace(/,(\s*[}\]])/g, "$1")
}

function parseMenu(text) {
  try {
    var data = JSON.parse(stripJsonc(String(text || "")))
    return data && typeof data === "object" ? data : {}
  } catch (error) {
    return {}
  }
}

// Searchable menu rows: { id, label, icon, path, keywords, penalty }.
// Rows with a `when` guard depend on machine state Spotlight cannot cheaply
// evaluate. The common case is an On/Off pair running the same toggle (e.g.
// "Nightlight On" / "Nightlight Off"): those merge into one "Nightlight" row,
// since summoning either id runs the toggle. Other guarded rows, provider-
// backed lists and links into other menus are left out. Removing and
// installing things rank below everyday settings with the same name.
function menuRows(menus) {
  var merged = {}
  for (var m = 0; m < menus.length; m++) {
    var menu = menus[m] || {}
    for (var key in menu) merged[key] = menu[key]
  }
  var rows = []
  var toggles = {}
  for (var id in merged) {
    var item = merged[id]
    if (!item || typeof item !== "object" || !item.label || item.target) continue
    if (id === "apps" || id.indexOf("apps.") === 0) continue
    var parts = id.split(".")
    var path = []
    for (var p = 1; p < parts.length; p++) {
      var parent = merged[parts.slice(0, p).join(".")]
      if (parent && parent.label) path.push(parent.label)
    }
    var row = {
      id: id,
      label: String(item.label),
      icon: String(item.icon || ""),
      path: path.join(" › "),
      keywords: [].concat(item.aliases || [], item.description ? [String(item.description)] : []),
      penalty: (/^(Remove|Uninstall)\b/.test(path[0] || "") ? 40 : /^Install\b/.test(path[0] || "") ? 15 : 0) + 2 * path.length
    }
    if (item.when) {
      if (!item.action) continue
      var action = String(item.action)
      ;(toggles[action] = toggles[action] || []).push(row)
      continue
    }
    rows.push(row)
  }
  for (var action in toggles) {
    var pair = toggles[action]
    if (pair.length < 2) continue
    var first = pair[0]
    var base = first.label.replace(/\s+(On|Off|Enable|Disable|Enabled|Disabled)$/i, "")
    rows.push({ id: first.id, label: base, icon: first.icon, path: /Toggle$/.test(first.path) ? first.path : (first.path ? first.path + " · Toggle" : "Toggle"),
      keywords: first.keywords.concat([first.label]), penalty: first.penalty })
  }
  return rows
}

// localsearch prints one file:// URI per line.
function parseFiles(output) {
  var lines = String(output || "").split("\n")
  var seen = {}
  var out = []
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (line.indexOf("file://") !== 0) continue
    var path
    try { path = decodeURIComponent(line.slice(7)) } catch (error) { path = line.slice(7) }
    if (seen[path]) continue
    seen[path] = true
    var slash = path.lastIndexOf("/")
    out.push({ path: path, name: path.slice(slash + 1) || path, folder: path.slice(0, slash) || "/" })
  }
  return out
}

function shortenHome(path, home) {
  var p = String(path || "")
  return home && p.indexOf(home) === 0 ? "~" + p.slice(home.length) : p
}

if (typeof module !== "undefined") {
  module.exports = { score: score, bestScore: bestScore, calculate: calculate, formatNumber: formatNumber,
    stripJsonc: stripJsonc, parseMenu: parseMenu, menuRows: menuRows, parseFiles: parseFiles, shortenHome: shortenHome }
}
