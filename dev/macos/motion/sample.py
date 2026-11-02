"""Bounded passive observation in the development VM; never creates a frame loop."""

import argparse
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time


def command(*args):
  return subprocess.check_output(args, text=True).strip()


def evaluate(source):
  response = command("hyprctl", "eval", source)
  if response != "ok":
    raise RuntimeError(response)


def process_sample():
  result = {}
  for entry in Path("/proc").iterdir():
    if not entry.name.isdigit():
      continue
    try:
      name = (entry / "comm").read_text().strip()
      if name not in ("Hyprland", "quickshell") or entry.stat().st_uid != os.getuid():
        continue
      # Everything after the final ')' starts at stat field 3.
      fields = (entry / "stat").read_text().rsplit(")", 1)[1].split()
      result[entry.name] = {"name": name, "started": int(fields[19]),
                            "ticks": int(fields[11]) + int(fields[12])}
    except (FileNotFoundError, ProcessLookupError, PermissionError):
      continue
  return result


def percentile(values, percent):
  if not values:
    return None
  values = sorted(values)
  index = (len(values) - 1) * percent / 100
  low = int(index)
  high = min(low + 1, len(values) - 1)
  return values[low] + (values[high] - values[low]) * (index - low)


def summarize(data):
  events = data["events"]
  realized = [event for event in events if event["presented"]]
  valid = [event for event in realized if event["valid_timestamp"]]
  intervals = []
  invalid_intervals = 0
  previous = None
  for event in events:
    if not event["presented"] or not event["valid_timestamp"]:
      previous = None
      continue
    if previous is not None:
      delta = event["presentation_ns"] - previous
      if delta > 0:
        intervals.append(delta / 1e6)
      else:
        invalid_intervals += 1
    previous = event["presentation_ns"]
  refresh = [event["refresh_ns"] / 1e6 for event in valid if event["refresh_ns"] > 0]
  nominal = statistics.median(refresh) if refresh else 1000 / data["refresh_hz"]
  return {
    "source": data["source"], "observed_seconds": data["observed_ns"] / 1e9,
    "events": len(events), "presented": len(realized), "discarded": len(events) - len(realized),
    "native_timestamp_events": len(valid), "hardware_clock_events": sum(bool(event["flags"] & 2) for event in valid),
    "hardware_completion_events": sum(bool(event["flags"] & 4) for event in valid),
    "nominal_refresh_ms": nominal,
    "presentation_interval_ms": {"p50": percentile(intervals, 50), "p95": percentile(intervals, 95),
                                  "p99": percentile(intervals, 99), "max": max(intervals, default=None)},
    "intervals_over_1_5_refresh": sum(interval > nominal * 1.5 for interval in intervals),
    "intervals": len(intervals), "non_increasing_intervals": invalid_intervals,
    "truncated": data["truncated"],
    "interpretation": "Presentation intervals include intentional idle gaps. They are not render time or a dropped-frame count. No FPS is inferred from the video encoder."
  }


def main():
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("--seconds", type=float, default=5)
  parser.add_argument("--output", required=True, type=Path, help="raw observation JSON; summary is saved beside it")
  parser.add_argument("--probe", type=Path, help="exact-ABI probe .so to temporarily load, if absent")
  parser.add_argument("--trigger", nargs=argparse.REMAINDER, help="optional bounded action, executed after observation begins")
  args = parser.parse_args()
  if not 0.1 <= args.seconds <= 120:
    parser.error("--seconds must be 0.1 through 120")
  if command("systemd-detect-virt") not in ("kvm", "qemu"):
    raise RuntimeError("This test entry point requires the isolated QEMU/KVM guest")
  evaluate("assert(_G.omarchy_macos_desktop == true, 'experimental desktop profile required')")
  loaded = False
  active = False
  trigger = None
  try:
    plugins = json.loads(command("hyprctl", "-j", "plugin", "list"))
    if not any(plugin["name"] == "everest-motion-probe" for plugin in plugins):
      if not args.probe:
        raise RuntimeError("Pass --probe for the exact-ABI presentation observer")
      command("hyprctl", "plugin", "load", str(args.probe.resolve()))
      loaded = True
    metadata = {"hyprland": json.loads(command("hyprctl", "-j", "version")),
                "monitors": json.loads(command("hyprctl", "-j", "monitors")),
                "clients": json.loads(command("hyprctl", "-j", "clients")),
                "layers": json.loads(command("hyprctl", "-j", "layers")),
                "cursor_position": json.loads(command("hyprctl", "-j", "cursorpos")),
                "packages": command("pacman", "-Q", "hyprland", "omarchy-hymission", "omarchy-hyprland-titlebars"),
                "source_path": os.environ.get("OMARCHY_PATH"), "trigger": args.trigger,
                "hymission_build": os.environ.get("OMARCHY_HYMISSION_BUILD")}
    try:
      metadata["material_geometry"] = json.loads(command("hyprctl", "dispatch", "everest:material_shape list"))
    except (subprocess.CalledProcessError, json.JSONDecodeError):
      metadata["material_geometry"] = None
    with tempfile.TemporaryDirectory(prefix="everest-motion-") as temporary:
      report = Path(temporary) / "observation.json"
      before = process_sample()
      begin = time.monotonic()
      evaluate(f"hl.plugin.everest_motion_probe.start({args.seconds})")
      active = True
      if args.trigger:
        trigger = subprocess.Popen(args.trigger)
      time.sleep(max(0, args.seconds - (time.monotonic() - begin)))
      elapsed = time.monotonic() - begin
      after = process_sample()
      evaluate("local f = assert(io.open(" + json.dumps(str(report)) + ", 'w')); "
               "f:write(hl.plugin.everest_motion_probe.finish()); f:close()")
      active = False
      data = json.loads(report.read_text())
      data["metadata"] = metadata
      data["process_cpu"] = [
        {"pid": int(pid), "name": current["name"],
         "one_core_percent": (current["ticks"] - before[pid]["ticks"]) / os.sysconf("SC_CLK_TCK") / elapsed * 100}
        for pid, current in after.items()
        if pid in before and current["started"] == before[pid]["started"]
      ]
      data["cpu_sample_seconds"] = elapsed
      if trigger:
        try:
          data["trigger_exit"] = trigger.wait(timeout=2)
        except subprocess.TimeoutExpired:
          trigger.terminate()
          trigger.wait(timeout=2)
          raise RuntimeError("trigger outlived the observation; its process was terminated")
      args.output.parent.mkdir(parents=True, exist_ok=True)
      args.output.write_text(json.dumps(data, indent=2) + "\n")
      summary = summarize(data)
      summary["process_cpu"] = data["process_cpu"]
      args.output.with_suffix(".summary.json").write_text(json.dumps(summary, indent=2) + "\n")
      print(json.dumps(summary, indent=2))
  finally:
    if active:
      try:
        evaluate("hl.plugin.everest_motion_probe.finish()")
      except Exception as error:
        print("Could not finish probe observation: " + str(error), file=sys.stderr)
    if trigger and trigger.poll() is None:
      trigger.terminate()
    if loaded:
      try:
        command("hyprctl", "plugin", "unload", str(args.probe.resolve()))
      except Exception as error:
        print("Could not unload temporary motion probe: " + str(error), file=sys.stderr)


if __name__ == "__main__":
  main()
