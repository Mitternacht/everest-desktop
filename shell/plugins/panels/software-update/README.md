# Software Update

`everest.software-update` is a glass window showing what an update would do and how to come back from a bad one. It opens from the Omarchy menu (Software Update…), from the menu-bar update indicator when its bar entry has `"action": "window"` (the Everest profile does), and with `omarchy-shell shell summon everest.software-update`.

It only reads:

- the verdict from `omarchy-update-available`, the same check that lights the indicator, and the full pending list from `checkupdates`, both through `omarchy-update-checkupdates` so only one check runs at a time;
- the last full system upgrade whose transaction completed, from `/var/log/pacman.log`;
- restore points from `omarchy-snapshot recorded`, which never asks for a password. On systemd-boot the boot entries are readable by anyone. Limine's snapshot list takes root, so `omarchy-snapshot create` and `omarchy-snapshot list` keep a copy in `~/.local/state/omarchy/snapshots.csv`. Without Limine or systemd-boot the restore points and recovery steps are hidden.

Update Now and List in Terminal… open a terminal running `omarchy-update` and `omarchy-snapshot list`, where `sudo` can ask for the password. The window never runs `sudo` and never changes Snapper's configuration.

State is read when the window opens or Check Again is pressed, and while it is open when pacman writes its log, the network comes up, or `omarchy-update` clears the indicator. Nothing polls.

Keys: Escape closes, Return runs the main button, R checks again, P shows or hides the packages.

Parsing is in `Model.js`, covered by `test/shell.d/software-update-test.sh`.
