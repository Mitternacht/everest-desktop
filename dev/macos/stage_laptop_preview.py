"""Assemble a relocatable, dedicated-user preview without installing anything."""

import argparse
import ctypes
import datetime
import hashlib
import importlib.util
import json
import os
import posixpath
from pathlib import Path, PurePosixPath
import pwd
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import uuid

sys.dont_write_bytecode = True
RECIPES = {"hyprland": "packages/hyprland-0.57", "hyprutils": "packages/hyprutils-0.14.3",
           "omarchy-hymission": "packages/hymission-0.57", "omarchy-hyprland-titlebars": "packages/titlebars-0.57",
           "everest-gtk-theme": "design/packages/gtk", "everest-icons": "design/packages/everest-icons"}
NATIVE = {"hyprland", "hyprutils", "omarchy-hymission", "omarchy-hyprland-titlebars"}
LOADER = "/usr/lib/ld-linux-x86-64.so.2"
GTK_MINIMUM = (4, 20, 0)
SYSTEM_ICON_THEMES = ("Adwaita", "hicolor")


def command(arguments, **kwargs):
  result = subprocess.run([str(argument) for argument in arguments], capture_output=True, text=True, **kwargs)
  if result.returncode:
    raise RuntimeError(f"command failed ({result.returncode}): {arguments[0]}\n{result.stderr.strip()}")
  return result.stdout.strip()


def digest(path):
  result = hashlib.sha256()
  with path.open("rb") as source:
    while chunk := source.read(1024 * 1024):
      result.update(chunk)
  return result.hexdigest()


def gtk_runtime_version():
  library = ctypes.CDLL("libgtk-4.so.1")
  version = tuple(getattr(library, "gtk_get_" + field + "_version")() for field in ("major", "minor", "micro"))
  if version < GTK_MINIMUM:
    raise RuntimeError("paired light/dark toolkit imports require GTK >= 4.20; found " + ".".join(map(str, version)))
  return version


def package_metadata(path):
  metadata = {}
  try:
    with tarfile.open(path) as archive:
      for name in (".PKGINFO", ".BUILDINFO"):
        member = archive.extractfile(name)
        if member is None:
          raise RuntimeError(f"{name} is not a file")
        values = {}
        for line in member.read().decode().splitlines():
          if " = " in line:
            key, value = line.split(" = ", 1)
            values.setdefault(key, []).append(value)
        metadata[name] = values
  except (tarfile.TarError, KeyError, OSError, RuntimeError, UnicodeError) as error:
    raise RuntimeError(f"cannot read package metadata from {path.name}: {error}") from error
  return metadata[".PKGINFO"], metadata[".BUILDINFO"]


def recipe_pins(fork):
  pins = {}
  for package, recipe in RECIPES.items():
    pkgbuild = fork / "dev/macos" / recipe / "PKGBUILD"
    text = pkgbuild.read_text()
    values = {}
    for field in ("pkgver", "pkgrel"):
      match = re.search(r"^" + field + r"=['\"]?([A-Za-z0-9.+_-]+)['\"]?$", text, re.MULTILINE)
      if not match:
        raise RuntimeError(f"cannot read {field} in {recipe}")
      values[field] = match.group(1)
    pins[package] = {"version": values["pkgver"] + "-" + values["pkgrel"], "pkgbuild_sha256": digest(pkgbuild)}
  return pins


# dev/macos/build-native compiles against private packages unpacked into a
# sysroot, which makepkg's .BUILDINFO cannot list; it records them per archive.
PROVENANCE = "sysroot-provenance.json"


def sysroot_provenance(folder):
  path = folder / PROVENANCE
  if not path.is_file():
    return {}
  records = json.loads(path.read_text())
  if not isinstance(records, dict) or not all(isinstance(record, dict) and isinstance(record.get("sysroot"), dict) for record in records.values()):
    raise RuntimeError(f"{PROVENANCE} must map archive names to sysroot records")
  return records


