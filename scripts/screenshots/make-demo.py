#!/usr/bin/env python3
"""Draws the demo volumes used for the app's screenshots (original artwork).

Writes the PDFs and translations.json, which demo-ollama.py answers with.
Same needs as make-site-images.py (cairocffi, pypdf, fonts Comic Relief and Anton).
"""
import importlib.util
import json
import math
import os
import random

import cairocffi as cairo

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("site", os.path.join(HERE, "..", "make-site-images.py"))
site = importlib.util.module_from_spec(spec)
spec.loader.exec_module(site)

W, H, M, G = 1200, 1720, 44, 24
SIZE = 34


def hill(ctx, x, y, w, h, flip=False, people=1):
    site.screentone(ctx, x, y, w, h, step=11, radius=3.4, fade=lambda px, py: 0.3 + 0.7 * (1 - (py - y) / h))
    mx = x + w * (0.2 if flip else 0.8)
    ctx.arc(mx, y + h * 0.3, h * 0.17, 0, 2 * math.pi)
    ctx.set_source_rgb(1, 1, 1)
    ctx.fill_preserve()
    ctx.set_source_rgb(0, 0, 0)
    ctx.set_line_width(4)
    ctx.stroke()
    ctx.move_to(x, y + h)
    ctx.curve_to(x + w * 0.2, y + h * 0.76, x + w * 0.6, y + h * 0.72, x + w, y + h * 0.86)
    ctx.line_to(x + w, y + h)
    ctx.close_path()
    ctx.fill()
    for i in range(people):
        site.figure(ctx, x + w * (0.56 + 0.12 * i), y + h * 0.80, h * (0.42 - 0.06 * i), sword=i == 0)


def speed(ctx, x, y, w, h, cx=0.5):
    site.speed_lines(ctx, x + w * cx, y + h * 0.6, x, y, w, h, count=170, inner=min(w, h) * 0.38)
    site.figure(ctx, x + w * cx, y + h * 1.12, h * 0.68)


def road(ctx, x, y, w, h):
    horizon, vx = y + h * 0.45, x + w * 0.72
    site.screentone(ctx, x, y, w, horizon - y, step=12, radius=2)
    ctx.set_source_rgb(0, 0, 0)
    ctx.set_line_width(2.5)
    for i in range(-16, 17):
        ctx.move_to(vx, horizon)
        ctx.line_to(vx + i * w * 0.12, y + h)
        ctx.stroke()
    ctx.move_to(x, horizon)
    ctx.line_to(x + w, horizon)
    ctx.stroke()
    site.figure(ctx, vx, horizon + 40, h * 0.24)
    site.figure(ctx, x + w * 0.26, y + h * 1.02, h * 0.62, sword=False)


def rain(ctx, x, y, w, h):
    site.screentone(ctx, x, y, w, h, step=10, radius=3)
    rnd = random.Random(7)
    ctx.set_source_rgb(1, 1, 1)
    ctx.set_line_width(3)
    for _ in range(int(w * h / 1800)):
        rx, ry = rnd.uniform(x, x + w), rnd.uniform(y, y + h)
        ctx.move_to(rx, ry)
        ctx.line_to(rx - 18, ry + 58)
        ctx.stroke()
    ctx.set_source_rgb(0, 0, 0)
    ctx.rectangle(x, y + h * 0.82, w, h * 0.18)
    ctx.fill()
    site.figure(ctx, x + w * 0.70, y + h * 0.84, h * 0.46)
    site.figure(ctx, x + w * 0.83, y + h * 0.84, h * 0.40, sword=False)


def duel(ctx, x, y, w, h):
    ctx.set_source_rgb(0, 0, 0)
    ctx.arc(x + w / 2, y + h * 0.62, h * 0.30, 0, 2 * math.pi)
    ctx.set_line_width(5)
    ctx.stroke()
    site.screentone(ctx, x, y + h * 0.62, w, h * 0.38, step=11, radius=2.6)
    ctx.rectangle(x, y + h * 0.9, w, h * 0.1)
    ctx.fill()
    site.figure(ctx, x + w * 0.22, y + h * 0.92, h * 0.50)
    site.figure(ctx, x + w * 0.78, y + h * 0.92, h * 0.50)


