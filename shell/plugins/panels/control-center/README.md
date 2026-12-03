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

Open through the icon or `omarchy-shell shell summon everest.control-center '{}'`. Escape or clicking outside dismisses it. Up/Down or Tab moves between controls; Left/Right adjusts the focused slider or chooses a power profile; Enter/Space activates the focused control. Clicking the Audio icon or right-clicking its slider toggles mute. Right-clicking the Wi-Fi or Bluetooth card opens its existing detailed panel when that panel is present on the bar. Notification history replays the shell's recent notification deck.

Before promotion, verify layout and keyboard navigation at the laptop's display scale, real volume and brightness changes, Bluetooth persistence across a guest reboot, AC/battery profile selection, state synchronization with the existing panels, unavailable-device states, outside-click dismissal on multiple monitors, and reduced motion. The VM can validate layout and backend behavior it actually exposes; laptop brightness and wireless hardware need the separate laptop test session.
