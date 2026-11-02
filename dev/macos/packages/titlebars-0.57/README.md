# Omarchy titlebars for the 0.57 material VM

This recipe builds upstream v0.3.0 from commit `b351b14bbed4b04ed55e6380e03784edcee68399`. It carries no renderer patch. The source archive SHA-256 is `b0f9d943da34cdeec56dac70661d86e94f63eaf2ef3c7f327b13b6fb1f9cc4fd`.

The package is `omarchy-hyprland-titlebars 0.3.0-1.4`, installed to the existing `/usr/lib/omarchy-hyprland-titlebars/titlebars.so` path. Both its package dependency and build guard require exactly `hyprland 0.57.0-1.3`, with matching `0aa6745f705f2c4b0a5004eb019ef76e5bbdb426` development headers. Its upstream runtime/header hash guard remains unchanged. Release `1.3` introduced client minimize against core `0.57.0-1.2`; release `1.4` preserves that behavior against the bounded-material core.

Build after the isolated material VM receives the new compositor headers. Do not use the 0.56 titlebar binary in this guest, and keep the validated 0.56 overlay unchanged. Traffic-light styling remains in the Omarchy profile's existing workspace-mode configuration.

## Native client minimize

`client-minimize.patch` adds default-off `plugin.hyprbars.handle_client_minimize`. When enabled in the separate desktop profile, a mapped window's native backend `stateRequest` event routes an explicit true minimize request to `omarchy-hyprland-window-minimize` with that requesting window's fixed hexadecimal address. False, missing, unmapped, disabled, and tiled-workspace requests do not run it. The existing nonempty `plugin.hyprbars.workspace_tag` identifies the floating-workspace policy shared with the Dock/minimize helper. Native `updateRules` events refresh eligibility when that tag changes, so tiled windows lose the advertised capability. Weak window references, window-close cleanup, and unload cleanup prevent stale native listeners. There is no hook, focus-based proxy, timer, or polling process.

This exact compositor advertises only fullscreen/maximize through `xdg_toplevel.wm_capabilities`, which causes GTK to disable a compliant minimize button. The opt-in integration therefore also advertises minimize on matching existing and newly mapped Wayland toplevels at protocol version 5 or later. It uses public Wayland client-resource enumeration and the generated protocol wrapper; it does not access private fields or alter compositor class layouts. The normal public `scheduleConfigure()` follows every capability change as xdg-shell requires. Fullscreen/maximize remain advertised. Disable, close, and unload restore the original two capabilities for resources to which this plugin advertised the third. Older protocol versions receive no unsupported event.

The original capability set is pinned-source knowledge, not an arbitrary future compositor guarantee. Do not port this DSO across header/runtime ABIs. The existing-client enable/disable path and actual GTK yellow-button request must be exercised in the isolated guest after installing the package. Verify Dock restore returns that same window to its remembered workspace/geometry and that closing/unloading does not leave a listener or capability behind. A synthetic keyboard minimize does not establish that CSD requests work.

CTest includes a standalone tri-state/opt-in/mapped/floating-workspace request policy check and an explicit-address command check. Live GTK protocol/button acceptance is separate from those seven assertions.
