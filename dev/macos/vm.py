"""Persistent desktop-development VM; deliberately independent of the daily session."""

import argparse
import base64
import contextlib
import fcntl
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile
import time
import uuid


class VmError(Exception):
  pass


def run(args, **kwargs):
  return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def copy_file(source, target):
  # Reflink on Btrfs; a sparse copy elsewhere. Checkpoints never modify a parent.
  run(["cp", "--reflink=auto", "--sparse=always", "--", source, target])


def ensure_ssh_port_available(port):
  with socket.socket() as probe:
    # Match QEMU's listener: accepted connections can outlive the old listener
    # in TIME_WAIT after a clean shutdown. A live listener still blocks bind.
    probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
      probe.bind(("127.0.0.1", port))
    except OSError as error:
      raise VmError(f"SSH port {port} is in use") from error


class Qmp:
  def __init__(self, path):
    self.socket = socket.socket(socket.AF_UNIX)
    self.socket.settimeout(10)
    self.socket.connect(str(path))
    self.file = self.socket.makefile("rwb")
    greeting = self.read()
    if "QMP" not in greeting:
      raise VmError("invalid QMP greeting")
    self.execute("qmp_capabilities")

  def __enter__(self):
    return self

  def __exit__(self, *_):
    self.file.close()
    self.socket.close()

  def read(self):
    line = self.file.readline()
    if not line:
      raise VmError("QMP connection closed")
    return json.loads(line)

  def execute(self, command, arguments=None):
    request_id = str(uuid.uuid4())
    request = {"execute": command, "id": request_id}
    if arguments is not None:
      request["arguments"] = arguments
    self.file.write(json.dumps(request).encode() + b"\n")
    self.file.flush()
    while True:
      reply = self.read()
      if reply.get("id") == request_id:
        if "error" in reply:
          raise VmError(reply["error"].get("desc", str(reply["error"])))
        return reply.get("return")


