# Everest experimental desktop

This opt-in desktop combines familiar Command-style window and application behavior with Everest Nocturne: charcoal glass, an alpine wallpaper, original mountain artwork and a compact command menu. Development and graphical verification run in isolated Omarchy VMs. The daily host desktop stays unchanged. A private hardware preview uses a separate account and native stack; VM results do not establish physical touchpad latency, GPU performance, external-display behavior or power use.

## Current stack

| Component | Selected package/source |
| --- | --- |
| Hyprland | `0.57.2-1.5`, upstream `11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947` plus explicit gesture cancellation, bounded native layer material geometry, Everest's clear and regular glass types with a physical glass rim, liquid glass with shape groups per layer, and an Aquamarine 0.15 build guard |
| Hyprutils | `0.14.3-1.1`, matching native analytic spring implementation |
| Hymission | `0.13.0-1.6`, source `8eec039db1b6f22a7ea569ec62e484daa5a44ae3`, ABI guard, explicit search, keyboard focus/release fixes, responsive exit, reduced-motion policy and an App Exposé class filter |
| Titlebars | `0.7.4-1.6`, source `7e901cb8f3e9b5c04fac26ffc36a93f209307521`, opt-in client minimize capability and request routing; screen-edge snap zones and preview, frame placement, button-menu events and the minimize flight |
| Toolkit | `everest-gtk-theme 20261102-4` and original `everest-icons 20261102-7`, pinned recipes/checksums and license files |
| Desktop | This fork's single Quickshell process, opt-in app switcher and Control Center, default `everest-dark` and paired `everest` themes |

