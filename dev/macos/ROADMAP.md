# What comes next for Everest

A ranked list of what would improve Everest most, drawn up on 25 December 2026 for `everest/daily-session` at aa358a7f1. Nine audits went through the running desktop, hidden previews, the source and the branches that were never merged. A second reader then tried to disprove the findings; what did not hold was corrected or left out. Items marked † rest on one audit with its pictures or measurements and were not checked a second time, so confirm them before building.

Effort is counted in agent sessions: **S** is under half a day, **M** one or two sessions, **L** more. **Apply** means `everest apply` is enough, **install** means `everest install` with the password and a new login.

## The order

| Step | What changes | Arrives with |
| --- | --- | --- |
| 1. Hands and search | Command keys edit text, windows reopen as they were, applications hide, search finds what is typed | Apply |
| 2. Nothing gets lost | A question before work is closed, lock times in Settings, a desktop that comes back after a crash | Apply, one part install |
| 3. One look everywhere | Everest's shapes in every theme, its own lock screen and start-up, glass terminals, light and dark by the sun | Apply, one part install |
| 4. One build of the compositor | Truer smoke, windows in one piece, fewer lost frames, Omarchy's compositor fixes | One install for all of it |
| 5. What only Everest has | A drop of glass for running work, notifications by conversation, Keep or Go Back | Apply |
| 6. The foundation | Omarchy's newer changes, a rebuild without a circle, real keys pressed before an apply | Apply |
| 7. A complete system | The empty Settings pages, a shortcut sheet, devices in Control Center, battery | Apply |

## 1. Hands and search

### 1.1 Finish the Command key · S, then M

Super works as Command for copy, paste, windows and applications, but not yet for text. Super+Left and Super+Right jump to a neighbouring window instead of the start or end of the line, Super+Backspace deletes nothing, Super+Shift+T opens the activity monitor instead of the last closed tab, and on a German keyboard Super+minus changes the display's scale instead of zooming the page.

First the rows that need no decision: moving, selecting and deleting text, and zoom. They were written on 3 December and fit today's `default/hypr/macos-keys.lua` almost line by line (`origin/everest/daily-desktop:everest/daily/hypr/everest-keys.lua`, 27d7a3011). Then the missing letters, tab numbers and application launchers, which need the decisions at the end of this page.

Take care: the old table as a whole would overwrite window control, Ask about this window, the agent dialogue and the agent workspace. The rows have to load before the application switcher, since `o.rebind` removes a chord from every submap. A held Option+arrow has to repeat.

### 1.2 Reopen windows where and as large as they were · S

Every application opens in the middle at one size, whatever it had before. A frame memory of about 170 lines exists (086ef79ed) and belongs in a file of its own, such as `default/hypr/macos-frames.lua`.

Take care: carried over unchanged it would remember nothing and say nothing, because it looks for the tag `omarchy-mode-opened`, which is gone before a window shows; `omarchy-mode-floated` is the one that stays. Saved frames have to fit the free area between menu bar and Dock.

### 1.3 Hide an application, and give its name a menu · S, then M

Super+H does nothing, and neither does a click on the bold name in the menu bar. Hide and Hide Others exist (da300c9bf) and still match how the Dock and minimizing work. Then the name pours out a glass card like the green button's menu: New Window, the application's own actions, Hide, Hide Others and Quit, each with its shortcut.

Take care: bringing all windows of an application back belongs in the Dock's `bringForward`, and full-screen windows have to leave their Space first.

### 1.4 Let search understand everyday words · S

Return on "bluetooth" or "wi-fi" opens a terminal that unblocks the radio, "sleep" and "restart" do not lead to Suspend and Reboot, and "do not disturb", "low power" and "dark mode" find nothing. Every page of System Settings should be a result, with rows for those three. `searchTerms` in `shell/plugins/menu/MenuModel.js` already takes words that are searched but not shown.

Two causes are small: descriptions are split at spaces only, so "wi-fi" does not match "Wi-Fi,"; and nested rows never rank above root rows. "Restart" should lead to Reboot only once 2.1 asks before closing work.

### 1.5 Let search find windows, sums, files and settings · S, then M

Open windows and sums first, then files, single settings, what was picked before, and one wrong letter in a longer word. The calculator and the window list of the earlier Spotlight can be carried over (0d73bdec7); the rest of it is a second menu without glass or translations and is better left. `fd` is fast enough without an index.

Take care: `Menu.qml` is Omarchy's file, so each source gets a file of its own and the menu only a hook. Slow results join below without moving the selection.

## 2. Nothing gets lost

### 2.1 Ask before work is closed · M

Log Out, Restart, Shut Down and Ctrl+Alt+Delete ask nothing. Every window gets a moment to close, the cover hides an application's own question, and a terminal closes with whatever runs in it. One glass dialog should come first and name what is open: running terminals, windows that would not close, coding agents at work. `shell/Ui/ConfirmDialog.qml` is the card, and `origin/agent-awake:bin/omarchy-agent-busy` tells whether an agent is working. Asking on Ctrl+Alt+Delete alone is small and can go first.