def select_packages(folder, pins):
  selected = {}
  missing = []
  provenance = sysroot_provenance(folder)
  for name, pin in pins.items():
    architecture = "x86_64" if name in NATIVE else "any"
    # Transfers publish by atomic rename. Open only the exact makepkg name, never
    # an adjacent partial or signature file or an unrelated build.
    paths = [path for suffix in (".pkg.tar.zst", ".pkg.tar.xz", ".pkg.tar.gz", ".pkg.tar.bz2")
             if (path := folder / f"{name}-{pin['version']}-{architecture}{suffix}").is_file()]
    if not paths:
      missing.append(name + "=" + pin["version"])
      continue
    if len(paths) > 1:
      raise RuntimeError("duplicate artifact for " + name)
    info, build = package_metadata(paths[0])
    if info.get("pkgname") != [name] or info.get("pkgver") != [pin["version"]] or info.get("arch") != [architecture]:
      raise RuntimeError(f"{paths[0].name}: package metadata does not match its file name")
    # pkgver-pkgrel alone has named different builds. The PKGBUILD hash also
    # pins every source and patch checksum the recipe lists.
    if build.get("pkgbuild_sha256sum") != [pin["pkgbuild_sha256"]]:
      raise RuntimeError(f"{paths[0].name} was not built from the fork's {RECIPES[name]}/PKGBUILD; rebuild it with a new pkgrel")
    built_with = {}
    for value in build.get("installed", []):
      match = re.fullmatch(r"(.+)-([^-]+-[^-]+)-[^-]+", value)
      if not match:
        raise RuntimeError(f"{paths[0].name}: invalid installed dependency in .BUILDINFO: {value}")
      built_with[match[1]] = match[2]
    record = provenance.get(paths[0].name)
    if record is not None:
      if record.get("sha256") != digest(paths[0]):
        raise RuntimeError(f"{paths[0].name} does not match its recorded sysroot build; rebuild it with dev/macos/build-native")
      built_with.update(record["sysroot"])
    selected[name] = {"path": paths[0], "pkgname": name, "pkgver": pin["version"], "arch": architecture,
                      "sha256": digest(paths[0]), "pkgbuild_sha256": pin["pkgbuild_sha256"],
                      "built_with": built_with}
  if missing:
    raise RuntimeError("missing exact source-pinned artifacts: " + ", ".join(missing))
  return selected


def build_abi(packages, host_abi_names):
  # The compositor and both plugins must come from one build environment that
  # used the private hyprutils, and the plugins from the selected compositor.
  expected = {}
  for name in ("hyprland", "omarchy-hymission", "omarchy-hyprland-titlebars"):
    built_with = packages[name]["built_with"]
    pairs = [("hyprutils", packages["hyprutils"]["pkgver"])] + ([] if name == "hyprland" else [("hyprland", packages["hyprland"]["pkgver"])])
    for dependency, version in pairs:
      if built_with.get(dependency) != version:
        raise RuntimeError(f"{name} was built against {dependency} {built_with.get(dependency)}, not the selected {version}")
    for dependency in host_abi_names:
      if built_with.get(dependency) is None or expected.setdefault(dependency, built_with[dependency]) != built_with[dependency]:
        raise RuntimeError(f"native packages were not built against one {dependency} version")
  return expected


def validate_compatibility(values, expected, commits):
  if (values.get("hyprland") != expected["hyprland"]
      or values.get("hymission") != expected["omarchy-hymission"].rsplit("-", 1)[0]
      or values.get("profile_api") != "1" or values.get("source") != commits["_commit"]
      or values.get("hyprland_commit") != commits["_hyprland_commit"]):
    raise RuntimeError("Hymission compatibility manifest does not match the selected compositor/profile")
  selected = expected["omarchy-hymission"]
  # The bundle must identify its exact loaded build and the reduced-motion policy.
  if "package" not in values or "motion_policy" not in values:
    raise RuntimeError("Hymission requires exact package provenance and motion_policy=1")
  if values["package"] != selected:
    raise RuntimeError("Hymission manifest package does not match the selected archive")
  if values["motion_policy"] != "1":
    raise RuntimeError("Hymission requires exact package provenance and motion_policy=1")


