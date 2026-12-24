# Motion

Read this before adding or changing any animation in `shell/`: a panel, popup, notification, button, list or anything else that moves, fades or resizes. The rules are adapted from Emil Kowalski's animation skills (https://github.com/emilkowalski/skills) to Qt Quick and to choices Omarchy has made; where the two differ, follow this file.

Every animation needs a reason: it shows where something came from or went, it confirms an input, or it keeps a change from jumping. "It looks nice" on something seen many times a day is not a reason. Verify every motion change frame by frame as described in [`visual-verification.md`](visual-verification.md).

## Should it animate

- Things opened many times a day by a single keystroke and gone in a moment don't animate: the menu, launcher, clipboard and emoji pickers have no open or close motion, and the volume/brightness OSD appears and disappears at once. On liquid glass the menu and the pickers are the exception: their glass swells in and drains away (`OverlayGlass` with `quick: true`), the words come up with it, and the keyboard is theirs from the first frame and released on the last keystroke. A choice that acts still leaves at once (`OverlayGlass.vanish()`), since what it starts may be a screenshot.
- A keystroke that acts and is done jumps: dismissing the newest notification, dismissing all, invoking the newest. They pass `instant` through `closeToasts()` in `shell/plugins/notifications/Service.qml`.
- Inside something the user stays and watches, keys get the same motion as the pointer: panels opened or closed by hotkey grow and fade like a click, and notification keyboard mode closes the selected card with its normal exit. There the motion shows where things went.
- Hover effects seen constantly stay small and quick, or don't animate.

## Tokens

- Every duration goes through `Style.duration(ms)`. It returns 0 when `omarchy toggle animations` has turned Hyprland's animations off, which is how the shell honours reduced motion. A bare `duration: 150` keeps animating after that, so don't write one; `test/shell.d/motion-test.sh` fails on it. A looping animation also needs `running: ... && !Style.reduceMotion`, or its zero-length steps spin the CPU.
- Movement and entrances use `Style.easeOut`, a strong ease-out (`cubic-bezier(0.23, 1, 0.32, 1)`) passed as `easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut`. Plain fades may use `Easing.OutCubic`, and hover colour changes `Easing.InOutQuad`.
- Never an ease-in curve on UI: it starts slowest at the moment the eye is on it. No overshoot or bounce, except in the shape of liquid glass (below).
- Never `Easing.Linear` except for constant motion such as a spinner.

## Durations

- UI motion stays under 300ms. Entrances take 180–250ms. The shape of liquid glass may settle for longer (below).
- Whatever leaves goes faster than it came, about two thirds of the time: panels open in 180ms and close in 120ms, notifications arrive in 250ms and leave in 200ms.
- Text fading out under something fading in takes half the time of the fade in, or the two texts show at once.
- Press feedback is 160ms.

## Liquid glass

The shape of liquid glass is the one thing that breaks the two rules above, on purpose. Glass moves like a drop: it grows out of the thing it belongs to (a panel out of its bar icon, a menu out of the Dock), runs a little past its rest shape and settles in a wobble or two, which takes longer than 300ms. It comes in two sizes, each with its own spring:

- Panels, menus and popups are the compositor's glass. Their geometry rides `LiquidSpring`.
- Controls, and panes that lie on their own window's content (a dropdown's list, a dialog, a tooltip), draw their glass in the shell with the engine of Liquid Glass UI. They ride `GlassSpring`, whose springs, stretch, pull and pouring all come from `shell/Ui/LiquidGlass.js`. Pick one of its `SPRINGS` by what moves (`press`, `drag`, `slide`, `knob`, `value`) rather than writing numbers.

The rules for both:

- Only glass geometry does this: a shape's `grow` from its `originRect`, a group's `merge`, a control's lens or pad, a pane pouring out of its trigger. `LiquidSpring`'s defaults are the house wobble; override them per surface only where a surface needs it, and never write a spring by hand.
- A control's glass follows the finger. A slider's or switch's knob clears into a lens while it is held and carries what is under it; a button swells a little, lights up where it is pressed and is pulled along through a rubber band; a segment's lens slides from choice to choice. Keys that change a value move the knob without opening the lens.
- Everything on the glass keeps every other rule in this file. Text, icons, controls and rows do not overshoot, do not ride the wobble and are done in under 300ms. Nothing is readable outside its glass while the glass is still small.
- The surface is usable at once: the glass is within a tenth of its rest shape in about 200ms and still in about half a second. The far edge runs past by a few percent of its travel, with one or two rebounds, each much smaller than the last.
- The way out does not wobble. It is damped hard, fades as it goes and is gone in 250ms or less.
- A spring at rest runs no clock, and a `ShaderEffectSource` under a lens captures only while the lens is open.
- With animations off the shell publishes no glass geometry and `Style.glassControls` is false, so none of this runs and every control falls back to its flat form.

## Icons

App icons in a layered set are stacks of layers, and `shell/Ui/AppIcon.qml` is the only thing that moves them ([`docs/icons.md`](../../docs/icons.md)). Pass it the state it should show; don't animate an icon's layers or light from outside.

- Hover: the layers lean toward the pointer by how high they lie and the light turns with it. It comes in 160ms, goes in 120ms, and in between follows the pointer as it is.
- Press: the layers lie flat, in 160ms.
- Launching: the light goes round once every 1.2s and the layers lean after it, for as long as the app is on its way; gears turn with it. This is the only loop, and it stops with `launching`.
- Attention (`notice()`): the layers lift once, 180ms up and 260ms back. Never repeated.
- A new theme's colors run over in 250ms in place. A different icon fades in over the old one, which stays until the new one has loaded.
- Live icons (clock, calendar, battery) step to their new state without motion and wake only when it changes.
- With animations off none of it moves; colors and live states still change.

## Patterns already in the shell

Build on these rather than writing a new open/close animation:

- `shell/Ui/KeyboardPanel.qml` - panels grow from 0.97 out of the point on their bar-facing edge nearest the icon they hang from (`growOrigin`), and fade. Switching between two panels in the same bar section morphs one card from the old place and size to the new (`morphFromLastCard`, `bar.popoutCardFor()`); across sections the old card fades and the new one grows in fresh. Content that arrives after opening, like a Wi-Fi scan, grows the card through `drawnHeight` and the card crops the new rows meanwhile.
- `shell/Ui/GlassPopup.qml` - a card on a layer window of its own, so the compositor can put glass behind it: it pours out of a bead on what it belongs to, and without liquid glass grows from 0.97 and fades. `PopupCard` (tray and media popups) and the bar's tooltip are built on it. `OverlayGlass` with `GlassCard` does the same for a card in the middle of a full-screen overlay: keep its window up while `present`, without keyboard or clicks, and give a plugin that is unloaded on closing a `leaving` property, which the shell waits for.
- `shell/Ui/GlassDrop.qml` - a dropdown's list pours out of its trigger, joined by a neck that thins and snaps. The rows fade in once the pane has reached them.
- `shell/Ui/Button.qml` - without glass, a button held down scales to 0.97. The `MouseArea` takes `1 / root.scale`, so only the drawing shrinks and a press near the edge still clicks.
- `shell/plugins/notifications/Service.qml` - one scene clock for the whole deck. A change snapshots where every card is now and retargets from there, so a move interrupted by another never jumps. A Behavior per card would restart from scratch on every retarget.

## Pitfalls

- Never scale from 0. Start at 0.95–0.97 with opacity 0.
- Scaling an item scales its `MouseArea` too; undo it on the hit area, as `Button` does.
- Animating height while content lays out to that height reflows every frame. Size the content to its final height and crop it with `clip` while the frame catches up.
- A `Behavior` that must not run for one particular change (a morph, a keyboard jump) needs its `enabled` condition true before the value changes. A flag set in `onOpenChanged` can be too late, because bindings may update first; use a binding that is already true, like `KeyboardPanel.takingOver`.
- A whole-shell flag that zeroes `Style.duration()` cuts short unrelated animations already running. Keep instant paths local, like `closeToasts(..., instant)`.
