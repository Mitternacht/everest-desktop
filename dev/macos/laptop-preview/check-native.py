"""Check the private native stack against this host's libraries without starting it."""

import json
from pathlib import Path
import re
import subprocess
import sys

LOADER = "/usr/lib/ld-linux-x86-64.so.2"
# One group per process: its executable, then the plugins loaded into it.
PROCESSES = (("usr/bin/Hyprland", "usr/lib/omarchy-hymission/hymission.so", "usr/lib/omarchy-hyprland-titlebars/titlebars.so"),
             ("usr/bin/hyprctl",), ("usr/bin/start-hyprland",), ("usr/lib/omarchy-hymission/hymission-search-input.native",))
# Host libraries without an ABI promise inside one soname. The private
# compositor and plugins were compiled against exact versions of these.
HOST_ABI = ("aquamarine", "hyprcursor", "hyprgraphics", "hyprlang", "hyprwire")
# Libraries staging copies beside the compositor: those five, and the ones whose
# soname changes with nearly every release, so a system update cannot take them
# away. libSPIRV-Tools stays the host's, because its soname never changes and
# Mesa loads it into the same process.
PRIVATE = ("libaquamarine", "libhyprcursor", "libhyprgraphics", "libhyprlang", "libhyprwire", "libhyprutils",
           "libre2", "libabsl_", "libmuparser", "liblua", "libglslang", "libdisplay-info", "libzip", "libtomlplusplus",
           "libjxl", "libhwy", "libxcb-errors")


def trace(root, relative, executable):
  # The loader stops before main(). For executables, binding every symbol now
  # also reports one that a same-soname host rebuild no longer provides.
  # Plugins legitimately leave compositor symbols for Hyprland to provide.
  environment = {"LD_TRACE_LOADED_OBJECTS": "1"}
  if executable:
    environment.update(LD_BIND_NOW="1", LD_WARN="1")
  result = subprocess.run([LOADER, "--library-path", str(root / "usr/lib"), str(root / relative)],
                          env=environment, capture_output=True, text=True)
  return result.returncode, result.stdout + result.stderr


def resolved(output):
  """The (soname, path) pairs of one loader listing."""
  for line in output.splitlines():
    match = re.match(r"(\S+) => (/\S+)", line.strip())
    if match:
      yield Path(match[1]).name, Path(match[2])


def host_copies(root, listings):
  """What staging must copy: private libraries the listings still take from the host."""
  return {soname: path for _, output in listings.values() for soname, path in resolved(output)
          if soname.startswith(PRIVATE) and not path.is_relative_to(root / "usr/lib")}


def closure_problems(root, listings, private=()):
  problems = []
  for group in PROCESSES:
    sonames = {}
    for relative in group:
      status, output = listings[relative]
      if status:
        problems.append(f"{relative}: the loader exited with status {status}")
      for line in output.splitlines():
        line = line.strip()
        if line.startswith("undefined symbol") or line.endswith("=> not found"):
          problems.append(f"{relative}: {line}")
      for soname, path in resolved(output):
        sonames.setdefault(soname.split(".so", 1)[0], set()).add(soname)
        if (soname.startswith("libhyprutils.so") or soname in private) and not path.is_relative_to(root / "usr/lib"):
          problems.append(f"{relative}: {soname} resolves to host {path}, not the private copy")
    # Host libraries rebuilt for a new soname would share one process with the
    # private copy and exchange objects across two ABIs.
    for stem, names in sorted(sonames.items()):
      if len(names) > 1:
        problems.append(f"{group[0]}: one process would load " + " and ".join(sorted(names)))
  return problems


def host_versions(names):
  result = subprocess.run(["pacman", "-Q", *names], capture_output=True, text=True)
  installed = dict(line.split(" ", 1) for line in result.stdout.splitlines() if " " in line)
  return {name: installed.get(name, "not installed") for name in names}


def abi_problems(expected):
  if not expected:
    return ["no host library versions were recorded at staging"]
  installed = host_versions(sorted(expected))
  return [f"host {name} is {installed[name]}; the private stack was built against {version}"
          for name, version in sorted(expected.items()) if installed[name] != version]


def listings(root):
  return {relative: trace(root, relative, relative == group[0]) for group in PROCESSES for relative in group}


def check(root, host_abi, private=()):
  found = listings(root)
  # With its own copies of those libraries, the stack no longer depends on
  # which versions the host has.
  return found, closure_problems(root, found, private) + ([] if private else abi_problems(host_abi))


if __name__ == "__main__":
  prefix = Path(sys.argv[1])
  manifest = json.loads((prefix / "session/manifest.json").read_text())
  _, problems = check(prefix, manifest["host_abi"], manifest.get("private_libraries", ()))
  if problems:
    print("The native stack no longer matches this host. Rebuild and restage it:", *problems, sep="\n  ", file=sys.stderr)
    sys.exit(1)
  print("Native closure is complete:", ", ".join(f"{name} {version}" for name, version in sorted(manifest["host_abi"].items())))
