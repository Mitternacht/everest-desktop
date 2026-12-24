-- Frosted glass from the glassy Starship (#14726): whatever is behind a
-- see-through window or shell surface is blurred. omarchy-theme-set-glass has
-- the terminals and GTK apps that must ask for that blur do so.
require("default.hypr.glass")()

-- Every window fades as a whole, since most apps draw their backgrounds solid.
-- GTK apps, such as Nautilus, get their blur from the backdrop-filter Glassy
-- adds to the user's gtk.css. Floating workspaces leave their opacity to this.
o.window(".*", { opacity = "0.75 0.75" })

hl.layer_rule({
  match = { namespace = "^(omarchy-bar|omarchy-menu|omarchy-notifications|omarchy-osd|omarchy-polkit|omarchy-reminders|omarchy-clipboard|omarchy-emojis|omarchy-image-selector|omarchy-keyboard-panel|omarchy-network-qr)$" },
  blur = true,
  ignore_alpha = 0.3,
})

-- Where the macOS desktop draws its liquid glass, a window's glass is one slab
-- with its titlebar. A faded window lets only a quarter of it through, its text
-- faded along with it. Terminals can draw their own background see-through, so
-- there they stay whole, with crisp text over the glass: omarchy-theme-set-glass
-- writes that background into the theme's terminal files, and their titlebar
-- takes the same see-through background over the same glass. Whether the glass
-- is drawn is known only once the whole config has loaded (the macOS modules,
-- Low Power Mode and the animations toggle), so this follows it from there, and
-- has the terminal files written again whenever they were written for the other
-- case, which also takes the see-through background out of a session without
-- that glass.
local paths = require("default.hypr.paths")

-- The alpha omarchy-theme-set-glass gives the terminal background, measured there.
local TERMINAL_OPACITY = 0.55
-- The terminals whose background omarchy-theme-set-glass makes see-through,
-- and the Omarchy app-ids they run under. Not the whole terminal tag: WezTerm
-- has no theme file to write, so its body would stay solid under a glass bar.
local SLAB_TERMINALS = "^(Alacritty|kitty|com\\.mitchellh\\.ghostty|foot|org\\.codeberg\\.dnkl\\.foot|org\\.omarchy\\..*|TUI\\..*)$"
local runtime = os.getenv("XDG_RUNTIME_DIR") or ""
local signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
local instance_dir = runtime .. "/hypr/" .. signature
-- omarchy-theme-set writes the current theme under ~/.local/state whatever
-- XDG_STATE_HOME says.
local theme_dir = paths.home .. "/.local/state/omarchy/current/theme"
-- Read by omarchy-theme-set-glass, also on a theme switch.
local session_marker = instance_dir .. "/everest-window-slab"
-- Left by omarchy-theme-set-glass in a theme whose terminal files it wrote so.
local theme_marker = theme_dir .. "/.everest-window-slab"
-- Under the theme switch's lock, so a switch can't drop what this writes.
-- Omarchy's own desktop loads this file too, and its omarchy-theme-set-glass
-- takes the background out without knowing about the theme's mark.
local function sync(slab)
  return 'flock "${XDG_RUNTIME_DIR:-/tmp}/omarchy-theme-set.lock" omarchy-theme-set-glass'
    .. (slab and "; " or " && rm -f '" .. theme_marker .. "'; ")
    .. "omarchy-restart-terminal; omarchy-theme-set-foot; omarchy-restart-btop"
end

local function exists(path)
  local file = io.open(path, "r")
  if file then
    file:close()
    return true
  end
  return false
end

-- The liquid core, with blur and animations on, outside Low Power Mode, whose
-- own handler turns blur off once the config has loaded, and on the GPU.
local function slab_drawn()
  return _G.omarchy_macos_desktop == true
    and runtime ~= "" and signature ~= ""
    and hl.get_config("decoration.blur.acrylic.liquid") == true
    and hl.get_config("decoration.blur.enabled") ~= false
    and hl.get_config("animations.enabled") ~= false
    and not exists(paths.state_home .. "/omarchy/toggles/hypr/low-power.lua")
    and not exists(instance_dir .. "/omarchy-software-rendering")
end

local function terminal_bar_color()
  local file = io.open(theme_dir .. "/colors.toml", "r")
  if not file then
    return nil
  end
  local background
  for line in file:lines() do
    background = background or line:match("^%s*background%s*=%s*[\"']#(%x%x%x%x%x%x)[\"']")
  end
  file:close()
  return background and string.format("rgba(%s%02x)", background, math.floor(TERMINAL_OPACITY * 255 + 0.5))
end

local rules
local synced
local function follow()
  local slab = slab_drawn()

  if _G.omarchy_macos_desktop == true then
    -- Rules made here come after every rule in the config, so the terminal's
    -- own opacity wins over the fade above. The titlebars plugin registers
    -- its effects once it is loaded.
    if not rules then
      rules = { hl.window_rule({ enabled = false, match = { class = SLAB_TERMINALS }, opacity = "1 1" }) }
      local bar_color = terminal_bar_color()
      if bar_color and hl.plugin and hl.plugin.hyprbars then
        rules[#rules + 1] = hl.window_rule({
          enabled = false,
          match = { class = SLAB_TERMINALS },
          ["hyprbars:bar_color"] = bar_color,
          ["hyprbars:bar_blur"] = true,
        })
      end
    end
    for _, rule in ipairs(rules) do
      rule:set_enabled(slab)
    end
  end

  if slab ~= exists(session_marker) then
    if slab then
      local file = io.open(session_marker, "w")
      if file then
        file:close()
      end
    else
      os.remove(session_marker)
    end
  end

  if slab ~= exists(theme_marker) and synced ~= slab then
    synced = slab
    hl.exec_cmd(sync(slab))
  end
end

hl.on("config.reloaded", follow)
hl.on("hyprland.start", follow)
