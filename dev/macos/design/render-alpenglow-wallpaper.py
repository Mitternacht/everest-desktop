"""Render the Everest Alpenglow wallpaper as SVG: a dusk range lit rose and amber from behind.

Glass needs colour and light behind it to read as glass, so the sky carries the
saturation and the foreground stays dark for the Dock. Raster it with grain so
the gradients do not band:
  python3 -I dev/macos/design/render-alpenglow-wallpaper.py /tmp/alpenglow.svg
  rsvg-convert -w 2560 -h 1440 /tmp/alpenglow.svg -o /tmp/alpenglow-raw.png
  magick /tmp/alpenglow-raw.png -attenuate 0.1 +noise Gaussian -depth 8 themes/everest-dark/backgrounds/00-alpenglow.png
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


def main(target):
  rng = random.Random(8848)
  far = ridge(rng, 1010, 380, 0.58, [(0.14, 0.17, 0.8), (0.4, 0.2, 1.0), (0.88, 0.18, 0.9)], jag=0.2)
  main_ridge = ridge(rng, 1150, 700, 0.55, [(0.62, 0.2, 1.0), (0.45, 0.16, 0.42), (0.8, 0.15, 0.48), (0.26, 0.2, 0.26)], jag=0.24)
  near = ridge(rng, 1320, 300, 0.6, [(0.1, 0.28, 0.9), (0.92, 0.25, 0.85), (0.5, 0.4, 0.2)], jag=0.22)
  sx, sy = min(main_ridge, key=lambda p: p[1])
  rim = [p for p in main_ridge if abs(p[0] - sx) < 420]
  stars = "".join(
    f'<circle cx="{rng.uniform(0, W):.0f}" cy="{rng.uniform(0, 520) ** 1.12 / 1.5:.0f}" r="{rng.choice((0.7, 0.9, 1.2))}" '
    f'fill="#ffffff" opacity="{rng.uniform(0.12, 0.5):.2f}"/>' for _ in range(160))
  contours = "".join(
    f'<path d="{path([(x, y + k * 26 + 8 * math.sin(x / 210 + k)) for x, y in near], close=False)}" '
    f'fill="none" stroke="#ffffff" stroke-opacity="{0.04 - k * 0.0035:.4f}" stroke-width="1"/>' for k in range(1, 9))
  svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
<defs>
  <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#060819"/><stop offset="0.3" stop-color="#121a3f"/><stop offset="0.5" stop-color="#2c2058"/>
    <stop offset="0.64" stop-color="#6c3373"/><stop offset="0.75" stop-color="#c4587a"/><stop offset="0.86" stop-color="#f29a6c"/>
  </linearGradient>
  <radialGradient id="sun" cx="{sx / W:.3f}" cy="{(sy + 420) / H:.3f}" r="0.5">
    <stop offset="0" stop-color="#ffd2a1" stop-opacity="0.7"/><stop offset="0.25" stop-color="#ff8f70" stop-opacity="0.35"/>
    <stop offset="0.6" stop-color="#c2477c" stop-opacity="0.12"/><stop offset="1" stop-color="#c2477c" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="aurora" cx="0.18" cy="0.12" r="0.5">
    <stop offset="0" stop-color="#4f7dff" stop-opacity="0.32"/><stop offset="1" stop-color="#4f7dff" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="farFill" x1="0" y1="0.25" x2="0" y2="1"><stop offset="0" stop-color="#4e3772"/><stop offset="0.5" stop-color="#2e2149"/><stop offset="1" stop-color="#191230"/></linearGradient>
  <radialGradient id="snow" gradientUnits="userSpaceOnUse" cx="{sx:.0f}" cy="{sy:.0f}" r="760" gradientTransform="translate({sx:.0f} {sy:.0f}) scale(1.25 1) translate(-{sx:.0f} -{sy:.0f})">
    <stop offset="0" stop-color="#f6c2b8"/><stop offset="0.1" stop-color="#b9718f"/><stop offset="0.3" stop-color="#4b2c5c"/><stop offset="0.62" stop-color="#22172f"/><stop offset="1" stop-color="#130d1d"/>
  </radialGradient>
  <linearGradient id="shade" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#0d0a18" stop-opacity="0.55"/><stop offset="{sx / W:.3f}" stop-color="#0d0a18" stop-opacity="0"/><stop offset="1" stop-color="#0d0a18" stop-opacity="0.35"/>
  </linearGradient>
  <linearGradient id="nearFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#140f20"/><stop offset="1" stop-color="#07060c"/></linearGradient>
  <linearGradient id="rim" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#ffb08f" stop-opacity="0"/><stop offset="0.4" stop-color="#ffc7a8" stop-opacity="0.6"/>
    <stop offset="0.5" stop-color="#fff1e6" stop-opacity="1"/><stop offset="0.6" stop-color="#ff9aa8" stop-opacity="0.6"/><stop offset="1" stop-color="#ff7a9a" stop-opacity="0"/>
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
  main(sys.argv[1])
