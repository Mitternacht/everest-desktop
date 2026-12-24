# Omarchy Shell Development

Read this before editing the Quickshell desktop under `shell/`.

The Quickshell desktop runs as a single long-running process out of
`shell/`. Hyprland autostart launches `bin/omarchy-launch-shell`, which runs
`quickshell -n -p` under `systemd-cat` (journal logging), a respawn loop, and
reload-suppressing env vars; do not start additional standalone Quickshell
instances for individual components. The login startup cover lives in-process in
`shell/services/BackgroundIntro.qml` (releasing Hyprland's `startup_hold_layer`
without spawning a second Quickshell instance; `shell/startup-cover.qml` stays
only as a standalone fallback). The sole standalone cover exception is the
restart cover (`shell/restart-cover.qml`), which `omarchy-restart-shell` holds
over the desktop while it swaps the shell.

Run `omarchy-restart-shell` after making changes to QML files.

## Plugin contract

- First-party plugins live directly under `shell/plugins/` or one category
  level deeper, such as `shell/plugins/panels/weather/`. First-party bar-only
  widgets may use adjacent `*.manifest.json` files. Third-party plugins live
  at `~/.config/omarchy/plugins/<id>/` with a `manifest.json` at the root.
- Every plugin manifest declares `schemaVersion`, `id`, `name`, `version`,
  `kinds`, and `entryPoints`. See
  [`docs/omarchy-shell.md`](../../docs/omarchy-shell.md) and
  `shell/services/PluginRegistry.qml` for the current contract; fields such as
  `activation` are optional.
- Entry-point QML files are `Item`s (not `ShellRoot`), and accept the shell-injected properties `omarchyPath`, `shell`, `manifest`, and `pluginRegistry` / `barWidgetRegistry` as appropriate. First-party plugins receive the host objects. Third-party plugins receive capability-scoped facades: ordinary plugins may look up and control only their own service and lifecycle, built-in clones retain narrow source-specific configuration and UI compatibility, menu plugins receive an application-library facade, and plugins can read detached scalar bar state; full-bar plugins additionally receive detached bar configuration and widget-catalog snapshots, narrow proxies for the non-authentication services used by built-in bar widgets, and lifecycle control over configured non-authentication UI plugins. Authentication capabilities must be stamped from trusted first-party manifests, and third-party registry views and bar configuration must be detached snapshots rather than shared objects. These facades reduce accidental authority but are not a same-process QML sandbox: a visual bar widget can walk its parent hierarchy to ordinary host objects. Authentication services must therefore remain outside both `ShellRoot._services` and the host QObject tree. Do not expose authentication services through new third-party-facing properties.
- Panel / overlay / menu plugins must expose `open(payloadJson)` and
  `close()` lifecycle methods for `shell summon` and `shell hide`.
- A panel built on `KeyboardPanel` passes its card as `content: PanelKeyCatcher { … }` rather than as children, so the tree is built the first time the panel opens instead of at startup on every monitor, and kept from then on. Ids inside the content are invisible to the rest of the file: expose the ones root-level code needs with `property alias` on the content root, read them through `panel.loadedContent` (null until the first open), and keep anything that must run while the panel is closed (timers, data, IPC) outside the content.

## IPC

- `bin/omarchy-shell` is the canonical IPC entry point. It forwards to
  the running shell and does not start it. Prefer it over re-implementing
  direct Quickshell socket calls in every CLI.
- The `shell` IPC target exposes lifecycle and configuration methods including
  `ping`, `summon`, `hide`, `toggle`, `call`, `rescanPlugins`, `reloadPlugins`, `reloadConfig`,
  `setPluginEnabled`, and `listPlugins`. `shell.qml` also registers
  `image-selector`, which drives the `omarchy.image-picker` panel.
- Individual plugins register their own IPC targets, named for the plugin rather than for where they appear: services register `background` and `omarchy.system-update`, and bar widgets register one target each — `omarchy.indicators`, `omarchy.clock`. There is no `bar` target.

## Keeping state current without polling

The shell runs all day on battery. The built-in bar creates a `BarPanel` for each screen in `Quickshell.screens`. A widget can have an instance on each monitor and be recreated when its screen is removed and added again. A `Timer`, `Process`, or network fetch in a widget can duplicate work and contend for shared locks. Don't poll for state that only changes through known events. Pick the first of these that fits:

