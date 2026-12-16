# Titlebars baseline

The first milestone can use Omarchy stable's signed `omarchy-hyprland-titlebars 0.2.2-2` package. Its `.BUILDINFO` identifies `hyprland-0.56.2-4`, `hyprlang-0.6.8-5` and `hyprutils-0.14.2-1`, matching the development guest. Install only inside the development VM and verify the selected version before proceeding. The plugin also compares Hyprland's runtime/header hash before initializing.

- Binary: `https://pkgs.omarchy.org/stable/x86_64/omarchy-hyprland-titlebars-0.2.2-2-x86_64.pkg.tar.zst`
- SHA-256: `f1339ded0d80243ae90ef564e784c5671bb57f7f0b06ad43406fa116fd2c8359`
- Detached signature: append `.sig` to the binary URL; verified with the trusted Omarchy packaging key `40DFB630FF42BCFFB047046CF0134EE680CAC571`.
- Source: [omacom/omarchy-hyprland-titlebars v0.2.2](https://github.com/omacom/omarchy-hyprland-titlebars/tree/379ff910fcce9f0cc9b41f9a87c527997076a417).
- Upstream packaging: [omacom/omarchy-pkgs](https://github.com/omacom/omarchy-pkgs/tree/master/pkgbuilds/omarchy-hyprland-titlebars).

The local recipe pins the same source commit and adds an exact packaged-compositor/header guard for rebuilding this baseline. It installs `/usr/lib/omarchy-hyprland-titlebars/titlebars.so`, the fixed path used by Omarchy's floating workspace support. The current upstream `0.3.0` source targets Hyprland `0.57.0` and must not replace this plugin in the `0.56.2-4` guest.

For the experimental compositor cancellation fix, build with `MACOS_HYPRLAND_PKGVER=0.56.2-4.1 makepkg`. This explicit selection changes the plugin's dependency and build guard to exactly `hyprland=0.56.2-4.1`, and gives the rebuilt titlebars package release `2.1` so its artifact cannot be mistaken for the stock build. Only `0.56.2-4` and `0.56.2-4.1` are accepted; the header commit must still match the pinned baseline. The signed distribution plugin declares `hyprland=0.56.2` without a package release, which permits either package release according to pacman's dependency matching. Rebuilding against the selected compositor is still the development workflow for plugin verification.

Buttons are configured by Omarchy's `default/hypr/workspace-modes.lua`. The plugin clears the button list before configuration reload, and its Lua API appends buttons with `hl.plugin.hyprbars.add_button`. With left alignment the append order is the visual left-to-right order. The macOS profile should select its button options and list at that existing configuration point, avoiding a second appended set.
