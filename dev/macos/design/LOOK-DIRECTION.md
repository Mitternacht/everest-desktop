# Everest look direction: Tahoe

Agreed with the user on 2026-12-03, after their first login to Everest on their own laptop (Alienware x15, eDP-2 2560×1440 at scale 1.6). It replaces the Nocturne direction in [README.md](README.md) wherever the two disagree. Nothing in this plan is built yet; each phase starts only on the user's go.

The comparison that led here is the private page [Everest Look Review](https://claude.ai/artifact/NbPTramcDdGUiGPaR1bc2t). It shows Apple's macOS Tahoe 26 and Everest side by side, surface by surface, with three mockup directions. Everest screenshots are in `work/look-review/` (taken read-only with `grim` on the live session); Apple references are Apple Newsroom images in `work/look-review/apple-ref/`.

## What the user said

In their words, Everest's glass looks "so 2D, so flat, so not polished", "too Linuxy" and "cartoonish", without Apple's "crispness", "classiness" and "glassiness". It is not only the glass but how the whole desktop feels.

## The choices

| Question | Choice |
| --- | --- |
| Direction | **A · Tahoe**: Liquid Glass as Apple does it. Clear glass, lensing edges, controls floating as separate pieces, a transparent menu bar, large concentric corners |
| Glass | **Clear by default**, with a **Tinted** setting (more opaque, for legibility), as in macOS 26.1 |
| Appearance | **Follow the time of day**: light by day, dark after sunset, switching live |
| Wallpaper | **Dynamic alpine**: the mountain scene changes with the time of day |
| Icons | **One squircle grid for every app**, third-party icons included, with shared light |
| Font | **Inter tuned to Apple's sizes, weights and tracking** (shippable; SF Pro's license limits it to Apple platforms) |
| Menu bar | Fully transparent, with app menus (follows Tahoe) |
| Window corners | Large and concentric (follows Tahoe) |
| Accent colour | **User-picked in Settings**, like macOS, with system blue as the default |

The choices are also stored in the review page's database (`review/choices`).

## Diagnosis: why Everest reads flat today

These were found on the live session and hold regardless of direction. The phases below fix each one.

1. **Outlines instead of light.** Every floating surface gets an equal bright rim all round. `shell/Ui/GlassRim.qml` draws a 1px border at 16% white on every side, on top of the compositor's own rim. Equal outlines are what stickers and cartoons use. Apple lights the edge from one side (bright top and lit corner, fading down the sides, a faint return opposite) and puts a dark hairline outside.
2. **Dark tint over dark, and no luminosity.** Glass stacks two dark tints, the compositor's acrylic tint (`rgba(0c0d1259)`, 35%) and the shell's fill (`[glass] panel-alpha = 0.22`), about half black together, at brightness 1.0. The compositor's light model is there (`acrylicfinish.frag`, a fixed `LIGHT_DIRECTION` with fresnel and specular), but its highlights are weak (0.045–0.13) and are buried under the shell's paint.
3. **A wallpaper that gives the glass nothing.** `00-nocturne.png` is a near-black night scene, and it is only 1672×941, upscaled to 2560×1440, so the backdrop itself is soft.
4. **No depth stacking.** Floating cards have no shadow of their own; windows have one Hyprland shadow (`range 34`, `#00000088`) that barely shows on the dark wallpaper.
5. **Glass inside glass.** Control Center is one dark panel filled with opaque grey tiles (`foreground` at 6.5% with 8% borders in `ControlCenter.qml` and `SliderCard.qml`). Tahoe has no panel there; each control is its own piece of glass.
6. **Type that shouts.** Heavy bold titles, large headings, UPPERCASE section labels ("POWER PROFILE"), default tracking.
7. **An icon zoo.** Circles, bare glyphs, document shapes and squares with different lighting side by side in the Dock, the Apps grid and Spotlight.
8. **Double chrome and soft lines.** The compositor title strip sits above apps' own toolbars (Claude, Chromium). At scale 1.6 a 1px logical line lands between physical pixels and goes soft.

## The Tahoe language for Everest

What "Tahoe" means here, surface by surface. Numbers are logical pixels at scale 1 and are starting points, to be judged on the laptop against the Apple references, not final.

