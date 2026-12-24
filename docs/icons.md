# Layered icons

Everest's icons are made the way Apple's Icon Composer makes them: an icon is a small stack of flat layers, and everything that looks like material is added when it is drawn. The light on an edge, the shadow a layer throws, the frost of a pane of glass and the tile underneath are never painted into the art. One source therefore gives every appearance, in every theme's colors, as a still picture for other programs and as a live one for the shell.

How icon sets are picked, installed and drawn in general is in [theming.md](theming.md#app-icons). This is what a layered set adds.

## The sets

| Set | Appearance |
| --- | --- |
| `everest` (the default in the Everest profile) | `default` in a light theme, `dark` in a dark one |
| `everest-color` | always `default`: full color with a white mark |
| `everest-dark` | always `dark`: smoked glass, some of what is behind it showing, with the mark lit in its own hue |
| `everest-clear` | `clear`: colorless glass, the mark in white (or near black in a light theme) |
| `everest-tinted` | `tinted`: one color, the theme's accent |

A set is layered when it has a `layers/` directory or a `set.toml`. The sources are all in `icons/everest/layers/`. The other four sets are a `set.toml` of two lines, `base = "everest"` and `appearance = "clear"`, and any set of the user's own can do the same. A set may add its own `layers/*.svg`, which go over the base's icon of the same file name, and a plain `NAME.svg` or `NAME.svg.tpl` in it goes over a layered icon of that name.

## A source

`icons/everest/layers/NAME.svg` is an SVG on a 1024 by 1024 canvas with one to four `<g>` children, the back layer first. The tile fills the middle 896 units; keep the mark inside the middle 620 or so.

On the root:

| Attribute | Meaning |
| --- | --- |
| `data-names` | every icon name apps ask for it by, separated by spaces |
| `data-hue` | the tile's color: `accent`, `red`, `orange`, `yellow`, `green`, `cyan`, `blue`, `magenta`, `pink`, `graphite`, `night`, `paper`, or a brand's own `#hex` |
| `data-context` | `apps` (the default), `places`, `mimetypes`, or `shell` for one only the shell draws, by its file name |
| `data-tile="none"` | it stands free, as a folder does, and is made of its hue |
| `data-bleed` | its layers run on past the tile, which cuts them off |
| `data-live` | something true the shell shows in it: `clock`, `calendar` or `battery` |
| `data-empty-names` | the names it has without the layers marked `data-full`, as the empty Trash |

On a layer:

| Attribute | Meaning |
| --- | --- |
| `data-fill` | its paint. `mark` (the default) is the light mark on the tile, `ink` its dark details, `paper` a white sheet; `deep`, `body` and `bright` are shades of the hue, for an icon without a tile or a pane of glass on one; a hue's name or a `#hex` is that color; `own` keeps the colors in the shapes, for a brand of several |
| `data-glass` | how much shows through it, 0 to 1. What is behind is frosted |
| `data-lift` | how high it lies, about 0 to 2.5: how far its shadow falls and how far it moves when the icon is tilted |
| `data-print` | it is printed on what is below, with no edge and no shadow of its own |
| `data-weight` | how light it is in the one-color appearances, 0 to 1, where its paint would say it wrong |
| `data-part` | a name the shell can move, turn or fill it by |
| `data-full` | only there while the icon is full |

Rules for the art, which are what keep the set one set:

- Flat and opaque. No gradients, shadows, highlights, bevels or outlines; use `data-glass` and `data-lift`.
- Lines carry `stroke-width` and `fill="none"`, and no `stroke`: a line takes the layer's paint like any other shape.
- Frontal, bold and rounded, with few pieces. Look at it at 16 and 24 pixels before anything else.
- A brand keeps its own mark and color. The tile, the grid and the light are ours; redrawing somebody's logo is not.
- Pieces that touch or fit into each other lie at the same height, or nearly, or the icon comes apart when it leans.
- In the one-color appearances the lightest layer of every icon is drawn at full light, so nothing needs a second drawing.

Most brand marks were taken over from Papercraft's shapes: `dev/icons/marks.toml` says which shapes, sizes and colors, and `dev/icons/import-mark` writes the sources from it. A logo that is a single path is taken apart along its own subpaths (`--list` numbers them), so a letter lies over its page and a cut-out shows a pane of glass, with every outline as the brand drew it. Everything else is drawn by hand in the source itself.

## Drawing

`omarchy-theme-set-icons` runs on every theme and icon-set change. For a layered set it calls `omarchy-theme-icon-layers`, which reads the sources and the theme's palette and writes, under `~/.local/state/omarchy/current/`:

- `icons/NAME.svg` - the finished app icons, linked into `~/.local/share/icons/hicolor` as any set's are
- `icon-layers/places/`, `icon-layers/mimetypes/` - finished folders and file types
- `icon-layers/sheets/ICON.svg` - an icon's bare layers side by side, for the shell
- `icon-layers/layers.json` - every icon's paints, glass, lifts and parts in this theme, and which names lead to it

All colors are worked out in OKLCH in the `Palette` class of that command, which is the one place to change how an appearance looks.

In the Everest profile `~/.local/share/icons/Everest/{apps,places,mimetypes}/scalable` are links to those directories, ahead of the packaged `Everest` icon theme, so GTK apps and file dialogs show the same icons. GTK keeps the icons it has loaded until its icon theme changes, so the command sets the theme away and back; a window that draws in between shows other icons for one frame. The `everest-icons` package holds the same art drawn on Everest's own palette, for an account that has not drawn its own yet; `dev/macos/design/render-package-icons.py` writes it.

## In the shell

`Ui/AppIcon.qml` is the one component for an app's icon. Give it `source`, the URL the app library found, or `icon`, the name of one of the set's own icons. `Commons/IconLayers.qml` finds the layered icon behind either.

- A layered icon is drawn live by `IconStack.qml` and `shaders/icon/layers.frag`.
- An app the set has no icon for gets its own picture on the same tile, by `IconPicture.qml` and `shaders/icon/picture.*`. The vertex shader measures the picture: one that is already a tile is cut to ours, and a free shape is laid on a plain one.
- Under a plain set (`papercraft`, `arcade`, `original`) it is an `Image` and nothing more.

The owner passes on what it knows: `hovered` and `pointerX`/`pointerY`, `pressed`, `launching`, `scaled` while something magnifies it, and `notice()` to call for attention. A `HoverHandler` under a `MouseArea` hears nothing, so the icon cannot find out by itself. How it moves is in [`agents/skills/motion.md`](../agents/skills/motion.md#icons).

At rest the drawing is kept in a texture and costs what an image does. On an Iris Xe at 4K and scale 2 a still 48-pixel icon takes about 0.005 ms of GPU time a frame, and one in motion about 0.2 ms.

Shaders are compiled ahead of time. After changing one under `shell/Ui/shaders/icon/`, run `dev/icons/build-shaders` and commit the `.qsb` files with it.

## Where icons are shown

Drawn by `AppIcon`:

| Place | What it does there |
| --- | --- |
| Dock apps | depth and light under the pointer, light travelling round while the app starts, a lift when its badge count goes up |
| Dock apps button | the set's own icon for all apps |
| Dock Downloads | folder whose front leans away from its paper |
| Dock Trash | fills with paper, and opens its lid for a file dragged over it |
| Dock Downloads stack | folders and file types; a picture shows itself |
| App grid, and an app dragged out of it | the selected app has depth |
| Menu and launcher rows | app rows |
| App switcher | the app that is reached has depth |
| Notification banners | the app's icon lifts once as the banner lands; a sender's photo stays a photo |
| Notification centre | the app's icon, and the mountain tile for the desktop's own |
| System Settings sidebar | one icon per pane; the gears turn under the pointer, the battery shows its charge |

The calendar shows the day of the month and the clock the time wherever they appear.

Drawn as finished SVGs, for everything that looks icons up in the icon theme: folders, places and file types in GTK apps and file dialogs, and app icons wherever another program shows them.

Left as they are, and why:

| Place | Why |
| --- | --- |
| Bar status symbols (Wi-Fi, sound, battery) | 16-pixel line symbols that carry a reading. They have their own set in `shell/Ui/assets/status/`, and tiles in the bar would be louder than what they say |
| Places and file types in Files | Omarchy's Files (Folio) draws its own line symbols and looks nothing up in the icon theme. It lives in another repository. Its app icon is ours, and a GTK file manager shows the whole set |
| Tray icons | they belong to the apps that put them there, which change them to tell something |
| Control Center and menu command glyphs | the label on a control, in the color of its text. Apple keeps symbols and app icons apart in the same way |
| The mountain in the bar and in panel headers | a mark, not an app |
| Agent logos in the agents panel | small one-color marks beside text |
| Download progress on an icon | nothing tells the Dock about it: apps report a badge count and no progress |
