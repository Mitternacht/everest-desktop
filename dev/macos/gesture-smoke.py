"""VM-only native workspace and Hymission continuous-gesture acceptance checks."""

import argparse
import json
import math
from pathlib import Path
import re
import signal
import subprocess
import sys
import time

sys.dont_write_bytecode = True
from smoke import Smoke, SmokeFailure, dispatch, geometry, hypr, query, run, wait_for


def evaluate(expression):
  response = hypr("eval", expression)
  if response != "ok":
    raise SmokeFailure(f"Lua rejected {expression}: {response}")


def lua_value(value):
  return str(value).lower() if isinstance(value, bool) else json.dumps(value)


def gestures_config(values):
  fields = ", ".join(key + " = " + lua_value(value) for key, value in values.items())
  evaluate("hl.config({ gestures = { " + fields + " } })")


class GestureSmoke(Smoke):
  def __init__(self, artifacts, record=False):
    super().__init__(artifacts)
    self.active_gesture = False
    self.configured = False
    self.saved_options = {}
    self.record_video = record
    self.recorder = None
    self.recorder_log = None

  def overview(self):
    return query("hymission-overview-state")

  def begin(self, fingers):
    evaluate(f"hl.plugin.macos_probe.begin({fingers})")
    self.active_gesture = True

  def update(self, dx, dy):
    evaluate(f"hl.plugin.macos_probe.update({dx}, {dy})")
    time.sleep(0.08)

  def finish(self, cancelled=False):
    evaluate("hl.plugin.macos_probe.finish(" + lua_value(cancelled) + ")")
    self.active_gesture = False

  def focus_workspace(self, workspace):
    dispatch(f'hl.dsp.focus({{ workspace = "{workspace}" }})')
    wait_for("workspace " + str(workspace), lambda: query("activeworkspace")["id"] == workspace)
    time.sleep(0.45)

  def colored_window(self, suffix, color):
    app_id = self.identity + "-" + suffix
    process = subprocess.Popen(["foot", "--app-id=" + app_id, "--title=Gesture smoke " + suffix,
                                "--override=colors-dark.alpha=1.0", "--override=colors-dark.background=" + color,
                                "--override=colors-light.alpha=1.0", "--override=colors-light.background=" + color,
                                "/bin/sh", "-c", "printf 'Continuous gesture acceptance\\n'; exec sleep 300"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    self.processes.append(process)
    window = wait_for("colored test window", lambda: next((item for item in self.clients() if item.get("class") == app_id), None))
    return self.stable(window["address"])

  def start_recording(self):
    if not self.record_video:
      return
    self.artifacts.mkdir(parents=True, exist_ok=True)
    self.recorder_log = (self.artifacts / "recording.log").open("wb")
    self.recorder = subprocess.Popen(["wf-recorder", "-r", "60", "-f", str(self.artifacts / "gestures.mp4")],
                                     stdout=self.recorder_log, stderr=self.recorder_log)
    time.sleep(0.3)
    if self.recorder.poll() is not None:
      raise SmokeFailure("wf-recorder exited; inspect recording.log")

  def stop_recording(self):
    if self.recorder:
      if self.recorder.poll() is None:
        self.recorder.send_signal(signal.SIGINT)
        self.recorder.wait(timeout=10)
      self.recorder_log.close()
      video = self.artifacts / "gestures.mp4"
      self.record("gesture motion recorded", video.is_file() and video.stat().st_size > 1024, video=str(video))
      self.recorder = None

  def color_bounds(self, color):
    ppm = subprocess.run(["grim", "-t", "ppm", "-"], capture_output=True, check=True, timeout=15).stdout
    header = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", ppm)
    if not header:
      raise SmokeFailure("invalid PPM frame")
    width, height = map(int, header.groups())
    pixels = ppm[header.end():]
    target = bytes.fromhex(color)
    points = []
    for y in range(height):
      row = pixels[y * width * 3:(y + 1) * width * 3]
      first, last = row.find(target), row.rfind(target)
      if first >= 0 and first % 3 == 0 and last % 3 == 0:
        points.extend(((first // 3, y), (last // 3, y)))
    if not points:
      raise SmokeFailure("colored test surface was not present in the rendered frame")
    return {"left": min(point[0] for point in points), "right": max(point[0] for point in points),
            "top": min(point[1] for point in points), "bottom": max(point[1] for point in points), "output_width": width}

  def held(self, name):
    state = self.overview()
    self.artifacts.mkdir(parents=True, exist_ok=True)
    (self.artifacts / (name + ".json")).write_text(json.dumps(state, indent=2) + "\n")
    return {"state": state, "screenshot": self.capture(name)}

  def distance_from_live(self, state):
    distances = []
    clients = {window["address"]: window for window in self.owned()}
    for item in state["windows"]:
      if item["address"] not in clients:
        continue
      live = clients[item["address"]]
      rect = item["contentGeometry"]
      # The endpoint exposes a live render rectangle, independently of the
      # window's unchanged compositor placement.
      rendered = [rect["x"], rect["y"], rect["width"], rect["height"]]
      distances.append(math.sqrt(sum((a - b) ** 2 for a, b in zip(rendered, geometry(live)))))
    if not distances:
      raise SmokeFailure("overview did not expose test-window render rectangles")
    return sum(distances)

  def exercise(self):
    self.guard()
    evaluate("assert(hl.plugin.macos_probe and hl.plugin.macos_probe.begin and hl.plugin.hymission and hl.plugin.hymission.gesture, 'gesture test plugins are missing')")
    evaluate("assert(package.loaded['default.hypr.macos'].overview_available, 'overview profile is unavailable')")
    self.record("overview initially closed", not self.overview()["active"])
    occupied = {workspace["id"] for workspace in query("workspaces")}
    self.record("private gesture workspaces unused", not ({97, 98} & occupied), occupied=sorted(occupied))
    self.start_recording()
    options = {"workspace_swipe_invert": False, "workspace_swipe_min_speed_to_force": 0,
               "workspace_swipe_use_r": True, "workspace_swipe_create_new": False,
               "workspace_swipe_distance": 300, "workspace_swipe_cancel_ratio": 0.5,
               "workspace_swipe_direction_lock": False, "workspace_swipe_forever": False}
    for name in options:
      value = json.loads(hypr("-j", "getoption", "gestures:" + name))
      self.saved_options[name] = next(value[key] for key in ("bool", "int", "float") if key in value)
    saved_lua = ", ".join(key + " = " + lua_value(value) for key, value in self.saved_options.items())
    evaluate("_G.everest_gesture_smoke_saved = { " + saved_lua + " }")
    self.configured = True
    gestures_config(options)
    # A distinct finger count isolates Hyprland's native action from the
    # desktop's three-finger Hymission registration without replacing it.
    evaluate('hl.gesture({ fingers = 9, direction = "horizontal", action = "workspace" })')
    self.focus_workspace(98)
    self.colored_window("workspace98", "8e5c14")
    self.focus_workspace(97)
    self.colored_window("workspace97", "145c8e")
    before = self.color_bounds("145c8e")
    self.capture("01-native-origin")

    self.begin(9)
    self.update(60, 0)
    first = self.color_bounds("145c8e")
    first_image = self.capture("02-native-held-20percent")
    self.update(60, 0)
    second = self.color_bounds("145c8e")
    second_image = self.capture("03-native-held-40percent")
    expected_step = before["output_width"] * 0.2
    self.record("native workspace translation follows held finger deltas", query("activeworkspace")["id"] == 97
                and abs((before["right"] - first["right"]) - expected_step) <= 3
                and abs((first["right"] - second["right"]) - expected_step) <= 3,
                origin=before, frame20=first, frame40=second, expected_pixel_step=expected_step, screenshots=[first_image, second_image])
    self.update(80, 0)
    self.finish()
    wait_for("native commit", lambda: query("activeworkspace")["id"] == 98)
    time.sleep(0.4)
    self.record("native swipe commits beyond threshold", query("activeworkspace")["id"] == 98, origin=97, after=98, screenshot=self.capture("04-native-committed"))

    self.focus_workspace(97)
    self.begin(9)
    self.update(220, 0)
    self.update(-190, 0)
    pulled_back = self.capture("05-native-pulled-back")
    self.finish()
    time.sleep(0.5)
    self.record("native reversal below threshold returns to origin", query("activeworkspace")["id"] == 97,
                origin=97, after=query("activeworkspace")["id"], screenshot=pulled_back)

    self.begin(9)
    self.update(220, 0)
    self.capture("06-native-before-backend-cancel")
    self.finish(True)
    time.sleep(0.5)
    after = query("activeworkspace")["id"]
    package = run(["pacman", "-Q", "hyprland"])
    # Keep running the other checks so the baseline report distinguishes this
    # compositor defect from independent overview behavior.
    self.results.append({"name": "backend-cancelled native swipe returns to origin", "passed": after == 97,
                         "origin": 97, "after": after, "package": package,
                         "known_baseline_failure": package == "hyprland 0.56.2-4", "screenshot": self.capture("07-native-after-backend-cancel")})
    self.focus_workspace(97)
    self.colored_window("overview-second", "236c40")
    invert = json.loads(hypr("-j", "getoption", "plugin:hymission:gesture_invert_vertical"))["int"]
    self.record("upward fingers open overview", invert == 0, raw_opening_delta_y=-60, invert_vertical=invert)
    opening_sign = -1

    self.begin(3)
    self.update(0, opening_sign * 60)
    overview20 = self.held("08-overview-held-20percent")
    self.update(0, opening_sign * 60)
    overview40 = self.held("09-overview-held-40percent")
    distance20 = self.distance_from_live(overview20["state"])
    distance40 = self.distance_from_live(overview40["state"])
    self.record("overview previews follow held finger movement", overview20["state"]["active"] and overview40["state"]["active"]
                and len(overview40["state"]["windows"]) >= 2 and distance40 > distance20 + 1,
                frame20=overview20, frame40=overview40, render_distance20=distance20, render_distance40=distance40, opening_delta_sign=opening_sign)
    self.update(0, -opening_sign * 90)
    reversal = self.held("10-overview-reversed")
    reversal_distance = self.distance_from_live(reversal["state"])
    self.record("overview reverses with the fingers", reversal_distance < distance20,
                reversed=reversal, reversed_render_distance=reversal_distance)
    self.finish()
    wait_for("overview reversal cancellation", lambda: not self.overview()["active"])
    self.record("overview pullback returns to the desktop", not self.overview()["active"], screenshot=self.capture("11-overview-pullback-closed"))

    self.begin(3)
    self.update(0, opening_sign * 220)
    self.capture("12-overview-before-backend-cancel")
    self.finish(True)
    wait_for("overview backend cancellation", lambda: not self.overview()["active"])
    self.record("backend-cancelled overview open returns to desktop", not self.overview()["active"], screenshot=self.capture("13-overview-backend-cancelled"))

    self.begin(3)
    self.update(0, opening_sign * 220)
    self.finish()
    opened = wait_for("overview open", lambda: (state if (state := self.overview())["phase"] == "active" else None))
    self.record("normal overview swipe opens live window overview", len(opened["windows"]) >= 2, state=opened, screenshot=self.capture("14-overview-open"))
    self.begin(3)
    self.update(0, -opening_sign * 90)
    close_mid = self.held("15-overview-close-held")
    self.finish(True)
    cancelled_close = wait_for("cancelled close restores open overview", lambda: (state if (state := self.overview())["phase"] == "active" else None))
    self.record("backend-cancelled overview close restores overview", cancelled_close["active"], held=close_mid, restored=cancelled_close,
                screenshot=self.capture("16-overview-close-cancelled"))
    self.begin(3)
    self.update(0, -opening_sign * 220)
    self.finish()
    wait_for("normal overview close", lambda: not self.overview()["active"])
    self.record("normal overview swipe closes to desktop", not self.overview()["active"], screenshot=self.capture("17-overview-closed"))
    if any(not check["passed"] for check in self.results):
      raise SmokeFailure("one or more gesture checks failed; see individual results")

  def cleanup_state(self):
    if self.active_gesture:
      self.finish(True)
    if self.configured:
      evaluate("hl.plugin.hymission.close()")
      wait_for("overview cleanup", lambda: not self.overview()["active"])
      # Reload removes only the transient test registration and restores the
      # source profile. Restore any original runtime option overrides as well.
      hypr("reload")
      time.sleep(0.4)
      gestures_config(self.saved_options)
      self.record("gesture configuration restored", all(next(option[key] for key in ("bool", "int", "float") if key in option) == value
                  for name, value in self.saved_options.items() for option in [json.loads(hypr("-j", "getoption", "gestures:" + name))]))
      self.record("configuration valid after gesture checks", hypr("configerrors") == "")
      self.focus_workspace(self.workspace)
    super().cleanup()

  def cleanup(self):
    try:
      self.cleanup_state()
    finally:
      self.stop_recording()


if __name__ == "__main__":
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--artifacts", help="new guest directory for screenshots")
  arguments.add_argument("--record", action="store_true", help="record actual gesture motion at 60 fps")
  options = arguments.parse_args()
  sys.exit(GestureSmoke(options.artifacts, options.record).execute())
