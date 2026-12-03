"""Render the Everest Alpenglow wallpaper as SVG: a dusk range lit rose and amber from behind.

Glass needs colour and light behind it to read as glass, so the sky carries the
saturation and the foreground stays dark for the Dock. Raster it with grain so
the gradients do not band:
  python3 -I dev/macos/design/render-alpenglow-wallpaper.py /tmp/alpenglow.svg
  rsvg-convert -w 2560 -h 1440 /tmp/alpenglow.svg -o /tmp/alpenglow-raw.png
  magick /tmp/alpenglow-raw.png -attenuate 0.1 +noise Gaussian -depth 8 themes/everest-dark/backgrounds/00-alpenglow.png

A second argument picks another hour over the same range: dusk (the default,
above), blue-hour, dawn or day. The brighter ones are candidates for the user
to judge, not shipped defaults.
"""
import math
import random
import sys

W, H = 2560, 1440


def ridge(rng, y_base, amplitude, roughness, peaks, jag=0.16, points=513):
  """Midpoint-displacement ridgeline shaped by a few sharp peaks."""
  n = points - 1
  ys = [0.0] * points
  step, scale = n, 1.0
  while step > 1:
    half = step // 2
    for i in range(half, n, step):
      ys[i] = (ys[i - half] + ys[i + half]) / 2 + rng.uniform(-1, 1) * scale
    step, scale = half, scale * roughness
  out = []
  for i, noise in enumerate(ys):
    x = i / n
    shape = sum(h * max(0.0, 1 - abs(x - c) / w) ** 1.25 for c, w, h in peaks)
    out.append((x * W, y_base - amplitude * (shape + jag * noise)))
  return out


def path(points, close=True):
  d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in points)
  return d + (f" L{W},{H} L0,{H} Z" if close else "")


# Each hour: sky stops from the zenith down, the light behind the summit, the
# northern glow, the far range, the snow from the summit outward, the shade on
# the flanks, the foreground, the lit ridge and how many stars still show.
HOURS = {
  "dusk": {
    "sky": [(0, "#060819"), (0.3, "#121a3f"), (0.5, "#2c2058"), (0.64, "#6c3373"), (0.75, "#c4587a"), (0.86, "#f29a6c")],
    "sun": [(0, "#ffd2a1", 0.7), (0.25, "#ff8f70", 0.35), (0.6, "#c2477c", 0.12), (1, "#c2477c", 0)],
    "aurora": ("#4f7dff", 0.32), "far": ("#4e3772", "#2e2149", "#191230"),
    "snow": ["#f6c2b8", "#b9718f", "#4b2c5c", "#22172f", "#130d1d"], "shade": "#0d0a18",
    "near": ("#140f20", "#07060c"), "rim": ["#ffb08f", "#ffc7a8", "#fff1e6", "#ff9aa8", "#ff7a9a"], "stars": 160,
  },
  "blue-hour": {
    "sky": [(0, "#0f2159"), (0.28, "#1f4390"), (0.48, "#3f74c2"), (0.64, "#7ea9dd"), (0.76, "#c3c9e8"), (0.88, "#f1d2d2")],
    "sun": [(0, "#fff0e2", 0.75), (0.25, "#f4c4cc", 0.35), (0.6, "#9aa8e8", 0.14), (1, "#9aa8e8", 0)],
    "aurora": ("#66b4ff", 0.34), "far": ("#6f8fca", "#46639f", "#2c4274"),
    "snow": ["#ffffff", "#cfe0fb", "#7d9ad0", "#3c568c", "#233762"], "shade": "#14224a",
    "near": ("#22335c", "#0f1830"), "rim": ["#bcd4ff", "#dce9ff", "#ffffff", "#ffd9df", "#d9c2f0"], "stars": 60,
  },
  "dawn": {
    "sky": [(0, "#2d4586"), (0.28, "#5470b4"), (0.48, "#9a8fc4"), (0.63, "#e2a1b0"), (0.76, "#ffc39c"), (0.88, "#ffe7bd")],
    "sun": [(0, "#fff6dc", 0.9), (0.25, "#ffd08a", 0.5), (0.6, "#ff9a8a", 0.18), (1, "#ff9a8a", 0)],
    "aurora": ("#8fb0ff", 0.3), "far": ("#9a86bd", "#6e5f98", "#4a416f"),
    "snow": ["#fff8ec", "#ffd0ae", "#c4859c", "#6a5585", "#3b335a"], "shade": "#2a2148",
    "near": ("#38305a", "#171430"), "rim": ["#ffc89a", "#ffe0b8", "#fffaf0", "#ffc0a8", "#ff9fae"], "stars": 0,
  },
  "day": {
    "sky": [(0, "#1659ad"), (0.28, "#2f7fd0"), (0.48, "#62a7e6"), (0.64, "#9bcaf2"), (0.76, "#c8e2f8"), (0.88, "#eaf5fd")],
    "sun": [(0, "#ffffff", 0.7), (0.25, "#e8f6ff", 0.35), (0.6, "#bfe0ff", 0.12), (1, "#bfe0ff", 0)],
    "aurora": ("#0d4fae", 0.3), "far": ("#9fbfe2", "#7298c4", "#4d719f"),
    "snow": ["#ffffff", "#e9f3fc", "#a9c2de", "#5b7aa3", "#38567e"], "shade": "#22406a",
    "near": ("#2f4a66", "#14263a"), "rim": ["#e6f2ff", "#f4f9ff", "#ffffff", "#e6f2ff", "#cfe4fa"], "stars": 0,
  },
}


