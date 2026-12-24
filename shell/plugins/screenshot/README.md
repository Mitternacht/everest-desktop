# Screenshots

The screenshot picker of the macOS desktop profile, on Super+Shift+3, 4 and 5. [The screenshots section](../../../dev/macos/README.md#screenshots) says how it works for the person using it; this is how it is built.

| File | What it does |
| --- | --- |
| `Screenshot.qml` | The controller: phases, options, keys, and what is taken |
| `PickerSurface.qml` | One per display: the still, the crosshair, the frame and the window under the pointer (`everest-screenshot-picker`) |
| `CaptureBar.qml` | The toolbar, its options and the countdown (`everest-screenshot-bar`) |
| `Thumbnail.qml` | The picture in the corner and its menu (`everest-screenshot-thumbnail`); any key puts the menu away |
| `ScreenshotModel.js` | Geometry and options without the shell, tested by `test/shell.d/screenshot-test.sh` |
| `bin/omarchy-everest-screenshot` | Freezes displays with grim, cuts and saves with ImageMagick |
| `default/hypr/macos-screenshots.lua` | Where the windows stand, and the mouse pointer kept out of or in the picture |

Two rules explain most of the code:

- **Nothing of the picker may be in a picture.** Super+Shift+3 and 4 freeze the displays before anything shows. The toolbar works on the live screen, so its shot waits for the compositor's `closelayer` events, and the thumbnail of the shot before goes without its closing motion.
- **The mouse pointer is part of the screen where the compositor draws it in software**, as it may with an NVIDIA card, and grim cannot leave it out then. It is hidden in the compositor until the still is taken. After a click that takes the compositor up to half a second.

A still is an uncompressed picture in `$XDG_RUNTIME_DIR/everest/screenshot`, readable by its owner only and removed after the shot; one that a crash left behind goes with the first still an hour later. The picker ends when the screen locks or the display it is on is unplugged. A window is cut from it with round corners and a shadow; one under other windows brings its own contents (`grim -T`), and its titlebar only where that is in sight. A picture that was only copied stays in `copied` there until the next one, for the thumbnail to open and drag.

Recordings go through `omarchy-capture-screenrecording --target=`, so its audio, notification and menu bar button are the same as from the capture menu.

The options are in `~/.local/state/omarchy/everest/screenshot.json`. The plugin remains dormant unless the profile's window management is loaded, which sets `EVEREST_WINDOW_MANAGEMENT=1` for the shell, or its entry is in the `plugins` array of `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.screenshot" }
```

The chords and scripts use its IPC; `state` answers with the phase, the tool, the options and the last picture:

```bash
omarchy-shell everest.screenshot take selection file
```

```bash
omarchy-shell everest.screenshot take screen clipboard
```

```bash
omarchy-shell everest.screenshot state
```