- **Material.** Floating controls and navigation are glass; content stays solid. Two variants per card, as Apple has: *regular* (blur plus luminosity and saturation; sidebars, menus, popovers, notifications) and *clear* (highly translucent, lensing rim, a dimming layer of up to 35% only over bright content; Dock, Control Center pieces, toolbar capsules, Spotlight). Glass has no colour of its own and takes it from what is behind it.
- **Light.** One light from the upper left. The edge highlight is about one physical pixel wide on the lit edges, brightest on the top edge and the lit corner, fading down the sides, with a faint return on the far corner. A dark hairline (one physical pixel, about 35–45% black) sits outside. No shell-drawn rim.
- **Lens.** Edges bend what is behind them like a thick slab; the middle stays calm. Bigger pieces of glass bend more and cast deeper shadows.
- **Depth.** Two shadows on everything that floats: a wide soft one and a tight contact one. Shadows under glass grow stronger over busy content. Active windows cast deeper shadows than inactive ones.
- **Shapes.** Concentric corners: inner radius = outer radius − padding. Controls are capsules or circles. Windows with toolbars get a larger radius (start at 22–26) than windows with only a titlebar (start at 16).
- **Menu bar.** No bar. White text with a soft legibility shadow on the wallpaper (dark text over a light wallpaper), bold app name, then app menus, then thin, regular-weight status symbols, date and time. Height 28 at scale 1.6 until measured otherwise.
- **Dock.** A thin, clear shelf (radius about 24) that stays put; windows end above it. Every icon on one squircle grid with one light. A hairline separator and small running dots.
- **Control Center.** No backing panel: Wi-Fi, Bluetooth, Focus, Now Playing, Display and Sound as separate glass capsules, circles and bars. Active toggles are solid white circles with an accent-tinted glyph.
- **Spotlight.** One wide glass panel (radius about 26), large light search text (about 22), a hairline under the field, 32px full-colour icons, two-line rows (title plus where it comes from), a quiet glass selection.
- **Notifications.** Glass banners and Notification Center cards with the app icon, a 13 semibold title, 13 regular body text and the time on the right; widgets are glass with title-case labels.
- **Windows.** Traffic lights live inside the app's toolbar or sidebar. A separate title strip appears only for apps with no toolbar of their own, as on a Mac (Terminal, for example), and then as a glass titlebar with a centred 13 semibold title.
- **Mission Control.** Windows spread over the dimmed, blurred desktop; the Spaces bar is small rounded thumbnails with names that expands when the pointer reaches the top, never a full-width grey band.
- **Type.** Inter (variable, with its display optical size above 20) set to Apple's macOS scale: 26 large title, 22 title, 17 and 15 smaller titles, 13 body and headline, 12 callout, 11 subheadline, 10 footnote and caption. Semibold for emphasis, never heavy bold; title case, never UPPERCASE labels. Tracking follows Inter's own dynamic metrics (tracking = −0.0223 + 0.185·e^(−0.1745·size) em: about −0.003 em at 13, −0.013 em at 17, −0.020 em at 26), because Apple's SF Pro values do not carry over to Inter's wider metrics.
- **Icons.** Every icon Everest draws (Dock, Apps grid, switcher, Spotlight, notifications) is masked to one squircle with a shared top light and a faint inner glass edge. Icons that are not square tiles sit on a neutral squircle backplate, as macOS 26 does for legacy icons. Everest's own icons are redrawn as layered squircles in default, dark, clear and tinted appearances.
- **Colour.** Apple-neutral surfaces: content `#FFFFFF` / `#F5F5F7` by day, `#1E1E1E` / `#2A2A2C` at night; secondary text as vibrancy levels (primary, secondary, tertiary), not fixed greys. One accent colour chosen by the user, system blue by default.
- **Pixels.** Every hairline and rim is drawn in whole physical pixels: at scale 1.6 one physical pixel is 0.625 logical, and edges snap to that grid.

### What Tahoe cannot mean on Linux