def stops(entries):
  return "".join(f'<stop offset="{entry[0]}" stop-color="{entry[1]}"'
                 + (f' stop-opacity="{entry[2]}"' if len(entry) > 2 else "") + "/>" for entry in entries)


def main(target, hour="dusk"):
  look = HOURS[hour]
  rng = random.Random(8848)
  far = ridge(rng, 1010, 380, 0.58, [(0.14, 0.17, 0.8), (0.4, 0.2, 1.0), (0.88, 0.18, 0.9)], jag=0.2)
  main_ridge = ridge(rng, 1150, 700, 0.55, [(0.62, 0.2, 1.0), (0.45, 0.16, 0.42), (0.8, 0.15, 0.48), (0.26, 0.2, 0.26)], jag=0.24)
  near = ridge(rng, 1320, 300, 0.6, [(0.1, 0.28, 0.9), (0.92, 0.25, 0.85), (0.5, 0.4, 0.2)], jag=0.22)
  sx, sy = min(main_ridge, key=lambda p: p[1])
  rim = [p for p in main_ridge if abs(p[0] - sx) < 420]
  stars = "".join(
    f'<circle cx="{rng.uniform(0, W):.0f}" cy="{rng.uniform(0, 520) ** 1.12 / 1.5:.0f}" r="{rng.choice((0.7, 0.9, 1.2))}" '
    f'fill="#ffffff" opacity="{rng.uniform(0.12, 0.5):.2f}"/>' for _ in range(160)).split("<circle ")
  stars = "".join("<circle " + star for star in stars[1:look["stars"] + 1])
  contours = "".join(
    f'<path d="{path([(x, y + k * 26 + 8 * math.sin(x / 210 + k)) for x, y in near], close=False)}" '
    f'fill="none" stroke="#ffffff" stroke-opacity="{0.04 - k * 0.0035:.4f}" stroke-width="1"/>' for k in range(1, 9))
  svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
<defs>
  <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
    {stops(look["sky"])}
  </linearGradient>
  <radialGradient id="sun" cx="{sx / W:.3f}" cy="{(sy + 420) / H:.3f}" r="0.5">
    {stops(look["sun"])}
  </radialGradient>
  <radialGradient id="aurora" cx="0.18" cy="0.12" r="0.5">
    {stops([(0, look["aurora"][0], look["aurora"][1]), (1, look["aurora"][0], 0)])}
  </radialGradient>
  <linearGradient id="farFill" x1="0" y1="0.25" x2="0" y2="1">{stops(zip((0, 0.5, 1), look["far"]))}</linearGradient>
  <radialGradient id="snow" gradientUnits="userSpaceOnUse" cx="{sx:.0f}" cy="{sy:.0f}" r="760" gradientTransform="translate({sx:.0f} {sy:.0f}) scale(1.25 1) translate(-{sx:.0f} -{sy:.0f})">
    {stops(zip((0, 0.1, 0.3, 0.62, 1), look["snow"]))}
  </radialGradient>
  <linearGradient id="shade" x1="0" y1="0" x2="1" y2="0">
    {stops([(0, look["shade"], 0.55), (f"{sx / W:.3f}", look["shade"], 0), (1, look["shade"], 0.35)])}
  </linearGradient>
  <linearGradient id="nearFill" x1="0" y1="0" x2="0" y2="1">{stops(zip((0, 1), look["near"]))}</linearGradient>
  <linearGradient id="rim" x1="0" y1="0" x2="1" y2="0">
    {stops(zip((0, 0.4, 0.5, 0.6, 1), look["rim"], (0, 0.6, 1, 0.6, 0)))}
  </linearGradient>
  <filter id="soft" x="-5%" y="-5%" width="110%" height="110%"><feGaussianBlur stdDeviation="8"/></filter>
</defs>
<rect width="{W}" height="{H}" fill="url(#sky)"/>
<rect width="{W}" height="{H}" fill="url(#aurora)"/>
{stars}
<rect width="{W}" height="{H}" fill="url(#sun)"/>
<path d="{path(far)}" fill="url(#farFill)" opacity="0.92"/>
<path d="{path(main_ridge)}" fill="url(#snow)"/>
<path d="{path(main_ridge)}" fill="url(#shade)"/>
<path d="{path(rim, close=False)}" fill="none" stroke="url(#rim)" stroke-width="10" filter="url(#soft)" opacity="0.6"/>
<path d="{path(rim, close=False)}" fill="none" stroke="url(#rim)" stroke-width="2"/>
<path d="{path(near)}" fill="url(#nearFill)"/>
{contours}
</svg>'''
  with open(target, "w") as f:
    f.write(svg)


if __name__ == "__main__":
  main(*sys.argv[1:3])
