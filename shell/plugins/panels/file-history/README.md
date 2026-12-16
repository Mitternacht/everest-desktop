# File History

Time Machine-style history of the home folder (`everest.file-history`): a folder's snapshot timeline, the folder as it was, a preview and versions of one item, and a restore that adds "name (restored DATE)" beside the original. The restore runs apart from the panel and reports in a notification.

It opens from **System > File History**, from "Browse History…" in Files (`default/folio/plugins/everest-history`, `default/nautilus-python/extensions/file-history.py`) and with `omarchy history open [path]`. All data comes from `omarchy-history`, asked only while the panel is open. `omarchy-history-setup` creates the Snapper timeline of `/home` it reads, and installs the Files entries.

Keys: Up/Down picks an item, Left/Right moves to an older or newer snapshot, Return opens a folder, Backspace goes up, `.` shows hidden files, `r` restores, Escape closes.

To try it without a real snapshot tree, point `OMARCHY_HISTORY_HOME_MOUNT` at a folder holding `.snapshots/<number>/{info.xml,snapshot/}` in the environment the shell starts with.
