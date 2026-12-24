pragma Singleton
import QtQuick
import qs.Commons as Commons
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Shared structural style tokens for the shell. Color is the palette
// singleton; Style holds everything else themes can influence — corner
// rounding, gap to screen edges, state affordances, spacing, typography
// scale, and bar dimensions.
//
// `cornerRadius` mirrors Hyprland's `decoration:rounding`. `gapsOut` is
// half of Hyprland's `general:gaps_out` — Hyprland's value works well as
// a window-to-window gap but feels too cavernous when used as the
// distance from a panel/notification to the screen edge, so the shell
// halves it. Themes and user Hyprland config own those values; the
// shell picks them up by re-running `hyprctl getoption` on startup and
// after theme IPC applies a theme.
//
// Typography, spacing, and bar size come from theme/shell.toml.
// `[font] base-size` is the rem root; every `Style.font.<token>` derives
// from it via the scale multipliers below unless the theme pins that
// specific token. `[spacing] scale` multiplies shared margins, gaps,
// padding, controls, and panel dimensions while preserving each component's
// proportions; by default it also tracks `base-size`. `[bar]
// size-horizontal` / `size-vertical` set the cross-axis dimension for
// top/bottom and left/right bars at the default 12px font size; by default
// those dimensions scale with `base-size` so larger fonts don't clip.
QtObject {
  id: root

  property int cornerRadius: 0
  property int gapsOut: 5

  // ---------------------------------------------------------- device pixels
  //
  // One physical pixel in logical units, for lines that must stay crisp at a
  // fractional scale, and a snap to that grid. Pass the window's ratio
  // (Window.window.devicePixelRatio): Screen.devicePixelRatio is rounded up to
  // a whole number on Wayland.
  function hairline(ratio) { return 1 / Math.max(1, Number(ratio) || 1) }
  function snap(value, ratio) {
    var r = Math.max(1, Number(ratio) || 1)
    return Math.round(value * r) / r
  }

  // ---------------------------------------------------------- state tokens
  //
  // Shared interactive-state tokens for every reusable surface in the kit.
  // The vocabulary:
  //   normal       — idle control chrome
  //   hover-cursor — mouse hover OR panel keyboard cursor (`hasCursor`)
  //   selected     — persistent chosen/current state
  //   focus        — actual Qt activeFocus, defaulting to hover-cursor
  //
  // Each state has a color token plus fill/border alphas. Color tokens
  // may be palette roles (`foreground`, `accent`, `urgent`, `background`)
  // or hex colors. Set a state's border width to 0 to drop that border.
  property var styleOverrides: ({})

  function styleRawNum(key) {
    var v = styleOverrides[key]
    var n = Number(v)
    return isFinite(n) ? n : null
  }

  function styleNum(key, fallback) {
    var n = styleRawNum(key)
    return n === null ? fallback : n
  }

  function styleAlpha(key, fallback) {
    return Util.clampAlpha(styleNum(key, fallback))
  }

  function styleString(key, fallback) {
    var v = styleOverrides[key]
    if (typeof v !== "string") return fallback
    v = v.replace(/^\s+|\s+$/g, "")
    return v.length > 0 ? v : fallback
  }

  // Touchpad deltas reach shell layers already scaled by Hyprland's touchpad
  // scroll_factor, without the per-window boost terminals get; 3.0 feels like foot at 1.5.
  readonly property real touchpadScrollFactor: 3.0

  readonly property string normalColorToken: styleString("normal-color", "foreground")
  readonly property string hoverColorToken: styleString("hover-cursor-color", "foreground")
  readonly property string selectedColorToken: styleString("selected-color", "foreground")
  readonly property string pressedColorToken: styleString("pressed-color", hoverColorToken)
  readonly property string focusColorToken: styleString("focus-color", hoverColorToken)
  readonly property string selectionColorToken: styleString("selection-color", "foreground")

  readonly property int normalBorderWidth: Math.max(0, Math.round(styleNum("normal-border-width", 1)))
  readonly property int hoverBorderWidth: Math.max(0, Math.round(styleNum("hover-cursor-border-width", normalBorderWidth)))
  readonly property int selectedBorderWidth: Math.max(0, Math.round(styleNum("selected-border-width", 0)))
  readonly property int focusBorderWidth: Math.max(0, Math.round(styleNum("focus-border-width", hoverBorderWidth)))

  readonly property real normalFillAlpha:    styleAlpha("normal-fill-alpha", 0.04)
  readonly property real hoverFillAlpha:     styleAlpha("hover-cursor-fill-alpha", 0.08)
  readonly property real selectedFillAlpha:  styleAlpha("selected-fill-alpha", 0.18)
  readonly property real pressedFillAlpha:   styleAlpha("pressed-fill-alpha", 0.22)
  readonly property real focusFillAlpha:     styleAlpha("focus-fill-alpha", hoverFillAlpha)
  readonly property real selectionFillAlpha: styleAlpha("selection-fill-alpha", 0.35)

  readonly property real normalBorderAlpha:   styleAlpha("normal-border-alpha", 0.4)
  readonly property real hoverBorderAlpha:    styleAlpha("hover-cursor-border-alpha", 0.25)
  readonly property real selectedBorderAlpha: styleAlpha("selected-border-alpha", 1.0)
  readonly property real focusBorderAlpha:    styleAlpha("focus-border-alpha", hoverBorderAlpha)

  function colorFromHex(value, fallback) {
    var s = String(value || "").replace(/^\s+|\s+$/g, "")
    var shortHex = s.match(/^#([0-9A-Fa-f]{3})$/)
    if (shortHex) {
      var sh = shortHex[1]
      return Qt.rgba(
        parseInt(sh.charAt(0) + sh.charAt(0), 16) / 255,
        parseInt(sh.charAt(1) + sh.charAt(1), 16) / 255,
        parseInt(sh.charAt(2) + sh.charAt(2), 16) / 255,
        1)
    }
    var hex = s.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/)
    if (!hex) return fallback
    var h = hex[1]
    return Qt.rgba(
      parseInt(h.substr(0, 2), 16) / 255,
      parseInt(h.substr(2, 2), 16) / 255,
      parseInt(h.substr(4, 2), 16) / 255,
      hex[2] ? parseInt(hex[2], 16) / 255 : 1)
  }

  function resolveStateColor(token, foreground, accent, urgent, fallback) {
    var fb = fallback || foreground || Commons.Color.foreground
    var s = String(token || "").replace(/^\s+|\s+$/g, "")
    var role = s.toLowerCase()
    if (role === "foreground" || role === "text") return foreground || Commons.Color.foreground
    if (role === "accent") return accent || Commons.Color.accent
    if (role === "urgent") return urgent || Commons.Color.urgent
    if (role === "background") return Commons.Color.background
    if (role === "transparent") return Qt.rgba(0, 0, 0, 0)
    return colorFromHex(s, fb)
  }

  function normalStateColor(foreground, accent, urgent) {
    return resolveStateColor(normalColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function hoverStateColor(foreground, accent, urgent) {
    return resolveStateColor(hoverColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function selectedStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectedColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function pressedStateColor(foreground, accent, urgent) {
    return resolveStateColor(pressedColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function focusStateColor(foreground, accent, urgent) {
    var role = String(focusColorToken || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (role === "hover" || role === "hover-cursor" || role === "inherit")
      return hoverStateColor(foreground, accent, urgent)
    return resolveStateColor(focusColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function selectionStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectionColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function normalFillFor(foreground, accent, urgent) { return Util.alpha(normalStateColor(foreground, accent, urgent), normalFillAlpha) }
  function hoverFillFor(foreground, accent, urgent) { return Util.alpha(hoverStateColor(foreground, accent, urgent), hoverFillAlpha) }
  function selectedFillFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedFillAlpha) }
  function pressedFillFor(foreground, accent, urgent) { return Util.alpha(pressedStateColor(foreground, accent, urgent), pressedFillAlpha) }
  function focusFillFor(foreground, accent, urgent) { return Util.alpha(focusStateColor(foreground, accent, urgent), focusFillAlpha) }
  function selectionFillFor(foreground, accent, urgent) { return Util.alpha(selectionStateColor(foreground, accent, urgent), selectionFillAlpha) }

  function normalBorderFor(foreground, accent, urgent) { return Util.alpha(normalStateColor(foreground, accent, urgent), normalBorderAlpha) }
  function hoverBorderFor(foreground, accent, urgent) { return Util.alpha(hoverStateColor(foreground, accent, urgent), hoverBorderAlpha) }
  function selectedBorderFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedBorderAlpha) }
  function focusBorderFor(foreground, accent, urgent) { return Util.alpha(focusStateColor(foreground, accent, urgent), focusBorderAlpha) }

  // Composite helpers for the focus > hover > normal priority chain used by
  // every form control surface (TextField, NumberField, Dropdown, Toggle,
  // etc.). Saves callers from re-writing the three-line ternary ladder for
  // fill / border / border-width on every Rectangle background.
  function controlFill(focused, hot, foreground, accent) {
    if (focused) return focusFillFor(foreground, accent)
    if (hot) return hoverFillFor(foreground, accent)
    return normalFillFor(foreground, accent)
  }

  function controlBorder(focused, hot, foreground, accent) {
    if (focused) return focusBorderFor(foreground, accent)
    if (hot) return hoverBorderFor(foreground, accent)
    return normalBorderFor(foreground, accent)
  }

  function controlBorderWidth(focused, hot) {
    if (focused) return focusBorderWidth
    if (hot) return hoverBorderWidth
    return normalBorderWidth
  }

  // Convenience colors resolved against the foundational palette.
  readonly property color normalFill: normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color hoverFill: hoverFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedFill: selectedFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color pressedFill: pressedFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color focusFillColor: focusFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color normalBorderColor: normalBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color hoverBorderColor: hoverBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedBorderColor: selectedBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color focusBorderColor: focusBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedAccentFill: Util.alpha(Commons.Color.accent, selectedFillAlpha)
  readonly property color selectionFill: selectionFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)

  // ---------------------------------------------------------- spacing
  //
  // The spacing scale is the shell equivalent of rem for margins, gaps,
  // and padding. Components keep their existing proportions by asking for
  // the old pixel value through `Style.space(px)` (or `spaceReal(px)` for
  // fractional geometry); themes can make the shell denser or roomier
  // with `[spacing] scale`, or pin individual tokens.
  property real spacingScale: 1.0
  property bool spacingScaleWithFont: true
  property var spacingOverrides: ({})
  readonly property real effectiveSpacingScale: spacingScale * (spacingScaleWithFont ? fontScale : 1)

  function spaceReal(px) {
    var n = Number(px)
    if (!isFinite(n) || n <= 0) return 0
    return n * effectiveSpacingScale
  }

  function space(px) {
    var n = spaceReal(px)
    if (n <= 0) return 0
    return Math.max(1, Math.round(n))
  }

  // How far a scrolled list fades out at an edge it can still scroll past
  // (Ui/EdgeFade).
  readonly property real listFadeReach: space(24)

  // Scrolls `list` to row `index`. ListView.Contain stops once the row is
  // inside the window, which can leave the keyboard's row half gone in a
  // faded edge; with `clearFade` the list scrolls on until the row stands
  // clear of it. Leave it false while the pointer is over the list: a list
  // that selects on hover would move the next row under the pointer, select
  // it and scroll again.
  function showListRow(list, index, clearFade) {
    if (!list || index < 0) return
    list.positionViewAtIndex(index, ListView.Contain)
    if (!clearFade || list.contentHeight <= list.height) return
    var item = list.itemAtIndex(index)
    if (!item) return
    var reach = Math.min(listFadeReach, Math.max(0, (list.height - item.height) / 2))
    var y = list.contentY
    if (item.y - y < reach) y = item.y - reach
    else if (item.y + item.height - y > list.height - reach) y = item.y + item.height - list.height + reach
    list.contentY = Math.max(list.originY, Math.min(list.originY + list.contentHeight - list.height, y))
  }

  function spacingToken(key, fallback) {
    var v = spacingOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n >= 0) ? Math.round(n) : space(fallback)
  }

  readonly property QtObject spacing: QtObject {
    readonly property real scale: root.effectiveSpacingScale

    readonly property int hairline: root.space(1)
    readonly property int xxs: root.spacingToken("xxs", 2)
    readonly property int xs: root.spacingToken("xs", 3)
    readonly property int sm: root.spacingToken("sm", 4)
    readonly property int md: root.spacingToken("md", 6)
    readonly property int lg: root.spacingToken("lg", 8)
    readonly property int xl: root.spacingToken("xl", 10)
    readonly property int xxl: root.spacingToken("xxl", 12)
    readonly property int xxxl: root.spacingToken("xxxl", 14)
    readonly property int huge: root.spacingToken("huge", 18)

    readonly property int controlGap: root.spacingToken("control-gap", 8)
    readonly property int controlPaddingX: root.spacingToken("control-padding-x", 10)
    readonly property int controlPaddingY: root.spacingToken("control-padding-y", 6)
    readonly property int inputPaddingY: root.spacingToken("input-padding-y", 7)
    readonly property int controlHeight: root.spacingToken("control-height", 28)
    readonly property int popupRowHeight: root.spacingToken("popup-row-height", 28)
    readonly property int dropdownWidth: root.spacingToken("dropdown-width", 240)
    readonly property int searchableDropdownWidth: root.spacingToken("searchable-dropdown-width", 260)
    readonly property int numberFieldWidth: root.spacingToken("number-field-width", 120)
    readonly property int searchablePopupMinHeight: root.spacingToken("searchable-popup-min-height", 220)
    readonly property int rowGap: root.spacingToken("row-gap", 8)
    readonly property int rowPaddingX: root.spacingToken("row-padding-x", 12)
    readonly property int labelGap: root.spacingToken("label-gap", 4)
    readonly property int panelGap: root.spacingToken("panel-gap", 14)
    readonly property int panelPadding: root.spacingToken("panel-padding", 18)
    readonly property int popupPadding: root.spacingToken("popup-padding", 14)
  }

  // Room a panel hero's icon takes before its title. Glyphs differ in width
  // (Bluetooth's is half of Audio's), so the title is set past this slot and
  // not past the glyph, and lands at the same spot in every panel.
  readonly property int heroIconSlot: Math.round(font.display * 7 / 6)
  function heroTitleInset(iconWidth) {
    return space(14) + Math.max(0, heroIconSlot - iconWidth)
  }

  // ---------------------------------------------------------- typography
  //
  // `fontFamily` defaults to "monospace" so the bar and every qs.Ui
  // component follows the fontconfig alias `omarchy-font-set` writes.
  // Themes can override per-token via [font] in shell.toml, but the
  // family stays system-wide unless a separate desktop session selects an
  // explicit OMARCHY_UI_FONT without changing application/terminal aliases.
  property string fontFamily: firstInstalled(Quickshell.env("OMARCHY_UI_FONT") || "monospace")

  // A session may name fonts in order of preference, "Inter Variable, Adwaita
  // Sans": the first installed one wins, and the last stands for the rest.
  function firstInstalled(list) {
    var names = String(list).split(",").map(function(name) { return name.trim() }).filter(Boolean)
    if (names.length < 2) return names.length ? names[0] : "monospace"
    var installed = Qt.fontFamilies()
    for (var i = 0; i < names.length - 1; i++) {
      if (installed.indexOf(names[i]) >= 0) return names[i]
    }
    return names[names.length - 1]
  }

  // Letter spacing from Inter's dynamic metrics, which open small text up and
  // draw large text together: tracking in em = -0.0223 + 0.185 e^(-0.1745 size).
  // Only for Inter and its Adwaita Sans cut; other families keep their own.
  readonly property bool trackedFamily: /^(Inter|Adwaita Sans)/.test(fontFamily)
  function tracking(pixelSize) {
    var size = Number(pixelSize)
    if (!trackedFamily || !(size > 0)) return 0
    return (-0.0223 + 0.185 * Math.exp(-0.1745 * size)) * size
  }

  // The concrete family `monospace` resolves to right now, e.g.
  // "JetBrainsMono Nerd Font". Bind `font.family` to `fontFamily` (so the
  // alias path keeps working when the user runs `omarchy font set`), but
  // read `resolvedFontFamily` when you want to *display* what's drawing.
  property string resolvedFontFamily: "monospace"

  // The only sanity floor is 1px. Themes and users can make this as large
  // as they like; if the shell gets ridiculous, that's their call.
  property int fontBaseSize: 12

  property var fontOverrides: ({})
  property var barOverrides: ({})
  property bool barScaleWithFont: true
  readonly property real fontScale: Math.max(1 / 12, fontBaseSize / 12)

  function fontPx(mult) {
    return Math.max(1, Math.round(fontBaseSize * mult))
  }

  function fontToken(key, fallback) {
    var v = fontOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n > 0) ? Math.round(n) : fallback
  }

  function barToken(key, fallback) {
    var v = barOverrides[key]
    var n = Number(v)
    var base = (isFinite(n) && n > 0) ? n : fallback
    if (barScaleWithFont) base *= fontScale
    return Math.max(1, Math.round(base))
  }

  function boolToken(value, fallback) {
    if (value === undefined || value === null) return fallback
    var s = String(value).replace(/^\s+|\s+$/g, "").toLowerCase()
    if (s === "true" || s === "1" || s === "yes" || s === "on") return true
    if (s === "false" || s === "0" || s === "no" || s === "off") return false
    return fallback
  }

  // The menu, polkit, emojis, and clipboard surfaces honor an
  // OMARCHY_MENU_FONT override for users who want a different family on the
  // summoned popups than on the bar. Resolved once at startup; an empty env
  // value falls back to the shared fontconfig alias.
  readonly property string menuFontFamily: {
    var override = Quickshell.env("OMARCHY_MENU_FONT")
    return (override && override.length > 0) ? firstInstalled(override) : fontFamily
  }

  readonly property QtObject font: QtObject {
    readonly property string family: root.fontFamily
    readonly property string resolvedFamily: root.resolvedFontFamily
    readonly property string menuFamily: root.menuFontFamily
    readonly property int baseSize: root.fontBaseSize

    readonly property int caption:      root.fontToken("caption",       root.fontPx(0.833))   // 10
    readonly property int bodySmall:    root.fontToken("body-small",    root.fontPx(0.917))   // 11
    readonly property int body:         root.fontToken("body",          root.fontPx(1.0))     // 12
    readonly property int subtitle:     root.fontToken("subtitle",      root.fontPx(1.083))   // 13
    readonly property int title:        root.fontToken("title",         root.fontPx(1.167))   // 14
    readonly property int heading:      root.fontToken("heading",       root.fontPx(1.333))   // 16
    readonly property int display:      root.fontToken("display",       root.fontPx(2.0))     // 24
    readonly property int displayLarge: root.fontToken("display-large", root.fontPx(2.333))   // 28

    // Apple's macOS text styles by name: 26, 22, 17, 15, 13, 12, 11 and 10 at a
    // 13px base. Emphasis is semibold.
    readonly property int largeTitle:   root.fontToken("large-title",   root.fontPx(2.0))     // 24
    readonly property int title1:       root.fontToken("title-1",       root.fontPx(1.692))   // 20
    readonly property int title2:       root.fontToken("title-2",       root.fontPx(1.308))   // 16
    readonly property int title3:       root.fontToken("title-3",       root.fontPx(1.154))   // 14
    readonly property int headline:     root.fontToken("headline",      body)                 // 12
    readonly property int callout:      root.fontToken("callout",       root.fontPx(0.923))   // 11
    readonly property int subheadline:  root.fontToken("subheadline",   root.fontPx(0.846))   // 10
    readonly property int footnote:     root.fontToken("footnote",      root.fontPx(0.769))   // 9

    readonly property int iconSmall:    root.fontToken("icon-small",    bodySmall)
    readonly property int icon:         root.fontToken("icon",          title)
    readonly property int iconLarge:    root.fontToken("icon-large",    root.fontPx(1.5))     // 18
  }

  readonly property QtObject bar: QtObject {
    readonly property int sizeHorizontal: root.barToken("size-horizontal", 26)
    readonly property int sizeVertical:   root.barToken("size-vertical",   28)
    // Calibrated notch cutout height in logical px, for panels whose real
    // cutout differs from the derived default (see BarModel.notchHeight).
    // 0 means derive it. Physical alignment, so it never scales with font.
    readonly property int notchHeight: {
      var v = Number(root.barOverrides["notch-height"])
      return (isFinite(v) && v > 0) ? Math.round(v) : 0
    }
    readonly property int iconSlot:       root.barToken("icon-slot",       27)
    readonly property int iconCanvas:     root.barToken("icon-canvas",     16)
    readonly property int iconFont:       root.barToken("icon-font",       13)
    readonly property int iconSize:       Math.min(iconCanvas, root.barToken("icon-size", 12))
    readonly property int statusSlot:     root.barToken("status-slot",     21)
  }

  // Off with Hyprland's own animations, as `omarchy toggle animations` turns
  // them off for machines that render on the CPU. Every shell animation runs
  // for Style.duration(ms), which is then 0, so nothing is drawn in between.
  property bool reduceMotion: false

  // Below 1 while Low Power Mode shortens animations, as it does Hyprland's.
  property real motionScale: 1

  function duration(ms) {
    return reduceMotion ? 0 : Math.round(ms * motionScale)
  }

  // Whether the compositor is drawing liquid glass: blur is on and its acrylic
  // finish runs the liquid path. Low Power Mode (blur off) and the session's
  // own off switch both arrive through the config reload that applies them. A
  // compositor without the option answers "no such option" and this stays off.
  property bool blurEnabled: false
  property bool acrylicLiquid: false
  readonly property bool liquidGlass: blurEnabled && acrylicLiquid

  // Whether the shared controls (sliders, switches, segments, buttons) draw
  // and move as liquid glass. They follow the desktop's glass and not the
  // surface they stand on, so a switch looks the same in a panel and in
  // Settings; without it they keep their flat look.
  readonly property bool glassControls: liquidGlass && !reduceMotion
  // The foreground's share in a glass button's fill, at rest and under the
  // pointer. Its label stands on it, on a panel's glass (glassFillLimit).
  readonly property real glassRestFill: 0.06
  readonly property real glassHoverFill: 0.1
  // The colours the glass's rim carries, from end to end: the compositor's
  // prism (acrylic:prism_colors), so small glass and large glass wear one light.
  property color prismFrom: "#ff8a5c"
  property color prismVia: "#6fd3ff"
  property color prismTo: "#c58bff"
  // The accent as a glass control wears it: the theme's own active color,
  // unless the control was given another accent.
  function glassAccent(accent) {
    return Qt.colorEqual(accent, Commons.Color.accent) ? Commons.Color.pick("glass.active", accent) : accent
  }

  // Whether the compositor draws any glass behind see-through shell surfaces:
  // blur is on, and so are animations, which turn it off with them. Low Power
  // Mode turns blur off on its own. A card that keeps only a faint tint over
  // the glass takes its solid fill without it, or its text would stand on the
  // bare desktop.
  readonly property bool glassDrawn: blurEnabled && !reduceMotion

  // ---------------------------------------------------------- glass in any theme
  //
  // Everest's own themes say how their cards are tinted over the glass
  // ([glass] in shell.toml), measured for their own text. Every other theme was
  // drawn for solid cards and has dimmer text: Tokyo Night's #a9b1d6 held 3.2:1
  // on bare glass over a white page. On liquid glass such a theme gets its
  // colors from here, so a theme of the user's own is glass as well. First its
  // ink (glassInk), then as much of its background in the glass as that ink
  // still needs (glassShade).
  readonly property bool glassTinted: liquidGlass && glassDrawn
  readonly property bool glassThemed: Commons.Color.pick("glass.tint", "") !== ""
  // The grey the glass comes to at its worst behind text, as a luminance: smoke
  // over a white page, milk over a black one.
  readonly property real glassWorstDark: 0.1
  readonly property real glassWorstLight: 0.5
  readonly property bool glassSmoked: Util.lightInk(Commons.Color.themeForeground)
  readonly property real glassWorst: glassSmoked ? glassWorstDark : glassWorstLight

  // A text color as glass wants it: its hue, moved towards white on a dark
  // theme's glass and black on a light one's, no further than it takes to be
  // read on the bare glass at its worst. A card with no fill of its own needs
  // no more than this. The theme says which way, not the color: rose-pine's
  // selected rows are written in a teal as bright as some dark themes' ink.
  function glassInk(ink) {
    ink = Qt.color(ink)
    if (!glassTinted || glassThemed) return ink
    var light = glassSmoked
    var worst = glassWorst
    return towardContrast(ink, light ? Qt.rgba(1, 1, 1, ink.a) : Qt.rgba(0, 0, 0, ink.a),
      function(c) { return contrastRatio(Util.luminance(c), worst) }, 4.7)
  }

  // The least share of the theme's background that keeps its text at 5:1 on the
  // glass at its worst, under a row's highlight as well: that leaves 4.5:1 at a
  // panel's lit corner, the brightest of it.
  readonly property real glassShade: {
    if (!glassTinted || glassThemed) return 0
    var ink = Commons.Color.foreground
    var paper = Commons.Color.background
    var grey = 1.055 * Math.pow(glassWorst, 1 / 2.4) - 0.055
    var bare = Qt.rgba(grey, grey, grey, 1)
    for (var share = 0; share < 0.7; share += 0.01) {
      var ground = Util.mix(Util.mix(bare, paper, share), ink, 0.12)
      if (contrastRatio(Util.luminance(ink), Util.luminance(ground)) >= 5) return share
    }
    return 0.7
  }

  // The tint of a panel's card. A theme's own [glass] values win. Otherwise it
  // is the theme's background: enough of it for the text, and at least enough
  // to give the glass the theme's color. Where no liquid glass is drawn the
  // card keeps `solid`, the share it has without it.
  function glassPanel(solid) {
    var share = glassTinted ? Math.max(glassSmoked ? 0.14 : 0.4, glassShade) : solid
    return Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), Commons.Color.pickAlpha("glass.panel-alpha", share))
  }

  // The fill of a piece of glass that keeps a breath of the ink: a module, a
  // popup, a password card.
  function glassWash(share) {
    var wash = Util.alpha(Commons.Color.foreground, share)
    return glassShade > 0 ? Util.over(wash, Util.alpha(Commons.Color.background, glassShade)) : wash
  }

  // The fill of a card that takes it from a theme's own surface color. Themes
  // made for glass have see-through ones; any other theme's are solid.
  function glassCard(fill) {
    return glassTinted && !glassThemed ? glassPanel(fill.a) : fill
  }

  // A see-through surface's fill: the theme's while glass (or blur under a
  // scrim) is behind it, and nearly solid while none is, so what is on the
  // desktop does not show through under its text. Blur alone does not do:
  // it keeps the page's brightness, and with Liquid Glass off a popup's 0.3
  // dark fill over a white page left its text at 1.5:1. The caller says what
  // is behind it, as glass. A fill that is that solid already stays.
  function surfaceFill(fill, glass) {
    return glass || fill.a >= 0.92 ? fill : Qt.rgba(fill.r, fill.g, fill.b, 0.92)
  }

  // The same for a card with no liquid glass of its own under it: with Liquid
  // Glass off in Settings, or animations off, it goes nearly solid; the older
  // acrylic look keeps the theme's fill over its blur.
  function plainFill(fill) {
    return surfaceFill(fill, glassDrawn && !liquidGlass)
  }

  // Secondary text (a subtitle, a reading, a choice not taken) is the
  // foreground at reduced opacity. Standing on liquid glass with little fill
  // of its own, it has the scene showing through behind it, so it keeps more
  // of its ink there: at 0.6 it fell to 2.7:1 over black in the light
  // appearance and 3.6:1 over white in the dark one. 0.9 held 4.5:1 over both
  // on fully covered glyphs, but a 10 px caption's thin strokes at 1x read
  // 4.3:1 there; at this they keep 4.5:1 too. Its smaller size and lighter
  // weight still set it apart.
  readonly property real glassSecondaryOpacity: 0.95
  // The most of the foreground that fills under text on glass may lay over
  // it, all of them together (a row's and a button's on it). More lifts the
  // dark appearance's smoked slab over a white page far enough to take
  // full-ink text below 4.5:1. Secondary text keeps 4.5:1 there under no
  // more than a hover's 0.09, and takes full ink on anything deeper.
  readonly property real glassFillLimit: 0.14
  // The least secondary text keeps on a solid card, off glass. The light
  // appearance binds: its #E4EAEE card, at the 0.92 a blur-off card takes over
  // a black page, holds dimmer ink only to 4.2:1 at 0.7. At 0.8 it held 4.7:1
  // on fully covered glyphs, but a 10 px caption's thin strokes at 1x never
  // reach full coverage: they read as low as 3.7:1 there, and 4.3:1 at 0.9.
  // At this they keep 4.5:1. Fainter text that is not read (a day outside the
  // month, a disabled row) keeps its own opacity.
  readonly property real solidSecondaryOpacity: 0.95

  // The opacity of secondary text that asked for `opacity`: the glass one on
  // glass, and no less than the solid one anywhere else.
  function secondaryOpacity(glass, opacity) {
    return glass ? glassSecondaryOpacity : Math.max(opacity, solidSecondaryOpacity)
  }

  // Secondary text as a color, for a part that cannot tell whether it stands
  // on glass or on a solid card: the two ask for the same ink. Darkening the
  // foreground instead (Qt.darker) kept a light appearance's contrast but
  // took a dark one's grey to 2-4:1 on dark glass over a white page.
  function secondaryInk(foreground) {
    return Util.alpha(foreground, Math.min(glassSecondaryOpacity, solidSecondaryOpacity))
  }

  // Secondary text that a card darkens by `factor` and that Everest's bright
  // ink can spare. On the glass of any other theme, whose ink has just enough,
  // it keeps what secondary text keeps there.
  function dimmedInk(foreground, factor) {
    return glassTinted && !glassThemed ? secondaryInk(foreground) : Qt.darker(foreground, factor)
  }

  // The WCAG contrast between two relative luminances.
  function contrastRatio(a, b) {
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
  }

  // Colored text (a day name in the accent, a warning, an error) keeps its
  // hue but is lightened beside light ink, or deepened beside dark ink, until
  // it holds 5:1 where the panel's background is at its worst behind it (so
  // a 10 px caption's thin strokes at 1x keep 4.5:1).
  // Dark glass over a white page lifts a module card to about 0.11 luminance
  // and a dark solid card stays under 0.035; the light appearance's cards,
  // glass or solid, come down to about 0.5 over a black page. There a dark
  // theme's #2F80ED read 1.7:1 and a light theme's #AC5753 2.8:1. White and
  // black keep the hue where the ink's own grey would wash it out.
  function legibleInk(color, ink, glass) {
    color = Qt.color(color)
    var lightInk = Util.lightInk(Qt.color(ink))
    var backdrop = lightInk ? (glass ? 0.11 : 0.035) : 0.5
    var goal = lightInk ? Qt.rgba(1, 1, 1, color.a) : Qt.rgba(0, 0, 0, color.a)
    return towardContrast(color, goal, function(c) { return contrastRatio(Util.luminance(c), backdrop) })
  }

  // The label of a choice taken, off glass: the accent on a tint of itself. A
  // theme made for glass has see-through cards, and over the wrong page its
  // blue came to 3.3:1 there; it is taken to 5:1. Other themes keep theirs.
  function selectedInk(foreground, accent) {
    var ink = selectedStateColor(foreground, accent)
    if (!Commons.Color.pick("glass.tint", "")) return ink
    var lightInk = Util.lightInk(Qt.color(foreground))
    return towardContrast(ink, lightInk ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1),
      function(c) { return contrastRatio(Util.luminance(c), lightInk ? 0.065 : 0.44) })
  }

  // The accent as the keyboard's ring wears it: lightened beside light ink, or
  // deepened beside dark, until it holds 3.1:1 where the glass is at its worst
  // behind it, smoke over a white page or milk over a black one. As it is, the
  // dark theme's #6CB6FF came to 2.5:1 there.
  function focusInk(accent) {
    var lightInk = Util.lightInk(Commons.Color.foreground)
    var goal = lightInk ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1)
    return towardContrast(Util.alpha(accent, 1), goal, function(c) { return contrastRatio(Util.luminance(c), lightInk ? 0.15 : 0.43) }, 3.1)
  }

  // A fill under text (white on the glass's active blue) deepened, or lifted
  // under dark text, until the text holds 5.5:1 on it: #2F80ED gave white only
  // 3.9:1. Thin white strokes at 1x never reach full white, so 5:1 on paper
  // still read 4.46 on the Settings sidebar's selected row.
  function legibleFill(fill, text) {
    fill = Qt.color(fill)
    var textLuminance = Util.luminance(Qt.color(text))
    var goal = textLuminance > 0.5 ? Qt.rgba(0, 0, 0, fill.a) : Qt.rgba(1, 1, 1, fill.a)
    return towardContrast(fill, goal, function(c) { return contrastRatio(Util.luminance(c), textLuminance) }, 5.5)
  }

  // The least step from color toward goal at which measure reaches target
  // (5:1 unless given).
  function towardContrast(color, goal, measure, target) {
    var least = target || 5
    if (measure(color) >= least)
      return color
    var near = 0
    var far = 1
    for (var i = 0; i < 12; i++) {
      var t = (near + far) / 2
      if (measure(Util.mix(color, goal, t)) >= least)
        far = t
      else
        near = t
    }
    return Util.mix(color, goal, far)
  }

  // A strong ease-out, for anything appearing or moving in answer to the
  // pointer: it starts at once and settles without a bounce.
  readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]

  property bool refreshPending: false
  property bool fontResolvePending: false

  function refresh() {
    // Reread on every config reload: the toggle comes and goes with one.
    lowPowerToggle.reload()
    if (hyprctlProc.running) {
      refreshPending = true
      return
    }
    hyprctlProc.running = true
  }

  function scheduleRefresh() {
    refreshTimer.restart()
  }

  function applyRoundingOption(json) {
    var n = Number(json.int)
    if (isFinite(n) && n >= 0) cornerRadius = n
  }

  function applyGapsOutOption(json) {
    var css = String(json.css || "")
    var parts = css.match(/-?\d+(?:\.\d+)?/g) || []
    var n = parts.length > 0 ? Number(parts[0]) : Number(json.int)
    if (isFinite(n) && n >= 0) gapsOut = Math.max(0, Math.round(n / 2))
  }

  function applyRoundingJson(raw) {
    try {
      applyRoundingOption(JSON.parse(raw || "{}"))
    } catch (e) {
      // hyprctl missing / Hyprland not running — leave the previous value.
    }
  }

  function applyGapsOutJson(raw) {
    try {
      applyGapsOutOption(JSON.parse(raw || "{}"))
    } catch (e) {
      // hyprctl missing / Hyprland not running — leave the previous value.
    }
  }

  // The first, middle and last of the prism's colours ("ffff8f2b ... 0deg",
  // alpha first). Its ends run warm to cool, whatever is between.
  function applyPrism(gradient) {
    var colors = String(gradient || "").split(/\s+/).filter(function(word) { return /^[0-9a-f]{8}$/i.test(word) })
    if (colors.length < 2) return
    prismFrom = "#" + colors[0].slice(2)
    prismVia = "#" + colors[Math.floor((colors.length - 1) / 2)].slice(2)
    prismTo = "#" + colors[colors.length - 1].slice(2)
  }

  function applyBatchOptionsJson(raw) {
    var chunks = String(raw || "").trim().split(/\n\s*\n/)
    for (var i = 0; i < chunks.length; i++) {
      var chunk = chunks[i].trim()
      if (!chunk) continue
      try {
        var json = JSON.parse(chunk)
        if (json.option === "decoration:rounding") applyRoundingOption(json)
        else if (json.option === "general:gaps_out") applyGapsOutOption(json)
        else if (json.option === "animations:enabled") root.reduceMotion = json.bool === false
        else if (json.option === "decoration:blur:enabled") root.blurEnabled = json.bool === true
        else if (json.option === "decoration:blur:acrylic:liquid") root.acrylicLiquid = json.bool === true
        else if (json.option === "decoration:blur:acrylic:prism_colors") root.applyPrism(json.gradient)
      } catch (e) {
        // hyprctl missing / Hyprland not running — leave the previous value.
      }
    }
  }

  // Pull typography, bar dimensions, state tokens, and spacing out of the
  // shell.toml dict that Color already parsed. Called by Commons.Color.loadShell so
  // a single parse pass feeds both singletons.
  function applyShellValues(values) {
    var fontOut = {}
    var barOut = {}
    var styleOut = {}
    var spacingOut = {}
    var nextBase = 12
    var nextSpacingScale = 1.0
    var nextSpacingScaleWithFont = true
    var nextBarScaleWithFont = true
    var v = values || {}
    for (var fullKey in v) {
      var dot = fullKey.indexOf(".")
      if (dot < 0) continue
      var section = fullKey.substr(0, dot)
      var key = fullKey.substr(dot + 1)
      var raw = v[fullKey]
      if (section === "font") {
        var ival = parseInt(raw, 10)
        if (!isFinite(ival)) continue
        if (key === "base-size") nextBase = ival
        else fontOut[key] = ival
      } else if (section === "bar") {
        if (key === "scale-with-font") {
          nextBarScaleWithFont = boolToken(raw, nextBarScaleWithFont)
        } else if (key === "size-horizontal" || key === "size-vertical" || key === "notch-height"
          || key === "icon-slot" || key === "icon-canvas" || key === "icon-font"
          || key === "icon-size" || key === "status-slot") {
          var b = parseInt(raw, 10)
          if (isFinite(b)) barOut[key] = b
        }
      } else if (section === "spacing") {
        if (key === "scale-with-font") {
          nextSpacingScaleWithFont = boolToken(raw, nextSpacingScaleWithFont)
        } else {
          var fval = parseFloat(raw)
          if (!isFinite(fval)) continue
          if (key === "scale") nextSpacingScale = fval
          else spacingOut[key] = fval
        }
      } else if (section === "controls" || section === "style") {
        // Strings are passed through; styleRawNum/styleString coerce on read.
        // [style] is the legacy name for [controls].
        styleOut[key] = raw
      }
    }
    // Keep only a 1px sanity floor. Per-token overrides aren't clamped
    // either — a theme that wants display-large = 64 should be allowed to
    // ship it.
    if (!isFinite(nextBase) || nextBase < 1) nextBase = 1
    if (!isFinite(nextSpacingScale) || nextSpacingScale < 0) nextSpacingScale = 1.0
    spacingScale = nextSpacingScale
    spacingScaleWithFont = nextSpacingScaleWithFont
    fontBaseSize = nextBase
    fontOverrides = fontOut
    barOverrides = barOut
    barScaleWithFont = nextBarScaleWithFont
    spacingOverrides = spacingOut
    styleOverrides = styleOut
  }

  property Process hyprctlProc: Process {
    id: hyprctlProc
    command: ["hyprctl", "-j", "--batch", "getoption decoration:rounding ; getoption general:gaps_out ; getoption animations:enabled ; getoption decoration:blur:enabled ; getoption decoration:blur:acrylic:liquid ; getoption decoration:blur:acrylic:prism_colors"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyBatchOptionsJson(text)
    }
    onExited: {
      if (root.refreshPending) {
        root.refreshPending = false
        running = true
      }
    }
  }

  // A reload is when the animations toggle, a theme or the user's own config
  // lands, and Hyprland only announces it once the new values are in effect.
  property Connections hyprlandEvents: Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "configreloaded") root.refresh()
    }
  }

  // Resolve the fontconfig alias to a concrete family name. `omarchy font
  // set <name>` rewrites ~/.config/fontconfig/fonts.conf and restarts the
  // shell, but rerun on file change anyway so manual edits propagate too.
  function resolveFontFamily() {
    if (fcMatchProc.running) {
      fontResolvePending = true
      return
    }
    fcMatchProc.running = true
  }

  property Process fcMatchProc: Process {
    id: fcMatchProc
    command: ["fc-match", "-f", "%{family[0]}", root.fontFamily]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var name = String(text || "").trim()
        if (name.length > 0) root.resolvedFontFamily = name
      }
    }
    onExited: {
      if (root.fontResolvePending) {
        root.fontResolvePending = false
        running = true
      }
    }
  }

  property FileView fontconfigFile: FileView {
    path: Quickshell.env("HOME") + "/.config/fontconfig/fonts.conf"
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: {
      reload()
      root.resolveFontFamily()
    }
  }

  // Re-poll Hyprland a beat after either input file changes. Hyprland's
  // auto-reload runs asynchronously when its sourced .lua files change,
  // so racing it with an immediate hyprctl gives the old value. 200ms is
  // generous enough for Hyprland to settle without being user-visible.
  property Timer refreshTimer: Timer {
    id: refreshTimer
    interval: 200
    repeat: false
    onTriggered: root.refresh()
  }

  property FileView lowPowerToggle: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/toggles/hypr/low-power.lua"
    printErrors: false
    onLoaded: root.motionScale = 0.6
    onLoadFailed: root.motionScale = 1
  }

  // `omarchy toggle window-gaps` creates/removes this flag file. Hyprland
  // reloads its config when sourced files change, then hyprctl reflects
  // the new effective value.
  property FileView windowNoGapsToggle: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/toggles/hypr/window-no-gaps.lua"
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: {
      reload()
      refreshTimer.restart()
    }
  }

  Component.onCompleted: {
    refresh()
    resolveFontFamily()
  }
}
