# Fixed-path XKB development package

The current fork's default input configuration selects `omarchy:shift_caps_compose`. Omarchy 4.0.6 does not ship the two `/etc/xkb` files defining it, and `omarchy dev link` only redirects `$OMARCHY_PATH` trees. This small temporary add-on installs exactly those two files from the reviewed fork checkout, plus provenance and license metadata. It has no install script, migration, service restart or boot changes.

Build without installing dependencies or changing the host:

```bash
OMARCHY_SRC=/path/to/everest-desktop makepkg --nodeps
```

Install the artifact only inside the isolated VM after a stopped-disk checkpoint. First check that `/etc/xkb/rules/evdev` and `/etc/xkb/symbols/omarchy` are absent and unowned. If an existing package owns either path, use that package's updated build instead. After installation, compile a keymap with `xkbcli compile-keymap --layout us --options omarchy:shift_caps_compose`, then reload Hyprland and check its config and log output. This validates a packaged fixed path while the original `omarchy` and `omarchy-settings 4.0.6-1` pair stays installed.

This add-on is a development bridge. A current full `omarchy-settings` package owns these same paths, so remove `omarchy-macos-xkb` before installing that full package. Do not use `--overwrite` to conceal the ownership conflict.

For a full fork package test, build `omarchy-settings-dev` and `omarchy-dev` from the same source using the upstream recipes and a common `dev.<sha>.dirty` version. Inspect both package payloads and scriptlets, stop/checkpoint the VM, then install both in one pacman transaction. The stable runtime requires `omarchy-settings=4.0.6`; replacing only settings with the unversioned dev provider does not satisfy that dependency. The existing `omarchy dev pkg-test` helper installs the two packages in separate transactions, so it does not provide this atomic stable-to-dev transition.

Full `omarchy-settings-dev` installation is broader: its scriptlet rewrites several `/etc` overrides, including OS identity, authentication defaults, name-service configuration, CUPS and Plymouth configuration, and the skeleton Bash startup file. Building the pair does not run the user's pending migrations; the existing migration notice remains until those migrations are deliberately handled. Keep the source dev link and reboot the VM after the full pair is installed so every session layer uses the same source environment.