class Vm:
  def __init__(self, state, base=None, port=None):
    self.state = Path(state).expanduser().resolve()
    self.base_override = Path(base).expanduser().resolve() if base else None
    self.port_override = port
    self.settings = None

  @property
  def disk(self):
    return self.state / "dev.qcow2"

  @property
  def firmware(self):
    return self.state / "ovmf_vars.fd"

  @property
  def qmp_path(self):
    return self.state / "qmp.sock"

  @contextlib.contextmanager
  def locked(self):
    self.state.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (self.state / "controller.lock").open("a") as lock:
      try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
      except BlockingIOError as error:
        raise VmError("another controller operation is using this VM") from error
      yield

  def load(self):
    settings_path = self.state / "settings.json"
    if settings_path.exists():
      self.settings = json.loads(settings_path.read_text())
      if self.base_override and str(self.base_override) != self.settings["base"]:
        raise VmError("base differs from this VM's recorded base; use a new state directory")
      if self.port_override and self.port_override != self.settings["port"]:
        raise VmError("SSH port differs from this VM's recorded port; use a new state directory")
    return self.settings

  def initialize(self):
    fresh = self.load() is None
    if fresh:
      if not self.base_override:
        raise VmError("first start requires --base IMAGE or MACOS_VM_BASE")
      if not self.base_override.is_file():
        raise VmError(f"base image does not exist: {self.base_override}")
      if self.base_override == self.disk:
        raise VmError("base image cannot be the development overlay")
      image = json.loads(run(["qemu-img", "info", "--output=json", self.base_override], capture_output=True).stdout)
      if image["format"] != "qcow2":
        raise VmError("base must be a qcow2 image")
      self.settings = {"base": str(self.base_override), "port": self.port_override or 2226,
                       "uuid": str(uuid.uuid4()), "version": 1}
      if self.disk.exists() or self.firmware.exists():
        raise VmError("untracked disk or firmware already exists; use another state directory")
    if not Path(self.settings["base"]).is_file():
      raise VmError(f"recorded base image is missing: {self.settings['base']}")
    if fresh:
      run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", self.settings["base"], self.disk])
      copy_file(os.environ.get("MACOS_VM_OVMF_VARS", "/usr/share/edk2/x64/OVMF_VARS.4m.fd"), self.firmware)
    elif not self.disk.is_file() or not self.firmware.is_file():
      raise VmError("recorded VM disk or firmware is missing; refusing to recreate/reset it")
    key = self.state / "id_ed25519"
    if not key.exists():
      if fresh:
        run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "macos-desktop-vm", "-f", key])
      else:
        raise VmError("recorded VM SSH key is missing; refusing to replace its identity")
    if not key.with_suffix(".pub").is_file():
      raise VmError("VM SSH public key is missing")
    if fresh:
      (self.state / "settings.json").write_text(json.dumps(self.settings, indent=2) + "\n")

  def pid(self):
    try:
      pid = int((self.state / "qemu.pid").read_text().strip())
      arguments = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
    except (FileNotFoundError, ProcessLookupError, ValueError):
      return None
    # A recycled PID must never be mistaken for our VM.
    if self.settings is None:
      self.load()
    expected = str(self.disk).encode()
    disk_matches = any(arg.startswith(b"file=" + expected + b",") for arg in arguments)
    uuid_matches = self.settings and self.settings["uuid"].encode() in arguments
    if disk_matches and uuid_matches:
      return pid
    if arguments:
      raise VmError("PID file points at another process; refusing to operate on it")
    return None

  def require_running(self):
    if not self.pid():
      raise VmError("development VM is stopped; run start first")

  def require_stopped(self):
    if self.pid():
      raise VmError("stop the development VM before changing checkpoints")
    if self.disk.exists():
      # Also catches another QEMU/NBD process holding this disk outside our wrapper.
      run(["qemu-img", "info", "--output=json", self.disk], capture_output=True)

  def ssh_args(self):
    if self.settings is None:
      self.load()
    if self.settings is None:
      raise VmError("development VM has not been initialized")
    return ["ssh", "-i", str(self.state / "id_ed25519"), "-p", str(self.settings["port"]),
            "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=accept-new",
            "-o", f"UserKnownHostsFile={self.state / 'known_hosts'}", "-o", "LogLevel=ERROR",
            "-o", "ConnectTimeout=3", "omarchy@127.0.0.1"]

  def start(self, memory, cpus, timeout):
    self.initialize()
    if self.pid():
      print(f"Already running (PID {self.pid()}).")
    else:
      self.require_stopped()
      ensure_ssh_port_available(self.settings["port"])
      if not os.access("/dev/kvm", os.R_OK | os.W_OK):
        raise VmError("/dev/kvm is unavailable")
      public_key = (self.state / "id_ed25519.pub").read_text().strip()
      credential = ("d /home/omarchy/.ssh 0700 omarchy omarchy -\n"
                    f"f+ /home/omarchy/.ssh/authorized_keys 0600 omarchy omarchy - {public_key}\n")
      encoded = base64.b64encode(credential.encode()).decode()
      device = "virtio-vga"
      display = "none"
      environment = os.environ.copy()
      if os.environ.get("MACOS_VM_GL") == "1":
        render_node = os.environ.get("MACOS_VM_RENDER_NODE")
        if not render_node or not os.access(render_node, os.R_OK | os.W_OK):
          raise VmError("GL mode requires an accessible MACOS_VM_RENDER_NODE (choose the integrated GPU)")
        device = "virtio-vga-gl"
        display = f"egl-headless,rendernode={render_node}"
      if os.environ.get("MACOS_VM_QEMU_MODULE_DIR"):
        environment["QEMU_MODULE_DIR"] = os.environ["MACOS_VM_QEMU_MODULE_DIR"]
      if os.environ.get("MACOS_VM_LIBRARY_PATH"):
        environment["LD_LIBRARY_PATH"] = os.environ["MACOS_VM_LIBRARY_PATH"] + (":" + environment["LD_LIBRARY_PATH"] if environment.get("LD_LIBRARY_PATH") else "")
      self.qmp_path.unlink(missing_ok=True)
      (self.state / "qemu.pid").unlink(missing_ok=True)
      args = ["qemu-system-x86_64", "-name", "macos-desktop-dev", "-enable-kvm", "-cpu", "host",
              "-machine", "q35,accel=kvm", "-smp", str(cpus), "-m", memory,
              "-drive", "if=pflash,format=raw,readonly=on,file=" + os.environ.get("MACOS_VM_OVMF_CODE", "/usr/share/edk2/x64/OVMF_CODE.4m.fd"),
              "-drive", f"if=pflash,format=raw,file={self.firmware}",
              "-drive", f"file={self.disk},format=qcow2,if=none,id=d0", "-device", "virtio-blk-pci,drive=d0",
              "-uuid", self.settings["uuid"], "-smbios", f"type=11,value=io.systemd.credential.binary:tmpfiles.extra={encoded}",
              "-device", device, "-device", "virtio-rng-pci", "-display", display,
              "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{self.settings['port']}-:22", "-device", "virtio-net-pci,netdev=n0",
              "-qmp", f"unix:{self.qmp_path},server=on,wait=off", "-pidfile", str(self.state / "qemu.pid"), "-daemonize"]
      run(args, env=environment)
      print(f"Started development VM (PID {self.pid()}, SSH 127.0.0.1:{self.settings['port']}).", flush=True)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
      self.require_running()
      result = subprocess.run(self.ssh_args() + ["true"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
      if result.returncode == 0:
        print("SSH ready. Use vm ssh [COMMAND ...].")
        return
      time.sleep(0.5)
    raise VmError("SSH readiness timed out; VM remains running for diagnosis (status/screenshot/stop)")

  def stop(self, timeout):
    if not self.pid():
      print("Development VM is already stopped.")
      return
    deadline = time.monotonic() + timeout
    # The desktop intercepts ACPI's power button for its menu. Run from the
    # guest user manager, which has the active desktop's authorization context.
    # --no-ask-password forbids an interactive authorization prompt over SSH.
    try:
      result = subprocess.run(self.ssh_args() + ["systemd-run --user --quiet --wait --pipe -- systemctl --no-ask-password poweroff --no-wall"],
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=min(timeout, 10))
      requested = result.returncode == 0
    except subprocess.TimeoutExpired:
      requested = False
    if not requested and self.pid():
      # Poweroff can tear down the user unit or SSH transport before either
      # reports success. Let QEMU finish before interpreting that as denial.
      teardown_deadline = min(deadline, time.monotonic() + 2)
      while time.monotonic() < teardown_deadline and self.pid():
        time.sleep(0.1)
    if not requested and self.pid():
      print("Guest poweroff command unavailable or denied; requesting ACPI shutdown.", flush=True)
      try:
        with Qmp(self.qmp_path) as qmp:
          qmp.execute("system_powerdown")
      except (OSError, VmError):
        if self.pid():
          raise
    while time.monotonic() < deadline:
      if not self.pid():
        print("Development VM powered off.")
        return
      time.sleep(0.25)
    raise VmError("guest did not power off in time; VM left running, no force-stop was attempted")

  def status(self):
    self.load()
    status = {"state": str(self.state), "initialized": self.settings is not None, "pid": self.pid(), "running": False}
    if self.settings:
      status.update(self.settings)
    if status["pid"]:
      status["running"] = True
      with Qmp(self.qmp_path) as qmp:
        status["qemu"] = qmp.execute("query-status")
    return status

  def checkpoint_path(self, name):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", name):
      raise VmError("checkpoint name must be 1–64 letters, digits, dots, underscores or dashes, starting with a letter or digit")
    return self.state / "checkpoints" / name

  def checkpoint(self, name):
    self.require_stopped()
    target = self.checkpoint_path(name)
    if target.exists():
      raise VmError("checkpoint already exists; choose a new name")
    if not self.disk.is_file() or not self.firmware.is_file() or not (self.state / "settings.json").is_file():
      raise VmError("development VM is not initialized")
    run(["qemu-img", "check", "-q", self.disk])
    target.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".checkpoint-", dir=target.parent) as temporary:
      scratch = Path(temporary)
      for filename in ("dev.qcow2", "ovmf_vars.fd", "settings.json"):
        copy_file(self.state / filename, scratch / filename)
      (scratch / "checkpoint.json").write_text(json.dumps({"created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "name": name}, indent=2) + "\n")
      # Rename an inner directory, allowing TemporaryDirectory to clean only its wrapper.
      complete = scratch / "complete"
      complete.mkdir()
      for filename in ("dev.qcow2", "ovmf_vars.fd", "settings.json", "checkpoint.json"):
        (scratch / filename).rename(complete / filename)
      complete.rename(target)
    print(f"Checkpoint saved: {target}")

  def restore(self, name):
    self.require_stopped()
    target = self.checkpoint_path(name)
    if not all((target / filename).is_file() for filename in ("dev.qcow2", "ovmf_vars.fd", "settings.json")):
      raise VmError("checkpoint is missing or incomplete")
    self.load()
    if json.loads((target / "settings.json").read_text()) != self.settings:
      raise VmError("checkpoint belongs to a different VM identity or base")
    run(["qemu-img", "check", "-q", target / "dev.qcow2"])
    backup = "before-restore-" + time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()) + "-" + uuid.uuid4().hex[:6]
    self.checkpoint(backup)
    with tempfile.TemporaryDirectory(prefix=".restore-", dir=self.state) as temporary:
      scratch = Path(temporary)
      for filename in ("dev.qcow2", "ovmf_vars.fd"):
        copy_file(target / filename, scratch / filename)
      for filename in ("dev.qcow2", "ovmf_vars.fd"):
        (scratch / filename).replace(self.state / filename)
    print(f"Restored {name}. Previous state retained as {backup}.")

  def list_checkpoints(self):
    folder = self.state / "checkpoints"
    if folder.exists():
      for target in sorted(folder.iterdir()):
        if (target / "checkpoint.json").is_file():
          metadata = json.loads((target / "checkpoint.json").read_text())
          print(f"{target.name}\t{metadata['created_utc']}")

  def screenshot(self, destination, image_format=None):
    self.require_running()
    destination = Path(destination).expanduser().resolve()
    suffix_format = {".png": "png", ".ppm": "ppm"}.get(destination.suffix.lower())
    if not suffix_format:
      raise VmError("screenshot destination must have a .png or .ppm extension")
    if image_format and image_format != suffix_format:
      raise VmError("screenshot format must match the destination extension")
    image_format = image_format or suffix_format
    if destination.exists():
      raise VmError("screenshot destination already exists; choose a new filename")
    if not destination.parent.is_dir():
      raise VmError("screenshot destination directory does not exist")
    with tempfile.TemporaryDirectory(prefix=".vm-screenshot-", dir=destination.parent) as temporary:
      capture = Path(temporary) / ("capture." + image_format)
      try:
        with Qmp(self.qmp_path) as qmp:
          qmp.execute("screendump", {"filename": str(capture), "format": image_format})
        data = capture.read_bytes()
      except VmError as error:
        if image_format != "png":
          raise VmError(f"QMP capture failed: {error}. Use a .png destination to allow guest capture on accelerated displays.") from error
        print(f"QMP capture unavailable ({error}); capturing the guest desktop.", file=sys.stderr)
        result = subprocess.run(self.ssh_args() + ["systemd-run --user --quiet --wait --pipe -- grim -t png -"],
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
        if result.returncode != 0:
          raise VmError("guest capture failed: " + result.stderr.decode(errors="replace").strip())
        data = result.stdout
      if image_format == "png" and not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise VmError("capture returned invalid PNG data")
      if image_format == "ppm" and not data.startswith(b"P6\n"):
        raise VmError("capture returned invalid PPM data")
      with destination.open("xb") as output:
        output.write(data)
    print(destination)


def parser():
  default_state = Path(__file__).resolve().parents[2].parent / "vm"
  result = argparse.ArgumentParser(description="Isolated persistent Omarchy desktop-development VM. The base image is never modified.",
                                   epilog="State defaults outside this checkout. No command resets/deletes the VM; stop never force-kills it. Screenshots use their .png or .ppm extension; PNG can fall back to guest capture. Environment: MACOS_VM_STATE, MACOS_VM_BASE, MACOS_VM_SSH_PORT, MACOS_VM_MEMORY, MACOS_VM_CPUS, MACOS_VM_OVMF_CODE, MACOS_VM_OVMF_VARS. Optional accelerated graphics: MACOS_VM_GL=1, MACOS_VM_RENDER_NODE, MACOS_VM_QEMU_MODULE_DIR, MACOS_VM_LIBRARY_PATH (applied only to QEMU).")
  result.add_argument("--state", default=os.environ.get("MACOS_VM_STATE", str(default_state)), help="persistent state directory")
  result.add_argument("--base", default=os.environ.get("MACOS_VM_BASE"), help="pristine qcow2 image, required for first start")
  result.add_argument("--port", type=int, default=int(os.environ["MACOS_VM_SSH_PORT"]) if "MACOS_VM_SSH_PORT" in os.environ else None, help="localhost SSH port (first start: 2226)")
  commands = result.add_subparsers(dest="command", required=True)
  start = commands.add_parser("start", help="boot the persistent overlay and await SSH")
  start.add_argument("--memory", default=os.environ.get("MACOS_VM_MEMORY", "4G"))
  start.add_argument("--cpus", type=int, default=int(os.environ.get("MACOS_VM_CPUS", "4")))
  start.add_argument("--timeout", type=float, default=180)
  status = commands.add_parser("status", help="print machine state")
  status.add_argument("--json", action="store_true")
  ssh = commands.add_parser("ssh", help="connect or execute a guest command; stdin passes through")
  ssh.add_argument("args", nargs=argparse.REMAINDER)
  stop = commands.add_parser("stop", help="request graceful shutdown; never kill on timeout")
  stop.add_argument("--timeout", type=float, default=45)
  checkpoint = commands.add_parser("checkpoint", help="save disk and firmware while stopped")
  checkpoint.add_argument("name")
  restore = commands.add_parser("restore", help="restore offline checkpoint, preserving current state in another checkpoint")
  restore.add_argument("name")
  commands.add_parser("list", help="list offline checkpoints")
  screenshot = commands.add_parser("screenshot", help="capture through QMP, falling back to the guest for PNG")
  screenshot.add_argument("destination", help="new output .png or .ppm path")
  screenshot.add_argument("--format", choices=("png", "ppm"), help="image format (must match filename; inferred by default)")
  return result


def main():
  args = parser().parse_args()
  if args.port is not None and not 1024 <= args.port <= 65535:
    raise VmError("SSH port must be between 1024 and 65535")
  if args.command == "start" and (args.cpus < 1 or args.timeout <= 0):
    raise VmError("CPU count and timeout must be positive")
  if args.command == "stop" and args.timeout <= 0:
    raise VmError("timeout must be positive")
  vm = Vm(args.state, args.base, args.port)
  if args.command == "ssh":
    vm.load()
    vm.require_running()
    remote = args.args[1:] if args.args[:1] == ["--"] else args.args
    return subprocess.call(vm.ssh_args() + remote)
  with vm.locked():
    vm.load()
    if args.command == "start":
      vm.start(args.memory, args.cpus, args.timeout)
    elif args.command == "stop":
      vm.stop(args.timeout)
    elif args.command == "status":
      state = vm.status()
      if args.json:
        print(json.dumps(state, indent=2))
      else:
        print(f"{'Running' if state['running'] else 'Stopped'}: {vm.state}")
        if state["initialized"]:
          print(f"Base: {state['base']}\nSSH: 127.0.0.1:{state['port']}\nUUID: {state['uuid']}")
    elif args.command == "checkpoint":
      vm.checkpoint(args.name)
    elif args.command == "restore":
      vm.restore(args.name)
    elif args.command == "list":
      vm.list_checkpoints()
    elif args.command == "screenshot":
      vm.screenshot(args.destination, args.format)
  return 0


if __name__ == "__main__":
  try:
    sys.exit(main())
  except (VmError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
    print(f"vm: {error}", file=sys.stderr)
    sys.exit(1)