def extract_package(path, destination):
  with tarfile.open(path) as archive:
    members = []
    for member in archive.getmembers():
      name = PurePosixPath(member.name)
      if name.is_absolute() or ".." in name.parts:
        raise RuntimeError(f"unsafe package member: {member.name}")
      if member.name in (".PKGINFO", ".BUILDINFO", ".MTREE", ".INSTALL"):
        continue
      if not name.parts or name.parts[0] != "usr":
        raise RuntimeError(f"unexpected file outside private usr tree: {member.name}")
      if member.issym() or member.islnk():
        link = member.linkname
        if link.startswith("/"):
          if not link.startswith("/usr/") or ".." in PurePosixPath(link).parts:
            raise RuntimeError(f"package link escapes private usr tree: {member.name}")
          link = link.lstrip("/")
          if member.issym():
            link = posixpath.relpath(link, str(name.parent))
        target = posixpath.normpath(posixpath.join(str(name.parent), link) if member.issym() else link)
        if target != "usr" and not target.startswith("usr/"):
          raise RuntimeError(f"package link escapes private usr tree: {member.name}")
        member = member.replace(linkname=link)
      members.append(member)
    archive.extractall(destination, members=members, filter="data")


def source_ignore(directory, names):
  ignored = {name for name in names if name in (".git", ".claude", "__pycache__") or ".pkg.tar." in name}
  path = Path(directory)
  if (path.parent.name == "packages" and path.parent.parent.name in ("macos", "design")):
    ignored.update({"src", "pkg"} & set(names))
  return ignored


def copy_source(source, destination):
  shutil.copytree(source, destination, symlinks=True, ignore=source_ignore)
  for path in destination.rglob("*"):
    if path.is_symlink():
      target = os.readlink(path)
      if os.path.isabs(target) or not path.resolve().is_relative_to(destination):
        raise RuntimeError(f"source symlink escapes the public fork: {path.relative_to(destination)} -> {target}")
    elif path.is_dir():
      path.chmod(0o755)
    elif path.is_file():
      # The reviewed public checkout must be readable by the distinct UID.
      # Never turn a source file's special mode bits into root-owned bits.
      path.chmod(0o755 if path.stat().st_mode & 0o111 else 0o644)
    else:
      raise RuntimeError(f"unsupported special file in source checkout: {path.relative_to(destination)}")
  destination.chmod(0o755)


def source_digest(folder):
  result = hashlib.sha256()
  for path in sorted(folder.rglob("*")):
    if path.is_dir() and not path.is_symlink():
      continue
    relative = str(path.relative_to(folder))
    result.update(relative.encode() + b"\0")
    result.update(str(path.lstat().st_mode & 0o777).encode() + b"\0")
    if path.is_symlink():
      result.update(os.readlink(path).encode())
    else:
      result.update(path.read_bytes())
  return result.hexdigest()


def bundle_libraries(native, private, host_abi):
  """Copy the host libraries a system update could replace beside the
  compositor, and return their sonames. The copies must be the versions the
  packages were built against."""
  problems = native.abi_problems(host_abi)
  if problems:
    raise RuntimeError("the host's libraries changed since the packages were built; run dev/macos/build-native:\n  " + "\n  ".join(problems))
  sonames = set()
  # A copied library can bring in another one from the list.
  while copies := native.host_copies(private, native.listings(private)):
    if sonames & copies.keys():
      raise RuntimeError("the loader ignores the private copy of " + ", ".join(sorted(sonames & copies.keys())))
    for soname, path in copies.items():
      shutil.copyfile(path, private / "usr/lib" / soname)
      (private / "usr/lib" / soname).chmod(0o755)
    sonames.update(copies)
  return sorted(sonames)


def write(path, content, executable=False):
  path.parent.mkdir(parents=True, exist_ok=True)
  path.write_text(content)
  path.chmod(0o755 if executable else 0o644)


def render(text, values):
  for key, value in values.items():
    text = text.replace("@@" + key + "@@", str(value))
  if re.search(r"@@[A-Z_]+@@", text):
    raise RuntimeError("unresolved preview template token")
  return text


def native_wrapper(prefix, binary, guard=True):
  return ("#!/bin/bash\nset -euo pipefail\n" + (f'source "{prefix}/session/guard"\n' if guard else "")
          + f'exec {LOADER} --library-path "{prefix}/usr/lib" "{prefix}/{binary}" "$@"\n')