Inside third-party apps the toolbars, sidebars and scroll edges are drawn by the app. The compositor cannot turn a GTK, Chromium or Electron toolbar into Liquid Glass. The Tahoe language applies in full to everything Everest draws: menu bar, Dock, Control Center, Spotlight, Notification Center, banners, the app switcher, menus, popovers, Mission Control, window chrome and the Settings app. Inside apps it is approximated through the Everest GTK theme (radii, neutral surfaces, headerbar with traffic lights) and per-app chrome rules. Clear glass also costs GPU time; Low Power Mode and the Tinted setting turn the lens and clarity down.

## Phased plan

Each phase ends the same way: restage the laptop bundle, the user installs it with one `sudo` step and logs in again, then `grim` shots of every surface go next to the Apple references on the review page for the user's verdict. A phase counts as done only after that verdict. Opus reviews every Sonnet result (diff, focused tests, screenshots in a nested preview or on the laptop) before it is merged into `everest/full-stack`.

### Phase 0 · Look lab (Sonnet)

So every later change is judged the same way.

- A script that opens the same scene in `dev/macos/nested-preview --hidden` (Files window, Control Center, Spotlight, a notification, the Dock, Mission Control) over a fixed set of wallpapers (night, day, bright browser) and writes one contact sheet per surface. Same scene on the laptop through Everest's actions, read-only `grim`.
- A short acceptance list per surface, taken from "The Tahoe language" above.

### Phase 1 · Stop painting over the glass (Sonnet; no compositor rebuild)

Shell, theme and Lua only, so the user sees a difference after one install.

- Remove the equal rim: `GlassRim.qml` drops its all-round borders and keeps only what the compositor does not draw; the compositor's directional highlight and a one-physical-pixel dark hairline take over (a `Style.hairline` helper that snaps to the device pixel grid).
- Lower the stacked tints: the shell's panel fills go to near zero on clear cards; acrylic `tint`, `vibrancy` and `brightness` in `default/hypr/macos-materials.lua` move to clear Tahoe values (dark and light sets); Control Center, Spotlight, menus and notifications switch from grey fills to glass.
- Transparent menu bar (`bar.background`) with the legibility shadow; a thin, regular-weight status icon set in one family.
- Typography: Apple's scale, semibold instead of bold, title-case labels, Inter's dynamic tracking, Inter variable with optical sizes (installed from the OFL `inter-font` package).
- Two-layer soft shadows under floating shell cards, drawn by the shell (Qt `RectangularShadow`), until the compositor takes over in phase 2.
- Dock stays visible and windows end above it (open gap).
- Interim wallpaper: a brighter alpine scene at native 2560×1440 or larger, so the glass has light to work with before the dynamic set exists.

### Phase 2 · Light, lens and depth in the compositor (Opus, native)

A new Hyprland release, `0.57.2-1.4`, built with `dev/macos/build-native` and checked in the nested preview first. The work happens in the dev tree `work/src/hyprland-0.57.2-everest` and lands as new or extended patches beside `everest-glass.patch` and `everest-glass-lens.patch`.

- **Light model.** Light direction, rim width (in physical pixels), highlight strength, the far-corner return and the outer dark hairline become `decoration.blur.acrylic.*` settings instead of constants in `acrylicfinish.frag`; the highlight becomes the main edge treatment, clearly visible on dark and light backdrops.
- **Several shapes per layer.** `everest:material_shape` allows one card per layer namespace and output today. Tahoe's Control Center is a dozen separate pieces of glass, so a layer needs a bounded list of rounded rectangles (with per-card regular or clear). This is the prerequisite for phase 3.
- **Thickness from size.** Lens depth (`refraction`, `bulb`) scales with each card's smaller side, so large panels bend more than small buttons.
- **Two-layer window shadows.** An ambient plus a key shadow, with active and inactive strengths, and a squircle corner profile matching the shell's.
- **Card shadows.** The compositor draws the two-layer shadow for registered cards, replacing the phase 1 shell shadows.
- **Clear and Tinted.** One switch that moves every card between Apple's clear and tinted settings, settable live through `hyprctl eval`.
- Budget checks: frame time with the Dock, Control Center and Spotlight open over a moving video, on the laptop's real GPU.

### Phase 3 · Everest's surfaces reshaped (Sonnet; needs phase 2's multi-shape API)

