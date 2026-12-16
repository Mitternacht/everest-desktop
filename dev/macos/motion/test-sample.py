"""Validate measurement semantics, especially idle gaps and rejected timestamps."""

import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("motion_sample", Path(__file__).with_name("sample.py"))
sample = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sample)


class PresentationSummaryTest(unittest.TestCase):
  def event(self, timestamp, *, valid=True, presented=True):
    return {"presented": presented, "valid_timestamp": valid, "presentation_ns": timestamp,
            "refresh_ns": 16666667, "flags": 0}

  def summary(self, events):
    return sample.summarize({"events": events, "refresh_hz": 60, "observed_ns": 5_000_000_000,
                             "source": "aquamarine-output-present", "truncated": False})

  def test_idle_is_not_invented_fps(self):
    result = self.summary([])
    self.assertEqual(result["presented"], 0)
    self.assertIsNone(result["presentation_interval_ms"]["p95"])
    self.assertNotIn("fps", result)

  def test_invalid_timestamp_breaks_interval_chain(self):
    result = self.summary([self.event(1_000_000_000), self.event(0, valid=False), self.event(2_000_000_000)])
    self.assertEqual(result["intervals"], 0)
    self.assertEqual(result["native_timestamp_events"], 2)

  def test_discarded_event_is_not_presented(self):
    result = self.summary([self.event(1_000_000_000), self.event(1_016_666_667, presented=False), self.event(1_033_333_334)])
    self.assertEqual(result["discarded"], 1)
    self.assertEqual(result["intervals"], 0)

  def test_long_gap_is_reported_without_calling_it_dropped_frames(self):
    result = self.summary([self.event(1_000_000_000), self.event(2_000_000_000)])
    self.assertEqual(result["intervals_over_1_5_refresh"], 1)
    self.assertEqual(result["presentation_interval_ms"]["max"], 1000)
    self.assertNotIn("dropped_frames", result)

  def test_duplicate_and_reversed_clocks_are_rejected(self):
    result = self.summary([self.event(1_000_000_000), self.event(1_000_000_000), self.event(999_000_000)])
    self.assertEqual(result["non_increasing_intervals"], 2)
    self.assertEqual(result["intervals"], 0)


if __name__ == "__main__":
  unittest.main()
