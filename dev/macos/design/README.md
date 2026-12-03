# Everest Nocturne

The look direction agreed on 2026-12-03 is Tahoe, recorded with its phased plan in [LOOK-DIRECTION.md](LOOK-DIRECTION.md). Where the two disagree, LOOK-DIRECTION.md wins; the Nocturne notes below describe the current build.

Nocturne is Everest's dark alpine instrument language: graphite glass, glacial light, restrained copper alpenglow, original faceted artwork, and a cinematic mountain landscape. The preferred starting theme is `everest-dark`; `everest` remains its daylight companion. Familiar macOS interaction stays useful—Super as Command, traffic-light controls, Dock, app switching, overview, search, and contextual controls—while the desktop has its own visual identity.

## Visual research and critique

The current [Raycast v2 launch](https://www.raycast.com/blog/the-new-raycast) and [v2 manual](https://manual.raycast.com/new-in-v2) were inspected on 2026-11-02, including the official [application image](https://www.raycast.com/uploads/blog-new-raycast/app.png) and [manual hero](https://fz1sd71lwhbqy6sh.public.blob.vercel-storage.com/raycast/images/app/new-in-v2/mac-newinv2-hero.jpg). The useful observations are a near-neutral dark material, luminous fine edges, dense readable rows, a clear text hierarchy, quiet selection, and contextual keyboard actions. Those images are research references only; their logo, application icons, wallpaper and interface artwork are not bundled.

The first functional appearance relied too strongly on familiar Mac artwork and light chrome. The current direction replaces that visual identity with original mountain imagery, a faceted own-tool icon family, slate folders, semantic documents, neutral graphite surfaces and a glacier/copper palette. The existing tested native architecture, interaction and application behavior remain the base.

The critical second review is material legibility. A thin transparent rectangle over a browser made the browser's controls read as part of Control Center. Nocturne puts the extra optical energy into edges, grazing highlights and finite refraction, while the central control/text field stays strongly diffused. A panel must remain readable over a bright browser and a detailed mountain ridge, not only over a dark empty desktop.

## Source assets and palette

`themes/everest-dark/backgrounds/00-alpenglow.png` is the dark theme's default: layered night ridgelines with an alpenglow rim, drawn as SVG by `render-alpenglow-wallpaper.py` (fixed seed, native 2560×1440) and rastered with grain so the gradients do not band. `themes/everest-dark/backgrounds/00-nocturne.png` is the original generated mountain wallpaper, also used by the daylight companion. It is a generated cinematic landscape, not a documentary photograph. Its native size is 1672×941; it is not labelled as native4K. The exact prompt, tool mode, original generation path, image hash and provenance are saved in `assets/nocturne.prompt.txt` and `assets/nocturne.json`. The old ribbon images are no longer in the active theme background selectors.

Color analysis of the actual wallpaper found deep blue-black/slate families around `#081818`, `#081828`, `#182838`, `#283848`, `#384858`, and `#485868`. Shell surfaces shift those blue shadows toward neutral graphite so blue belongs to the landscape and interaction, rather than tinting every control. Snow/ice inform the foreground and highlight, and the small sunlit ridge informs the restrained warm accent.

| Role | Nocturne | Daylight companion |
| --- | --- | --- |
| Nominal base | `#14191F` | `#E4EAEE` |
| Raised content | `#202832` | `#F4F6F7` |
| Primary text | `#E8EDF1` | `#26323F` |
| Secondary text | `#99A6B1` | `#596874` |
| Action/focus | `#A8CEDF` | `#245F7F` |
| Quiet selection | `#304653` | `#C8DAE4` |
| Alpenglow accent | `#D3AA91` | `#976A4E` |
| Material tint | `#151A21` | `#DAE5EB` |
| Material highlight | `#D9EBF3` | `#FFFFFF` |

Actual source values are in each theme's `colors.toml` and `shell.toml`. Reuse those tokens rather than introducing unrelated blue, gray and accent values in each surface. Copper is a small secondary detail, not an all-screen orange glow. Red/green/yellow remain available for functional status and window controls.

## Native glass contract

Each `shell.toml` supplies a `[glass]` contract for the real native surfaces: `tint`, `highlight`, `panel-alpha`, `dock-top-alpha` and `dock-bottom-alpha`. Initial Nocturne values are panel0.78, Dock top0.64 and Dock bottom0.84. The daylight companion uses0.82,0.70 and0.90. These are composited backing values, not claims of universal material contrast; the final native screenshots decide whether they need adjustment.

- Use a dense, diffused central body with a gentle top/side highlight, subtle inner hairline and grounded shadow. Native blur/refraction provides the optical depth; alpha alone does not.
- A visible icy rim should occupy roughly one logical pixel, with a broader quiet grazing reflection in the first6–10px. Avoid a bright outline of equal strength around all four edges.
- Keep nested control groups quiet. A second glass panel behind every tile creates stacked borders and weak hierarchy.
- Keep diffusion strong enough that background text is unreadable through the content field. Background color and broad shapes may remain visible.
- Opt-in rounded cards bound their requested blur output; the native provider expands sampling support and retains its reusable full-size framebuffers. Dock hover/menu/tooltip and transformed native cases retain conservative fallbacks. No screenshot-per-card technique, idle animation loop or continuously repainted wallpaper is added.
- Press feedback can briefly strengthen a local highlight. Motion should settle; no idle icon bobbing, particle snow or always-running shimmer.

## Geometry and typography

All dimensions are logical pixels; compositor scaling owns physical pixels. Fonts and geometry remain independently controlled.

| Element | Contract |
| --- | --- |
| Type | Sans13 body,12 secondary,11 caption,16 title,20 panel heading,28 display; stronger weight and spacing establish hierarchy |
| Top bar | 28 high, quiet tinted background without a lens or bevel, original peak mark, real application context and essential status |
| Main window | 12 corner radius, thin neutral edge and restrained shadow; one control row per app |
| Compositor titlebar | Approximately34 high;12 control circles,8 gaps,14 left inset; native semantics remain explicit |
| Dock | 48 artwork within64 hit slots,8 outer padding,20 container radius,12 bottom inset; original own-tool art and truthful third-party brands |
| Command palette | Approximately640 wide, direct search focus, compact rows, quiet selected fill, real keyboard actions |
| Context controls | 360 wide,18 outer padding,20 outer radius,16 title, unboxed inner groups and compact real sections; unavailable hardware is honestly disabled |
| Notifications | Approximately360 wide, real title/time/body/actions,12–16 padding and reachable history |
| Overview | Quiet workspace strip around128 high, useful live window area and readable application labels; tested direct gesture ownership remains intact |

The motion profile and its measured limits are documented separately in `../motion/README.md`. Reduced motion remains user-owned; the toolkit generator does not force GTK animations on.

## Original icon package

The shell bundles its own mountain mark in `shell/Ui/assets`, with light and dark palettes and the artwork license. `MountainMark.qml` resolves those files directly, so the menu, command header and Controls heading do not depend on icon-theme activation completing at first login. Other configured menu icons still resolve through the user's selected icon theme.

`packages/everest-icons/artwork/` contains23 original code-native SVG assets under MIT. They use a clipped summit/fold motif, glacier highlights, slate material and a restrained warm detail. Assets include the peak mark, Files, Terminal, Calculator, Notes, Settings, nine folder/trash variants and eight document/media/code/archive/PDF variants. SVG gradients are static; no raster filters or animation are required.

The `everest-icons` package installs the actual icon theme `Everest`, with real desktop application aliases, Places aliases, and MIME aliases. Both theme `icons.theme` files and toolkit settings select `Everest`. The theme inherits `Adwaita,hicolor`; Chromium and other third-party identities remain the upstream installed artwork. It does not provide a Finder face or repaint third-party app logos into an invented Everest brand. The shell's selected-theme icon lookup must traverse inherited directories and symlinked app directories correctly, preferring appropriate scalable art over tiny symbolic assets.

Package release2 also covers the profile's `omacalc` and `omawrite` icon names, so its Calculator and Notes pins use the original artwork rather than inherited stock tool icons.

The menu mark source is `packages/everest-icons/artwork/everest-peak.svg`, installed as `everest-peak`. Original artwork is the canonical source; flat source links alongside the PKGBUILD satisfy makepkg's basename-based local source discovery. Source package creation dereferences those links into reproducible files.

## GTK integration and package provenance

The GTK engine is derived from pinned [MacTahoe source](https://github.com/vinceliuice/MacTahoe-gtk-theme) commit `1e45e19f510edb8cde18fa84d6cd5319f60b086b`, whose inspected COPYING is MIT and credits WhiteSur Developers. The recipe compiles only GTK3/GTK4 styles directly; it never runs the upstream installers/tweaks, installs a theme-switcher app, changes GNOME Shell, or modifies Firefox.

GTK package release3 applies first-party alpine color and metric variables through `everest-tokens.py`: graphite/light slate content, glacial selection with appropriate text contrast, Sans typography,44px headerbar,12px window corner,8px controls and restrained menu/popover radii. This keeps reusable toolkit mechanics while aligning real Files/dialogs to Everest's own surfaces and iconography. Content is opaque. The shell owns behind-window optical material and its GPU budget.

The pinned source no longer ships bitmap sidebar states and a legacy Documents thumbnail frame still referenced by its GTK3 stylesheet. The recipe selects its normal rounded CSS sidebar state branch and uses a neutral CSS thumbnail border. Re-audit every compiled stylesheet's file URLs after each package change. Source hashes are pinned for both the upstream archive and local token helper.

## Automatic appearance policy

`render-toolkit-profile.py DESTINATION` defaults to dark and renders only a new/empty staging directory. Explicit `--mode light` remains supported. Merge its `.config` leaves into the backed-up dedicated preview profile. Its `apply-toolkit` selects the matching theme with `OMARCHY_THEME_WAIT=1`, waiting for the normal serialized retint so a second settings writer cannot race it.

The data-only `.config/omarchy/everest-toolkit` marker opts only that profile into `omarchy-theme-set-gnome`. Exact selected names `everest` and `everest-dark` choose the trusted installed `Everest-Light` and `Everest-Dark` GTK styles. The policy does not execute theme code or accept arbitrary import paths. Profiles without the marker retain stock behavior. Another theme in this profile removes only the managed CSS block and resumes stock Adwaita policy.

GTK4.20+ supplies a stable pair of `@media (prefers-color-scheme: light/dark)` imports. GTK binds its user CSS provider's media scheme to GtkSettings, and libadwaita updates that setting when appearance changes. This allows an app launched with the adaptive sheet to switch day/night without polling or reopening. Old processes that loaded the original fixed import need one restart at the integration upgrade. Private resource URIs honor `OMARCHY_MACOS_PREFIX`. See [GTK media queries](https://docs.gtk.org/gtk4/css-properties.html), [CssProvider scheme property](https://docs.gtk.org/gtk4/property.CssProvider.prefers-color-scheme.html), [GtkSettings binding](https://github.com/GNOME/gtk/blob/4.24.1/gtk/gtksettings.c), and [libadwaita appearance policy](https://gnome.pages.gitlab.gnome.org/libadwaita/doc/1-latest/styles-and-appearance.html).

Keep `QT_QPA_PLATFORMTHEME=gtk3` for supported native Qt integration, then verify representative Qt applications. Custom-painted applications still need their own supported appearance choices. Fresh Chromium preview data uses `browser.custom_chrome_frame=false` to select its native/system frame and leave one functional compositor control row; never replace an existing Preferences document with the minimal fresh seed. Files/Nautilus keeps its native GTK headerbar and the verified per-app `hyprbars:no_bar` suppression rule. Native GTK minimize support/capability bridging must remain covered by functional tests. Do not globally disable GTK CSD.

## Acceptance

A source preview sheet is useful for artwork QA, not proof of desktop completion. Inspect the actual branch running in the isolated guest:

- Show Nocturne with real Files and browser content, the original mountain wallpaper, meaningful active-app context and the installed original folder/tool artwork.
- Open context controls over a detailed ridge and a bright browser. Check text contrast, edge optics, enabled/disabled state, clipping, focus and real subpanel navigation. Background browser text must not read as foreground content.
- Switch a running Files window Nocturne→daylight→Nocturne; confirm palette and actual folder/document icons, then compare a freshly launched dialog.
- Confirm one window-control row, working close/minimize/fullscreen behavior, correct Dock restoration and the selected Super shortcuts.
- Exercise palette search, app switching, overview gesture commit/reversal/cancel and notification history without changing the tested native ownership.
- Record short motion and review frames for blank surfaces, duplicated text, stale input focus and jumps. Measure with capture stopped for timing/idle evidence, and keep VM measurements distinct from physical laptop performance claims.

The final minimal pass keeps optical depth on floating cards and the Dock. The reserved top bar is a flat translucent tint, with no native blur or optical geometry. Context controls use one small title, no repeated brand eyebrow, transparent group backgrounds, focus-only inner borders and softer grazing highlights. The same live Files process/window was verified across light/dark appearance changes; it did not need reopening.
