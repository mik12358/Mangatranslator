#!/usr/bin/env python3
"""Draws the app icon (concept D: two speech balloons over manga speed lines).

Writes assets/AppIcon.svg and the PNG sizes of assets/AppIcon.iconset, which
scripts/build-app.sh turns into AppIcon.icns with iconutil on macOS.

Rendering needs cairosvg (pip install cairosvg) or rsvg-convert.
"""
import math
import os
import random
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
SVG_PATH = os.path.join(ASSETS, "AppIcon.svg")
ICONSET = os.path.join(ASSETS, "AppIcon.iconset")

INK = "#17171A"
RED = "#E5392E"
RED_DARK = "#B52A21"


def speed_lines(cx, cy, inner, outer, count, seed=7):
    """Tapered black wedges radiating from (cx, cy), like manga focus lines."""
    rng = random.Random(seed)
    parts = []
    for i in range(count):
        angle = 2 * math.pi * i / count + rng.uniform(-0.04, 0.04)
        start = inner * rng.uniform(0.92, 1.25)
        width = rng.uniform(0.010, 0.024)
        a1, a2 = angle - width, angle + width
        x1, y1 = cx + start * math.cos(angle), cy + start * math.sin(angle)
        x2, y2 = cx + outer * math.cos(a1), cy + outer * math.sin(a1)
        x3, y3 = cx + outer * math.cos(a2), cy + outer * math.sin(a2)
        parts.append(f'<path d="M{x1:.1f} {y1:.1f} L{x2:.1f} {y2:.1f} L{x3:.1f} {y3:.1f} Z"/>')
    return "\n    ".join(parts)


def balloon(cx, cy, rx, ry, tail, fill, stroke_width, text_fill, lines):
    """An oval balloon with a tail; `lines` are (dx, width) stylised text bars."""
    (tx1, ty1), (tx2, ty2), (tx3, ty3) = tail
    bars = []
    for i, (dx, w) in enumerate(lines):
        y = cy - (len(lines) - 1) * 26 + i * 52 - 11
        bars.append(f'<rect x="{cx + dx - w / 2:.1f}" y="{y:.1f}" width="{w}" height="22" rx="11" fill="{text_fill}"/>')
    return f"""
  <g>
    <path d="M{tx1} {ty1} L{tx2} {ty2} L{tx3} {ty3} Z" fill="{fill}" stroke="{INK}" stroke-width="{stroke_width}" stroke-linejoin="round"/>
    <ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{fill}" stroke="{INK}" stroke-width="{stroke_width}"/>
    <path d="M{tx1} {ty1} L{tx2} {ty2} L{tx3} {ty3} Z" fill="{fill}"/>
    {"".join(bars)}
  </g>"""


def svg():
    # macOS icon grid: 1024 canvas, 824 shape at 100, corner radius about 185.
    shape = '<rect x="100" y="100" width="824" height="824" rx="185" ry="185"/>'
    white = balloon(cx=430, cy=420, rx=230, ry=165,
                    tail=((330, 540), (268, 650), (420, 572)),
                    fill="#FFFFFF", stroke_width=22, text_fill=INK,
                    lines=[(0, 230), (0, 170)])
    red = balloon(cx=620, cy=655, rx=210, ry=150,
                  tail=((700, 770), (790, 860), (612, 790)),
                  fill="url(#red)", stroke_width=22, text_fill="#FFFFFF",
                  lines=[(0, 210), (0, 150)])
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="paper" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFFFFF"/>
      <stop offset="1" stop-color="#ECE8E1"/>
    </linearGradient>
    <linearGradient id="red" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{RED}"/>
      <stop offset="1" stop-color="{RED_DARK}"/>
    </linearGradient>
    <clipPath id="shape">{shape}</clipPath>
    <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
      <feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000000" flood-opacity="0.28"/>
    </filter>
  </defs>
  <g filter="url(#shadow)">
    <rect x="100" y="100" width="824" height="824" rx="185" ry="185" fill="url(#paper)"/>
  </g>
  <g clip-path="url(#shape)" fill="{INK}">
    {speed_lines(520, 540, 330, 720, 64)}
  </g>
  <rect x="100" y="100" width="824" height="824" rx="185" ry="185" fill="none" stroke="#000000" stroke-opacity="0.08" stroke-width="3"/>
  {white}
  {red}
</svg>
"""


def render(svg_path, png_path, size):
    try:
        import cairosvg
        cairosvg.svg2png(url=svg_path, write_to=png_path, output_width=size, output_height=size)
        return
    except ImportError:
        pass
    if shutil.which("rsvg-convert"):
        subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", png_path, svg_path], check=True)
        return
    sys.exit("Install cairosvg (pip install cairosvg) or rsvg-convert to render the icon.")


def main():
    os.makedirs(ICONSET, exist_ok=True)
    with open(SVG_PATH, "w") as f:
        f.write(svg())
    for base in (16, 32, 128, 256, 512):
        render(SVG_PATH, os.path.join(ICONSET, f"icon_{base}x{base}.png"), base)
        render(SVG_PATH, os.path.join(ICONSET, f"icon_{base}x{base}@2x.png"), base * 2)
    print(f"Wrote {SVG_PATH} and {ICONSET}")


if __name__ == "__main__":
    main()