def compositor_wrapper(prefix):
  # Plugins find their hook targets by reading Hyprland's own symbols through
  # /proc/self/exe, which is ld.so when the loader starts the program. Run the
  # binary itself; the preview configuration clears this variable before
  # Hyprland starts any client, so applications keep the system libraries.
  return (f'#!/bin/bash\nset -euo pipefail\nsource "{prefix}/session/guard"\n'
          f'export LD_LIBRARY_PATH="{prefix}/usr/lib"\nexec "{prefix}/usr/bin/Hyprland" "$@"\n')


def write_launchers(private, prefix):
  write(private / "session/bin/Hyprland", compositor_wrapper(prefix), executable=True)
  write(private / "session/bin/hyprctl", native_wrapper(prefix, "usr/bin/hyprctl"), executable=True)
  supervisor = (f'#!/bin/bash\nset -euo pipefail\nsource "{prefix}/session/guard"\n'
                + f'exec {LOADER} --library-path "{prefix}/usr/lib" "{prefix}/usr/bin/start-hyprland" --path "{prefix}/session/bin/Hyprland" -- --config "$HOME/.config/hypr/hyprland.lua" "$@"\n')
  write(private / "session/bin/start-hyprland", supervisor, executable=True)
  helper = private / "usr/lib/omarchy-hymission/hymission-search-input"
  helper.rename(helper.with_name("hymission-search-input.native"))
  write(helper, native_wrapper(prefix, "usr/lib/omarchy-hymission/hymission-search-input.native", guard=False), executable=True)


def install_applications(share, fork):
  """Desktop entries the profile adds ahead of the system's, by XDG_DATA_DIRS order."""
  shutil.copytree(fork / "dev/macos/applications", share / "applications", dirs_exist_ok=True)


def seed_profile(private, fork, prefix, values, materials):
  home = private / "profile/home"
  config = home / ".config"
  for directory in ("hypr", "omarchy", "foot", "alacritty", "kitty", "ghostty", "xdg-desktop-portal"):
    shutil.copytree(fork / "config" / directory, config / directory, symlinks=True)
  shutil.copy2(fork / "config/hyprland-mimeapps.list", config / "hyprland-mimeapps.list")
  write(home / ".XCompose", f'include "{prefix}/source/omarchy/default/xcompose"\n')
  templates = fork / "dev/macos/laptop-preview"
  write(config / "hypr/hyprland.lua", render((templates / "hyprland.lua").read_text(), values))
  write(home / ".bashrc", render((templates / "bashrc").read_text(), values))
  write(home / ".profile", f'. "{prefix}/session/environment"\n')
  write(home / ".bash_profile", f'source "{prefix}/session/environment"\n[[ -f $HOME/.bashrc ]] && source "$HOME/.bashrc"\n')
  write(config / "uwsm/env.d/99-everest-preview", f'. "{prefix}/session/environment"\n')
  # The wildcard native supervisor keeps its installed integration/plugin name.
  write(config / r"systemd/user/wayland-wm@start\x2dhyprland.service.d/10-keep-shell.conf", "[Service]\nKillMode=mixed\n")
  state = home / ".local/state/omarchy"
  write(state / "workspace-layouts/default.lua", 'o.workspace_mode({ default = "floating" })\n')
  shell_path = config / "omarchy/shell.json"
  shell = json.loads((fork / "dev/macos/profile-shell.json").read_text())
  shell["materials"] = {"layerGeometry": materials}
  write(shell_path, json.dumps(shell, indent=2) + "\n")
  # Use the designer's data-only opt-in generator; it never applies settings.
  with tempfile.TemporaryDirectory(prefix="everest-toolkit-") as temporary:
    toolkit = Path(temporary) / "profile"
    command([sys.executable, fork / "dev/macos/design/render-toolkit-profile.py", toolkit, "--mode", "dark"])
    shutil.copytree(toolkit / ".config", config, dirs_exist_ok=True)
  current = state / "current"
  runtime = home / ".runtime"
  runtime.mkdir(mode=0o700)
  environment = os.environ.copy()
  environment.update({"HOME": str(home), "OMARCHY_PATH": str(fork), "XDG_CONFIG_HOME": str(config),
                      "XDG_STATE_HOME": str(home / ".local/state"), "XDG_DATA_HOME": str(home / ".local/share"),
                      "XDG_CACHE_HOME": str(home / ".cache"), "XDG_RUNTIME_DIR": str(runtime),
                      "OMARCHY_THEME_OFFLINE": "1", "PATH": str(fork / "bin") + ":/usr/bin"})
  environment.pop("DBUS_SESSION_BUS_ADDRESS", None)
  environment.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
  command([fork / "bin/omarchy-theme-set", "everest-dark"], env=environment)
  shutil.rmtree(runtime)
  for path in (current / "theme").iterdir():
    if path.is_file() and path.suffix in (".conf", ".toml", ".ini", ".css", ".lua", ".json", ".theme"):
      try:
        path.write_text(path.read_text().replace(str(fork), prefix + "/source/omarchy"))
      except UnicodeDecodeError:
        pass
  # Headless theme selection points at the temporary copy. Pin the public URI.
  (current / "background").unlink(missing_ok=True)
  backgrounds = sorted((fork / "themes/everest-dark/backgrounds").iterdir())
  background = next(path for path in backgrounds if path.is_file())
  (current / "background").symlink_to(prefix + "/source/omarchy/themes/everest-dark/backgrounds/" + background.name)


