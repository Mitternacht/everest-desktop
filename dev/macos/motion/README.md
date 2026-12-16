# Everest motion session

The desktop should feel attached to the hand, preserve the identity of a window, and settle quickly. Motion communicates spatial changes; it does not decorate every keystroke. The implementation reuses native Hyprland animation variables and the shell's existing transform/opacity animation owners. It adds no animation daemon, polling loop, continuously updating wallpaper, or alternate shell process.

## Motion contract

| Interaction | Mechanic | Timing / threshold |
| --- | --- | --- |
| Three-finger Space swipe | Native workspace offsets follow each input update directly; reverse direction without waiting for a transition. | 300 input units for a full swipe; 50% commit distance; native averaged-speed commit threshold 30; configured natural direction. |
| Space release / cancel | Continue from the current offset to the committed or original Space using a monotonic ease-out. | 260ms, Bézier `(0.22,1,0.36,1)`. This is the release tail, not an input filter. |
| Mission Control gesture | Hymission's gesture openness directly controls the preview geometry. | Existing tested vertical gesture; raw upward opens, downward closes. Do not add a second QML animation. |
| Mission Control keyboard / settle | Native preview transition with the focused motion-policy patch. | Open 180ms, close 140ms, both ease-out cubic; relayout 140ms. Owned timed transitions complete immediately with reduced motion. |
| Window open | Keep the final center and grow from 97% size, fade from transparent. | Geometry 220ms; opacity 180ms; Bézier `(0.23,1,0.32,1)`. |
| Window close | Shrink only to 98% around its center and fade promptly. | Geometry 140ms; opacity 120ms; same ease-out. |
| Resize / maximize / restore geometry | Native monotonic ease-out, retargeted from current geometry. | 260ms, Bézier `(0.22,1,0.36,1)`; no bounce or long physical tail. |
| Focus / border | Small color transition; no positional motion or hover enlargement. | 120ms. |
| Contextual panels | One QML scale/opacity owner, from 97% at the icon-facing edge; retarget existing card geometry during panel handoff. | Existing shell 180ms entrance / 120ms exit, `Style.duration()`. |
| Dock | Existing transform-based tuck/reveal and restrained press feedback. | Reuse Dock motion; no animated size relayout on hover. No idle icon bobbing. |
| Super+Tab / launchers / OSD | Immediate response, because these are brief and frequent. | No entrance delay. |
| Reduced motion | `animations.enabled=false` disables compositor motion and `Style.duration()` becomes zero. | The profile never forces the global setting back on. Looping shell effects must also test `!Style.reduceMotion`. |

The explicit `windowsIn`/`windowsOut` leaves matter: changing only `windows` leaves Omarchy's stock 87% child pop-in active. `default/hypr/macos-motion.lua` replaces those leaves and uses the same bounded resize curve on the preserved 0.56.2 baseline and 0.57. Shell layer rules already disable compositor entrance animations so that a contextual panel is not animated twice.

### Interruption and honest limits

The default native Bézier retargets from current geometry; it does not claim exact velocity continuity during a reversal. The dedicated session also evaluated a critically damped native 0.57 spring (stiffness 2500, damping 100, mass 1). It is analytically integrated in wall time, monotonic from rest, reaches 99% around 133ms, and reaches both native convergence epsilons in approximately 271–300ms at 30–240Hz. However, repeated VM presentation observations were less consistent than the bounded Bézier, so it is available only when `omarchy_macos_spring_resize = true` is explicitly set before loading the profile. It is not a measured speed improvement.

The optional spring begins at the current geometry and preserves normalized velocity. Arithmetic variables rescale it by old/new distance; Vector2D variables do not, so this is not a claim of exact physical pixel-velocity preservation during arbitrary two-dimensional reversal. A reversal can retain a short amount of momentum. Target-laptop presentation timing and rapid reversal review must justify enabling this research option.

Native trackpad offsets already follow the finger without easing, but native `setValue()` resets spring state. Merely changing the release curve to a spring would **not** inherit measured finger velocity. Keep the proven native distance/speed commit mechanic and use a short monotonic Bézier tail. A true velocity-seeded gesture continuation would need a focused native source change, with cancellation/reversal acceptance rerun; it is not implied by this profile.

Upstream Hymission 0.12 closes with ease-in cubic and runs its own timeline independently of global animation preferences. The focused [native patch](hymission-motion.patch), included in `packages/hymission-0.57` release `1.3`, changes only the exit curve and owned timed-motion policy. It selects the saved preference while Hymission temporarily disables native animations internally; treating that temporary setting as the user's choice would incorrectly suppress all overview animation. Open/close, relayout, drag/drop, and thumbnail replacement complete immediately under reduced motion. Finger-driven progress remains direct. The geometry-stability check before closing still protects correct final native window placement. Applying the Lua profile alone does not patch an already loaded plugin: rebuild, install, restart the isolated session, and repeat live acceptance before claiming the native behavior is active.

Minimize currently parks a window on its native special workspace and restores its remembered geometry through the Dock. This profile does not implement a Genie animation or a flight anchored to a Dock icon.

