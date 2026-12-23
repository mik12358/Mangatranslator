#!/usr/bin/env python3
"""Draws the illustrations of the website (docs/images): an original manga
strip lettered in English and in Italian, and the social card.

Everything is drawn here, so the site shows no third-party artwork.
Needs cairocffi (pip install cairocffi) and the fonts Comic Relief, Anton and Inter.
"""
import math
import os
import random
import sys

import cairocffi as cairo

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "images")
LETTERING = "Comic Relief"
DISPLAY = "Anton"
SANS = "Inter"

W, H = 1500, 1000
GUTTER = 22
MARGIN = 30

# The strip, read right to left as in a manga. Each balloon: English, Italian.
TEXT = {
    "where": ("WHERE ARE YOU GOING, KENJI?", "DOVE STAI ANDANDO, KENJI?"),
    "find": ("TO FIND SOMEONE STRONGER THAN ME.", "A CERCARE QUALCUNO PIÙ FORTE DI ME."),
    "wait": ("KENJI-SAN, WAIT FOR ME!", "KENJI-SAN, ASPETTAMI!"),
    "huf": ("HUF...", "HUF..."),
    "rain": ("IT'S GOING TO RAIN ALL NIGHT.", "PIOVERÀ PER TUTTA LA NOTTE."),
}


def screentone(ctx, x, y, w, h, step=9, radius=1.6, fade=None):
    """Halftone dots; `fade(px, py)` returns 0…1 to scale the dots."""
    ctx.save()
    ctx.rectangle(x, y, w, h)
    ctx.clip()
    ctx.set_source_rgb(0, 0, 0)
    row = 0
    py = y
    while py < y + h + step:
        px = x + (step / 2 if row % 2 else 0)
        while px < x + w + step:
            r = radius * (fade(px, py) if fade else 1)
            if r > 0.25:
                ctx.arc(px, py, r, 0, 2 * math.pi)
                ctx.fill()
            px += step
        py += step * 0.87
        row += 1
    ctx.restore()


def speed_lines(ctx, cx, cy, x, y, w, h, count=140, seed=3, inner=120):
    rnd = random.Random(seed)
    ctx.save()
    ctx.rectangle(x, y, w, h)
    ctx.clip()
    ctx.set_source_rgb(0, 0, 0)
    far = math.hypot(w, h)
    for i in range(count):
        a = 2 * math.pi * i / count + rnd.uniform(-0.01, 0.01)
        start = inner + rnd.uniform(0, 90)
        spread = rnd.uniform(0.004, 0.012)
        ctx.move_to(cx + math.cos(a) * start, cy + math.sin(a) * start)
        ctx.line_to(cx + math.cos(a - spread) * far, cy + math.sin(a - spread) * far)
        ctx.line_to(cx + math.cos(a + spread) * far, cy + math.sin(a + spread) * far)
        ctx.close_path()
        ctx.fill()
    ctx.restore()


