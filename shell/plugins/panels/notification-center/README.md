# Notification Center

`everest.notification-center` is a bar widget that draws the menu-bar clock and opens Everest's Notification Center when the clock is clicked: a glass column on the right with the notifications grouped by app over a Today column of widgets. The Everest profile (`dev/macos/profile-shell.json`) puts it where `omarchy.clock` was. Anywhere else, add it to a bar section in `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.notification-center", "format": "ddd d MMM  HH:mm" }
```

The label takes the clock's own settings (`format`, `formatAlt`, `verticalFormat`, `verticalFormatAlt`, `weekStartDay`). Right-click cycles the format and middle-click opens the timezone menu, as on the clock. While the clock itself is off the bar this widget also answers the `omarchy.clock` IPC target, so the wake resync and the timezone menu still reach a clock.

## Notifications

The center owns no notifications of its own. It lists what `omarchy.notifications` already holds: the cards on screen and the history in `~/.local/state/omarchy/notifications/history.json`, merged by key (a card on screen wins, since it still has its sender's buttons) and grouped by app as the toast deck groups them. Omarchy's own toasts and bare `notify-send` share one System group. A notification that was clicked, or cleared here, is not listed.

- A group shows its newest notification on a stack of the rest; Show all opens it, Show less closes it.
- The × on a group clears the group, the × on a hovered notification clears that one, and Clear All clears everything. Cleared notifications close at their sender and leave history, so the Control Center's history replay does not bring them back.
- Clicking a notification runs its click as the toast would (Omarchy's `--exec` command, the sender's default action, its window, site or app) and closes the center. Its buttons run as on the toast: a live card offers its sender's actions and Omarchy's `--action` buttons, a stored one only the `--action` buttons.
- While the center is open the toast deck steps aside and its cards stop counting down, so what it lists is still live when it closes.

Do Not Disturb is the notification service's own switch, the same one the Control Center and `omarchy-shell notifications toggleDnd` flip.

## Today

Each widget reads a service the shell already runs; none adds a timer:

- Calendar: today and this month's grid from the clock's `Model.js`, ticking with the label's minute clock.
- Weather: the weather panel itself (`../weather/Panel.qml`), built only while the center is open, so it fetches when you look. The last reading is kept for the next opening.
- World clock: the cities of the `omarchy.elsewhen` entry, else Elsewhen's first-run three. One `date` probe per opening gives their offsets, through Elsewhen's `probeCommand`.
- Now playing: the `omarchy.media` service's active player, with previous, play/pause and next.
- Battery: UPower's display device, read with the power panel's `Model.js`. Hidden without a battery.

## Keys and IPC

Up and Down walk the groups, Enter or Space opens a group (or runs its only notification), Delete or x clears it, Tab moves to the next bar panel and Escape closes. Open it with `omarchy-shell shell summon everest.notification-center '{}'`, or `omarchy-shell everest.notification-center toggle`.

## Material

The card uses the Control Center's glass: the theme's `glass.tint`, `glass.panel-alpha` and `glass.active` tokens, the shared `KeyboardPanel` card options, and the optical rim when `materials.layerGeometry` is on. The layer namespace is `everest-notification-center`; `default/hypr/macos-shell.lua` blurs it in the Everest session. Where the compositor draws liquid glass (`KeyboardPanel.liquid`), the card stays one glass shape: the compositor draws its rim, hairline and shadow, the shell's own are not painted, and the glass materializes with the card as it opens and closes.