# Each page: rows of panels; each panel: width share, scene, balloons
# (centre x, centre y, tail x, tail y as shares, English, Italian, shout).
VOLUME = [
    [(0.36, [(1, hill, [(0.27, 0.25, 0.47, 0.42, "WHERE ARE YOU GOING, KENJI?", "Dove stai andando, Kenji?", 0)])]),
     (0.34, [(0.5, speed, [(0.5, 0.24, 0.58, 0.5, "TO FIND SOMEONE STRONGER THAN ME.", "A cercare qualcuno più forte di me.", 0)]),
             (0.5, rain, [(0.42, 0.24, 0.66, 0.44, "AT THIS HOUR?", "A quest'ora?", 0)])]),
     (0.30, [(1, road, [(0.45, 0.24, 0.3, 0.46, "KENJI-SAN, WAIT FOR ME!", "Kenji-san, aspettami!", 1), (0.5, 0.76, 0.34, 0.64, "HUF...", "HUF...", 0)])])],
    [(0.33, [(1, rain, [(0.27, 0.32, 0.6, 0.5, "IT'S GOING TO RAIN ALL NIGHT.", "Pioverà per tutta la notte.", 0)])]),
     (0.31, [(0.5, hill, [(0.38, 0.26, 0.5, 0.44, "THEN WE WALK IN THE RAIN.", "Allora cammineremo sotto la pioggia.", 0)]),
             (0.5, speed, [(0.5, 0.22, 0.58, 0.5, "YOU NEVER CHANGE!", "Non cambi mai!", 1)])]),
     (0.36, [(1, duel, [(0.3, 0.2, 0.25, 0.44, "SO YOU ARE THE ONE THEY TALK ABOUT.", "Dunque sei tu quello di cui parlano.", 0), (0.76, 0.24, 0.76, 0.44, "MOVE ASIDE.", "Fatti da parte.", 0)])])],
    [(0.34, [(0.5, speed, [(0.5, 0.22, 0.58, 0.5, "DRAW YOUR SWORD!", "Sfodera la spada!", 1)]),
             (0.5, duel, [(0.5, 0.2, 0.76, 0.46, "I HAVE NO REASON TO FIGHT YOU.", "Non ho motivo di combatterti.", 0)])]),
     (0.33, [(1, road, [(0.45, 0.22, 0.3, 0.46, "KENJI-SAN, BEHIND YOU!", "Kenji-san, dietro di te!", 1)])]),
     (0.33, [(1, hill, [(0.28, 0.28, 0.48, 0.46, "THE MOON IS BRIGHT TONIGHT.", "La luna è luminosa stanotte.", 0)])])],
    [(0.32, [(1, duel, [(0.3, 0.22, 0.24, 0.44, "YOU WERE FASTER THAN ME.", "Sei stato più veloce di me.", 0), (0.76, 0.24, 0.76, 0.44, "ONLY THIS TIME.", "Solo questa volta.", 0)])]),
     (0.36, [(0.5, rain, [(0.42, 0.24, 0.68, 0.46, "THE RAIN HAS STOPPED.", "Ha smesso di piovere.", 0)]),
             (0.5, speed, [(0.5, 0.24, 0.58, 0.5, "THE ROAD IS STILL LONG.", "La strada è ancora lunga.", 0)])]),
     (0.32, [(1, road, [(0.45, 0.24, 0.3, 0.46, "THEN LET'S GO TOGETHER!", "Allora andiamo insieme!", 1)])])],
]


def cover(number):
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H)
    ctx = cairo.Context(surface)
    ctx.set_source_rgb(*[(0.80, 0.16, 0.13), (0.15, 0.30, 0.45), (0.85, 0.60, 0.15)][number - 1])
    ctx.paint()
    site.speed_lines(ctx, W / 2, H * 0.62, 0, 0, W, H, count=190, inner=430)
    ctx.arc(W / 2, H * 0.62, 380, 0, 2 * math.pi)
    ctx.set_source_rgb(0.97, 0.96, 0.93)
    ctx.fill()
    site.figure(ctx, W / 2, H * 0.86, 760)
    site.text(ctx, W / 2, 330, "KENJI", site.DISPLAY, 330, (1, 1, 1), center=True)
    site.text(ctx, W / 2, H - 70, str(number), site.DISPLAY, 150, (1, 1, 1), center=True)
    return surface


def page(rows, table):
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H)
    ctx = cairo.Context(surface)
    ctx.set_source_rgb(1, 1, 1)
    ctx.paint()
    y, usable = M, H - 2 * M - G * (len(rows) - 1)
    for share, panels in rows:
        h = usable * share
        x = M
        for wshare, scene, balloons in panels:
            w = (W - 2 * M - G * (len(panels) - 1)) * wshare
            site.clip_panel(ctx, x, y, w, h)
            scene(ctx, x, y, w, h)
            for bx, by, tx, ty, en, it, shout in balloons:
                table[en] = it
                site.balloon(ctx, x + w * bx, y + h * by, en, 300, (x + w * tx, y + h * ty), size=SIZE, shout=bool(shout),
                             pad=(78, 62) if shout else (56, 44))
            ctx.restore()
            site.panel_frame(ctx, x, y, w, h)
            x += w + G
        y += h + G
    return surface


def main():
    table = {}
    pages = [page(rows, table) for rows in VOLUME]
    for number, order in ((1, [0, 1, 2, 3]), (2, [2, 0, 3, 1]), (3, [3, 2, 1, 0])):
        pdf = cairo.PDFSurface(os.path.join(HERE, f"Kenji Vol {number:02d}.pdf"), 432, 619.2)
        ctx = cairo.Context(pdf)
        for surface in [cover(number)] + [pages[i] for i in order]:
            ctx.save()
            ctx.scale(432 / W, 432 / W)
            ctx.set_source_surface(surface, 0, 0)
            ctx.paint()
            ctx.restore()
            pdf.show_page()
        pdf.finish()
    # A volume whose pages are stored lying down and turned by /Rotate, to
    # check that the app shows and letters them upright.
    pdf = cairo.PDFSurface("/tmp/rotated.pdf", 619.2, 432)
    ctx = cairo.Context(pdf)
    for surface in pages[:2]:
        ctx.save()
        ctx.translate(0, 432)
        ctx.rotate(-math.pi / 2)
        ctx.scale(432 / W, 432 / W)
        ctx.set_source_surface(surface, 0, 0)
        ctx.paint()
        ctx.restore()
        pdf.show_page()
    pdf.finish()
    from pypdf import PdfReader, PdfWriter
    writer = PdfWriter()
    for item in PdfReader("/tmp/rotated.pdf").pages:
        item.rotate(90)
        writer.add_page(item)
    writer.write(os.path.join(HERE, "test-rotated", "Rotated.pdf"))
    json.dump(table, open(os.path.join(HERE, "translations.json"), "w"), ensure_ascii=False, indent=1)
    pages[0].write_to_png("/tmp/demo1.png")
    pages[1].write_to_png("/tmp/demo2.png")


if __name__ == "__main__":
    main()