def stage(args):
  if os.geteuid() == 0:
    raise RuntimeError("staging requires no privileges; run as the daily user")
  fork, artifacts, destination = (Path(value).expanduser().resolve() for value in (args.fork, args.artifacts, args.destdir))
  prefix = str(PurePosixPath(args.prefix))
  if not re.fullmatch(r"/opt/[A-Za-z0-9_-]+", prefix):
    raise RuntimeError("private prefix must be one directory directly below /opt")
  system_roots = ("/etc", "/usr", "/opt", "/bin", "/sbin", "/lib", "/lib64", "/boot", "/root", "/proc", "/sys", "/dev", "/run")
  if destination.exists() or destination == Path("/") or any(destination.is_relative_to(Path(path)) for path in system_roots):
    raise RuntimeError("destdir must be a new staging directory outside the live prefix")
  if destination.is_relative_to(fork) or fork.is_relative_to(destination):
    raise RuntimeError("destdir must be outside the fork to avoid recursively copying staged output")
  if not re.fullmatch(r"[a-z_][a-z0-9_-]{0,30}", args.user) or args.user == pwd.getpwuid(os.getuid()).pw_name:
    raise RuntimeError("choose a distinct dedicated test username")
  try:
    account = pwd.getpwnam(args.user)
  except KeyError:
    account = None
  if args.user == "root" or account and account.pw_uid in (0, os.getuid()):
    raise RuntimeError("preview account must have a distinct non-root UID")
  if not (fork / "AGENTS.md").is_file() or not (fork / "shell/shell.qml").is_file():
    raise RuntimeError("fork does not point to the Omarchy source checkout")
  pins = recipe_pins(fork)
  expected = {name: pin["version"] for name, pin in pins.items()}
  packages = select_packages(artifacts, pins)
  specification = importlib.util.spec_from_file_location("check_native", fork / "dev/macos/laptop-preview/check-native.py")
  native = importlib.util.module_from_spec(specification)
  specification.loader.exec_module(native)
  host_abi = build_abi(packages, native.HOST_ABI)
  # The commit alone does not identify a working tree with local changes.
  source_changes = sorted(command(["git", "-C", fork, "diff", "--name-only", "HEAD"]).splitlines()
                          + command(["git", "-C", fork, "ls-files", "--others", "--exclude-standard", "--directory"]).splitlines())
  gtk_version = gtk_runtime_version()
  inherited_icons = {theme: f"/usr/share/icons/{theme}/index.theme" for theme in SYSTEM_ICON_THEMES}
  for theme, path in inherited_icons.items():
    if not Path(path).is_file():
      raise RuntimeError(f"Everest icon inheritance requires the installed {theme} icon theme")
  destination.parent.mkdir(parents=True, exist_ok=True)
  with tempfile.TemporaryDirectory(prefix=".laptop-preview-", dir=destination.parent) as temporary:
    bundle = Path(temporary) / "bundle"
    private = bundle / prefix.lstrip("/")
    private.mkdir(parents=True)
    for package in packages.values():
      extract_package(package["path"], private)
    manifest_values = dict(line.split("=", 1) for line in (private / "usr/share/omarchy-hymission/compatibility").read_text().splitlines() if "=" in line)
    recipe = (fork / "dev/macos/packages/hymission-0.57/PKGBUILD").read_text()
    commits = {field: re.search(r"^" + field + r"=([a-f0-9]{40})$", recipe, re.MULTILINE).group(1)
               for field in ("_commit", "_hyprland_commit")}
    validate_compatibility(manifest_values, expected, commits)
    fork_copy = private / "source/omarchy"
    copy_source(fork, fork_copy)
    if "OMARCHY_MACOS_PREFIX" not in (fork_copy / "default/hypr/macos-plugins.lua").read_text() or "OMARCHY_MACOS_PREFIX" not in (fork_copy / "default/hypr/workspace-modes.lua").read_text():
      raise RuntimeError("fork profile/titlebar loader lacks private-prefix integration")
    values = {"PREFIX": prefix, "USER": args.user, "DAILY_UID": os.getuid(), "MATERIALS": str(args.materials).lower()}
    templates = fork / "dev/macos/laptop-preview"
    for filename in ("environment", "guard", "start", "seed-user.py", "check-native.py", "activate-toolkit"):
      write(private / "session" / filename, render((templates / filename).read_text(), values), executable=filename in ("start", "activate-toolkit"))
    shutil.copytree(fork_copy / "etc/xkb", private / "etc/xkb")
    for name, reason in (("omarchy-theme-set-browser", "Browser policies are system-wide; preview uses its own native-frame preference."),
                         ("omarchy-theme-set-keyboard", "Keyboard lighting is shared hardware; preview theme changes leave it alone.")):
      write(private / "session/bin" / name, f'#!/bin/bash\nset -euo pipefail\nsource "{prefix}/session/guard"\n# {reason}\nexit 0\n', executable=True)
    write_launchers(private, prefix)
    seed_profile(private, fork_copy, prefix, values, args.materials)
    # The headless theme switch links app icons into ~/.local/share by absolute
    # path through this temporary folder, so they dangle once the bundle moves.
    # seed-user.py never copies ~/.local/share, so nothing reads them.
    shutil.rmtree(private / "profile/home/.local/share/icons", ignore_errors=True)
    install_applications(private / "usr/share", fork_copy)
    required_assets = ("usr/share/icons/Everest/index.theme", "usr/share/icons/Everest/icon-theme.cache",
                       "usr/share/themes/Everest-Light/gtk-4.0/gtk.css", "usr/share/themes/Everest-Dark/gtk-4.0/gtk.css",
                       "source/omarchy/themes/everest-dark/backgrounds/00-alpenglow.png")
    for relative in required_assets:
      if not (private / relative).is_file():
        raise RuntimeError("private appearance asset is missing: " + relative)
    keymap_environment = os.environ.copy()
    keymap_environment["XKB_CONFIG_EXTRA_PATH"] = str(private / "etc/xkb")
    keymap_environment["XDG_CONFIG_HOME"] = str(private / "profile/home/.config")
    keymap_environment["HOME"] = str(private / "profile/home")
    keymap = command(["xkbcli", "compile-keymap", "--layout", "us", "--options", "omarchy:shift_caps_compose"], env=keymap_environment)
    caps = re.search(r"key\s+<CAPS>\s*\{([^{}]*)\};", keymap, re.DOTALL)
    if not caps or not all(value in caps[1] for value in ("TWO_LEVEL", "Caps_Lock", "Multi_key", "LockMods", "NoAction")):
      raise RuntimeError("private XKB option did not compile to the expected compose/caps keymap")
    # Verify native runtime dependencies without starting a compositor or GTK.
    # The same check runs again from check-runtime and every preview start.
    private_libraries = bundle_libraries(native, private, host_abi)
    listings, problems = native.check(private, host_abi, private_libraries)
    if problems:
      raise RuntimeError("native runtime closure does not match this host:\n  " + "\n  ".join(problems))
    closure = {binary: output for binary, (_, output) in listings.items()}
    check = ("#!/bin/bash\nset -euo pipefail\n" + f'python3 -I "{prefix}/session/check-native.py" "{prefix}"'
             + '\npython3 - <<\'PY\'\nimport ctypes\nlibrary = ctypes.CDLL("libgtk-4.so.1")\nversion = tuple(getattr(library, "gtk_get_" + field + "_version")() for field in ("major", "minor", "micro"))\nif version < (4, 20, 0):\n  raise SystemExit("Everest toolkit requires GTK >= 4.20")\nprint("GTK runtime:", ".".join(map(str, version)))\nPY\n'
             + f'XKB_CONFIG_EXTRA_PATH="{prefix}/etc/xkb" xkbcli compile-keymap --kccgst --layout us --options omarchy:shift_caps_compose | grep -F "omarchy(shift_caps_compose)"\n')
    check += "\n".join(f'test -r "{prefix}/{relative}"' for relative in required_assets) + "\n"
    check += "\n".join(f'test -r "{path}"' for path in inherited_icons.values()) + "\n"
    write(private / "session/check-runtime", check, executable=True)
    write(bundle / "usr/share/wayland-sessions/everest-nocturne-preview.desktop",
          f"[Desktop Entry]\nName=Everest Nocturne preview\nComment=Dedicated {args.user} test login; daily Omarchy remains available\nExec={prefix}/session/start\nTryExec={prefix}/session/start\nType=Application\nDesktopNames=Hyprland\n")
    manifest = {"format": 1, "bundle_id": uuid.uuid4().hex, "created_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "prefix": prefix, "test_user": args.user, "daily_uid": os.getuid(), "materials_opt_in": args.materials,
                "appearance": {"theme": "everest-dark", "gtk_theme": "Everest-Dark", "icon_theme": "Everest",
                               "wallpaper": "source/omarchy/themes/everest-dark/backgrounds/00-alpenglow.png",
                               "required_assets": list(required_assets), "system_icon_inheritance": inherited_icons},
                "source_commit": command(["git", "-C", fork, "rev-parse", "HEAD"]), "source_tree_sha256": source_digest(fork_copy),
                "source_dirty": bool(source_changes), "source_changes": source_changes,
                "packages": [{key: str(value) for key, value in package.items() if key != "built_with"} for package in packages.values()],
                "plugin_compatibility": manifest_values, "host_abi": host_abi, "private_libraries": private_libraries,
                "gtk_runtime": {"version": ".".join(map(str, gtk_version)), "minimum": "4.20.0"},
                "private_xkb": {"compile_keymap": "passed", "files": {str(path.relative_to(private)): digest(path) for path in (private / "etc/xkb").rglob("*") if path.is_file()}},
                "native_dependency_closure": {binary: result.replace(str(private), prefix) for binary, result in closure.items()}}
    write(private / "session/manifest.json", json.dumps(manifest, indent=2) + "\n")
    write(bundle / "MANIFEST.json", json.dumps(manifest, indent=2) + "\n")
    document = render((fork / "dev/macos/laptop-preview.md").read_text(), {**values, "DESTDIR": str(destination)})
    write(bundle / "INSTALL.md", document)
    staging_links = [str(path.relative_to(bundle)) for path in bundle.rglob("*")
                     if path.is_symlink() and Path(temporary) in Path(os.readlink(path)).parents]
    if staging_links:
      raise RuntimeError("links point into the temporary staging folder:\n  " + "\n  ".join(staging_links[:20]))
    bundle.rename(destination)
  print(json.dumps({"staged": str(destination), "prefix": prefix, "test_user": args.user, "materials_opt_in": args.materials,
                    "packages": expected, "host_system_modified": False}, indent=2))


if __name__ == "__main__":
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--artifacts", required=True, help="directory containing the six source-pinned native, toolkit and icon package archives")
  arguments.add_argument("--destdir", required=True, help="new staging directory; never a live system path")
  arguments.add_argument("--fork", default=str(Path(__file__).resolve().parents[2]), help="Omarchy fork checkout to freeze into the bundle")
  arguments.add_argument("--prefix", default="/opt/everest-macos", help="future private installation prefix")
  arguments.add_argument("--user", default="everest-preview", help="future dedicated test account, distinct from the daily user")
  arguments.add_argument("--materials", action="store_true", help="opt in to the native optical material experiment after VM validation")
  try:
    stage(arguments.parse_args())
  except Exception as error:
    print("stage-laptop-preview:", error, file=sys.stderr)
    sys.exit(1)