def wrap(ctx, text, size, max_width):
    ctx.select_font_face(LETTERING, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    ctx.set_font_size(size)
    words, lines, line = text.split(), [], ""
    for word in words:
        test = (line + " " + word).strip()
        if ctx.text_extents(test)[4] > max_width and line:
            lines.append(line)
            line = word
        else:
            line = test
    lines.append(line)
    return lines


def balloon(ctx, cx, cy, text, width, tail, size=30, shout=False, pad=(34, 30)):
    """An oval balloon centred on (cx, cy), lettered, with a tail to `tail`."""
    lines = wrap(ctx, text, size, width)
    line_h = size * 1.18
    text_w = max(ctx.text_extents(l)[4] for l in lines)
    text_h = line_h * len(lines)
    rx, ry = text_w / 2 + pad[0], text_h / 2 + pad[1]

    ctx.save()
    ctx.set_line_width(3.2)
    # Tail.
    angle = math.atan2(tail[1] - cy, tail[0] - cx)
    base = 0.22
    ctx.move_to(cx + rx * 0.8 * math.cos(angle - base), cy + ry * 0.8 * math.sin(angle - base))
    ctx.line_to(*tail)
    ctx.line_to(cx + rx * 0.8 * math.cos(angle + base), cy + ry * 0.8 * math.sin(angle + base))
    ctx.close_path()
    ctx.set_source_rgb(1, 1, 1)
    ctx.fill_preserve()
    ctx.set_source_rgb(0, 0, 0)
    ctx.stroke()
    # Body.
    ctx.save()
    ctx.translate(cx, cy)
    ctx.scale(rx, ry)
    if shout:
        spikes = 22
        for i in range(spikes * 2 + 1):
            a = math.pi * i / spikes
            r = 1.0 if i % 2 == 0 else 0.86
            (ctx.move_to if i == 0 else ctx.line_to)(math.cos(a) * r, math.sin(a) * r)
    else:
        ctx.arc(0, 0, 1, 0, 2 * math.pi)
    ctx.restore()
    ctx.set_source_rgb(1, 1, 1)
    ctx.fill_preserve()
    ctx.set_source_rgb(0, 0, 0)
    ctx.stroke()
    # Cover the joint between tail and body.
    ctx.save()
    ctx.translate(cx, cy)
    inset = 0.84 if shout else 1
    ctx.scale(rx * inset - 2, ry * inset - 2)
    ctx.arc(0, 0, 1, 0, 2 * math.pi)
    ctx.restore()
    ctx.set_source_rgb(1, 1, 1)
    ctx.fill()
    # Lettering.
    ctx.set_source_rgb(0, 0, 0)
    ctx.select_font_face(LETTERING, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    ctx.set_font_size(size)
    y = cy - text_h / 2 + size * 0.95
    for l in lines:
        ctx.move_to(cx - ctx.text_extents(l)[4] / 2, y)
        ctx.show_text(l)
        y += line_h
    ctx.restore()


def figure(ctx, x, y, s, sword=True, hair=True):
    """A silhouette standing at (x, y) (feet), s = height."""
    ctx.save()
    ctx.set_source_rgb(0, 0, 0)
    head = s * 0.085
    ctx.arc(x, y - s + head, head, 0, 2 * math.pi)
    ctx.fill()
    if hair:
        # A samurai topknot.
        ctx.save()
        ctx.translate(x - head * 0.15, y - s - head * 0.15)
        ctx.rotate(-0.5)
        ctx.scale(head * 0.62, head * 0.32)
        ctx.arc(0, 0, 1, 0, 2 * math.pi)
        ctx.restore()
        ctx.fill()
    # Cloak.
    ctx.move_to(x - head * 0.9, y - s + head * 2.0)
    ctx.line_to(x + head * 0.9, y - s + head * 2.0)
    ctx.curve_to(x + head * 2.4, y - s * 0.45, x + head * 2.8, y - s * 0.15, x + head * 2.2, y - s * 0.12)
    ctx.line_to(x - head * 2.0, y - s * 0.12)
    ctx.curve_to(x - head * 2.6, y - s * 0.2, x - head * 2.2, y - s * 0.5, x - head * 0.9, y - s + head * 2.0)
    ctx.fill()
    # Legs.
    ctx.set_line_width(head * 0.75)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.move_to(x - head * 0.7, y - s * 0.14)
    ctx.line_to(x - head * 1.1, y)
    ctx.move_to(x + head * 0.7, y - s * 0.14)
    ctx.line_to(x + head * 1.3, y)
    ctx.stroke()
    if sword:
        ctx.set_line_width(head * 0.32)
        ctx.move_to(x - head * 2.6, y - s * 0.62)
        ctx.line_to(x + head * 3.4, y - s * 0.34)
        ctx.stroke()
    ctx.restore()


def panel_frame(ctx, x, y, w, h):
    ctx.save()
    ctx.set_source_rgb(0, 0, 0)
    ctx.set_line_width(5)
    ctx.rectangle(x, y, w, h)
    ctx.stroke()
    ctx.restore()


def clip_panel(ctx, x, y, w, h):
    ctx.save()
    ctx.rectangle(x, y, w, h)
    ctx.clip()
    ctx.set_source_rgb(1, 1, 1)
    ctx.paint()


def draw_strip(path, lang):
    t = {k: v[0 if lang == "en" else 1] for k, v in TEXT.items()}
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H)
    ctx = cairo.Context(surface)
    ctx.set_source_rgb(0.97, 0.96, 0.93)
    ctx.paint()

    inner_w = W - 2 * MARGIN
    inner_h = H - 2 * MARGIN
    top_h = inner_h * 0.56
    # Panel 1 (top right): night, moon, figure on a hill.
    p1 = (MARGIN + inner_w * 0.42 + GUTTER / 2, MARGIN, inner_w * 0.58 - GUTTER / 2, top_h - GUTTER / 2)
    # Panel 2 (top left): speed lines, the answer.
    p2 = (MARGIN, MARGIN, inner_w * 0.42 - GUTTER / 2, top_h - GUTTER / 2)
    # Panel 3 (bottom right): the road, someone running after him.
    p3 = (MARGIN + inner_w * 0.5 + GUTTER / 2, MARGIN + top_h + GUTTER / 2, inner_w * 0.5 - GUTTER / 2, inner_h - top_h - GUTTER / 2)
    # Panel 4 (bottom left): rain.
    p4 = (MARGIN, MARGIN + top_h + GUTTER / 2, inner_w * 0.5 - GUTTER / 2, inner_h - top_h - GUTTER / 2)

    # 1 — night on the hill.
    x, y, w, h = p1
    clip_panel(ctx, x, y, w, h)
    screentone(ctx, x, y, w, h, step=8, radius=2.6, fade=lambda px, py: 0.35 + 0.65 * (1 - (py - y) / h))
    ctx.set_source_rgb(1, 1, 1)
    ctx.arc(x + w * 0.74, y + h * 0.3, h * 0.17, 0, 2 * math.pi)
    ctx.fill()
    ctx.set_source_rgb(0, 0, 0)
    ctx.set_line_width(3)
    ctx.arc(x + w * 0.74, y + h * 0.3, h * 0.17, 0, 2 * math.pi)
    ctx.stroke()
    ctx.move_to(x, y + h)
    ctx.curve_to(x + w * 0.2, y + h * 0.7, x + w * 0.55, y + h * 0.66, x + w, y + h * 0.82)
    ctx.line_to(x + w, y + h)
    ctx.close_path()
    ctx.fill()
    figure(ctx, x + w * 0.56, y + h * 0.725, h * 0.36)
    balloon(ctx, x + w * 0.27, y + h * 0.24, t["where"], 300, (x + w * 0.34, y + h * 0.52), size=30)
    ctx.restore()
    panel_frame(ctx, *p1)

    # 2 — speed lines.
    x, y, w, h = p2
    clip_panel(ctx, x, y, w, h)
    speed_lines(ctx, x + w * 0.5, y + h * 0.55, x, y, w, h, inner=150)
    figure(ctx, x + w * 0.5, y + h * 1.05, h * 0.62, sword=True)
    balloon(ctx, x + w * 0.5, y + h * 0.24, t["find"], 300, (x + w * 0.52, y + h * 0.45), size=31)
    ctx.restore()
    panel_frame(ctx, *p2)

    # 3 — the road.
    x, y, w, h = p3
    clip_panel(ctx, x, y, w, h)
    horizon = y + h * 0.42
    ctx.set_source_rgb(0, 0, 0)
    ctx.set_line_width(2)
    vx = x + w * 0.62
    for i in range(-14, 15):
        ctx.move_to(vx, horizon)
        ctx.line_to(vx + i * w * 0.12, y + h)
        ctx.stroke()
    ctx.move_to(x, horizon)
    ctx.line_to(x + w, horizon)
    ctx.stroke()
    screentone(ctx, x, y, w, horizon - y, step=9, radius=1.5)
    figure(ctx, vx + 8, horizon + 30, 70)
    figure(ctx, x + w * 0.24, y + h * 0.98, h * 0.6, sword=False)
    balloon(ctx, x + w * 0.31, y + h * 0.2, t["wait"], 260, (x + w * 0.27, y + h * 0.42), size=31, shout=True)
    balloon(ctx, x + w * 0.5, y + h * 0.66, t["huf"], 160, (x + w * 0.33, y + h * 0.6), size=28)
    ctx.restore()
    panel_frame(ctx, *p3)

    # 4 — rain.
    x, y, w, h = p4
    clip_panel(ctx, x, y, w, h)
    screentone(ctx, x, y, w, h, step=7, radius=2.2)
    rnd = random.Random(7)
    ctx.set_source_rgb(1, 1, 1)
    ctx.set_line_width(2.2)
    for _ in range(260):
        rx, ry = rnd.uniform(x, x + w), rnd.uniform(y, y + h)
        ctx.move_to(rx, ry)
        ctx.line_to(rx - 14, ry + 46)
        ctx.stroke()
    ctx.set_source_rgb(0, 0, 0)
    ctx.move_to(x, y + h * 0.78)
    ctx.line_to(x + w, y + h * 0.72)
    ctx.line_to(x + w, y + h)
    ctx.line_to(x, y + h)
    ctx.fill()
    figure(ctx, x + w * 0.7, y + h * 0.76, h * 0.42)
    figure(ctx, x + w * 0.82, y + h * 0.74, h * 0.36, sword=False)
    balloon(ctx, x + w * 0.33, y + h * 0.3, t["rain"], 300, (x + w * 0.62, y + h * 0.48), size=30)
    ctx.restore()
    panel_frame(ctx, *p4)

    surface.write_to_png(path)


def rounded(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    ctx.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    ctx.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
    ctx.close_path()


def text(ctx, x, y, string, face, size, color, bold=False, center=False):
    ctx.select_font_face(face, cairo.FONT_SLANT_NORMAL,
                         cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)
    ctx.set_font_size(size)
    ctx.set_source_rgb(*color)
    if center:
        x -= ctx.text_extents(string)[4] / 2
    ctx.move_to(x, y)
    ctx.show_text(string)


def card_panel(ctx, x, y, w, h, line, label, label_color):
    """One whole panel, on paper, with its language underneath."""
    pad = 12
    ctx.set_source_rgb(0.97, 0.96, 0.93)
    ctx.rectangle(x, y, w, h)
    ctx.fill()
    px, py, pw, ph = x + pad, y + pad, w - 2 * pad, h - 2 * pad
    clip_panel(ctx, px, py, pw, ph)
    speed_lines(ctx, px + pw / 2, py + ph * 0.62, px, py, pw, ph, count=120, inner=120)
    figure(ctx, px + pw / 2, py + ph * 1.06, ph * 0.555)
    balloon(ctx, px + pw / 2, py + ph * 0.215, line, 155, (px + pw / 2 + 34, py + ph * 0.50), size=22)
    ctx.restore()
    panel_frame(ctx, px, py, pw, ph)
    ctx.select_font_face(SANS, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    ctx.set_font_size(22)
    lw = ctx.text_extents(label)[4] + 36
    rounded(ctx, x + w / 2 - lw / 2, y + h - 19, lw, 40, 20)
    ctx.set_source_rgb(*label_color)
    ctx.fill()
    text(ctx, x + w / 2, y + h + 9, label, SANS, 22, (1, 1, 1), bold=True, center=True)


def social_card(icon_png, path):
    """1280 x 640, as GitHub advises; everything stays 60 px from the edges."""
    cw, ch = 1280, 640
    red = (1, 0.365, 0.333)
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, cw, ch)
    ctx = cairo.Context(surface)
    gradient = cairo.LinearGradient(0, 0, cw, ch)
    gradient.add_color_stop_rgb(0, 0.08, 0.075, 0.09)
    gradient.add_color_stop_rgb(1, 0.20, 0.07, 0.09)
    ctx.set_source(gradient)
    ctx.paint()

    icon = cairo.ImageSurface.create_from_png(icon_png)
    ctx.save()
    ctx.translate(54, 92)
    ctx.scale(112 / icon.get_width(), 112 / icon.get_width())
    ctx.set_source_surface(icon, 0, 0)
    ctx.paint()
    ctx.restore()
    text(ctx, 64, 300, "MANGATRANSLATOR", DISPLAY, 66, (1, 1, 1))
    text(ctx, 64, 366, "Your manga, in your language.", SANS, 31, red, bold=True)
    text(ctx, 64, 410, "Translated on your Mac.", SANS, 31, red, bold=True)
    text(ctx, 64, 500, "Free and open source", SANS, 25, (0.80, 0.78, 0.82))
    text(ctx, 64, 536, "Ollama + Komga, PDF to CBZ", SANS, 25, (0.80, 0.78, 0.82))

    w, h, y = 280, 460, 80
    left, right = 610, 940
    card_panel(ctx, left, y, w, h, TEXT["find"][0], "English", (0.30, 0.28, 0.33))
    card_panel(ctx, right, y, w, h, TEXT["find"][1], "Italiano", red)
    # Arrow between the two.
    cx, cy = (left + w + right) / 2, y + h / 2
    ctx.arc(cx, cy, 36, 0, 2 * math.pi)
    ctx.set_source_rgb(*red)
    ctx.fill()
    ctx.set_source_rgb(1, 1, 1)
    ctx.set_line_width(6)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    ctx.move_to(cx - 15, cy)
    ctx.line_to(cx + 15, cy)
    ctx.move_to(cx + 3, cy - 12)
    ctx.line_to(cx + 15, cy)
    ctx.line_to(cx + 3, cy + 12)
    ctx.stroke()
    surface.write_to_png(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    en = os.path.join(OUT, "strip-en.png")
    it = os.path.join(OUT, "strip-it.png")
    draw_strip(en, "en")
    draw_strip(it, "it")
    icon = os.path.join(ROOT, "assets", "AppIcon.iconset", "icon_256x256@2x.png")
    social_card(icon, os.path.join(OUT, "social-preview.png"))
    print("Wrote", OUT)


if __name__ == "__main__":
    sys.exit(main())
