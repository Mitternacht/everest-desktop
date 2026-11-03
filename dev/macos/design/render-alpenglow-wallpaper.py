"""Render the Everest Alpenglow wallpaper as SVG: layered night ridgelines with an alpenglow rim.

Raster it with grain so the dark gradients do not band:
  python3 -I dev/macos/design/render-alpenglow-wallpaper.py /tmp/alpenglow.svg
  rsvg-convert -w 2560 -h 1440 /tmp/alpenglow.svg -o /tmp/alpenglow-raw.png
  magick /tmp/alpenglow-raw.png -attenuate 0.12 +noise Gaussian -depth 8 themes/everest-dark/backgrounds/00-alpenglow.png
"""
import math
import random
import sys

W, H = 2560, 1440


def ridge(rng, y_base, amplitude, roughness, peaks, jag=0.16, points=513):
    """Midpoint-displacement ridgeline shaped by a few gaussian peaks."""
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
    far = ridge(rng, 1000, 330, 0.58, [(0.16, 0.16, 0.8), (0.42, 0.2, 1.0), (0.86, 0.17, 0.85)], jag=0.2)
    main_ridge = ridge(rng, 1130, 620, 0.55, [(0.62, 0.2, 1.0), (0.45, 0.16, 0.42), (0.8, 0.15, 0.48), (0.26, 0.2, 0.26)], jag=0.24)
    near = ridge(rng, 1310, 250, 0.6, [(0.1, 0.28, 0.9), (0.92, 0.25, 0.85), (0.5, 0.4, 0.2)], jag=0.22)
    summit = min(main_ridge, key=lambda p: p[1])
    sx, sy = summit
    # Rim light: the summit's ridgeline segment, brightest at the top.
    rim = [p for p in main_ridge if abs(p[0] - sx) < 340]
    stars = "".join(
        f'<circle cx="{rng.uniform(0, W):.0f}" cy="{rng.uniform(0, 640) ** 1.15 / 1.7:.0f}" r="{rng.choice((0.7, 0.9, 1.2))}" '
        f'fill="#dfe8ff" opacity="{rng.uniform(0.08, 0.38):.2f}"/>' for _ in range(140))
    contours = "".join(
        f'<path d="{path([(x, y + k * 26 + 8 * math.sin(x / 210 + k)) for x, y in near], close=False)}" '
        f'fill="none" stroke="#ffffff" stroke-opacity="{0.035 - k * 0.003:.3f}" stroke-width="1"/>' for k in range(1, 9))
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
<defs>
  <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#0a0e16"/><stop offset="0.55" stop-color="#08090d"/><stop offset="1" stop-color="#07080a"/>
  </linearGradient>
  <radialGradient id="glow" cx="{sx / W:.3f}" cy="{(sy + 140) / H:.3f}" r="0.42" gradientTransform="translate({sx / W:.3f} 0) scale(1 0.9) translate(-{sx / W:.3f} 0)">
    <stop offset="0" stop-color="#ff6f6a" stop-opacity="0.26"/><stop offset="0.35" stop-color="#d0506e" stop-opacity="0.10"/><stop offset="1" stop-color="#d0506e" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="ice" cx="0.16" cy="0.08" r="0.55">
    <stop offset="0" stop-color="#6cb6ff" stop-opacity="0.09"/><stop offset="1" stop-color="#6cb6ff" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="farFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#151925"/><stop offset="1" stop-color="#0b0d12"/></linearGradient>
  <linearGradient id="mainFill" x1="0" y1="{sy / H:.3f}" x2="0" y2="1">
    <stop offset="0" stop-color="#1a1b22"/><stop offset="0.25" stop-color="#101116"/><stop offset="1" stop-color="#090a0d"/>
  </linearGradient>
  <linearGradient id="nearFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0b0c0f"/><stop offset="1" stop-color="#060708"/></linearGradient>
  <linearGradient id="rim" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#ff8f70" stop-opacity="0"/><stop offset="0.38" stop-color="#ff9a7c" stop-opacity="0.35"/><stop offset="0.5" stop-color="#ffc2a8" stop-opacity="0.9"/><stop offset="0.62" stop-color="#ff7a86" stop-opacity="0.35"/><stop offset="1" stop-color="#ff5f7e" stop-opacity="0"/>
  </linearGradient>
  <radialGradient id="slope" cx="{sx / W:.3f}" cy="{sy / H:.3f}" r="0.3" gradientTransform="translate({sx / W:.3f} {sy / H:.3f}) scale(1 1.6) translate(-{sx / W:.3f} -{sy / H:.3f})">
    <stop offset="0" stop-color="#ff9a80" stop-opacity="0.055"/><stop offset="1" stop-color="#ff9a80" stop-opacity="0"/>
  </radialGradient>
  <filter id="soft" x="-5%" y="-5%" width="110%" height="110%"><feGaussianBlur stdDeviation="6"/></filter>
</defs>
<rect width="{W}" height="{H}" fill="url(#sky)"/>
<rect width="{W}" height="{H}" fill="url(#ice)"/>
{stars}
<rect width="{W}" height="{H}" fill="url(#glow)"/>
<path d="{path(far)}" fill="url(#farFill)" opacity="0.9"/>
<path d="{path(main_ridge)}" fill="url(#mainFill)"/>
<path d="{path(main_ridge)}" fill="url(#slope)"/>
<path d="{path(rim, close=False)}" fill="none" stroke="url(#rim)" stroke-width="7" filter="url(#soft)" opacity="0.55"/>
<path d="{path(rim, close=False)}" fill="none" stroke="url(#rim)" stroke-width="1.6"/>
<path d="{path(near)}" fill="url(#nearFill)"/>
{contours}
</svg>'''
    with open(target, "w") as f:
        f.write(svg)


if __name__ == "__main__":
    main(sys.argv[1])
