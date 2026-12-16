import os
import shutil

from gi import require_version

require_version("Nautilus", "4.1")

from gi.repository import GObject, Gio, Nautilus


class BrowseHistoryAction(GObject.GObject, Nautilus.MenuProvider):
    """Right-click "Browse History…" for files and folders under /home."""

    def _history_path(self, file):
        location = file.get_location() if file else None
        path = location.get_path() if location else None
        if not path or not shutil.which("omarchy-history"):
            return None

        home = os.path.realpath(os.environ.get("OMARCHY_HISTORY_HOME_MOUNT") or "/home")
        real = os.path.join(os.path.realpath(os.path.dirname(path)), os.path.basename(path))
        return path if real == home or real.startswith(home + os.sep) else None

    def _make_item(self, name, path):
        item = Nautilus.MenuItem(
            name=f"OmarchyHistoryNautilus::{name}",
            label="Browse History…",
            icon="document-open-recent",
        )
        item.connect("activate", self._on_activate, path)
        return item

    def _on_activate(self, _menu, path):
        command = shutil.which("omarchy-history")
        if command:
            Gio.Subprocess.new([command, "open", path], Gio.SubprocessFlags.NONE)

    def get_file_items(self, *args):
        files = args[0] if len(args) == 1 else args[1]
        path = self._history_path(files[0]) if len(files) == 1 else None
        return [self._make_item("browse_item", path)] if path else []

    def get_background_items(self, *args):
        path = self._history_path(args[-1])
        return [self._make_item("browse_folder", path)] if path else []
