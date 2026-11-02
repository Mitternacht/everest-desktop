# Experimental macOS desktop

This opt-in profile develops a floating desktop, continuous Spaces gestures and a live Mission Control overview in an isolated Omarchy VM. The daily desktop is not the development target. This is the first milestone of the larger desktop project; grouped application switching, a unified Control Center, application toolkit integration and optical glass refraction remain separate work.

## Architecture and pinned baseline

- Omarchy integration and Quickshell UI live in this fork. Existing floating-workspace placement, minimize/restore, application launch, Dock, notifications and top-bar services are reused.
- Hyprland is based on the official `0.56.2-4` package. The experimental `0.56.2-4.1` recipe adds a focused fix so a cancelled backend workspace gesture returns to its origin. Its source patch includes an upstream integration regression.
- Hymission `0.11.0`, source `91326b304b165b5aa54d98c06baa186c6851de82`, supplies live compositor previews and continuous overview gestures. Focused patches add a header/runtime ABI check before native hooks, recognize this fork's floating-titlebar render pass, and make search explicit so it stays clear of the Spaces strip. Press `/` inside overview to search.
- Titlebars `0.2.2`, source `379ff910fcce9f0cc9b41f9a87c527997076a417`, supplies compositor window controls. The signed Omarchy package `0.2.2-2` matches the original baseline; the fallback recipe can target either tested compositor package revision.
- Plugin recipes require the exact selected compositor package and headers. Set `MACOS_HYPRLAND_PKGVER=0.56.2-4.1` when building against the experimental compositor. Native plugin guards additionally compare the complete running compositor/header ABI hash before hooks are installed.

The profile enables natural touchpad scrolling, click focus, stable pointer position, floating-workspace placement, rounded windows/shadows, horizontal slide animations, three-finger horizontal Spaces switching, three-finger vertical overview gestures, F3 overview, traffic-light controls, Control+Super+F fullscreen and Alt+Super+F maximize. Titlebar double-click maximizes. The existing Dock restores minimized windows. GTK applications can still draw their own header controls; consistent application chrome requires toolkit work.

The Dock's optional `appearance: "glass"` uses theme tint, translucent gradients, edge highlights and compositor blur. It does not implement optical refraction. Transparent popup space is excluded from blur using the layer's alpha mask.

## Isolated development machine

See [vm.md](vm.md) for lifecycle, checkpoint and recovery commands. Use a pristine base and a separate state directory. Never attach, disconnect or modify another workflow's mounted overlay.

```bash
dev/macos/prepare-qemu-runtime /path/to/work/qemu-runtime
export MACOS_VM_STATE=/path/to/work/vm
export MACOS_VM_BASE=/path/to/omarchy-4.0.6.qcow2
export MACOS_VM_GL=1
export MACOS_VM_RENDER_NODE=/dev/dri/renderD129 # choose the integrated GPU on this machine
export MACOS_VM_QEMU_MODULE_DIR=/path/to/work/qemu-runtime/root/usr/lib/qemu
export MACOS_VM_LIBRARY_PATH=/path/to/work/qemu-runtime/root/usr/lib
dev/macos/vm start
```

Graphics staging verifies distribution package signatures and requires the installed QEMU package revision. It installs no host packages. The chosen render node must be checked on each machine; node numbers are not stable hardware identities.

Transfer this source tree into `~/src/everest-desktop` in the guest, excluding `.git` and build products. Guest commands that need graphical state should run through the user manager, for example `systemd-run --user --quiet --wait --pipe bash -lc '<command>'`. This supplies the running session's Wayland socket and compositor signature.

Before system changes, stop and checkpoint the VM. Build dependencies belong in the guest. The recipes use ordinary `makepkg`, with the compositor built before plugins targeting it. Keep package artifacts together and inspect their exact versions before installation. Restart the VM after installing the compositor; never replace the daily session during testing.

For the original packaged compositor, the profile can first be tested with the matching Hymission package and signed titlebars package. The patched compositor is needed to pass explicit backend cancellation after a swipe has crossed its commit threshold. Both paths keep the same pinned source/header commit.

Activate the profile from a guest terminal:

```bash
MACOS_HYPRLAND_PKGVER=0.56.2-4.1 dev/macos/guest-setup
```

For SSH, allocate a terminal with `dev/macos/vm ssh -- -tt '<checkout>/dev/macos/guest-setup'` and set the selected package revision in that command. `guest-setup` checks the VM and package revision, validates input, backs up user configuration, stages the profile, records floating as the default workspace mode, and calls `omarchy dev link --no-reboot`. Reboot the VM to make its shell, launcher and session environments agree. It deliberately refuses an existing activation; use its backup or an offline VM checkpoint to return to a prior state.

## Verification and promotion

Use the guest behavioral smoke test and the VM-only gesture probe to exercise live state. `gesture-probe/build.sh` builds the probe against matching headers. Load it only in the disposable guest, then call `hl.plugin.macos_probe.begin(3)`, successive `update(dx,dy)` calls and `finish(false)` or `finish(true)`. This enters the same gesture manager as the compositor's upstream native test harness. It does not test libinput's recognition of a physical touchpad.

Inspect screenshots for titlebar artifacts, clipped previews, full-surface blur, Dock labels and running indicators. Record short motion clips; check intermediate gesture frames and both commit and cancellation. Test fullscreen/Dock visibility, minimize/restore, workspace boundaries, empty workspaces, reduced motion and fractional scaling. Use `hyprctl reload` followed by `hyprctl configerrors` after Lua changes.

Promotion requires a separate laptop login/session using the tested package set and backed-up user configuration. Validate actual trackpad direction and finger tracking, cancellation, scaling on the laptop display, external monitors, GPU selection, frame pacing and power behavior there. Keep the existing session and recovery paths available. No VM result substitutes for those hardware checks.

## Primary sources

- [Hyprland gestures](https://wiki.hypr.land/Configuring/Gestures/)
- [Hyprland 0.56.2 source](https://github.com/hyprwm/Hyprland/tree/v0.56.2)
- [Arch Hyprland package baseline](https://gitlab.archlinux.org/archlinux/packaging/packages/hyprland/-/tree/0.56.2-4)
- [Hymission matching release](https://github.com/gfhdhytghd/hymission/tree/v0.11.0-v0.56.2)
- [Omarchy titlebars](https://github.com/omacom/omarchy-hyprland-titlebars/tree/v0.2.2)

Hyprland 0.57's material variants, including acrylic, should be evaluated in a separate matched compositor/plugin stack before adding a new renderer. This baseline intentionally does not mix a 0.57 plugin with the 0.56 compositor.
