# Hot corners

`everest.hot-corners` runs an action when the pointer rests in a screen corner. Every corner is off by default. Choose the actions under **Setup > Hot Corners** in the Omarchy menu, or with `omarchy hot-corners <corner> <action>`.

The settings live in `shell.json`:

```json
"hotCorners": { "top-left": "mission-control", "bottom-right": "show-desktop", "delay": 250 }
```

Corners are `top-left`, `top-right`, `bottom-left` and `bottom-right`. Actions are `mission-control` and `app-expose` (both need Hymission, and the menu offers App Exposé only while it is loaded), `show-desktop`, `notification-center`, `lock` and `screensaver`; anything else is off. `delay` is how long, in milliseconds, the pointer must rest in the corner.

Only a corner with an action gets a surface: a 2×2 overlay layer in namespace `everest-hot-corner` on each screen. It is unmapped while the session is locked or a fullscreen window covers the screen, so it neither fires nor stands in the way of direct scanout. Nothing polls: a hover starts a single-shot dwell timer. After firing, or when the pointer is taken from it without moving, a corner stays quiet until `hyprctl cursorpos`, asked once on that event, puts the pointer outside it.