- A native Quickshell service that signals on change: `UPower` and `PowerProfiles` (`Quickshell.Services.UPower`), `Hyprland` and each workspace's `lastIpcObject`, `Pipewire`, `Mpris`, `SystemTray`, `Notifications`, and `Networking` (`Quickshell.Networking`). When `Networking.connectivity` becomes `NetworkConnectivity.Full`, refetch only if the last check is missing, failed, or stale. If a check is already running, wait for its result and retry only if a fresh check is still needed.
- An event stream the shell already runs, such as the Hyprland IPC events or the long-running `pactl subscribe` in `Commons/PulseAudio.qml`. Extend it rather than starting a second one.
- A file watch: `FileView` with `watchChanges`, or the directory watch in `plugins/bar/Bar.qml`, when the state lives in a file the user can read.
- A push from the command that changes the state. If only Omarchy commands change it, have them call `omarchy-shell -q <target> refresh` after the change, the way `omarchy-reminder` and `omarchy-sudo-passwordless` do. When the change happens later, without a command running (an expiry, say), schedule the refresh with a transient `systemd-run --user --on-active=…` timer. A root-owned timer cannot reach the user's shell.

Polling is the last resort, kept for state with no change signal at all (a remote API, say). Gate the timer on the panel being open where you can and pick the longest interval the UI can tolerate. Put network fetches, `Process` spawns, and startup timers in one shared service and let `BarWidget.qml` read its state. Set `keepLoaded: true` in the plugin manifest if the service must retain its state or in-flight work across plugin hot-reload. For polling that serves only the bar, use `bar.layout` to know when the built-in bar needs it and account separately for replacement bars that use the service. Never poll a privileged probe: every `sudo -n` can write to the auth log.

## Liquid glass

Glass is drawn in two places. The compositor draws it behind whole layers, where it can bend the live desktop; the shell draws it for anything that lies on its own window's content, which the compositor's glass never sees. Both run the engine of Liquid Glass UI (https://github.com/bilalgursen/liquid-glass, MIT, licence in `shell/Ui/shaders/LICENSE.liquid-glass`) with Everest's changes marked in the code. Use the parts in `shell/Ui/` rather than a rectangle with a border:

- A card in the middle of a full-screen overlay: `OverlayGlass` with a `GlassCard` for each piece.
- A card or tooltip next to something on the bar: `PopupCard`, or `GlassPopup` under it. An `xdg_popup` gets no rounded glass, so these are layer windows: a `PopupCard` takes `contentWidth` and `contentHeight`, and its children are its `content`; it has no `anchor` of its own. Their layers are named `everest-popup-…`, one per card, and both the stock no-animation rule (`default/hypr/apps/omarchy-shell.lua`) and the glass rules (`default/hypr/macos-materials.lua`) go by that name.
- Something over its own window's content (a list, a dialog): `GlassPlate`, frosted so text on it stays readable, given what is `behind` it; `GlassDrop` pours one out of a trigger.
- Controls: `Button`, `PanelActionButton`, `HeroButton`, `ButtonGroup`, `PanelSlider`, `ToggleSwitch`, the text fields and the dropdowns are glass already. A new control takes `GlassPad` (its body), `GlassLens` (a knob that clears into a lens) or `GlassField` (a well for text).
- The keyboard's place on a control: `GlassFocus`, a ring in `Style.focusInk`, which keeps 3:1 on the glass. A brighter fill or rim is the pointer's answer and is not enough for the keyboard. A panel that moves its cursor with the pointer passes `shown` for the keyboard alone.

Rules that keep it right: frost wherever there is text and clear glass only where there is none; text keeps 4.5:1 over white, black and saturated colour; edges are one hairline, never a border on top of a rim; every part has a flat form for when `Style.liquidGlass` or its own `available` is false, and stock themes and compositors get that one. The flat form of a see-through card is `Style.plainFill(fill)`: nearly solid with animations or Liquid Glass off, so check both before calling a card done. A layer that dims more than its card sets `onlyShapes` on its material, or the whole screen blurs when Liquid Glass is switched off. Motion is in [`motion.md`](motion.md).

The shell's shaders are `shell/Ui/shaders/*.frag` over one `liquid-glass.glsl`. Qt loads only the compiled `.qsb` next to them: run `dev/shaders/build` after any edit and commit both. The compositor's is `default/hypr/shaders/acrylicfinish.frag`; it has no spare register on Mesa's Intel driver, so check a change with `dev/macos/design/liquid-glass/bench/finishbench.sh`, which also measures contrast and cost.

## Editing widget files with glyphs

Widget files in `shell/plugins/bar/widgets/` contain Nerd Font glyphs as raw
unicode characters. Agent file-editing tools can strip multi-byte codepoints
in some positions — do **not** rewrite widget files wholesale through those
tools. For glyph fixes, make a targeted edit with the surrounding context, or
use a Python script that inserts codepoints via `chr(0xXXXXX)`.

## Palette references

Import `qs.Commons as Commons` and use `Commons.Color` for the palette singleton, including `Connections.target`. Qt 6.12 introduces a `Color` type in `QtQuick` that shadows unqualified palette references. This applies to first-party components and third-party plugin QML alike. Keep the unqualified `qs.Commons` import when the file also uses `Style`, `Util`, or `Border`.
