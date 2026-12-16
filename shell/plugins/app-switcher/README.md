# Application switcher

An experimental application switcher for the macOS desktop profile. It remains dormant until its entry is explicitly added to `~/.config/omarchy/shell.json`. The optional macOS desktop loads its bindings after the ordinary defaults; the ordinary desktop never loads them.

Append this entry to the existing `plugins` array, preserving other entries:

```json
{ "id": "everest.app-switcher" }
```

Restart the source tree's shell with `omarchy restart shell`. In the separate test session, load the optional bindings after Omarchy and personal bindings:

```lua
dofile(os.getenv("OMARCHY_PATH") .. "/shell/plugins/app-switcher/bindings.lua")
```

Super acts as the Command key. Super+Tab selects the previous application. Repeated Tab or Right cycles application groups, Shift+Tab or Left reverses, releasing the last held Super commits, Return commits early, Escape cancels, and Down shows the selected application's windows in App Exposé where the macOS profile's window management is loaded. Clicking an icon commits it; clicking outside cancels. A compositor submap owns the held chord, preventing unrelated desktop shortcuts from acting on the underlying window. Super+Escape retains its ordinary System menu action outside the chord. Release observers leave ordinary applications' Super releases intact and reset the submap even if the shell restarts. Appearance and switching remain immediate.

The global shortcut app id is `everest.app-switcher`, with `next`, `previous`, `commit`, `cancel` and `expose` names. The same actions are available through IPC:

```bash
omarchy-shell everest.app-switcher next
omarchy-shell everest.app-switcher previous
omarchy-shell everest.app-switcher commit
omarchy-shell everest.app-switcher cancel
omarchy-shell everest.app-switcher expose
omarchy-shell everest.app-switcher state
```

`state` returns detached application keys, window addresses, the session order and selection for VM acceptance checks.

Applications use the desktop entry that claims their Wayland app id, including terminal applications resolved through the dock's existing identity helper. Unclaimed windows use their actual app id. Titles and process ids never define application identity. Child dialogs and special workspaces stay out; minimized windows remain available in MRU order. Applications are ordered by native focus history, with the live active application first. If the current app has only an excluded special-workspace window, the first step selects the most recent eligible app. One chord freezes that order while windows open or close. Commit dismisses transient menu/picker/Apps overlays and activates the app's most recent running window, or restores its most recent minimized window when none is running, using the dock's existing activation path. Cancel preserves an underlying overlay. Apps without windows are outside this model.

The first-party service wrapper follows the shell's existing service loading contract. Its model, shortcuts and overlay are instantiated only for the explicit configuration entry. Removing the entry destroys them. Updates come from native Hyprland models and events; no polling timer or idle process is used. Frequent keyboard switching opens and closes immediately, following the shell motion guide.

Pure grouping, MRU, target selection and session reconciliation are covered by `test/shell.d/app-switcher-test.sh`. Runtime acceptance should include multiple windows of one app, another workspace, a minimized app, reverse cycling, Escape, a quick Super release, both Super keys, and closing the selected app during a chord. Verify the overlay on each output and at fractional scale in the VM before loading bindings in a laptop test session.
