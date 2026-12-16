# Desktop development VM

`./dev/macos/vm` owns an isolated persistent development overlay. It never starts or stops the existing `boot`/`work` environment and never writes to its base image. It requires the host's QEMU, OpenSSH, Python 3 and accessible KVM; it does not install packages.

Supply the pristine base on first start:

```bash
./dev/macos/vm --base /path/to/omarchy-4.0.6.qcow2 start
./dev/macos/vm status --json
./dev/macos/vm ssh uname -r
./dev/macos/vm screenshot /absolute/path/desktop.png
./dev/macos/vm stop
./dev/macos/vm checkpoint pristine
```

State defaults to `../vm` beside this checkout. Override it with `--state` or `MACOS_VM_STATE`. It contains the overlay, UEFI variables, a stable UUID, an SSH key, pinned SSH host keys, a QMP socket and named checkpoints. The default localhost SSH port is 2226; set `--port` on first start to choose another. The recorded base and port cannot subsequently change through an environment override.

The controller first requests noninteractive guest shutdown through its user manager, then falls back to ACPI if unavailable or denied. It allows a short teardown grace period when shutdown closes SSH before the command returns success, and reports a timeout without killing the guest. Startup permits the previous SSH connection's TCP TIME_WAIT state while still rejecting an active listener on the selected port. Both checkpoint and restore require a stopped VM and refuse a disk held by another QEMU/NBD process. Checkpoints include the overlay and UEFI variables. Restoring automatically preserves the current state in a `before-restore-*` checkpoint. There is no reset or delete command. Preserve the base file and state directory together; moving or deleting a backing image breaks its dependent overlays.

```bash
./dev/macos/vm list
./dev/macos/vm restore pristine
./dev/macos/vm start
```

`ssh` passes stdin through, so guest provisioning can use `./dev/macos/vm ssh bash -s <script.sh`. The sealed image accepts the generated SSH key through its systemd firmware credential; the controller does not enable password SSH. CPU and memory defaults are 4 vCPUs and 4 GiB, configurable through `start --cpus`, `start --memory`, `MACOS_VM_CPUS` and `MACOS_VM_MEMORY`.

For accelerated rendering, supply a compatible QEMU GL runtime and explicitly choose the integrated GPU's render node:

```bash
MACOS_VM_GL=1 \
MACOS_VM_RENDER_NODE=/dev/dri/renderD129 \
MACOS_VM_QEMU_MODULE_DIR=/absolute/path/runtime/usr/lib/qemu \
MACOS_VM_LIBRARY_PATH=/absolute/path/runtime/usr/lib \
  ./dev/macos/vm start
```

The render-node number is an example; check its sysfs driver on each machine. GL mode selects `virtio-vga-gl` and `egl-headless,rendernode=...`. Module and library paths apply only to the QEMU process. Without GL mode, the VM uses non-accelerated virtio graphics and no host display. Screenshots infer their format from `.png` or `.ppm`; an explicit `--format` must match the filename. When QMP cannot capture an accelerated surface, PNG falls back to `grim` through the guest user manager. This needs a running guest desktop and its existing `grim` package. PPM remains a QMP capture. `MACOS_VM_OVMF_CODE` and `MACOS_VM_OVMF_VARS` override the firmware templates when the host stores them elsewhere.

This VM can establish configuration validity, window behavior and rendering regressions. Physical finger-tracked gestures, display latency, laptop power use and haptics require the later separate laptop test session.

Run the host-only socket regression checks without starting a VM:

```bash
python3 dev/macos/test-vm.py
```
