# Experimental Control Center

`everest.control-center` is an opt-in built-in bar widget with a unified popup. Add this entry to the guest's `bar.layout.right` array in `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.control-center" }
```

The existing separate panels remain the default. The Control Center reuses the active Audio and Display panel objects for DSP-aware volume routing and serialized hardware brightness writes. If those two icons are removed from the layout, it lazily creates hidden adapters from the same existing implementations. Network and Bluetooth toggles use Quickshell's live backend state and Omarchy's persistent Bluetooth helper; unavailable hardware is displayed as unavailable. Power profiles are read on opening and written through the existing AC/battery-aware profile helper. Night Light, Stay Awake, Do Not Disturb and notification history use the running shell services. No recurring process polling is added.

The Low Power Mode tile runs `omarchy toggle low-power`: the power-saver profile through `omarchy-powerprofiles-set`, a 60 Hz mode for a faster built-in panel, no blur or shadows, and animations at three fifths of their duration, in Hyprland and the shell. What was there before is kept in `~/.local/state/omarchy/low-power.json` and put back when the mode goes off; the compositor half is the `low-power` Hyprland toggle, applied through `default/hypr/low-power.lua`. The tile reads the state when the panel opens.

The popup supplies its own tint and rounding through the shared `KeyboardPanel.cardBackground` and `cardRadius` options. These options retain the previous defaults for all other panels. To enable background blur for this surface in the test profile, use:

```lua
hl.layer_rule({
  name = "everest-control-center-material",
  match = { namespace = "^everest-control-center$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})
```

The alpha threshold keeps the full-screen dismissal surface transparent outside the card. The shell's shared panel animation handles motion and reduced-motion settings; the compositor rule prevents a second layer animation.

On liquid glass (material geometry API 4 with `decoration:blur:acrylic:liquid` on) the popup has no card behind it. Each module, and a capsule under the heading, is a shape of one `LayerMaterialGroup` on the panel's layer (`KeyboardPanel.contentMaterial`), so the compositor draws every piece's lens, rim and shadow, and the modules keep only a faint tint of their own that the pointer and a press lift. Opening, the panel pours out of its bar icon: the glass starts as the panel's bead under the icon (`KeyboardPanel.beadRect`), and every module's shape runs out of it on a spring of its own (`ModuleGlass.qml`, a `LiquidSpring` stiffer for the modules near the bead than for the far ones), a little past its place and back. While the pieces travel, the group's merge distance holds them together as one drop (`glassMergeFused`); it then drops to `glassMergeNecks`, just under what bridges a gap at rest, so each seam opens as the piece beyond it draws back from its run past, one seam after another from the icon outward, and finally to `glassMergeRest`. The merge distance rides a slower clock of its own (`glassCalm`). What stands on a module fades in once its glass has landed (`ModuleGlass.reveal`) and never moves with the glass. Closing, the content fades, the pieces fuse and drain into the bead without a wobble, thinning out as they go. The merge values sit together at the top of `ControlCenter.qml`, the module springs at the top of `ModuleGlass.qml`, and the bead, the way back and the content's hold in the liquid glass section of `shell/Ui/KeyboardPanel.qml`. The sliders and the power profiles are the shell's shared ones (`PanelSlider`, `ButtonGroup`), the same as in System Settings. Without liquid glass (an older core, Low Power Mode, reduced motion, layer geometry off) nothing changes: one card with the tint above, and the modules as fills on it. The card is near-clear only while the compositor blurs behind it; with blur off, as Low Power Mode turns it, there is no glass under the card, so it takes the solid fill it has with reduced motion. On the glass, a tile's subtitle and a power profile under the pointer take full ink, as the hover fill lifts the glass behind them.

Open through the icon or `omarchy-shell shell summon everest.control-center '{}'`. Escape or clicking outside dismisses it. Up/Down or Tab moves between controls; Left/Right adjusts the focused slider or chooses a power profile; Enter/Space activates the focused control. Clicking the Audio icon or right-clicking its slider toggles mute. Right-clicking the Wi-Fi or Bluetooth card opens its existing detailed panel when that panel is present on the bar. Notification history replays the shell's recent notification deck.

Before promotion, verify layout and keyboard navigation at the laptop's display scale, real volume and brightness changes, Bluetooth persistence across a guest reboot, AC/battery profile selection, state synchronization with the existing panels, unavailable-device states, outside-click dismissal on multiple monitors, reduced motion, and on liquid glass the morph on opening and closing and the legibility of every module over bright and dark backdrops in both appearances. The VM can validate layout and backend behavior it actually exposes; laptop brightness and wireless hardware need the separate laptop test session.