- **Control Center** as floating pieces with no panel: capsules, circles, glass sliders, white "on" circles, Now Playing.
- **Spotlight** (`shell/plugins/menu`) in Tahoe's layout: big search text, 32px icons, two-line rows, hairline, glass selection.
- **Notifications and Notification Center**: glass banners and cards with app icons, Apple's type, glass widgets with title-case labels.
- **Dock**: thin clear shelf, hairline separator, running dots; **app switcher**, **window menu**, **menus, popovers and tooltips** in the same material.
- **Icon squircle**: one QML component that masks any app icon to the squircle, adds the shared light and inner edge, and puts non-square icons on a backplate; used by the Dock, Apps grid, switcher, Spotlight and notifications.
- **Everest icons redrawn** (`icons/everest/layers`, drawn by `omarchy-theme-icon-layers`; the `everest-icons` package takes its art from there) as layered squircles in default, dark, clear and tinted appearances. Opus reviews the artwork against the Apple references before it ships.

### Phase 4 · Window chrome (Opus for the native plugins, Sonnet for rules and theme)

- **Traffic lights in the toolbar row.** GTK and libadwaita apps: the Everest GTK theme puts traffic-light window buttons at the left of the headerbar and the compositor strip is suppressed (as Files already does). Chromium: its own tab strip with the GTK button layout, one row (`browser.custom_chrome_frame` and the button layout), compositor strip suppressed. Electron apps such as Claude: investigate Electron's window-controls overlay on Linux; failing that, a titlebars-plugin "overlay" mode that draws the lights over the app's own toolbar with a per-app inset, for apps that leave room. Apps with no toolbar keep a Tahoe glass titlebar.
- **Titlebars plugin** (`titlebars-0.57`): Tahoe titlebar look (glass, centred 13 semibold title, traffic lights with Apple's hover glyphs), and the overlay mode above.
- **Window corners**: larger radius for windows with toolbars, matched in the GTK theme so client and compositor corners agree.
- **Mission Control** (`hymission-0.57`): replace the full-width grey strip with the small Spaces bar that expands at the top edge; rounded window previews with soft shadows over the dimmed desktop.

### Phase 5 · A living desktop (Sonnet for scheduling, art and Settings; Opus for adaptive glass)

- **Appearance by time of day**: switch between the `everest` and `everest-dark` themes at sunrise and sunset (location from the weather service if allowed, fixed times otherwise), live, with GTK following through its media-query import, and compositor glass switching between its light and dark sets.
- **Dynamic alpine wallpaper**: a set of alpine scenes for dawn, day, dusk and night at native resolution (2560×1440 or higher), crossfaded by the background plugin on the same schedule. The art needs the user's approval before it ships.
- **Settings > Appearance**: Light, Dark or Auto; Glass: Clear or Tinted; Accent colour row (multicolour, blue, purple, pink, red, orange, yellow, green, graphite), wired to the shell tokens and the GTK theme; Wallpaper: Dynamic alpine.
- **Adaptive glass** (Opus): the compositor measures each card's backdrop brightness (downsampled, only on damage) and reports it over the event socket, so the shell flips that card's text between light and dark with hysteresis, and shadows under glass strengthen over busy content.
- **Materialize**: glass appears by ramping its lens strength rather than fading opacity, within the motion rules in `../motion/README.md`.

### Phase 6 · App menus in the menu bar (separate functional track)

Tahoe's menu bar needs real app menus next to the bold app name. Global menus exist on Linux only for some toolkits (DBusMenu for Qt and GTK3, nothing for GTK4 and libadwaita). The plan for this is its own piece of work: Everest standard menus (File, Edit, View, Window, Help) wired to Everest's actions and Command shortcuts for every app, plus DBusMenu where an app exports one.

## Who builds what

| Work | Model |
| --- | --- |
| Shader light model, multi-shape material API, lens thickness, window and card shadows, Clear/Tinted switch, adaptive backdrop measurement | Opus (native compositor) |
| Titlebars plugin overlay mode and Tahoe titlebar; Hymission Spaces bar | Opus (native plugins) |
| Phase 0 look lab; phase 1 shell, theme and Lua; phase 3 surfaces, icon squircle and icon redraw; phase 4 GTK theme and per-app rules; phase 5 scheduling, wallpapers, Settings | Sonnet, each result reviewed by Opus before it counts as done |
| Art direction for icons and wallpapers; the verdict after each phase | The user, from shots on their real screen |
