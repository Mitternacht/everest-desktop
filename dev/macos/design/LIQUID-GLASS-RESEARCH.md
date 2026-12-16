# Liquid Glass for Everest: research, measurements and proof

Research for phase 2 of [LOOK-DIRECTION.md](LOOK-DIRECTION.md) ("compositor light and lens with multi-shape cards"), 2026-12-04. Branch `everest/liquid-glass`. Nothing here is installed; the prototype ran only in the nested preview and an offscreen GPU bench. The illustrated version of this report, with the screenshots and charts, is the private page https://claude.ai/artifact/LnJyRunN7ofMwD2ZA7xxRC.

## Recommendation

Rebuild Everest glass as **one cheap lens pass per glass group over a shared, reduced-resolution backdrop that is cached while nothing behind it changes**, and give the shell **shape groups** so glass can move, merge and split. This is the same structure Apple describes for its own material (glass is rendered per container, shapes in a container share one sampling pass, and glass never samples other glass), and it is what the best open reimplementations converge on.

Measured on this laptop's Intel Iris Xe at 2560x1440:

- The prototype draws the Dock, Control Center, a menu and a banner in **0.31 ms** of GPU time where today's pipeline needs **1.45 ms** (bench, GPU at full clock). With the backdrop cached it is **0.13 ms**.
- In the real compositor (nested preview, same scripted load), today's glass costs **4.75 ms per frame** with the Dock, Control Center and a menu open over a scrolling window, more than the whole 4.17 ms frame at 240 Hz. The prototype costs **2.4 ms**. The remaining in-situ gap to the bench is per-pass overhead and low GPU clocks, which the shared and cached backdrop (phase 2 below) removes.
- An empty notifications layer is blurred at full size (1016x1440 px) on every frame where anything behind it changes, at about **2.1 ms per frame** in situ, on either pipeline. Fixing that is the cheapest win available.
- Two glass shapes morphing into each other cost **0.09-0.12 ms** per frame with the backdrop cached.

## 1. How Apple's Liquid Glass works

Sources: WWDC25 sessions 219 "Meet Liquid Glass", 356 "Get to know the new design system", 323 "Build a SwiftUI app with the new design" and 310 "Build an AppKit app with the new design"; the HIG Materials page; the SwiftUI `Glass` / `GlassEffectContainer` and AppKit `NSGlassEffectView` docs; Apple Newsroom (June 2025). Apple publishes no formulas; the "likely computed" column is inference, checked against Apple's own screenshots in `work/look-review/apple-ref/`. No Apple patent on the material could be verified by number, so none is cited.

| Ingredient | What Apple says | What it likely is |
| --- | --- | --- |
| Lensing | The defining trait: the material bends and concentrates light like a transparent object, where older materials scattered it. Elements appear and disappear by modulating lensing, not by fading. Expanded elements (a menu from a button) look thicker: stronger lensing, deeper shadow. | A bezel band along the shape's edge, driven by the shape's SDF, where the backdrop is displaced; the flat interior shows the backdrop almost undistorted. Bezel width and displacement scale with "thickness". |
| Backdrop | Regular glass blurs and adjusts luminosity for legibility and is used for most system UI (menus, sidebars, popovers, alerts). Clear glass is highly translucent and only for media-rich backgrounds, with a 35% dimming layer when the content is bright. The two are not mixed. | Regular: a strong frost with saturation and brightness adjustment. Clear: little or no blur plus the lens. Glass samples a region larger than its shape (to refract light from just outside it). |
| Light | Highlights come from environment lights, follow the geometry and move with interaction (and with device motion on iOS). | A thin specular line on the rim, brightest where the edge faces the light and again, fainter, on the opposite edge (light leaving the glass); a soft Fresnel glow across the steep bezel. Apple's Control Center pills show both: bright upper-left and lower-right arcs, faint in between, and a luminous band inside the edge. |
| Adaptivity | Each layer adapts continuously to what is below: shadows get stronger over text, tint and dynamic range shift. Small elements flip between light and dark; large ones adapt but do not flip. Unfocused windows recede. | Per-element backdrop luminance (from a tiny blurred level) drives dimming, shadow strength and, for small elements, a light/dark flip with hysteresis. |
| Merging and morphing | `GlassEffectContainer` combines shapes into one that can morph; `spacing` sets how close shapes must be to blend; `glassEffectID` morphs one view into another; grouped shapes share one sampling pass; glass cannot sample other glass. | A smooth-minimum union of the shapes' SDFs, one lens and one backdrop for the group. |
| Interaction | Interactive glass scales, bounces and lights up from the touch point, gel-like. | A pointer-centred brightness term and spring-driven shape changes. |
| Dispersion | Not mentioned. | At most a faint colour split on the rim. |
| Accessibility | Reduce Transparency makes glass frostier; Increase Contrast makes it black or white with a border. macOS 26.1 added Clear (default) vs Tinted. | A "solidity" scalar on the material parameters, plus an outline mode. |
| Shapes | Fixed, capsule and concentric shapes; windows have larger, concentric corners. No numeric radii are published. | Measure from screenshots. |

