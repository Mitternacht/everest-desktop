# Everest: matching macOS, then going past it

Audit of 2026-12-03. Daily desktop: branch `everest/daily-desktop` at `114536ca8` on the stock `omarchy 4.5.0-3` package (built 2026-11-05) and Hyprland `0.56.2-4`, Alienware x15 R2, internal panel eDP-2 2560×1440 at 240 Hz and scale 1.6, Synaptics touchpad, Dell keyboard plus an ASUS ROG receiver. The live session was only read (`hyprctl` queries, one `grim` screenshot, `omarchy-shell everest.app-switcher state`, package and file listings); nothing was reloaded or changed.

Sources read: `everest/daily/*`, the full-stack branches `feature/macos-desktop` and `feature/everest-summit` (13 commits, 190 files, +10,875 lines over `quattro`), `dev/macos/{README,design/README,motion/README}.md`, `default/hypr/macos*.lua`, `shell/plugins/panels/control-center/`, `themes/everest*`, the installed package under `/usr/share/omarchy`, upstream `upstream/quattro` (`66392e2e3`, 7,736 commits past the fork base `a69b19f64`), and `VISION.md` / `ROADMAP.md` of `Mitternacht/everest-desktop-prototype`.

## Headline findings

1. **The daily layer already covers the core Mac reflexes**: floating windows, traffic lights, ⌘ chords, ⌘Tab, Mission Control, five swipeable Spaces, Show Desktop and the Launchpad pinch. What hurts most every day now is small and cheap to fix: the zoomed window covers the Dock, ⌘⇧3/4/5 *moves the focused window to Space 3/4/5* instead of taking a screenshot, there is no ⌘H, the text-editing chords (⌘←/→, ⌥←/→, ⌘⌫, ⌘+/−) go to the compositor or nowhere, and every window opens at the same 1100×760 frame.
2. **Upstream Omarchy has moved toward Everest since the installed package was built**: glassy Dock by default (#21224), Auto Dock (#21145), a Dock and floating titlebars on every workspace (#20529), plugin-drawn titlebar shapes with a fourth "tile" button (#20778, #20791), Chromium on the system titlebar (#20557), cascade from the centre (#20801), focus following the mouse on floating workspaces (#20770), and un-maximizing a zoomed window when another opens. The next `omarchy` package update changes exactly the code the daily layer wraps (`everest-early.lua` intercepts `add_button`, `everest.lua` overrides the hyprbars settings), so the layer needs a compatibility pass before that update lands.
3. **Most of the full-stack polish does not need Hyprland 0.57.** Only the native layer-material geometry, Hymission 0.12, titlebars 0.3 (client minimize bridge) and the optional spring resize do. The motion curves, layer blur rules, Everest themes, icons and GTK styling are Lua, theme files or per-user assets and can reach the daily desktop now. Control Center, the glass Dock appearance and the command-menu home are shell changes in the fork and arrive with the rebase.
4. **The prototype vision is about everyday tasks being graphical** (Settings, software, displays, recovery). That part is the furthest behind: Omarchy still routes setup, updates and snapshots through menus and terminals.

## 1. Current-state inventory

### Live on the daily desktop (verified in the running session)

| Area | What is there |
| --- | --- |
| Windows | Every workspace floats (`workspace-layouts/default.lua`); click to focus; hairline borders, 12 px rounding, soft shadows; hyprbars titlebars with traffic lights on the left, grey when inactive, centered Adwaita Sans title, double-click to zoom |
| Window controls | Close; minimize to `special:minimized` (Dock restores); zoom = Hyprland maximized mode; ⌘⌃F full screen; ⌘M; ⌘\` next window of the app |
| Keyboard | Super as Command for A C V X Q W N T S O P F Z ⇧Z R L comma; terminal-aware (no control characters leak); displaced Omarchy chords moved to Super+Alt |
| Switching | `everest.app-switcher` personal shell plugin: ⌘Tab groups by desktop entry, MRU order frozen per chord, release commits, restores minimized windows |
| Spaces | Five persistent Spaces per monitor; 3/4-finger horizontal swipes; ⌘⌃←/→ without wrap; swipe past the last occupied Space creates one |
| Mission Control | Hymission 0.11.0 (`hyprctl plugin list` shows it loaded) built locally with an ABI guard; F3 and 3-finger vertical swipe; Spaces strip with +; off switch file |
| Gestures | 4-finger pinch in = Launchpad (Dock app grid), thumb+3 spread = Show Desktop (⌘F3) |
| Shell (stock Omarchy 4.5) | Top bar: Omarchy menu, Space numbers, centered clock, tray, keyboard layout, agents, Bluetooth, network, audio, monitor, power. Dock: pins, running apps with dots, drag reorder, apps grid, right-click New Window / Keep in Dock / Quit, auto-hide option, 1.15× hover. Toasts top right with history in the notifications store. Clock popup with a month grid |
| Stock tools worth building on | `omarchy-capture-*` (smart region screenshot over frozen screen, recording, OCR, QR, colour picker), voxtype dictation (Alt+Space, F9 push-to-talk), agents panel, `sushi` (Quick Look for Nautilus), `localsend`, `localsearch` + `tinysparql` (file index), `fd`, `ripgrep`, `snapper` with `limine-snapper-sync` (bootable root snapshots), CUPS + system-config-printer, power profiles |
| Look | Theme Tokyo Night, GTK `Adwaita-dark`, icons `Yaru-magenta`, Adwaita Sans 11, cursor `default` |

### Exists only on the full-stack branches

| Piece | Where | Needs Hyprland 0.57? | Route to daily |
| --- | --- | --- | --- |
| Motion profile: 95 %/97 % pop-in, ~170 ms arrive / ~110 ms leave, 260 ms ease-out Space settle | `default/hypr/macos-motion.lua` | No (written for both 0.56.2 and 0.57) | Copy into `everest.lua` now |
| Layer blur for Dock, OSD, notifications, menu, panels; flat quiet bar | `macos.lua`, `macos-shell.lua` | No | Copy the `hl.layer_rule` lines now |
| Everest Nocturne (`everest-dark`) and daylight `everest` themes, Alpenglow wallpaper | `themes/everest*` | No | Per-user theme directory now; the `[glass]` tokens only work with the fork's shell |
| Everest icon theme (23 original SVGs) and Everest GTK (MacTahoe-derived, token-retuned) | `dev/macos/design/packages/` | No | Per-user install now (`~/.local/share/icons`, `~/.local/share/themes`); GTK name is reset by stock `omarchy-theme-set-gnome` |
| Control Center (Wi-Fi, Bluetooth, volume, brightness, power profile, Night Light, Stay Awake, Do Not Disturb, notification history) | `shell/plugins/panels/control-center/` | No, but it uses the fork's `KeyboardPanel` card options | Rebase, or vendor the card into a personal plugin |
| Glass Dock appearance with tooltips and focused-app dot | fork `shell/plugins/dock` | Optional native material | Upstream glassy Dock arrives with 4.6; port tooltips/dot in the rebase |
| Command menu home with Dock favourites and keycap hints | fork `shell/plugins/menu` | No | Rebase |
| `LayerMaterial` / `GlassRim` liquid-glass surfaces | `shell/Ui/` | Yes for bounded native geometry | Rebase plus custom Hyprland |
| Hymission 0.12 (search, keyboard focus fixes, reduced motion, responsive exit) | `dev/macos/packages/hymission-0.57` | Yes | After the custom compositor |
| Titlebars 0.3 with client minimize bridge (GTK minimize buttons work) | `dev/macos/packages` | Yes | After the custom compositor |
| Native spring resize | `macos-motion.lua` (opt-in) | Yes | Research only |
| VM harness, gesture probe, motion presentation probe, laptop preview bundle | `dev/macos/` | — | Keep as test tooling |

### Missing entirely

⌘H / hide others, screenshot chords, text-navigation chords, remembered window frames, halves/quarters, full-screen-as-a-Space, App Exposé, hot corners, an app menu in the top bar, Spotlight-level search (files, calculator), a Notification Center panel, widgets, a Settings app, a software/update GUI, Time Machine-style history for `/home`, phone continuity, Dock Trash/stacks/badges, a minimize animation into the Dock, Everest boot and login screens.

## 2. Gap table

Effort: S ≈ under half a day, M ≈ one to three days, L ≈ a week or more. Risk names what could bite: root, a native plugin, a compositor or shell restart, Omarchy churn, or displaced Omarchy muscle memory.

### Window management

| Topic | macOS | Everest today | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| Zoom vs Dock | Green light / title double-click fills the screen between menu bar and Dock (full height when the Dock auto-hides); stays zoomed when other windows open | Hyprland maximized mode covers the Dock: the live Claude window is 1598×840 at y 59, reaching y 899, while the Dock layer starts at y 693. Upstream 4.6 also un-zooms on the next window open | New: make zoom a frame change in Lua instead of maximized mode. Compute the work area from `monitor.reserved` minus the Dock band (skip when Dock auto-hide is on), remember the previous frame on a window tag for unzoom, rebind the green light, ⌘⌥F and double-click. Do not reserve a monitor band: `DockWindow.qml` reads `monitor.reserved` to place the Dock and would move up with it | S | No root; re-check after the 4.6 titlebar changes |
| Placement and remembered sizes | Apps reopen at their last frame; new windows cascade from the front window | Every floating window opens at min(1100, 64 %)×min(760, 68 %), centered, 24 px cascade (`workspace-modes.lua:113`) | New: Lua frame memory keyed by app class (plus title for known multi-window apps) in `~/.local/state/everest-daily/frames.json`; record on `window.destroy` and on focus loss, apply on `window.open` when the frame fits the current monitor; dialogs and transients keep their own size (the full stack already exempts them) | M | No root; hook ordering against Omarchy's own `window.open` placement |
| Halves and quarters | Drag to an edge with preview; ⌃🌐 arrows; green-light hover menu "Move & Resize" | Nothing in floating mode | New, in two steps: keyboard first (⌃⌥←/→/↑/↓ halves, ⌃⌥U/I/J/K quarters, ⌃⌥Return fill, ⌃⌥C centre, computed from the work area in Lua), then a small shell popup from right-clicking the green light. Edge-drag snapping with a preview needs a move-end hook that 0.56 Lua may not expose | S keys, M popup, L drag | Drag preview likely needs a native plugin |
| ⌘H / ⌘⌥H | Hide app; hide others; Dock click or ⌘Tab brings it back | Not mapped (`hyprctl binds` has no Super+H) | New: move every window of the app to `special:minimized` with a `everest-hidden` tag; ⌘⌥H does it for all other classes on the Space. Teach the switcher plugin to restore all hidden windows of the chosen app (the Dock restores one minimized window per click) | S/M | No root |
| Minimize animation | Genie or Scale into the Dock icon | Instant park, no flight | Cheap now: a Scale-style `windowsOut` already comes with the motion profile. Flight to the icon needs a compositor animation to a target rectangle | L | Native plugin; low priority |
| Full-screen apps as their own Space | Full screen opens a new Space to the right; swipe between | ⌘⌃F goes full screen in place on the current Space | New: on user-initiated full screen move the window to the first empty Space after the current one and remember its origin; on exit move it back. Leave games and video players (programmatic full screen) alone | M | No root; interplay with Hymission's strip and the five fixed Spaces |
| App Exposé | Four-finger down or ⌃↓ shows all windows of the current app | Missing | Check whether Hymission 0.11/0.12 can filter by class; otherwise add a class filter to the local patch set | M | Native plugin patch |
| Stage Manager | Optional side strip of app groups | Missing | Do not copy; offer per-Space tiling and scrolling layouts instead (see Beyond macOS) | — | — |
| Titlebar consistency | One titlebar style everywhere | Compositor traffic lights on all floating windows; GTK and Chromium set to `appmenu:` (no own buttons), so libadwaita apps show the compositor bar plus their own headerbar; Electron apps draw their own chrome under it | Adopt upstream's `o.self_framed_apps` list and Chromium `no_bar = "csd"` policy when 4.6 lands; per-app policy table: headerbar apps keep their headerbar with GTK buttons on the left styled as traffic lights (`button-layout 'close,minimize,maximize:'` plus Everest GTK CSS) and drop the compositor bar; everything else keeps the compositor bar | M | GTK's minimize button needs the full-stack client minimize bridge (titlebars 0.3) or an equivalent Lua hook on 0.56 |
| Traffic-light detail | 12 px circles, 8 px gaps, symbols on group hover | 13 px, symbols per-button hover | Tune to the design table (12/8/14 px); group hover needs plugin support | S | Cosmetic |

### Shell

| Topic | macOS | Everest today | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| Menu bar, app menu | Apple menu, bold app name, the app's menus; status on the right | Omarchy logo menu, Space numbers 1–5, centered clock, status icons; no app context | New personal bar-widget plugin: Everest mark → About, Settings, Sleep / Restart / Shut Down / Lock / Log Out (reusing the Omarchy System menu); bold active-app name (stock `ActiveWindow` widget as base); an app menu with universal actions (New Window ⌘N, Close ⌘W, Minimize ⌘M, Zoom, Full Screen, Move to Space, tile halves, Hide ⌘H, Quit ⌘Q, Settings ⌘,) and "Search actions…" opening the palette. Real global menus are out of reach: GTK4 dropped exported menubars, Chromium/Electron export DBusMenu only on X11, and Hyprland has no app-menu protocol. Move Space numbers out of the bar (Mission Control shows Spaces) | M | Shell restart to load; layout edit in `shell.json` |
| Control Center | Wi-Fi, Bluetooth, AirDrop, Focus, display, sound, now playing | Separate bar icons, each with a popup (works) | Reuse the full-stack Control Center through the rebase; before that, only by vendoring its card into a personal plugin | M | Depends on fork shell changes |
| Dock | Magnification (off by default), running dots, recents section, Downloads stack, Trash, badges, drop files on icons | Stock Dock: pins, dots, drag reorder, app grid, right-click menu, auto-hide, 1.15× hover | Take the glassy Dock from 4.6 or the fork's `appearance: glass`; then, in the fork's Dock: Trash (gio trash), a Downloads stack, unread badges via the `com.canonical.Unity.LauncherEntry` D-Bus API that Chromium, Electron and Telegram already emit, and file drops onto app icons | M each | Fork shell change; a personal plugin cannot extend the first-party Dock |
| Launchpad | Grid of apps, search, folders | Dock app grid on the four-finger pinch and the apps button | Good enough; add type-to-search if missing | S | — |
| Spotlight | ⌘Space: apps, files, calculator, conversions, settings, web | ⌘Space opens the Omarchy menu (menu tree plus app search); ⌘⌥Space the apps launcher; no files, no maths | New palette on ⌘Space: apps, open windows, Omarchy settings routes, files from the existing `localsearch` index (falls back to `fd` in `$HOME`), an inline calculator and unit converter (QML evaluator, or add libqalculate), web search fallback. Build it as menu providers (see `docs/menu.md`) or a personal overlay plugin. Omarchy menu moves to the bar logo and ⌘⌥Space | M | Shell restart; index scope must stay in `$HOME` |
| Notification Center | Click the clock: notifications grouped by app, widgets, Focus | Toasts plus a store with history; ⌘⌥comma acts on the latest; no panel | Clock popup becomes calendar + notification history grouped by app + Do Not Disturb, reusing the stock notifications store and clock grid | M | Needs the store exposed to a personal plugin, else via the rebase |
| Widgets | Desktop and Notification Center widgets | Weather, Elsewhen world clock, agents panels in the bar | Low priority; a "Today" column in the Notification Center later | M | — |
| Quick Look | Space in Finder | `sushi` is installed: Space in Nautilus | Verify; nothing to build | S | — |
| Screenshots | ⌘⇧3 screen, ⌘⇧4 region (Space for window), ⌘⇧5 toolbar with recording; add ⌃ to copy | Print = smart region over frozen screen (click snaps to a window), Alt+Print recording, ⌃⌘Print OCR, ⌘Print colour picker. **⌘⇧3/4/5 currently move the focused window to Space 3/4/5** | Bind ⌘⇧3 full screen, ⌘⇧4 smart region, ⌘⇧5 a capture menu (screenshot, recording, OCR, QR, colour picker), ⌃ variants to the clipboard, all through `omarchy-capture-*`. Move "move window to Space N" to ⌃⇧N | S | Displaces an Omarchy chord |
| Hot corners | Optional corner actions | Missing | Corner hover regions on a shell layer (as the Dock's edge `HoverHandler` already does, no polling) → Mission Control, Show Desktop, Lock | S/M | Shell plugin |

### Input

| Topic | macOS | Everest today | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| Text navigation | ⌘←/→ line start/end, ⌘↑/↓ document, ⌥←/→ word, ⌥⌫ word, ⌘⌫ line | Super+arrows focus neighbouring windows (Omarchy tiling binds); Super+Backspace toggles transparency; Alt+arrows reach apps as Alt (browser back) | Table-driven translation in `everest.lua`: ⌘←/→ → Home/End, ⌘↑/↓ → Ctrl+Home/End, ⌥←/→ → Ctrl+←/→, ⌥⌫ → Ctrl+Backspace, ⌘⌫ → Shift+Home then Delete; in terminals send the readline equivalents (Esc b / Esc f, Ctrl+U). Shift variants select | M | Displaces Omarchy focus chords; per-app exceptions (editors with own keymaps) |
| Remaining ⌘ chords | ⌘+/−/0 zoom, ⌘[ / ⌘] back/forward, ⌘⇧T reopen tab, ⌘1–9 tab N, ⌘D/E/G/K/B/I/U, ⌘Return | Super+minus/equal resize windows, Super+1–9 switch Spaces, Super+slash changes monitor scale, Super+Shift+letters launch Omarchy apps (⌘⇧T opens Activity, ⌘⇧N the editor, ⌘⇧S Google Maps) | Same table: every Super+key not reserved for the desktop becomes Ctrl+key in apps; Spaces move to ⌃1–5 (the macOS default), Omarchy app launchers to Super+Alt+Shift or a Hyper chord. Keep one switch to fall back to stock | M | Largest displacement of Omarchy muscle memory |
| Command key position | ⌘ sits next to the space bar | Both keyboards are PC layouts: Super sits where a Mac has ⌥/Fn | Optional `kb_options = altwin:swap_lalt_lwin` so the key beside the space bar is Command; Alt chords (Alt+Space dictation) follow to the old Super key. Ask the user first | S | Preference; affects every chord |
| Physical trackpad | Swipes track the fingers, inertia, tuned speed | Swipes, pinch and Mission Control verified only through the gesture probe; ⌘Tab hold/release not yet pressed on real keys | 20-minute acceptance run with the user; then tune `workspace_swipe_distance` for scale 1.6, `scroll_factor`, acceleration; check kinetic scrolling per toolkit (GTK4 has it; check Chromium/Electron on Wayland) | S | Needs the user's hands |
| Press-and-hold accents | Hold a key for accent choices | Compose key and fcitx5 | Low priority; an fcitx5 add-on if wanted | M | — |

### System

| Topic | macOS | Everest today | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| Settings app | One window: Wi-Fi, Bluetooth, Network, Sound, Displays, Appearance, Desktop & Dock, Keyboard, Trackpad, Battery, Notifications, Users, Printers, Software Update, Privacy | Omarchy menu routes, bar popups, TUIs and config files | New Qt Quick app following the `omarchy-app` pattern: a sidebar of those panes, each backed by existing Omarchy commands and shell services, with keyboard and trackpad panes reading `hyprctl binds` and the gesture table. Start with Appearance, Displays, Desktop & Dock, Keyboard, Trackpad | L | Some panes need root through polkit; maintenance against Omarchy churn |
| Files (Finder habits) | ⌘⌫ trash, ⌘↑ enclosing folder, ⌘↓ open, ⌘I info, ⌘⇧G go to, ⌘⇧. hidden files, Quick Look, tags, column view | Nautilus 51 with sushi, gvfs SMB/MTP; ⌘⌫ toggles window transparency instead | Per-app rows in the key table for Nautilus (⌘⌫ → Delete, ⌘↑ → Alt+↑, ⌘↓ → Return, ⌘I → Alt+Return, ⌘⇧G → Ctrl+L, ⌘⇧. → Ctrl+H). No column view or tags; do not remap Return to rename | S/M | Per-app maps |
| Software install and update | App Store, Software Update pane with restart prompt | Omarchy menu Install/Update (terminal), bar update indicator widget | Settings pane "Software Update" that runs the normal `omarchy-update` flow in a visible window and states the snapshot it takes; app browsing later | M (update) / L (store) | Root through the existing update flow |
| Time Machine | Hourly backups to another disk, browse history per folder | Bootable root snapshots via snapper and `limine-snapper-sync`; no `/home` config; timeline timer disabled | Add a snapper config for `/home` with an hourly timeline and cleanup, plus "Earlier versions" in Files through the shipped `nautilus-python` hook; real backups to another disk (btrbk or restic) as a second step | M | Root; disk space; snapshots on the same disk are not backups |
| AirDrop and continuity | AirDrop, Handoff, universal clipboard, phone notifications | LocalSend installed; Taildrop helpers present but Tailscale not installed | "Share → LocalSend" in Files and the Dock; Valent or KDE Connect for phone notifications, clipboard and SMS | S / M | Package install (root) for Valent |
| Printing | Add printer pane, AirPrint | CUPS and system-config-printer installed and enabled | Verify discovery of an IPP Everywhere printer; link the Settings pane to system-config-printer | S | Polkit prompts |
| Displays | Arrangement drag, "looks like" sizes, mirroring, Night Shift | Display menu (⌃⌘D), Super+/ scale steps, monitor bar panel, Spaces per monitor (11–15 on an external) | Settings Displays pane: arrangement, scale presets, refresh rate, mirroring, Night Light schedule; check XWayland sharpness at 1.6 | M | Monitor config files are Omarchy's |
| Sleep, battery | Reliable sleep, Low Power Mode, battery in menu bar | Omarchy sleep/lid handling, battery notifications, power profiles; Hymission is a native plugin on an NVIDIA hybrid laptop | Verify suspend/resume and lid close with Mission Control loaded and with an external display unplugged during sleep; a Low Power Mode toggle (see Beyond) | S/M | Native plugin across resume |

### Visual

| Topic | macOS | Everest today | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| Theme | One coherent system appearance, light and dark | Tokyo Night | Install `everest-dark` and `everest` into `~/.config/omarchy/themes/`, select `everest-dark` | S | Partial until rebase: stock shell ignores the fork's `[glass]` tokens |
| Icons | One icon family | Yaru-magenta | Install the Everest icon theme to `~/.local/share/icons/Everest`; stock `omarchy-theme-set-gnome` already applies the theme's `icons.theme` | S | — |
| GTK, Qt, fonts | Same controls everywhere | GTK forced to `Adwaita-dark` by stock theme switching; no Qt platform theme set; Adwaita Sans in titlebars | Everest GTK CSS per user (`~/.local/share/themes`, `~/.config/gtk-4.0/gtk.css` after checking Omarchy does not own that file); `QT_QPA_PLATFORMTHEME=gtk3`; Adwaita Sans for bar and menu through `OMARCHY_UI_FONT` | M | Environment changes need a log out |
| Motion | Quick, slightly springy, interruptible | Stock Omarchy curves | Port `macos-motion.lua` | S | Reload only; watch 240 Hz pacing |
| Glass | Translucent sidebars, menus, Dock, Control Center | Blur on the switcher only | Port the layer blur rules; the full liquid glass waits for the custom compositor | S | GPU cost on battery |
| Boot and login | Branded boot and login | Omarchy Plymouth and SDDM | Everest Plymouth and SDDM themes later | M | Root |

### Maintenance (keeps the rest working)

| Topic | Problem | Proposed approach | Effort | Risk |
| --- | --- | --- | --- | --- |
| Next `omarchy` package | 4.6 adds a fourth titlebar button with drawn shapes, `bar_app_icon`, `bar_part_of_window`, un-zoom on window open, glassy and auto Dock, focus following the mouse on floating workspaces. `everest-early.lua` keeps only the first `add_button` call and `everest.lua` overrides 4.5's hyprbars settings, so both need checking against the new options | Run the layer against upstream `default/hypr/workspace-modes.lua` in the VM before updating the laptop; keep the traffic-light wrapper but pass shapes through, keep `follow_mouse = 0`, replace maximized-mode zoom (above), decide whether the tile button stays (a fourth light is not Mac-like; ⌘⌥T already tiles) | S/M | Breaks titlebars on update if skipped |
| Hyprland updates | Hymission is pinned to `0.56.2-4`; an Arch `hyprland` update disables Mission Control silently through the version check | Keep the guard; add a notification when the guard skips the plugin, and a one-command rebuild after checking the new pins | S | Native plugin |
| Rebase | Fork base is 2026-11-02; upstream is 7,736 commits ahead | Rebase `feature/everest-summit` onto `upstream/quattro` (the main session is starting this); prefer dropping fork changes that upstream now covers (glassy Dock, cascade, Chromium titlebar) | L | Conflicts in Dock, menu, workspace modes |

## 3. Beyond macOS

Things this base allows that macOS can't or won't do, phrased as what the user would see and do. Effort in brackets.

1. **Tiling when you want it, per Space** (S/M). Right-click a Space in Mission Control or the green light and choose *Tile this Space* or *Scroll this Space*: that Space's windows snap into a tiled or scrolling layout while the other Spaces stay floating; ⌘⌥T toggles back. Omarchy already cycles tiling, floating and scrolling per workspace (Super+Alt+L); Everest only needs the visible entry points and to keep traffic lights consistent. macOS has only fixed halves and quarters.
2. **Spaces that set themselves up** (M). A Space can have a recipe: "Write" opens the editor at 60 % left and notes at 40 % right on Space 2 with its own wallpaper; plugging in the external monitor moves the browser there. One Lua table per recipe, triggered from the palette or a monitor event. macOS cannot reliably place other apps' windows without accessibility hacks.
3. **⌘Tab that can search windows** (S/M). While holding ⌘ and tabbing, start typing: the switcher filters apps and individual window titles, including minimized and hidden windows on other Spaces, and Return goes there. The plugin already has every window with its title and Space in its model. macOS ⌘Tab shows apps only.
4. **One palette for the whole desktop** (M). ⌘Space finds apps, files and sums, but also every window action, every Omarchy setting ("dark mode", "night light", "move to Space 3", "tile this Space", "record screen"), each with its keycap hint (already built on the fork's command menu). It doubles as the menu search that the missing global menu can't provide.
5. **Everything scriptable** (S, documentation). Every action Everest adds is a Lua function exposed through `hyprctl eval` and every shell surface through `omarchy-shell` IPC, so "hide everything except the terminal and start a 25-minute focus timer" is one bound key. Publish the `everest_actions` table as a documented API.
6. **Local dictation everywhere** (S). Alt+Space or F9 dictates into any text field, terminals included, with a local Whisper model through voxtype; nothing leaves the machine and the model is the user's choice. Everest just needs a menu-bar indicator and a Settings pane.
7. **Agents built into the desktop** (M). The agents panel already sits in the bar. Add *Ask about this window*: ⌘⇧A captures the focused window, runs the existing OCR, and hands text and image to the default agent in a floating terminal; *Explain clipboard* does the same for copied errors. Opt-in, local models listed first.
8. **Whole-desktop themes in one click** (S). Switching Dawn/Dusk recolours terminal, editor, browser chrome, GTK apps, bar, Dock, lock screen, boot splash and (where Omarchy supports the keyboard) its backlight together, and can follow sunset through the Night Light service. macOS offers light/dark and an accent colour.
9. **Roll back a bad update from the boot menu** (S to surface, M for `/home`). Every system update already creates a bootable root snapshot through `limine-snapper-sync`; Everest shows "Snapshot taken before this update" in the update window and explains how to boot the previous one. With a `/home` timeline, Files gets per-folder history. macOS can't roll back an OS update this way.
10. **Low Power Mode that means it** (S). One toggle in the Control Center: power-saver profile, 60 Hz instead of 240 Hz, blur and shadows off, animations shortened. All are existing switches; macOS cannot drop the panel refresh rate on demand.
11. **Drop-down terminal on every Space** (S). The Quake console (Super+Alt+\`) slides over any Space and keeps its state; give it a ⌘-style chord and a Settings entry.
12. **Private by default** (S, communicate). No account, no telemetry, a local file index, a microphone indicator in the bar. Say so in Settings > Privacy with the actual list of services that touch the network.

## 4. Recommended order for the next week

The rebase runs in parallel in the main session; everything below works on the current stock 4.5 desktop and needs no root.

1. **Physical input acceptance with the user** (S): swipes, pinch, spread, ⌘Tab hold and release on both keyboards, clicking in Mission Control. Every gesture and switcher claim so far is probe-tested only; a failure here changes what comes next.
2. **Screenshots on ⌘⇧3/4/5, move-to-Space on ⌃⇧N** (S): today a Mac-trained ⌘⇧4 silently throws the focused window onto Space 4.
3. **Zoom that stops above the Dock** (S): the green light and title double-click are the most used window controls, and right now they hide the Dock.
4. **Make the layer survive the next Omarchy update** (S/M): 4.6 changes the titlebar buttons, zoom and Dock code the layer wraps; validate in the VM before the laptop updates.
5. **⌘H and ⌘⌥H** (S/M): a constant Mac reflex with no equivalent today, and it reuses the minimize path the Dock and switcher already restore.
6. **Text-editing and remaining ⌘ chords** (M): ⌘←/→, ⌥←/→, ⌥⌫, ⌘⌫, ⌘+/−/0, ⌘[ ], ⌘1–9 for tabs with Spaces on ⌃1–5. This is every text field, all day.
7. **Everest look on the daily desktop** (M): `everest-dark` theme, Everest icons, the motion profile and the layer blur rules, all per-user. Ends Tokyo Night and makes the desktop feel like one product.
8. **Remembered window frames per app** (M): apps open where and how big they were last time instead of the same 1100×760 frame.
9. **Spotlight on ⌘Space** (M): apps, files from the existing index, calculator and Omarchy settings in one box; the Omarchy menu moves to the logo and ⌘⌥Space.
10. **App name and app menu in the top bar** (M): replaces Space numbers with what a Mac user reads first, puts Hide/Quit/Zoom/Move to Space a click away, and hosts "Search actions…".

After that week: Control Center and the glass Dock through the rebase, halves/quarters, full screen as a Space, the Notification Center panel, and the first panes of a Settings app.
