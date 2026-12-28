"""Add fan boost to the Alienware x17 R2's Balanced profile on AC and battery."""

from collections import deque
import os
from pathlib import Path
import select
from statistics import median
import sys
import time

# (degrees C, raw AWCC boost). These are neither RPM nor duty-cycle percentages.
STEPS = ((50, 40), (65, 60), (75, 80))
STATE = Path("/run/everest-balanced-fans/boost")
PROFILE = Path("/sys/firmware/acpi/platform_profile")


class Curve:
  def __init__(self):
    self.level = 0
    self.recent = deque(maxlen=3)
    self.cool_since = None

  def sample(self, hottest, now):
    self.recent.append(hottest)
    # Ignore isolated small spikes, but never filter out a hot reading.
    temperature = hottest if hottest >= STEPS[-1][0] else median(self.recent)
    target = sum(temperature >= threshold for threshold, _ in STEPS)
    if target > self.level:
      self.level = target
      self.cool_since = None
    if self.level and hottest < STEPS[self.level - 1][0] - 5:
      if self.cool_since is None:
        self.cool_since = now
      elif now - self.cool_since >= 10:
        self.level -= 1
        self.cool_since = None
    else:
      self.cool_since = None
    return STEPS[self.level - 1][1] if self.level else 0


def hwmon(name):
  for path in Path("/sys/class/hwmon").glob("hwmon*"):
    try:
      if (path / "name").read_text().strip() == name:
        return path.resolve(strict=True)
    except FileNotFoundError:
      continue
  raise RuntimeError(f"Missing hwmon device {name}")


def channels(device, pattern):
  return [device / pattern.format(i) for i in range(1, 5)]


def release(state=STATE):
  # Also run by ExecStopPost if the controller crashed halfway through a write.
  if not state.exists():
    return
  owned = {int(value) for value in state.read_text().split()} - {0}
  failed = []
  for path in channels(hwmon("alienware_wmi"), "fan{}_boost"):
    try:
      if int(path.read_text()) in owned:
        path.write_text("0\n")
        if int(path.read_text()) != 0:
          failed.append(path.name)
    except (OSError, ValueError):
      failed.append(path.name)
  if failed:
    raise RuntimeError(f"Failed to clear boost on {failed}")
  state.unlink()
  print("Released fan boost")


class Controller:
  def __init__(self, state=STATE):
    self.state = state
    self.wmi = hwmon("alienware_wmi")
    self.boost = channels(self.wmi, "fan{}_boost")
    self.automatic = channels(hwmon("dell_smm"), "pwm{}_enable")
    core = hwmon("coretemp")
    self.package = next(p.with_name(p.name.replace("_label", "_input"))
                        for p in core.glob("temp*_label") if p.read_text().strip() == "Package id 0")
    self.temperatures = [self.package, self.wmi / "temp1_input", self.wmi / "temp2_input"]
    self.curve = Curve()
    self.last = 0

  def temperature(self):
    cpu, dell, gpu = (int(p.read_text()) / 1000 for p in self.temperatures)
    # The sleeping GPU reports 2 C on this model. It cannot mask a hot CPU.
    if not (0 < cpu <= 120 and 0 < dell <= 120 and 0 <= gpu <= 120):
      raise RuntimeError(f"Invalid temperatures {cpu}, {dell}, {gpu}")
    return max(cpu, dell, gpu)

  def check_control(self):
    if any(int(p.read_text()) != 2 for p in self.automatic):
      raise RuntimeError("Dell automatic fan control is disabled")
    actual = [int(p.read_text()) for p in self.boost]
    if any(value not in (0, self.last) for value in actual):
      raise RuntimeError("Another fan boost setting is present")
    return actual

  def update(self, now):
    target = self.curve.sample(self.temperature(), now)
    actual = self.check_control()
    if not target:
      if self.last:
        release(self.state)
        self.last = 0
      return
    if actual == [target] * 4:
      return
    # Keep both values until all four writes succeed. Never write PWM or change profiles.
    self.remember(self.last, target)
    for path in self.boost:
      path.write_text(f"{target}\n")
    if any(int(path.read_text()) != target for path in self.boost):
      raise RuntimeError("Firmware did not retain the requested boost")
    self.remember(target)
    self.last = target

  def remember(self, *values):
    pending = self.state.with_suffix(".new")
    pending.write_text(" ".join(map(str, values)))
    pending.replace(self.state)

  def reset(self):
    release(self.state)
    self.last = 0
    self.curve = Curve()


def run(fans, profile_path=PROFILE):
  with profile_path.open("rb", buffering=0) as profile:
    events = select.poll()
    events.register(profile, select.POLLPRI)
    while True:
      active = os.pread(profile.fileno(), 128, 0).strip() == b"balanced"
      if active:
        fans.update(time.monotonic())
      else:
        fans.reset()
      # Profile changes signal POLLPRI. Temperature sensors have no change signal.
      events.poll(1000 if active else None)


if __name__ == "__main__":
  if sys.argv[1:] == ["--release"]:
    release()
  elif sys.argv[1:] == ["--check"]:
    fans = Controller()
    fans.check_control()
    print(f"Automatic cooling enabled, warmest sensor {fans.temperature():g} °C")
  elif not sys.argv[1:]:
    release()
    run(Controller())
  else:
    raise SystemExit("Expected --check, --release or no arguments")