Native recipes require exact compositor headers/packages; plugins compare the complete running/header ABI before installing hooks. The material extension changes blur shape without changing existing class layouts or hook signatures. The shell submits bounded logical card geometry only when it changes. On the `1.4` core a layer registers a group of up to 16 shapes and the compositor draws them as [liquid glass](packages/hyprland-0.57/README.md#everest-liquid-glass): one lens pass over a reduced-resolution backdrop, with the rim light, the shadow and the necks between merging shapes. Virtio's alpha-format workaround requires an explicit VM marker.

The preserved `0.56.2-4.1` / Hymission `0.11.0` / titlebars `0.2.2` stack remains a behavioral recovery baseline. It lacks the new optical renderer and client minimize bridge. Never mix plugins between stacks.

## Behavior and design

Super acts as Command (see [Keyboard](#keyboard)): Super+Tab switches applications, Shift+Super+Tab reverses, release commits, and Super+M minimizes. The switcher groups applications, freezes MRU order during a chord, and restores minimized or cross-workspace windows through existing Dock policy. Control+Super+F toggles full screen, which takes the window to a Space of its own (see [Window management](#window-management)); Alt+Super+F and titlebar double-click toggle maximize. A zoomed window stays zoomed when another window or dialog opens over it. Compositor traffic lights close, minimize and enter fullscreen. Files owns its GTK headerbar, including its native maximize action, with duplicate compositor controls suppressed; Control+Super+F remains the common fullscreen shortcut. Chromium's separate preview profile selects native controls.

Spaces float by default. The profile seeds `workspace-layouts/default.lua` with floating only when no default was saved, so a default picked under Appearance > Workspace Layout stays the one the compositor, Dock and minimize helper share. Corners, gaps and Animations Off chosen under Appearance win over the profile's look; with animations off, blur, shadows, acrylic and the overview backdrop blur stay off. Dialogs, transient and fixed-size windows that Hyprland floats itself open at their own size instead of the floating Space's 1100x760 cascade.

Three-finger horizontal gestures track Spaces directly, including reversal and cancellation. Three-finger vertical gestures and F3 control Mission Control; Alt+F3 shows App Exposé. Press `/` inside overview to search below the Spaces strip. The Dock retains pin/reorder, launch, restore, fullscreen and auto-hide behavior. Control Center reuses real audio/display/network/Bluetooth/power services and reports unavailable hardware honestly.

[Hot corners](../../shell/plugins/hot-corners/README.md) are off by default and chosen under Setup > Hot Corners. Control Center's Low Power Mode tile switches to power saver, 60 Hz on a faster built-in panel, no blur or shadows, and shorter animations, and puts the previous settings back when turned off.

`profile-shell.json` defines shared bar/Dock/plugin defaults. [Design](design/README.md) records metrics, toolkit integration and visual acceptance. [Motion](motion/README.md) records timing, spring behavior, interruption limits, reduced motion and presentation measurement. Acrylic diffusion protects content legibility; it is not Apple's proprietary renderer. Minimize parks windows on the native minimized workspace while a snapshot of the window scales down into its app's Dock icon; there is no Genie warp.

## Window management

`default/hypr/macos-windows.lua` decides where windows go; the titlebars build's `window-management.patch` supplies the compositor half (see [its README](packages/titlebars-0.57/README.md#window-management)). Everything reacts to compositor, socket2 or shell events; nothing polls.

- **Halves, quarters and Fill.** Super+Ctrl+Alt with an arrow tiles the focused floating window to that half, with U, I, J and K to the top-left, top-right, bottom-left and bottom-right quarters, Return to Fill, Space to the center at the size it has and Backspace back to the size it had before it was first tiled. The same arrow again makes the half two thirds of the screen, then one third. Frames include the titlebar, keep the profile's gaps as margins, stay clear of the bar and of a Dock that stays out, and animate on the window move curve. The profile keeps the Dock out (`dock.visibility: "always"`), and a floating window that opens reaching under it is lifted clear. Zoom (maximize) and full screen still cover it, and the Dock then waits at its edge. On a tiled Space, where the layout sizes the windows, the same keys take the window to that side of the layout, Return zooms it and Backspace ends the zoom.
- **Screen edges.** Dragging a floating window so the pointer presses against the left or right edge shows a frosted preview of that half once the pointer has rested there for `plugin.hyprbars.snap_dwell` (150 ms); the top edge previews Fill, between the bar and the Dock, and the corners (along any edge) the quarters. Releasing tiles the window there; a pointer that leaves the edge first takes the preview away, and a window dropped before its preview showed stays where it was put. The bottom edge belongs to the Dock, so only its corners count, and an edge shared with another monitor never snaps. A tiled or zoomed window dragged by its titlebar takes back its previous size under the pointer first.
- **Green traffic light.** Resting the pointer on it for a moment opens a menu (`shell/plugins/window-menu`) with Move & Resize (halves and quarters), Fill & Arrange (Fill, Center), Enter Full Screen and Return to Previous Size. A click on the button itself still enters full screen.
- **Full screen as a Space.** A window entering full screen, by Control+Super+F, the green button, the menu or the application itself, moves to a new Space just right of its own and the view slides to it. When the next Space is taken, it and those after it up to the first free slot of the monitor's ten move one along. Mission Control and swipes treat the new Space like any other. Leaving full screen brings the window back to its Space and frame, with anything opened over it; the Space closes and the Spaces moved along for it move back. The view follows only when the full-screen Space is the one showing, so an app leaving full screen or closing out of sight does not move it. Every open full-screen Space's record follows each move, so several apps can be full screen from the same Space and each returns to its own. A Space with a layout of its own under Appearance keeps its number and is never moved: with one in the way, or with the monitor's ten slots full, the window goes full screen in place. The records live in window tags, so a config reload keeps them.
- **App Exposé.** Alt+F3, a variant of F3, or a four-finger swipe down shows every window of the focused application on all Spaces as live previews, through Hymission's `activeapp` filter (`app-filter.patch`); other applications' windows stay out of view. Show All Windows in a running app's Dock menu, and Down while the application switcher is held, do the same for that app. A click focuses the window; Escape, or the same chord or swipe, leaves. Minimized windows are not shown yet: Hyprland draws a special workspace only while it is its monitor's active one, so the bottom row of minimized windows needs Hymission to reveal `special:minimized` for the view and to bring a chosen window back to the current Space.
- **Minimize into the Dock.** `omarchy-hyprland-window-minimize` asks for the flight just before parking the window. The Dock publishes where its icons rest whenever that changes (`EVEREST_WINDOW_MANAGEMENT=1`, set by the profile); without a published icon the window flies to the middle of the Dock's edge. The Genie warp would need a subdivided mesh pass of its own in the plugin, so only Scale is implemented.

- **Spaces and displays from the keyboard.** `default/hypr/macos-window-control.lua` adds them. Super+Ctrl with Left or Right goes to the Space beside this one, past the last one to a new one, and in a window group first through the group's windows; Up and Down are Mission Control and App Exposé, as Control with an arrow is on a Mac. With Shift, the arrow takes the window to the display on that side or, where there is none, to the Space on that side. A window that fills a zone fills the same zone on the other display, and any other window is made to fit there. The pointer comes along, since the compositor would otherwise give the focus back to the display it stayed on. Super+Ctrl+Alt+N opens a new Space after the last one and Super+Ctrl+Alt+X closes the current one: its windows go to the Space before it, and the other Spaces keep their numbers. A Space that a full-screen window has to itself takes no other window: both pass it over. A display has ten Spaces at most, an empty Space disappears once it is left, and the only Space besides full-screen ones cannot be closed.

## Window control

Super+E turns on window control, a mode in which single keys act on the focused window and the Spaces until Escape, or Super+E again. A guide above the Dock (`shell/plugins/window-control`) shows the keys, the windows on the screen and the display's Spaces. The pointer keeps working, and other keys do nothing rather than type into the window. The lid, volume, brightness, media and power keys work as always.

The mode also ends when something else is to have the keyboard: with Super, so that every shortcut works on its first press; with a right click, a menu, a panel or a password prompt; and when the screen locks. That holds for the Super of Super+E too: the guide shows at once, but the keys below apply only after Super is let go, and until then a shortcut works as it does anywhere else.

| Key | Does |
| --- | --- |
| Left, Right, Up, Down | Tile to that half; again for two thirds, then one third |
| U, I, J, K | Tile to the top-left, top-right, bottom-left or bottom-right quarter |
| Return / Space / Backspace | Fill / center / return to the previous size |
| Shift+arrow | Move the window a step, or on a tiled Space change places with its neighbour |
| Alt+arrow | Make the window larger (Right, Down) or smaller (Left, Up) |
| Tab / Shift+Tab | Next / previous window |
| F / Z / T | Full screen / zoom / float or tile |
| M / Shift+M | Minimize / bring back the last minimized window |
| Ctrl+Left, Ctrl+Right | Previous / next Space |
| Ctrl+Shift+arrow | Take the window to the display or Space on that side |
| 1-0 / Shift+1-0 | Go to that Space / take the window there |
| N / Shift+N | New Space / with the window |
| X | Close the Space |
| Ctrl+Up / Ctrl+Down | Mission Control / App Exposé, which leave the mode |
| D | Show the desktop, and again to bring the windows back |

Closing a window is not among them: a slip in a mode of single keys should not cost work, and Super+W and Super+Q are at hand.

## Keyboard

`default/hypr/macos-keys.lua` makes Super the Command key. It loads from `macos.lua`, after the default and personal bindings, and owns the chords below; a personal binding on one of them has to follow the profile block in `hyprland.lua`.

| Chord | Applications | Terminals | Stock Omarchy action on the chord |
| --- | --- | --- | --- |
| Super+A, C, V, X | Ctrl+A, C, V, X | Ctrl+A, Ctrl+Shift+C, Ctrl+Shift+V, Ctrl+X | (unchanged, `bindings/clipboard.lua`) |
| Super+Q | Quit: close every window of the active application, minimized ones included | same | Close window |
| Super+W | Ctrl+W (close tab or window) | Close the window | Close window |
| Super+N | Ctrl+N (new window) | Open a terminal in the same directory | (none) |
| Super+T | Ctrl+T (new tab) | Nothing | Toggle floating, now Super+Alt+T |
| Super+S | Ctrl+S (save) | Nothing | Toggle scratchpad, now Super+Ctrl+Alt+S |
| Super+O | Ctrl+O (open) | Nothing | Pop window out, now Super+Alt+O |
| Super+P | Ctrl+P (print) | Nothing | Pseudo-tile (tiling only, dropped) |
| Super+F | Ctrl+F (find) | Nothing | Fullscreen, now Super+Ctrl+F as on a Mac |
| Super+Z / Super+Shift+Z | Ctrl+Z / Ctrl+Shift+Z (undo / redo) | Nothing | (none) |
| Super+R | Ctrl+R (reload) | Nothing | (none) |
| Super+L | Ctrl+L (location bar) | Nothing | Cycle Space layout, still on Super+Alt+L and XF86Display |
| Super+comma | Ctrl+comma (settings); System Settings with no window focused | Nothing | Act on notification; Super+Ctrl+comma still drives notifications |
| Super+\` / Super+Shift+\` | Next / previous window of the active application on this Space | same | Quake console, now Super+Alt+\` (move window there: Super+Shift+Alt+\`) |
| Super+Alt+W | Close the window, for applications without Ctrl+W | same | (none) |
| Super+Tab / Super+Shift+Tab | Application switcher, release commits | same | Next / previous Space |
| Super+M | Minimize to the Dock | same | (same) |
| Super+Shift+3 / 4 / 5 | [Screenshot](#screenshots) of the screen / of a portion or window / with the toolbar, which also records | same | Move window to Space 3, 4, 5; every Space's move is now Ctrl+Shift+1-0 |
| Super+Ctrl+Shift+3 / 4 | Copy the screen / a portion or window to the clipboard, no file | same | (none) |
| Super+Ctrl+Escape | Stop the screen recording | same | (none) |
| Super+Shift+A | [Ask the default agent about this window](../../docs/everest-actions.md#asking-the-agent-from-the-keyboard) | same | ChatGPT web app (in China, DeepSeek), still in the app launcher |
| Super+Shift+Alt+A | Explain the clipboard with the default agent | same | Grok web app, still in the app launcher |
| Super+Ctrl+F / Super+Alt+F | Full screen as its own Space / zoom | same | Tiled fullscreen / full width |
| Super+E | [Window control](#window-control), and again to leave | same | (none) |
| Super+Ctrl+Alt+Left, Right, Up, Down | Tile to the left, right, top or bottom half; again for two thirds, then one third | same | (none) |
| Super+Ctrl+Alt+U, I, J, K | Tile to the top-left, top-right, bottom-left or bottom-right quarter | same | (none) |
| Super+Ctrl+Alt+Return / Space / Backspace | Fill / center / return to the size before tiling | same | (none) |
| Super+Ctrl+Left / Right | Previous / next Space, through a window group first | same | Previous / next window in a group |
| Super+Ctrl+Up / Down | Mission Control / App Exposé | same | (none) |
| Super+Ctrl+Shift+Left / Right | Take the window to the display on that side, or to the Space there | same | Move the window to that monitor |
| Super+Ctrl+Alt+N / Super+Ctrl+Alt+Shift+N | New Space / with the window | same | (none) |
| Super+Ctrl+Alt+X | Close the Space | same | (none) |
| Super+Alt+M | Bring back the last minimized window | same | (none) |
| Super+F3 | Show the desktop, and again to bring the windows back | same | (none) |
| F3, three-finger swipe up | Mission Control | same | (none) |
| Alt+F3, four-finger swipe down | App Exposé: the focused application's windows | same | (none) |
| Super+Down while the switcher is held | App Exposé for the selected application | same | Focus the window below (outside the switcher) |

Terminals read Control+letter as a control character (^S stops output, ^Z suspends the job), so Command chords without a terminal action do nothing there rather than reach the shell. The displaced actions move only while `omarchy_default_bindings` is on. Super+1-0 still switch Spaces and Super+Space keeps the Omarchy menu. Super+H (hide) is not mapped yet. Super+G, K, I, J, minus/equal and the other Super+Shift app launchers (which hold Command+Shift+N, S and T) keep their Omarchy meaning.

Scripts and coding agents drive the same desktop through [named actions and a local MCP server](../../docs/everest-actions.md).

## Screenshots

Super+Shift+3, 4 and 5 take screenshots as Command+Shift+3, 4 and 5 do on a Mac, and with Ctrl the first two copy instead of saving. The picker is a shell plugin, [`shell/plugins/screenshot`](../../shell/plugins/screenshot/README.md); Omasnap, a program of its own that is not part of this repository, marks a picture up, stays on Omarchy's Print keys and takes the shot where the shell is not running.

- **3, the screen.** Every display goes into a file of its own; with Ctrl, only the display in use is copied.
- **4, a portion or a window.** Drag for a portion, with its size in pixels beside the crosshair. While dragging, Space held moves the selection, Shift held changes one side only and Alt held grows it from its middle; Ctrl held on release copies it. Space before a drag switches to windows and back: a click takes the highlighted window with its shadow, with Alt held without it, and the menu bar can be taken the same way. Escape, a click without a drag or the same chord again ends it.
- **5, the toolbar.** Six tools take or record the screen, a window or a portion, whose frame is moved by its inside and changed by its edges. The arrow keys go through the tools, Return takes the shot, and the toolbar itself can be dragged out of the way. Options has where to save, a timer of 5 or 10 seconds, the thumbnail, whether the last frame comes back, the mouse pointer and, for recordings, microphone and computer audio. The choices are kept. The folder and the thumbnail count for 3 and 4 as well, and the pointer for 3; with 4 it is the crosshair.

The screen is held still from the moment 3 or 4 is pressed, so an open menu stays in the picture. 5 lies over the live screen and takes it once the toolbar is gone.

A thumbnail then shows in the bottom right corner for five seconds, longer under the pointer. A click marks the picture up, a drag takes it into an application, a push to the right puts it away and a right click has the rest, Copy and Move to Trash among it. The picture is saved before the thumbnail shows, in `~/Pictures/Screenshots` or `OMARCHY_SCREENSHOT_DIR`.

A recording goes to the Videos folder and always has the mouse pointer in it. Stop it with Super+Ctrl+Escape, with the button in the menu bar or from the toolbar.

A window under others is taken whole, from its own contents, and without what shows through it where it is see-through. Its titlebar is drawn by the compositor and has no copy of its own, so where that is covered, the picture is without it.

## Building and trying it on the host

`dev/macos/build-native` builds the whole native stack on this machine without root; see [the Hyprland 0.57 stack](packages/hyprland-0.57/README.md#building-on-the-host). `dev/macos/nested-preview start` then runs the full desktop on that compositor build, nested in the current Hyprland session, with a private home, runtime directory and GSettings keyfile store:

```bash
dev/macos/build-native
dev/macos/nested-preview start --hidden
dev/macos/nested-preview open foot
dev/macos/nested-preview shot /tmp/everest.png
dev/macos/nested-preview stop
```

`--hidden` renders on a private 1920x1080 output (`--mode` and `--scale` change it) for scripted checks; without it the desktop opens in a window, where the host still owns its Super bindings. `run` executes a command such as `hyprctl` or `omarchy-shell` inside it. The nested session stubs commands that would act on the daily session (`pkill`, `systemctl`, `uwsm`, shell restarts) and never updates the daily D-Bus activation environment; `uwsm-app` starts the app inside the preview, on a private D-Bus session, instead of in a scope of the daily user manager, so bindings and launchers open their windows there. `--private-bus` gives the whole preview a session bus of its own, which notifications sent inside it need: without it they go to the daily desktop. It has no settings portal, so GTK headerbars keep their default button layout there; trackpad gestures, idle and power remain checks for the dedicated preview account. `EVEREST_GLASS_*` variables set for `start` reach the nested compositor: `EVEREST_GLASS_LIQUID=0` starts it with the acrylic finish in place of liquid glass, and `EVEREST_GLASS_TIMING=1` logs the GPU time of every glass call.

## Look lab

`dev/macos/look-capture` shoots the same surfaces the same way, so every look change is judged alike. `nested OUT` runs them in a hidden nested preview with its own run directory and session bus, over the wallpaper alone and with a bright white browser window behind them, and writes a contact sheet per surface to `OUT/sheets`; `compare BEFORE AFTER OUT` puts two such runs side by side. `--scale 1.6 --mode 2560x1440@60` stands in for the laptop panel. `live OUT` runs on the real Everest session: it announces itself with a notification, opens each surface briefly, takes read-only `grim` shots and returns to the Space it started on.

```bash
nice -n 19 dev/macos/look-capture nested /tmp/look/after
dev/macos/look-capture compare /tmp/look/before /tmp/look/after /tmp/look/compare
```

## Isolated development

See [vm.md](vm.md) for lifecycle, offline checkpoints and recovery. Use a pristine base and separate overlay/state directory. Never touch another workflow's mounted overlay. `prepare-qemu-runtime` verifies distribution signatures and stages matching graphics modules without host package installation. Render-node numbers are machine-specific.

Copy source into `~/src/everest-desktop` excluding `.git` and build products. Run graphical commands through the guest user manager: `systemd-run --user --quiet --wait --pipe bash -lc '<command>'`. Stop/checkpoint before native system changes. Build dependencies belong in the guest. Build/install Hyprutils and the compositor before matching plugins, then the toolkit packages. Reboot after compositor changes.

From a guest terminal with Chromium closed:

```bash
MACOS_HYPRLAND_PKGVER=0.57.2-1.5 dev/macos/guest-setup
# Reboot, then inside the guest desktop:
OMARCHY_THEME_WAIT=1 omarchy theme set everest-dark
```

The setup refuses non-VM/root/non-terminal use, checks exact packages, validates input, backs up configuration, stages the profile/toolkit marker, records floating workspace mode, then calls `omarchy dev link --no-reboot`. It writes the loader marker last and leaves an existing activation's user files unchanged; re-running it after an interrupted or failed source link only finishes `omarchy dev link`. Use the backup or offline checkpoint to recover the previous configuration. `MACOS_HYPRLAND_PKGVER=0.56.2-4.1` stages only the earlier baseline behavior profile.

## Verification and hardware preview

The smoke tools exercise live window state, application switching, configured gestures, overview search and cancellation. The gesture probe enters the actual gesture manager; it does not test libinput recognition of physical fingers. The motion observer passively records native presentation events and CPU boundaries. Encoded video frame rate is visual evidence, not a compositor performance measurement.

Keep complete logs. Run focused checks after changes and the full shared-shell suite once at the end, following `AGENTS.md`. Inspect actual screenshots and every recorded transition frame for clipping, duplicate controls, stale focus, blanks, incorrect anchors and reversal jumps. Repeat relevant geometry at fractional scale and verify reduced motion. Numerical spring checks and successful builds do not replace runtime checks.

[Laptop preview](laptop-preview.md) covers assembling and reviewing the private bundle. It stages the six source-pinned packages, public fork and a dedicated-user profile without installing host packages or changing the daily account. Runtime checks select the private hyprutils and plugins, compile private XKB definitions and require GTK 4.20 or newer. The generated guide includes manual installation, backup/restore and recovery commands.

After that bundle is reviewed and installed with a distinct `everest-preview` account, keep the daily session logged in and lock it. Switch to an unused text VT, such as Ctrl+Alt+F3, log in as the preview user with its own password, and run `/opt/everest-macos/session/start` (adjust the prefix if configured). The stock Omarchy greeter has no account/session selectors, so adding the optional desktop entry alone does not make it selectable there. No global SDDM theme or default-session change is needed for the text-VT route.

Exit using `uwsm stop` in the preview terminal, log out of that text login and return to the daily session's VT. A distinct UID keeps UWSM, D-Bus, runtime files, Chromium preferences and source overrides separate. Hardware promotion still requires actual touchpad tracking, cancellation, scaling, external monitors, GPU presentation timing, controls, idle and power testing. Report outstanding checks explicitly.

[Everest as the everyday desktop](login-boot.md) covers `dev/macos/install-everest`, which makes this checkout the desktop the daily user signs in to, with the installed Omarchy underneath and as the fallback, and the SDDM and Plymouth themes for machines that still use those.
