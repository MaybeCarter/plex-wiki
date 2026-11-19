#!/usr/bin/env python3
"""
Draws the jump-to-lightspeed burst at the top of the newsletter, one PNG per
theme in light and dark, into headers/. build_newsletter.py only links to
these, so this needs running again only when the drawing or a theme's colors
change. Needs Pillow (pip3 install pillow); the newsletter build doesn't.

    python3 make_header.py

Lines run in from every edge of the frame toward a vanishing point in the
middle. Each is a slice of a wedge from that point, so it widens with
distance: heavy at the far ends, fine above and below the center. Where each
one gives out is random, which keeps the middle ragged rather than a clean
oval.
"""
import math
import random

from PIL import Image, ImageDraw

import build_newsletter as nl

# The size it shows at in the email (the card's width less its padding).
WIDTH, HEIGHT = 584, 176
# Drawn at 2x for sharp screens; the email scales it to WIDTH.
PIXELS = 2
# Supersampling, for smooth edges on the fine lines.
SAMPLES = 3
# Change for a different scatter of lines; the same seed draws the same burst.
SEED = 11
# About how many lines meet each short edge of the frame.
LINES_PER_SIDE = 21



def edge_points(width, height, spacing, rnd):
    """Points around the frame where lines meet it, each with the edge's
    direction there. Gaps vary so the lines bunch and spread."""
    points = []
    corners = [(0, 0), (width, 0), (width, height), (0, height), (0, 0)]
    for (x0, y0), (x1, y1) in zip(corners, corners[1:]):
        length = math.hypot(x1 - x0, y1 - y0)
        tx, ty = (x1 - x0) / length, (y1 - y0) / length
        at = rnd.uniform(0, spacing)
        while at < length:
            points.append((x0 + tx * at, y0 + ty * at, tx, ty))
            at += spacing * rnd.lognormvariate(0, 0.3)
    return points


def draw_burst():
    """The burst as a grayscale mask: 255 where the lines are."""
    scale = PIXELS * SAMPLES
    width, height = WIDTH * scale, HEIGHT * scale
    mask = Image.new('L', (width, height), 0)
    draw = ImageDraw.Draw(mask)
    cx, cy = width / 2, height / 2
    rnd = random.Random(SEED)
    spacing = height / LINES_PER_SIDE
    nearest, farthest = height / 2, math.hypot(cx, cy)
    hairline = 0.45 * scale

    for px, py, tx, ty in edge_points(width, height, spacing, rnd):
        dx, dy = px - cx, py - cy
        distance = math.hypot(dx, dy)
        ux, uy = dx / distance, dy / distance
        # 0 straight above or below the center, 1 at the corners.
        depth = ((distance - nearest) / (farthest - nearest)) ** 0.55
        # How much of the frame's edge the line covers where it meets it. A
        # line meeting the edge at a slant needs less width to cover as much.
        cover = spacing * (0.07 + 0.44 * depth) * rnd.uniform(0.7, 1.2)
        cover *= abs(ux * ty - uy * tx)
        # Where the line gives out, anywhere from near the center to most of
        # the way out. Lines toward the ends tend to reach further in.
        side = abs(ux)
        start = distance * (0.08 + rnd.betavariate(1.6, 2.2) * (0.80 - 0.30 * side))
        # Past the frame, so the edge cuts every line cleanly.
        end = distance * 1.2
        pieces = [(start, end)]
        if side < 0.6 and rnd.random() < 0.18:
            # Now and then a fine line breaks near the edge, like a worn print.
            cut = rnd.uniform(max(start, distance * 0.7), distance * 0.97)
            pieces = [(start, cut), (cut + distance * rnd.uniform(0.02, 0.06), end)]

        nx, ny = -uy, ux
        for a, b in pieces:
            wa = max(hairline, cover * a / distance) / 2
            wb = max(hairline, cover * b / distance) / 2
            ax, ay = cx + ux * a, cy + uy * a
            bx, by = cx + ux * b, cy + uy * b
            draw.polygon([(ax + nx * wa, ay + ny * wa), (bx + nx * wb, by + ny * wb),
                          (bx - nx * wb, by - ny * wb), (ax - nx * wa, ay - ny * wa)], fill=255)
    return mask.resize((WIDTH * PIXELS, HEIGHT * PIXELS), Image.LANCZOS)


def save(mask, color, path):
    """The mask in one color on a transparent background, so the email's own
    background shows through. A palette PNG of one color at every opacity is
    exact and small; 16 steps of opacity look the same as 256 at half the size."""
    rgb = bytes.fromhex(color.lstrip('#'))
    mask = mask.point(lambda v: round(v * 15 / 255) * 17)
    image = Image.frombytes('P', mask.size, mask.tobytes())
    image.putpalette(rgb * 256)
    image.save(path, optimize=True, transparency=bytes(range(256)))


def main():
    nl.HEADERS.mkdir(exist_ok=True)
    mask = draw_burst()
    for theme in nl.PALETTES:
        for name, palette in [(nl.header_image(theme), nl.PALETTES[theme]['deep']),
                              (nl.header_image(theme, dark=True), nl.PALETTES_DARK[theme]['mid'])]:
            save(mask, palette, nl.HEADERS.parent / name)
            print(f'Wrote {name}')


if __name__ == '__main__':
    main()