## Performance boundaries

- Keep one owner per moving property. Hyprland animates window geometry; QML animates its card transform and opacity. Do not animate a content layout's implicit dimensions every frame.
- Native window scaling can make a client repaint during actual resize; it is not universally a texture-only operation. Opacity and shell transforms avoid unnecessary layout work. Native acrylic/refraction still has a GPU cost proportional to visible damaged material area; it must be measured on the target laptop.
- Leave `debug.vfr`, output damage tracking, VRR, GPU selection, and monitor refresh configuration alone. No artificial continuous repaint is acceptable for a benchmark or for smoother-looking idle behavior.
- Target hardware should present within its refresh budget during a continuous gesture. Investigate repeated gaps above 1.5 refresh intervals inside that active span, discarded output commits, or CPU work that persists after settling. A long intentional idle gap is not a dropped frame.
- Measure with the recorder stopped for timing and idle tests. Screen capture can itself request frames. A 60fps encoded clip is visual evidence, not a compositor FPS measurement.
- QEMU's virtual output, host scheduling, and virtio renderer cannot prove physical laptop GPU latency, battery life, or panel power savings. Report VM results as VM results.

## Passive presentation measurement

`probe/main.cpp` listens to the focused monitor's existing Aquamarine `events.present` signal. It records the backend's presentation timestamp, refresh interval, sequence, flags, commit ID, and success/discard state. It does not create a surface, request frames, schedule timers, change config, or issue input. Memory is bounded to 20,000 events and observations to 120 seconds. `finish()` detaches the listener. The DSO rejects a runtime/header ABI mismatch and is never included in the desktop's plugin loader.

Build and run **inside the isolated 0.57 VM**, in its graphical session environment:

```bash
bash dev/macos/motion/probe/build.sh /tmp/everest-motion-probe.so
python -B dev/macos/motion/sample.py --seconds 10 --output /tmp/motion-idle.json --probe /tmp/everest-motion-probe.so
python -B dev/macos/motion/sample.py --seconds 3 --output /tmp/motion-panel.json --probe /tmp/everest-motion-probe.so --trigger bash /path/to/finite-panel-exercise.sh
```

The sampler also reads Hyprland/Quickshell process CPU ticks at the two boundaries; percentages are fractions of one CPU core. It samples processes already alive at the start, not children appearing later. It automatically unloads a probe it loaded, finishes its active observation on failure, and terminates its own overlong trigger process. A trigger script must clean up any children or temporary UI it creates. The entry point refuses a non-QEMU/KVM host.

Raw JSON preserves every event. The adjacent `.summary.json` reports native timestamp counts, hardware timestamp/completion flags, discarded events, and presentation interval percentiles. Invalid or discarded timestamps break an interval chain. Long gaps remain visible and are explicitly not labelled as dropped frames. Where a virtual backend supplies no usable presentation timestamps, the tool does not substitute callback arrival time or encoded video FPS and pretend those are presentation measurements.

Use separate short runs for idle, one continuous Space swipe, uninterrupted maximize, rapid maximize/restore reversal, Mission Control, and contextual panel handoff. Save the trigger, package versions, display mode, raw JSON, summary, and visual clip together. Compare the same finite exercise against baseline and candidate after warmup; do not compare a busy video recording against an idle baseline.

## Repeatable checks

```bash
python -B dev/macos/motion/test-sample.py
bash dev/macos/motion/check-spring.sh /path/to/unpacked/hyprutils-0.14.3
```

The spring check executes the actual selected hyprutils `advanceSpring` implementation at 30/60/90/120/144/240Hz and an irregular cadence. It checks monotonic rest-to-goal motion, no overshoot, finite values, agreement with the analytic critical-spring solution, and settling below both native epsilons inside 300ms. It is a numerical behavior check, not a substitute for live input/video review. Summary tests cover timestamp rejection, discard handling, idle, and avoiding false FPS/dropped-frame claims.

The initial numerical run against unpacked hyprutils 0.14.3 passed: settling was 300 / 283.333 / 277.778 / 275 / 270.833 / 270.833ms at the six cadences, and 293ms with irregular 6–32ms steps. Maximum normalized error was `1.19209e-7`. All five timestamp/summary checks passed. These are simulation and measurement-tool checks; live presentation and frame inspection are tracked separately.

## Recorded VM evidence

The first live motion session used Virtual-1 at 1280×800, scale 1, 74.994Hz, core `0.57.0-1.2`, Hymission `0.12.0-1.3`, and titlebars `0.3.0-1.3`. The rebuilt package DSOs were SHA-256 identical to the installed binaries. The recorder was stopped during all presentation observations. Raw JSON, summaries, the 10-second motion clip, a separate interrupted-resize clip, and reduced-motion/CSD state evidence are preserved in the workspace's `outputs/motion-validation/` directory. This is baseline evidence for subsequent material optimization, not a claim about a later visual redesign.

