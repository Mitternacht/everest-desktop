"""Use temporary sensor files. No privileges or real fan writes are needed."""

from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import balanced_fans as fans


class FanTest(unittest.TestCase):
  def setUp(self):
    temporary = tempfile.TemporaryDirectory()
    self.addCleanup(temporary.cleanup)
    root = Path(temporary.name)
    self.state = root / "state"
    self.profile = root / "profile"
    for name in ("coretemp", "dell_smm", "alienware_wmi"):
      (root / name).mkdir()
    self.enterContext(patch.object(fans, "hwmon", side_effect=lambda name: root / name))
    (root / "coretemp/temp3_label").write_text("Package id 0")
    self.control = fans.Controller(self.state)
    for path in self.control.automatic:
      path.write_text("2")
    for path in self.control.boost:
      path.write_text("0")
    self.temps(55, 53, 2)

  def temps(self, *values):
    for path, value in zip(self.control.temperatures, values):
      path.write_text(str(value * 1000))

  def boosts(self):
    return [int(p.read_text()) for p in self.control.boost]

  def test_profile_events_release_and_reset_history(self):
    self.profile.write_text("performance")
    events = self.enterContext(patch.object(fans.select, "poll")).return_value
    profiles = iter(("balanced", "power-saver", "balanced-performance", "balanced"))
    observed = []

    def advance(timeout):
      observed.append((timeout, self.boosts()))
      self.profile.write_text(next(profiles))
      if len(observed) > 1:
        self.temps(41, 42, 2)

    events.poll.side_effect = advance
    with self.assertRaises(StopIteration):
      fans.run(self.control, self.profile)
    self.assertEqual(observed, [(None, [0]*4), (1000, [40]*4), (None, [0]*4),
                                (None, [0]*4), (1000, [0]*4)])
    self.assertFalse(self.state.exists())

  def test_thermal_response_and_delayed_release(self):
    self.control.update(0)
    self.temps(52, 50, 81)
    self.control.update(1)
    self.assertEqual(self.boosts(), [80]*4)
    for second in range(2, 20):
      self.temps(70 if second == 10 else 44, 44, 2)
      self.control.update(second)
      self.assertEqual(self.boosts(), [80]*4)
    for second, expected in ((21, 60), (22, 60), (32, 40), (33, 40), (43, 0)):
      self.control.update(second)
      self.assertEqual(self.boosts(), [expected]*4)

  def test_brief_spike_filtered_but_not_critical_reading(self):
    curve = fans.Curve()
    readings = [54, 53, 72, 53, 68, 67, 98]
    self.assertEqual([curve.sample(t, i) for i, t in enumerate(readings)], [40, 40, 40, 40, 60, 60, 80])

  def test_interrupted_transition_cleans_both_levels(self):
    self.control.update(0)
    self.temps(91, 60, 2)
    original = Path.write_text

    def interrupt(path, data):
      if path == self.control.boost[2]:
        raise OSError("write failed")
      return original(path, data)

    with patch.object(Path, "write_text", interrupt), self.assertRaises(OSError):
      self.control.update(1)
    self.assertEqual(self.boosts(), [80, 80, 40, 40])
    fans.release(self.state)
    self.assertEqual(self.boosts(), [0]*4)

  def test_sensor_fault_and_external_settings(self):
    self.control.update(0)
    self.temps(-1, 58, 2)
    with self.assertRaises(RuntimeError):
      self.control.update(1)
    self.control.boost[1].write_text("33")
    fans.release(self.state)
    self.assertEqual(self.boosts(), [0, 33, 0, 0])
    self.temps(86, 78, 44)
    with self.assertRaises(RuntimeError):
      self.control.update(2)
    self.control.boost[1].write_text("0")
    self.control.automatic[2].write_text("1")
    with self.assertRaises(RuntimeError):
      self.control.update(3)
    self.assertEqual(self.boosts(), [0]*4)


if __name__ == "__main__":
  unittest.main()
