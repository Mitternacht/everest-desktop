// A color part of the way from one to another, the one with more of itself
// showing counting for more. `part` 0 is all `from`, 1 all `to`.
function between(from, to, part) {
  if (part >= 1 || from === undefined || from === to) return to
  var a = Qt.color(from), b = Qt.color(to)
  var alpha = a.a + (b.a - a.a) * part
  if (alpha <= 0) return to
  var share = b.a * part / alpha
  return Qt.rgba(a.r + (b.r - a.r) * share, a.g + (b.g - a.g) * share, a.b + (b.b - a.b) * share, alpha)
}