| Finite observation | Native presented events | Presentation interval p95 | Observation window |
| --- | ---: | ---: | ---: |
| Settled desktop | 3 | 13.335ms between those initial events | 5s |
| Previous 350ms Bézier maximize | 22 | 13.335ms | 1.2s |
| Selected 260ms Bézier maximize | 22 | 13.335ms | 1.2s |
| Warmed Control Center entrance, 0.86 backing | 25 | 13.335ms | 1.2s |

All four observations had zero discarded commits and usable native hardware-clock/completion flags from the virtual backend. The 5-second idle observation used approximately 0.2% of one core in Hyprland and 0% in Quickshell at the process-tick sampling resolution. The selected maximize observation used approximately 2.5% and 1.7% respectively over its 1.2-second window. These short samples are not statistically robust CPU/GPU comparisons. The optional critical spring had less consistent repeated presentation intervals in this VM and therefore did not earn the default.

The overview observation delivered mostly 26.669ms intervals while its preview was changing, followed by 213ms and 507ms settled gaps. Its whole-window p95 includes those intentional gaps and must not be called render time or a dropped-frame count. The changing overview did not reach the output's 13.334ms refresh cadence in this VM. Hardware performance, latency, and power remain unproven.

The native plugin's debug log confirmed progressive normal open/close timelines and exactly one `t=1` update for each reduced-motion open/close. The final global-off check also confirmed compositor animations/blur/shadow all false, an empty native material geometry registry with Control Center open, and full normal restoration afterwards. The plugin selects the preference saved before its internal animation override; changing that preference during an already-active override remains a separate unvalidated edge case.

The GTK acceptance used an actual pointer click on Nautilus's yellow CSD control. Client protocol tracing showed `set_minimized()`, the same window moved to `special:minimized` with its origin tag, and a real Dock click restored its address, workspace, and geometry. Existing-client disable/enable, tiled/floating changes, and plugin unload/reload produced the expected 8-byte/12-byte capability-array changes and disabled clicks produced no request. This establishes the native client path; a keyboard proxy was not used for this check.

Every recorded transition was inspected through full-rate frame sheets: window entrance/exit, overview entrance/exit, panel entrance/exit, and a separate maximize interrupted after 60ms using two IPC calls in one guest shell. No blank window, duplicate card, or final geometry jump was found. GTK content briefly scales/reflows while native window bounds change; this is not a guarantee of client-buffer synchronization. Minimize/Dock restore remain immediate spatial state changes rather than an anchored flight effect. Recorder frame rate is used only for this visual review.

### Bounded material comparison

A separate comparison used the same pre-minimal Nocturne guest paint before and after core `0.57.0-1.3` plus matching plugin releases `1.4`. All 378 GUI source-file hashes matched, with the same 819×544 Files window at (207,104), scale-1 1280×800 output, and pointer outside the Dock. The required offline checkpoint was saved before the native upgrade. Raw data, source manifests, screenshots, and the qualified aggregate are preserved in `outputs/material-comparison/`.

All three warmed Control Center entrances had native presentation p95 13.335ms both before and after clipping. Baseline observations contained 25/22/24 presented events and 0/1/1 intervals above 1.5 refresh; bounded observations contained 25/25/25 events and 0/0/0 such intervals. No commits were discarded. Both 5-second idle observations contained two presentations, approximately 0.2% of one CPU core in Hyprland, and 0% in Quickshell at tick resolution. Short process-CPU samples were lower after clipping, but these trials do not establish a robust speedup, GPU duration, or physical power savings.

The bounded path preserves normal frame delivery while limiting requested blur output to its actual optical card; native blur/refraction sampling padding remains intact and framebuffer allocation remains full-sized. Normal-scale card edges and Dock tooltip were visually inspected. Hover used the conservative unrestricted path and returned to bounded rendering after dismissal. A right-click attempt did not visibly establish an open context menu, so that runtime case is explicitly deferred to independent final validation rather than counted as passed. Fractional/portrait and final minimal-paint pacing are also separate final checks; later styling changes must not be presented as part of this matched-paint comparison.

After applying the profile, record a short full-screen clip of open/close, maximize/restore/reversal, workspace gesture commit/cancel, overview, and a contextual panel handoff. Review the changed moment at every recorded frame. Look for jumps, a stale thumbnail, a blank card, simultaneous text, clipping, incorrect scale origin, and motion that continues after the user's action is complete. Repeat reduced-motion interaction checks with the normal global toggle and restore the prior value afterwards.

## Source references

- [Hyprland animation API](https://wiki.hypr.land/configuring/core/animations/): leaf inheritance, decisecond durations, native spring syntax.
- Exact Hyprland 0.57 source: `src/config/shared/animation/AnimationTree.cpp`, `src/config/lua/bindings/LuaBindingsConfigRules.cpp`, `src/animation/AnimationManager.cpp`, `src/output/Monitor.cpp`.
- Hyprutils 0.14.3: `src/animation/Spring.cpp`, `src/animation/AnimatedVariable.cpp`, `include/hyprutils/animation/AnimatedVariable.hpp`.
- Hymission `v0.12.0-v0.57.0`: `src/overview_controller.cpp`, especially `visualProgress()` and the open/close/relayout constants.