**What makes it glass rather than blur plus tint**, in order of weight: the edge lens; the lit rim (directional, two-sided) and Fresnel glow; a backdrop that stays luminous rather than tinted dark; adaptive dimming and shadow; thickness cues (bezel width, shadow depth); merging; interaction light.

## 2. Why Everest's glass reads flat

- **The backdrop is erased before the lens sees it.** Today's acrylic blurs with dual Kawase at size 9 over 3 passes (a sampling reach of 126 px), so the lens bends a featureless gradient and nothing visibly refracts.
- **The rim is too narrow to show.** The glass-edge rim is capped at an eighth of the short side with at most 1.1 px of bend per rim pixel: about 14 px and 15 px on the Dock, applied to that blurred image.
- **The light reads as an outline.** A thin line all round, where Apple's is strong on two opposite arcs with a glow inside the edge.
- **Dark tint and strong dimming** (up to 0.9 toward #0c0d12) keep the glass from glowing; Apple's dark-mode glass stays luminous.
- **Opaque tiles inside glass.** Control Center's modules are grey tiles on one glass card; Apple's modules are each glass.
- **No shadow, no motion, no merging.** One shape per layer namespace and no way to morph.
- The lens samples outward from the edge; a convex glass edge (and most reimplementations) samples inward, magnifying the edge. A minor point next to the others.

## 3. Open implementations

| Project | Licence | What it gets right | How | Cost | Use |
| --- | --- | --- | --- | --- | --- |
| Kyant0/AndroidLiquidGlass (Backdrop module) | Apache-2.0 | Clean interior, thin rim lens, dispersion, directional rim | Rounded-rect SDF with analytic gradient (gradient radius 1.5 r avoids corner creases); quarter-circle displacement `(1 - sqrt(1 - t^2)) * amount`; early-out in the interior | 1 fetch per pixel, 7 in the rim with dispersion; blur is separate | **Copyable** with attribution |
| whynotmake-it/flutter_liquid_glass `liquid_glass_renderer` | Apache-2.0 (+ IQ MIT) | Most complete: shapes merge like liquid; claims match with Apple within about half a point | Geometry pass only when shapes change (low-res matte); polynomial smooth-min with blended gradients; bevel clamped to half the short side; 3-tap dispersion skipped under a quarter pixel | 1 matte + 1-3 backdrop fetches; their own measurements say the backdrop capture is the unit of cost and siblings should share one | **Copyable** |
| hyprnux/hyprglass (local clone `work/src/hyprglass`) | BSD-3-Clause | Thick-glass look; `pomme` preset closest to Apple in the earlier comparison | Crease-free bevel SDF; soft exponential edge refraction or a Snell lens mode; Schlick Fresnel; per-channel IOR dispersion; background cache and damage observer | Separable Gaussian blur (2 passes per iteration), finish with 1-4 fetches | **Copyable** (bevel SDF, caching ideas) |
| Hyprland 0.57.2 upstream acrylic | BSD-3-Clause | Bulb refraction, Fresnel, specular | Full-resolution Kawase chain per element, then a finish with an 8-step bisection for optical depth | What Everest uses today; see measurements | Base of our patches |
| shuding/liquid-glass, rdev/liquid-glass-react | MIT | Convincing edge bulge in Chromium | CPU-baked displacement map + `feDisplacementMap` | Map rebuilt on every size change | Idea only (baking duplicates the SDF) |
| kube.io "Liquid Glass in the Browser" | No licence, no code | Best physical derivation (Snell, convex squircle profile) | Displacement from Snell's law over `(1 - (1 - x)^4)^(1/4)` | Baked map | Formulas only |
| KWin blur, Better Blur, Blur My Shell, liquid-de KWin demo | GPL-2.0+/GPL-3.0 | Dual Kawase; static (cached) wallpaper blur; refraction | | | **Ideas only** |
| Shadertoy shaders (WftXD2, wccSDf, 3cdXDX) | CC BY-NC-SA by default | | | | **Ideas only** |
| spacedouut/liquid-glass | No licence; claims to transcribe Apple's binary shaders | | | | **Do not use** |

Techniques: dual Kawase (Bjørge, ARM, SIGGRAPH 2015 "Bandwidth-Efficient Rendering"; 5 taps down, 8 up), Inigo Quilez's rounded-box SDF and smooth minimum (MIT per his site), Schlick's Fresnel approximation, screen-space refraction with clamped or padded sampling.

**Ranked approaches for Everest:**

1. SDF bezel lens in one pass per glass group, reading a reduced-resolution backdrop pyramid (this proof). Best look per cost; morphs for free.
2. Shared and cached backdrop: one pyramid per output per frame for all glass above windows, reused while nothing behind it changes. The single largest saving once 1 is in place.
3. Physical Snell profile (kube.io, Blur My Shell, hyprglass, today's `everestLens`). Slightly more physical; can be baked to a 1D lookup texture. Not needed for the look.
4. Today's full-resolution Kawase plus finish per card. Rejected: about five times the cost of 1 at full clock.
5. Baked displacement maps (SVG approaches). Rejected: memory per size, no cheap morphing.

## 4. Hardware and budget

- `lspci`: Intel Alder Lake-P GT2 Iris Xe (8086:46a6, i915) and NVIDIA GA104M RTX 3070 Ti Laptop (10de:24e0). The panel eDP-2 hangs off the Intel card (card2), and the live Hyprland's DRM clients are all on 0000:00:02.0: **the compositor renders on the Iris Xe**. The NVIDIA GPU is idle for the desktop.
- 2560x1440 at 240 Hz, scale 1.6: **4.17 ms per frame**. On the Iris Xe one full-screen 2560x1440 textured pass costs **0.24 ms**, so a frame holds about 17 full-screen passes of everything.
- The Iris Xe shares memory bandwidth with the CPU; full-resolution passes are the cost to avoid.

## 5. Measurements

Two independent methods, both GPU timers (`GL_TIME_ELAPSED_EXT`):

- **Bench** (`dev/macos/design/liquid-glass/bench/`): a headless EGL program on the Intel render node that runs Hyprland's own blur and acrylic shaders (inlined, colour management off as on this sRGB panel) and the prototype shaders at 2560x1440, median of 200 frames. The GPU holds 1300-1350 MHz during it.
- **In situ**: the prototype compositor in the nested preview at 2560x1440, scale 1.6, 60 Hz, with a full-screen terminal scrolling behind the glass (`nested-load-run.sh`). `EVEREST_GLASS_TIMING=1` times every glass call. GPU time per frame is GPU milliseconds per second divided by 60. Here the GPU picks its own clock (mostly idle or 300-700 MHz), so these milliseconds are higher than the bench's and comparable only with each other.

**Bench, Iris Xe, full clock** (median ms of GPU time):

| Glass | Today (acrylic) | Prototype, own pyramid | Shared pyramid | Backdrop cached |
| --- | --- | --- | --- | --- |
| Dock (866x122 px) | 0.265 | 0.064 | | 0.022 |
| Dock + Control Center + menu + banner | 1.452 | 0.308 | 0.225 | 0.133 |
| Full-width bar strip (2560x52) | 0.328 | 0.074 | | |
| Two shapes morphing (one frame) | | 0.16-0.19 | | 0.09-0.12 |

(Prototype with the four-level pyramid; three levels are 5-15% cheaper. Reference: one full-screen pass 0.237 ms.)

**In situ, nested preview, scrolling window behind the glass** (GPU ms per frame at 60 Hz, empty notifications layer's blur switched off):

| Glass open | Today (acrylic) | Prototype (5 levels) | Prototype (3 levels) |
| --- | --- | --- | --- |
| Dock | ~1.05 | ~0.49 | ~0.37 |
| Dock + Control Center | ~2.6 | ~1.33 | ~1.1 |
| Dock + Control Center + menu | ~4.75 | ~2.4 | ~1.95 |

**Waste found:** the `omarchy-notifications` layer (1016x1440 px, transparent when no toast shows) has a blur rule, so every frame that damages anything behind it runs a full blur over 1.46 Mpx: about 2.1 ms per frame in situ on either pipeline, more than the Dock, Control Center and menu glass together on the prototype. The Dock, Control Center and menu are correctly clipped to their cards.

## 6. The proof

- **Compositor**: `liquid-glass/everest-liquid-glass-prototype.patch` on top of the Hyprland 0.57.2 dev tree (commit "Everest liquid glass prototype" on branch `liquid-glass` of `work/src/hyprland-0.57.2-everest`). `decoration:blur:acrylic:liquid = true` switches the acrylic variant to: level 1 (half resolution, kept as the clear layer) from the scene, Kawase down to 1/2^N and back up to 1/4 (the frosted layer), then one full-resolution finish over the card's damage only. No full-resolution prepare pass, no full-resolution up pass, no sharp full-resolution copy.
- **Shader**: the liquid path in `default/hypr/shaders/acrylicfinish.frag` (and the dev tree's built-in copy): rounded-box SDF and gradient, a convex bezel that pulls the backdrop inward with a quarter-circle profile (Kyant0's Apache-2.0 formula), frost, tint and adaptive dimming, a two-sided specular line, a Fresnel glow, rim-only dispersion. Interior pixels read two texels, bezel pixels four. With the switch off, the shader runs today's code unchanged, so the file is safe for the installed 1.3 build.
- **Config**: `EVEREST_GLASS_LIQUID=1` turns it on in `macos-materials.lua` (regular glass fully frosted, clear glass 60% clear layer, five levels); the nested preview passes `EVEREST_GLASS_*` variables through.
- **Bench**: the multi-shape lens (`lg_lens_multi.frag`) proves merging and morphing: up to four shapes joined by a polynomial smooth minimum with blended gradients, animated as a round button sliding into a pill, merging and pulling away.

The screenshots (Dock, Control Center, menu, banner over the wallpaper and over a bright page; edge close-ups; the morph animation; Apple references) are on the Artifact page. In short: at a fraction of the cost, the prototype is at least as good as today's glass and cleaner at screen edges (today's Control Center shows a dark smear along its right edge over a bright page). Over bright or detailed content the edge lens and lit rim read as glass. The flat look that remains comes mostly from the shell: opaque tiles inside Control Center, a dark tint, no shadows and no motion. Those belong to the phases below.

## 7. Efficient design

1. **No work when nothing changes**: Hyprland already renders only damaged regions; glass adds nothing then.
2. **Shared backdrop per output per frame**: one pyramid for all layer-shell glass above windows, built at the first glass draw from the union of the glass groups' regions. Apple's rule that glass does not sample glass makes this correct by definition.
3. **Cached backdrop**: keep the pyramid between frames and rebuild only regions where something under the glass was damaged. Shape moves, morphs, hover and a ticking clock then cost only the lens pass (Dock 0.022 ms, four surfaces 0.13 ms).
4. **Reduced resolution everywhere except the final pass**: level 1 at half resolution is the clear layer, the frosted layer comes up from 1/8-1/32. Colour management folds into the first down pass.
5. **One full-resolution pass per glass group**, over the group's damaged bounds, written straight into the frame (today's composite pass after the blur disappears). Interior pixels: 2 texture reads; bezel: 4.
6. **Damage stays tight**: the liquid reach (pyramid spread plus refraction) is about 60-90 px instead of 163 px, and every glass surface registers a clipped card.
7. **Precision**: pyramid passes in mediump; the lens pass in highp (SDF in pixels).
8. **Battery ladder**: on battery, four levels, no dispersion, and the pyramid rebuilt at most at 60 Hz while the panel runs at 240 Hz; Reduce Transparency removes the lens.

## 8. Motion and morphing

- Shapes are data, not textures, so moving or morphing glass costs only the lens pass over the union of the old and new bounds.
- **Groups** (the GlassEffectContainer equivalent): the shell registers several shapes under one namespace with a merge distance; the lens pass joins them with a smooth minimum and blends the gradients with the same weight, so the rim, lens and light flow across the neck. Proven in the bench at 0.09-0.12 ms per frame.
- **Appear and disappear** by animating lens strength and bezel width, as Apple does, instead of fading opacity.
- **Interaction**: a pointer position uniform adds a soft light under the pointer on hovered glass; springs in QML drive the shapes (the shell's motion guide applies).

## 9. Implementation plan

Each phase ends with a nested-preview look capture, the GPU-timer load run and the user's review. Opus reviews every Sonnet result before it counts as done.

| Phase | Work | Who | Done when |
| --- | --- | --- | --- |
| 0. Stop wasted blur | Notifications layer blurs only its visible toasts (register their card, or no blur when empty); audit every blurred layer with `everest:material_shape list` and the timer log so every glass surface is clipped to its card. | Sonnet (shell and Lua), Opus review | The load run shows no full-layer blur calls. |
| 1. Liquid pipeline | Productionise the prototype: colour management in the first down pass, lens written straight into the frame (no composite pass), tight reach, settings for regular/clear and light/dark, `everest-liquid-glass.patch`, pkgrel 1.4, timers behind `EVEREST_GLASS_TIMING`. | Opus (compositor, shaders) | Bench and in situ at or below the prototype numbers; look capture approved. |
| 2. Shared and cached backdrop | One pyramid per output per frame for glass above windows; dirty-region tracking so the pyramid is rebuilt only where something behind glass changed; battery ladder. | Opus | Cards that only move or change content cost the lens pass alone (bench 0.13 ms for four). |
| 3. Groups, motion, morph | `everest:material_shape` groups (up to 8 shapes, merge distance) and the smooth-union lens; damage from old and new bounds; lens-strength appear/disappear; pointer light. | Opus (compositor); Sonnet (QML helpers, springs) | Control Center modules and a Dock popover merge and split smoothly at 240 Hz. |
| 4. Tahoe look in the shell | Control Center modules and menu highlights become glass shapes in a group instead of opaque tiles; lighter dark-mode veil; soft shadows from the lens pass; Clear/Tinted, Reduce Transparency and Increase Contrast mapped to material settings in Settings. | Sonnet builds, Opus reviews by screenshots | Side by side with Apple's references, approved by the user. |
| 5. Adaptive light and dark | The compositor computes each group's backdrop luminance from the smallest level (nearly free) and publishes changes; small elements flip light/dark with hysteresis; shadows strengthen over text. | Opus (compositor), Sonnet (shell) | Dock and bar items stay legible over white pages and dark wallpapers. |
| 6. Guard rails | Parser tests for groups; a GPU budget check in the nested load run; docs. | Sonnet, Opus review | Tests in place; README updated. |

## 10. Reproduce

```bash
# Bench (Intel render node; shaders from the Hyprland dev tree)
cd dev/macos/design/liquid-glass/bench
python3 -I expand.py ../../../../../../src/hyprland-0.57.2-everest/src/render/shaders/glsl shaders
gcc -O2 -o glassbench glassbench.c -lEGL -lGLESv2 -lgbm -lm
magick some-screenshot.png -resize '2560x1440!' -depth 8 rgba:bg.rgba
nice -n 19 ./glassbench /dev/dri/renderD129 bg.rgba out/run 200 4
nice -n 19 ./glassbench /dev/dri/renderD129 bg.rgba out/run 1 3 morph
```

```bash
# In situ: build the dev tree with the prototype patch, repack it as the 1.3 package
# in ../native-liquid-glass/packages, then
NOTIF_NOBLUR=1 dev/macos/design/liquid-glass/bench/nested-load-run.sh liquid
NOTIF_NOBLUR=1 dev/macos/design/liquid-glass/bench/nested-load-run.sh acrylic
EVEREST_GLASS_LIQUID=1 dev/macos/look-capture nested OUT --scale 1.6 --mode 2560x1440@60 --packages ../native-liquid-glass/packages
```

## Sources

- Apple: developer.apple.com/videos/play/wwdc2025/219, /356, /323, /310; HIG Materials; SwiftUI `Glass`, `GlassEffectContainer`; AppKit `NSGlassEffectView`; apple.com/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design.
- Secondary: MacRumors on macOS 26.1 (Clear/Tinted); Six Colors on Reduce Transparency (November 2025).
- Code: github.com/Kyant0/AndroidLiquidGlass; github.com/whynotmake-it/flutter_liquid_glass; github.com/hyprnux/hyprglass; github.com/hyprwm/Hyprland (v0.57.2); github.com/shuding/liquid-glass; github.com/rdev/liquid-glass-react; kube.io/blog/liquid-glass-css-svg; github.com/taj-ny/kwin-effects-forceblur; github.com/aunetx/blur-my-shell; KDE KWin blur.
- Techniques: M. Bjørge, "Bandwidth-Efficient Rendering", SIGGRAPH 2015; iquilezles.org (2D distance functions, smooth minimum); C. Schlick, 1994.

## Pick up here

State on 2026-12-16, branch `everest/liquid-glass-groups`: the production pass of phases 0, 1 and 3 and part of phase 4 is implemented as core release `0.57.2-1.4`.

- **What exists.** The liquid finish in the compositor (material geometry API 4), groups of up to 16 shapes per layer through `everest:material_group`, materialize, the lens-pass shadow and the pointer light; the shell's `LayerMaterialGroup` and `LayerMaterialShape`, with Control Center, the Dock and notifications on groups; liquid glass on by default at API 4 in `default/hypr/macos-materials.lua` (`EVEREST_GLASS_LIQUID=0` turns it off). The protocol, the pipeline and the compositing rule are in [the stack README](../packages/hyprland-0.57/README.md#everest-liquid-glass), the look contract in [README.md](README.md#liquid-glass).
- **Against the plan above.** Phase 0 is covered under liquid glass by the registered-empty notifications layer. Phase 1 is in with two differences: the liquid path has no colour management (colour-managed outputs run it in the buffer's own encoding, untested), and the finish still returns a buffer that the caller composites, with the stencil dropped for bounded groups, instead of writing into the frame. Phase 3 is in with 16 shapes and a verb of its own instead of 8 shapes on `everest:material_shape`, and with eased `NumberAnimation`s where the plan said springs, as the shell's motion guide requires. Of phase 4, Control Center's modules as glass shapes and the compositor's shadows are in; menu highlights as glass and the Clear/Tinted, Reduce Transparency and Increase Contrast settings are not. Phase 6 has the parser and wire-format tests; the GPU budget check is open.
- **Open.** Phase 2 (a backdrop shared per output and cached between frames: every glass element still builds its own pyramid on every frame that damages it), phase 5 (adaptive light and dark), a colour-managed variant of the liquid finish, window chrome and application menus, and interpolation in the compositor (the shell sends one dispatch per animated frame, and its cost at 240 Hz is unmeasured).
- **To measure next.** The section 5 load run (`liquid-glass/bench/nested-load-run.sh`) and a look capture on the `1.4` packages, then on the laptop the frame time with the Dock, Control Center and a menu open over a moving window at 240 Hz, and Control Center's merge while it opens.
- **Where things are.** The Hyprland dev tree is `../native/dev/hyprland-0.57.2-everest` beside the checkout (its git directory is `../native/dev/hyprland.git`), with a Ninja build in `build/`: source `../native/toolchain/env` and put `../native/sysroot/usr/lib/pkgconfig` on `PKG_CONFIG_PATH` before `cmake --build build`. `dev/macos/build-native` builds the six packages into `../native/packages`. The implementation contract and the studies of each subsystem behind it are in `../native/liquid-glass-notes/`.
- **The prototype.** `liquid-glass/` keeps the research prototype's patch, the bench and the raw results. Its options are no longer set by `macos-materials.lua`: the prototype binary sets only the `acrylicLiquid` uniform and matches `default/hypr/shaders/acrylicfinish.frag` as of commit `9995a81cd`, while the checkout's shader follows the `1.4` uniforms, and the `1.4` core refuses that older shader's liquid branch. The repacked prototype packages (`work/native-liquid-glass/packages`) and the research screenshots (`work/look-review/liquid-glass/`) were kept in the workspace the research ran in; neither is in this checkout or in `../native`.