Take care: count windows, not processes. A shutdown for an empty battery never waits for an answer. `bin/omarchy-system` is Omarchy's, so it gets one hook line.

### 2.2 Lock and screen saver times in System Settings · S

No window offers other times than two and a half and five minutes. A Lock Screen page with two choices, and an end time for Stay Awake. `shell/plugins/services/idle/Service.qml` already follows changed times and reads 0 as never.

### 2.3 Survive a change of display scale · S

A notification with a picture that is loaded while a display changes its scale takes the shell down; it comes back after about a second. The cause is a layer in `shell/plugins/notifications/Toast.qml` that switches with the scale, and `shell/Ui/AppIcon.qml` shows the fix. The line is Omarchy's, so it is worth sending upstream.

### 2.4 Come back as Everest after a compositor crash · M · install

After a crash the watchdog starts Hyprland's safe mode, with a US keyboard and without menu bar and Dock. It should start Everest again, locked if it was locked. `dev/macos/login-boot/session/Hyprland` sees the arguments. A second crash within a few minutes has to lead to the login screen, from the first version on.

## 3. One look everywhere

### 3.1 Everest's shapes in every theme · S †

The thin status symbols, the type scale, the spacing and the borderless controls exist only in the two Everest themes. Under any other theme the shell falls back to Omarchy's. A layer in `mergeShell()` in `shell/Commons/Color.qml`, between the theme and the user's own file, can hold the shapes and leave the colours to the theme. Notification banners name a typeface of their own in `Toast.qml` and should take the shell's.

### 3.2 A lock screen and a start-up of its own · S to M

The lock screen shows a password field and nothing else, and the desktop arrives behind Omarchy's logo. The lock screen gets the clock and date of the login screen, the battery and a Caps Lock hint, in a part that loads apart from the password field so that an error in it can never take the field away. `shell/startup-cover.qml` gets Everest's mark.

### 3.3 Everest's typeface in Files and dialogs · S · install

Files, and the open and save dialogs that come from it, use the terminal's fixed-width font. A font file of Everest's own, named in the session files, changes that inside Everest only. The design asks for Inter, which is not installed so far, so the shell runs on Adwaita Sans.

### 3.4 Glass for terminals, then Files and Plain · S, then M

Terminals can already sit on glass with crisp text, but only through the option that fades every other window too (35a763a95). Separate the two, then let Files and Plain draw their own backgrounds see-through. Only then decide whether the compositor should make a background colour transparent, which is large and would punch holes into pictures and web pages.

### 3.5 Light and dark by the sun, with an accent · M

A light and a dark theme, Auto between them at sunrise and sunset, Night Light on the same clock, an accent colour, and the Clear or Tinted glass that the code has and no window offers. The sun's height is in `shell/plugins/panels/elsewhen/GlobeModel.js`. The accent goes into `bin/omarchy-theme-set` just before the templates are written, so that every application follows.

Take care: a change by itself must keep a chosen wallpaper, skip a theme's intro clip and wait while something is full screen.

## 4. One build of the compositor

Everything here changes the compositor or its plugins, so it belongs in one build, tried in a hidden preview and installed once. 2.4 and 3.3 travel with it.

### 4.1 Smoke that keeps light and shade · M †

Behind dark glass a colourful wallpaper turns into olive and burgundy patches, and its brightest part comes out grey: the smoke's curve is nearly level for everything bright, while colours are kept and strengthened. A neutral density keeps bright brighter than dark at almost the same ceiling for text. The same change belongs in the compositor's patch and in `shell/Ui/shaders/liquid-glass.glsl`. It is a matter of taste, so before and after pictures come first, and text contrast is measured again.

### 4.2 Windows in one piece · M †

A window is two parts today: a strip with the traffic lights, and below it the application with round top corners of its own, so wedges show at both sides. Only the outer corners should be round, and the strip should take the colour of the application's top edge. Chrome needs less: with its own title bar switched on, Everest's strip already steps aside, and only the window buttons and a place to drag the window are missing.

### 4.3 Draw only what can be seen · S †

With several windows on top of each other, the compositor treats ordinary windows as see-through and keeps drawing what lies beneath, and panels and resizing lose frames. `needsLiveBlur` in `everest-liquid-glass.patch` should answer no for a window that is fully opaque. Later, windows that are completely covered can rest as those on another Space do.

### 4.4 A calmer Mission Control · M †

Blur the wallpaper once when it opens instead of for every frame, and turn the band of Spaces into rounded tiles with names and a light ring around the current one.

### 4.5 Windows that fly out of the Dock · M †

A minimized window flies into its icon but comes back without any movement. The same flight in reverse, then for the first window of an application started with a click. Shortcuts stay as quick as they are.

### 4.6 Omarchy's twelve compositor fixes · S

Omarchy's Hyprland carries twelve patches that Everest's does not. They hold the boot picture until the desktop can draw, and fix drags that drop on an empty Space and typing that goes to a closed console. Eleven apply almost as they are, and one needs a line placed by hand. Both plugins have to be rebuilt against the result. Check first that the boot picture has the colours of the current theme; previews can write those of another one, and they should be kept from it.

