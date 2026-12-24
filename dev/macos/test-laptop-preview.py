#!/usr/bin/python3
"""Exercise real preview file replacement/recovery without an account or session."""

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import pwd
import shutil
import subprocess
import sys
import tarfile
import tempfile
import types
import unittest

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("preview_stage", HERE / "stage_laptop_preview.py")
stage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage)
spec = importlib.util.spec_from_file_location("preview_native", HERE / "laptop-preview/check-native.py")
native = importlib.util.module_from_spec(spec)
spec.loader.exec_module(native)
seed = types.ModuleType("preview_seed")
exec(compile(stage.render((HERE / "laptop-preview/seed-user.py").read_text(),
                         {"PREFIX": "/opt/everest-test", "USER": "everest-test", "DAILY_UID": 1000}), "seed-user.py", "exec"), seed.__dict__)


class PreviewFiles(unittest.TestCase):
  def setUp(self):
    self.temporary = tempfile.TemporaryDirectory(prefix="everest-preview-test-")
    self.addCleanup(self.temporary.cleanup)
    self.root = Path(self.temporary.name)
    self.home = self.root / "home"
    self.home.mkdir()
    self.prefix = self.root / "private"
    stage.write(self.prefix / "session/manifest.json", '{"bundle_id":"candidate-1"}\n')
    profile = self.prefix / "profile/home"
    stage.write(profile / ".bashrc", "preview shell\n")
    stage.write(profile / ".config/gtk-4.0/gtk.css", "preview css\n")
    stage.write(profile / ".config/chromium/Default/Preferences", '{"browser":{"custom_chrome_frame":false}}\n')
    self.originals = {".bashrc": "original shell\n", ".config/gtk-4.0/gtk.css": "original css\n",
                      ".config/chromium/Default/Preferences": '{"browser":{"custom_chrome_frame":true,"other":7},"keep":[1,2]}\n'}
    for name, contents in self.originals.items():
      stage.write(self.home / name, contents)
    self.output = io.StringIO()

  def run_seed(self, **options):
    with contextlib.redirect_stdout(self.output):
      seed.seed(self.home, self.prefix, **options)

  def test_session_configs_only_load_modules_the_source_has(self):
    # Upstream deleted default/hypr/startup-cursor.lua; both session configs
    # still loaded it and could not start. Every module they require must exist.
    import re
    hypr = HERE.parents[1] / "default/hypr"
    for config in (HERE / "laptop-preview/hyprland.lua", HERE / "login-boot/session/hyprland.lua"):
      for module in re.findall(r'require\("default\.hypr\.([^"]+)"\)', config.read_text()):
        path = module.replace(".", "/")
        self.assertTrue((hypr / f"{path}.lua").is_file() or (hypr / path / "init.lua").is_file(),
                        f"{config.name} requires default.hypr.{module}, which the source no longer has")

  def test_seed_merge_and_restore_preserve_existing_files(self):
    stage.write(self.home / "unrelated", "untouched\n")
    self.run_seed()
    preferences = json.loads((self.home / ".config/chromium/Default/Preferences").read_text())
    self.assertFalse(preferences["browser"]["custom_chrome_frame"])
    self.assertEqual(preferences["browser"]["other"], 7)
    self.assertEqual(preferences["keep"], [1, 2])
    marker = self.home / ".local/state/everest-preview/seeded.json"
    backup_name = json.loads(marker.read_text())["backup"]
    backup = marker.parent / "backups" / backup_name
    self.assertTrue((backup / "seed-replaced/0").is_file())
    self.run_seed(restore=backup_name)
    for name, contents in self.originals.items():
      self.assertEqual((self.home / name).read_text(), contents)
    self.assertEqual((self.home / "unrelated").read_text(), "untouched\n")
    self.assertFalse(marker.exists())
    self.assertTrue(any(backup.glob("displaced-*/seeded.json")))

  def test_matching_bundle_is_idempotent_and_changed_bundle_requires_reseed(self):
    self.run_seed()
    bashrc = self.home / ".bashrc"
    bashrc.write_text("preview user's edit\n")
    self.run_seed(if_needed=True)
    self.assertEqual(bashrc.read_text(), "preview user's edit\n")
    stage.write(self.prefix / "session/manifest.json", '{"bundle_id":"candidate-2"}\n')
    with self.assertRaisesRegex(RuntimeError, "bundle changed"):
      self.run_seed(if_needed=True)
    self.assertEqual(bashrc.read_text(), "preview user's edit\n")

  def test_restored_reseed_backup_survives_next_start(self):
    self.run_seed()
    bashrc = self.home / ".bashrc"
    bashrc.write_text("preview user's edit\n")
    self.run_seed()
    marker = self.home / ".local/state/everest-preview/seeded.json"
    self.run_seed(restore=json.loads(marker.read_text())["backup"])
    self.run_seed(if_needed=True)
    self.assertEqual(bashrc.read_text(), "preview user's edit\n")

  def test_symlink_parent_rejected_before_any_replacement(self):
    outside = self.root / "outside"
    outside.mkdir()
    # An existing account can have a symlinked .config; never follow it.
    (self.home / ".config").rename(outside / "original-config")
    (self.home / ".config").symlink_to(outside, target_is_directory=True)
    with self.assertRaisesRegex(RuntimeError, "symlink parent"):
      self.run_seed()
    self.assertEqual((self.home / ".bashrc").read_text(), self.originals[".bashrc"])
    self.assertFalse((self.home / ".local/state/everest-preview").exists())
    self.assertEqual(list(outside.iterdir()), [outside / "original-config"])

  def test_invalid_existing_browser_json_rejected_before_replacement(self):
    (self.home / ".config/chromium/Default/Preferences").write_text("invalid JSON\n")
    with self.assertRaises(json.JSONDecodeError):
      self.run_seed()
    self.assertEqual((self.home / ".bashrc").read_text(), self.originals[".bashrc"])
    self.assertFalse((self.home / ".local/state/everest-preview").exists())

  def test_archive_path_traversal_rejected_without_outside_write(self):
    archive = self.root / "bad.tar"
    with tarfile.open(archive, "w") as destination:
      entry = tarfile.TarInfo("../escaped")
      entry.size = 4
      destination.addfile(entry, io.BytesIO(b"oops"))
    with self.assertRaisesRegex(RuntimeError, "unsafe package member"):
      stage.extract_package(archive, self.root / "extract")
    self.assertFalse((self.root / "escaped").exists())

  def test_absolute_package_usr_symlink_is_relocated_and_external_link_rejected(self):
    archive = self.root / "links.tar"
    with tarfile.open(archive, "w") as destination:
      binary = tarfile.TarInfo("usr/bin/Hyprland")
      binary.size = 4
      destination.addfile(binary, io.BytesIO(b"ELF?"))
      link = tarfile.TarInfo("usr/bin/hyprland")
      link.type = tarfile.SYMTYPE
      link.linkname = "/usr/bin/Hyprland"
      destination.addfile(link)
    extracted = self.root / "extract"
    stage.extract_package(archive, extracted)
    link = extracted / "usr/bin/hyprland"
    self.assertEqual(link.read_bytes(), b"ELF?")
    self.assertEqual(link.resolve(), extracted / "usr/bin/Hyprland")
    with tarfile.open(archive, "w") as destination:
      link = tarfile.TarInfo("usr/bin/bad")
      link.type = tarfile.SYMTYPE
      link.linkname = "/etc/passwd"
      destination.addfile(link)
    with self.assertRaisesRegex(RuntimeError, "link escapes"):
      stage.extract_package(archive, extracted)
    self.assertFalse((extracted / "usr/bin/bad").exists())

  def package(self, recipe_sha256):
    package = self.root / "everest-icons-20261102-2-any.pkg.tar.gz"
    with tarfile.open(package, "w:gz") as archive:
      for name, metadata in ((".PKGINFO", "pkgname = everest-icons\npkgver = 20261102-2\narch = any\n"),
                             (".BUILDINFO", f"pkgbuild_sha256sum = {recipe_sha256}\n")):
        entry = tarfile.TarInfo(name)
        entry.size = len(metadata)
        archive.addfile(entry, io.BytesIO(metadata.encode()))
    return package

  def test_package_selection_ignores_incomplete_transfer_and_signature(self):
    package = self.package("a" * 64)
    (self.root / "incoming.pkg.tar.zst.partial").write_bytes(b"incomplete archive")
    (self.root / "everest-icons-20261102-2-any.pkg.tar.gz.sig").write_bytes(b"signature")
    selected = stage.select_packages(self.root, {"everest-icons": {"version": "20261102-2", "pkgbuild_sha256": "a" * 64}})
    self.assertEqual(selected["everest-icons"]["path"], package)
    self.assertEqual(selected["everest-icons"]["sha256"], stage.digest(package))

  def test_package_selection_takes_sysroot_builds_from_their_recorded_provenance(self):
    package = self.package("a" * 64)
    pins = {"everest-icons": {"version": "20261102-2", "pkgbuild_sha256": "a" * 64}}
    record = {"sha256": stage.digest(package), "sysroot": {"hyprutils": "0.14.3-1.1"}}
    (self.root / stage.PROVENANCE).write_text(json.dumps({package.name: record}))
    self.assertEqual(stage.select_packages(self.root, pins)["everest-icons"]["built_with"], {"hyprutils": "0.14.3-1.1"})
    (self.root / stage.PROVENANCE).write_text(json.dumps({package.name: dict(record, sha256="0" * 64)}))
    with self.assertRaisesRegex(RuntimeError, "recorded sysroot build"):
      stage.select_packages(self.root, pins)

  def test_package_selection_refuses_same_version_built_from_another_recipe(self):
    self.package("b" * 64)
    with self.assertRaisesRegex(RuntimeError, "not built from the fork's"):
      stage.select_packages(self.root, {"everest-icons": {"version": "20261102-2", "pkgbuild_sha256": "a" * 64}})

  def test_compositor_launcher_runs_hyprland_itself_with_private_libraries(self):
    # Plugins read hook targets from /proc/self/exe; through ld.so every hook fails.
    private = self.root / "opt"
    stage.write(private / "session/guard", "")
    stage.write(private / "usr/lib/omarchy-hymission/hymission-search-input", "")
    stage.write_launchers(private, str(private))
    compositor = private / "usr/bin/Hyprland"
    compositor.parent.mkdir(parents=True)
    for probe, argument, expected in (("readlink", "/proc/self/exe", compositor.resolve()), ("printenv", "LD_LIBRARY_PATH", private / "usr/lib")):
      shutil.copy2(shutil.which(probe), compositor)
      result = subprocess.run([private / "session/bin/Hyprland", argument], capture_output=True, text=True, check=True)
      self.assertEqual(result.stdout.strip(), str(expected))

  def test_native_closure_rejects_mixed_hyprutils_and_unbound_symbols(self):
    # ld.so lists both sonames and exits 0, so "not found" alone misses a host rebuild.
    private = self.root / "opt"
    listings = {relative: (0, "") for group in native.PROCESSES for relative in group}
    listings["usr/bin/Hyprland"] = (0, f"\tlibhyprutils.so.13 => {private}/usr/lib/libhyprutils.so.13 (0x1)\n"
                                       "\tlibaquamarine.so.14 => /usr/lib/libaquamarine.so.14 (0x2)\n")
    self.assertEqual(native.closure_problems(private, listings), [])
    listings["usr/lib/omarchy-hymission/hymission.so"] = (0, "\tlibhyprutils.so.14 => /usr/lib/libhyprutils.so.14 (0x3)\n")
    listings["usr/bin/hyprctl"] = (0, "undefined symbol: _ZN9Hyprutils3CLI7CLoggerD1Ev\t(/usr/lib/libhyprwire.so.3)\n")
    problems = "\n".join(native.closure_problems(private, listings))
    self.assertIn("libhyprutils.so.13 and libhyprutils.so.14", problems)
    self.assertIn("usr/bin/hyprctl: undefined symbol", problems)

  def test_private_libraries_are_copied_once_and_then_required(self):
    private = self.root / "opt"
    listings = {relative: (0, "") for group in native.PROCESSES for relative in group}
    listings["usr/bin/Hyprland"] = (0, "\tlibre2.so.11 => /usr/lib/libre2.so.11 (0x1)\n\tlibc.so.6 => /usr/lib/libc.so.6 (0x2)\n")
    self.assertEqual(native.host_copies(private, listings), {"libre2.so.11": Path("/usr/lib/libre2.so.11")})
    # A copy that is missing later would silently come from the host again.
    self.assertIn("libre2.so.11 resolves to host", "\n".join(native.closure_problems(private, listings, ["libre2.so.11"])))
    listings["usr/bin/Hyprland"] = (0, f"\tlibre2.so.11 => {private}/usr/lib/libre2.so.11 (0x1)\n")
    self.assertEqual(native.closure_problems(private, listings, ["libre2.so.11"]), [])
    self.assertEqual(native.host_copies(private, listings), {})

  def test_compatibility_requires_exact_final_build_and_motion_policy(self):
    commits = {"_commit": "a" * 40, "_hyprland_commit": "b" * 40}
    expected = {"hyprland": "0.57.2-1.1", "omarchy-hymission": "0.13.0-1.1"}
    values = {"hyprland": expected["hyprland"], "hymission": "0.13.0", "profile_api": "1",
              "source": commits["_commit"], "hyprland_commit": commits["_hyprland_commit"],
              "package": expected["omarchy-hymission"], "motion_policy": "1"}
    stage.validate_compatibility(values, expected, commits)
    for field in ("package", "motion_policy"):
      missing = dict(values)
      del missing[field]
      with self.assertRaisesRegex(RuntimeError, "requires exact package provenance"):
        stage.validate_compatibility(missing, expected, commits)
    with self.assertRaisesRegex(RuntimeError, "package does not match"):
      stage.validate_compatibility(dict(values, package="0.13.0-1.0"), expected, commits)
    with self.assertRaisesRegex(RuntimeError, "motion_policy=1"):
      stage.validate_compatibility(dict(values, motion_policy="0"), expected, commits)

  def test_command_refuses_daily_uid_before_accessing_profile(self):
    account = pwd.getpwuid(os.getuid())
    script = self.root / "seed-user.py"
    script.write_text(stage.render((HERE / "laptop-preview/seed-user.py").read_text(),
                                  {"PREFIX": self.root / "missing-private", "USER": account.pw_name, "DAILY_UID": os.getuid()}))
    environment = os.environ.copy()
    environment["HOME"] = account.pw_dir
    result = subprocess.run([sys.executable, script], env=environment, capture_output=True, text=True)
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("Run only as the dedicated preview account", result.stderr)
    self.assertFalse((self.root / "missing-private").exists())


if __name__ == "__main__":
  unittest.main()