### 4.7 Count frames before an install · S †

The scenes used for the measurements above, as a script that opens every surface over three windows and reports lost frames against a limit.

## 5. What only Everest has

### 5.1 A drop of glass for running work · M

The middle of the menu bar is empty. A drop should appear there as soon as something runs: a coding agent that is working, waiting or done, a screen recording, a reminder, music. It splits off a second drop for a second activity and pours into a card with one row and one action for each. The bar already draws a capsule around widgets placed there, and `GlassPopup.qml`, `LayerMaterialGroup.qml` and `LiquidSpring.qml` are the parts for the rest.

Take care: Claude Code's hooks are the supported signal, but they change the owner's settings and need a yes; its session files need no setup, but they are internal. An unknown format or a dead process hides the drop and never shows a wrong state. Names stay hidden while the screen is locked or shared.

### 5.2 Notifications by conversation · M

Cards from one application form one pile, whatever they are about, a card that comes while nobody is there is soon gone, and the clock that opens the list gives no sign. One group per conversation, a count beside the clock, and cards that wait while the screen is locked. The Claude app does not pass its conversation id on, so the headline has to do, and its different kinds of card word it differently.

### 5.3 Keep or go back · M

`everest undo` goes one copy back and removes the copy it left, so there is no way forward again, and nothing on the desktop offers it. First the command: `everest keep`, `use` and `list`, more copies kept, and an undo that deletes nothing. Then a card after every apply with what changed, and a page with past versions as pictures from the hidden preview (`dev/macos/look_capture.py`). Last, a key that runs the undo without the shell, because the shell may be the broken part.

### 5.4 Agent keys that open the Claude app · S, after 6.1

Super+Shift+A and its neighbours end in a chooser until a default agent is picked. Omarchy taught `omarchy-agent` to open the desktop app on 23 December (9b867036e), so that half comes with the merge and should not be built twice. Everest adds the question about a window as a plain chat, because text read off the screen must not land in a session that may run commands. Showing every application's own launcher actions in the Dock's menu and in search brings the app's Sessions Waiting for You along.

## 6. The foundation

### 6.1 Take Omarchy's newer changes with its next release · M

A trial merge of the 256 changes leaves ten files in conflict, about 300 lines, most of them added side by side. It brings themed pointers, notification icons found by application name, a camera panel for the keyboard, Wi-Fi that reconnects after a manual join, and the agent link above.

Take care: setting the time zone and turning passwordless sudo on change their form with that release. A small bridge that tries both forms keeps them working on either side, so build it first. `--supervised` of `omarchy-agent` stays in the terminal.

### 6.2 Rebuild without a circle · S, then M

After an update of one of five Hyprland libraries, `everest install` asks for `build-native`, and `build-native` finds nothing to do. It should compare the library versions as `dev/macos/stage_laptop_preview.py` already does, and take a force option. Then `everest rebuild` as one command, offered in the notification that says a rebuild is needed.

### 6.3 Press real keys before an apply · M

Two reviews found 23 faults in window control and screenshots; by count, about eleven would have shown up if the keys had been pressed in a hidden preview. About six scenes with real keys and clicks, run when window, Dock, screenshot or lock files changed. `keyboard.py` and `pointer.py` in `default/computer/omarchy_computer` press them.

Take care: a preview shares the machine's sound and brightness, so both need stand-ins before a test presses those keys.

### 6.4 Tools and documents · S

The login rehearsal, the script that writes the glass patch and the key tool belong in Git. The openings of `dev/macos/README.md` and `laptop-preview.md` still describe an experiment beside the daily desktop, and the front page is Omarchy's: a short README with one picture should say what Everest is.

## 7. A complete system

- **Settings** · M. General, Accessibility, Privacy & Security and Users say Coming soon. Fill them, let search find single settings, and bring text size, rotation and the arrangement of displays into Displays.
- **A sheet of shortcuts** · M, after 1.1. Smoked glass while Command is held, grouped, with the gestures and the names printed on the keys. A short guide on the first sign-in, and what is new after an apply.
- **Control Center** · M †. Tiles that grow into their list of devices, networks or outputs, and music while something plays.
- **Trackpad** · M †. Four fingers for the applications and the desktop, scroll speed, and a page that shows each gesture.
- **Battery** · M †. Save power without a hand and in two steps, the first of which keeps the glass.
- **Updates** · M †. Run inside the Software Update window instead of a terminal.

## Later

Applications that return to their Spaces after login, Spaces with a name and a purpose, an application library, numbered builds, and pointing at a part of the desktop to ask for a change. Each is large, and most rest on something above.

## Decisions to make

1. May Command+1 to 9 pick tabs, with Spaces on Control+1 to 0?
2. May the application launchers move to Super+Ctrl+Shift with their letter?
3. Should the agent keys open the Claude app or an agent in the terminal?
4. Which light theme goes with a dark one such as Tokyo Night, and which accent comes first?
5. Which applications are glass by default?
