#!/usr/bin/env python3
"""Render the 660x400 pt Finder installer background at 1x and 2x.

Run python3 scripts/dmg/make-background.py with Pillow installed after editing.
The DMG build uses the checked-in PNG files directly.
"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 660, 400                      # Finder content area in points
ICON_Y = 149                         # centers in make-dmg.sh
APP_X, APPS_X = 130, 530
FONT = "/System/Library/Fonts/Helvetica.ttc"



def render(scale: int) -> Image.Image:
    s = scale
    img = Image.new("RGB", (W * s, H * s))
    px = ImageDraw.Draw(img)
    # Medium gray keeps both black and white Finder labels legible.
    top, bottom = (132, 132, 142), (96, 96, 108)
    for y in range(H * s):
        t = y / (H * s - 1)
        px.line([(0, y), (W * s, y)], fill=tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))

    d = ImageDraw.Draw(img, "RGBA")
    f = lambda size, bold=False: ImageFont.truetype(FONT, size * s, index=1 if bold else 0)

    def centered(text, y, font, fill):
        w = d.textlength(text, font=font)
        d.text(((W * s - w) / 2, y * s), text, font=font, fill=fill)

    centered("Install Printou", 17, f(30, True), (255, 255, 255, 255))
    centered("Drag Printou to the Applications folder", 60, f(16), (255, 255, 255, 220))

    # Arrow pointing from Printou to Applications.
    x0, x1, y = (APP_X + 92) * s, (APPS_X - 92) * s, ICON_Y * s
    sh, hd, hl = 4 * s, 20 * s, 28 * s          # shaft half-height, head half-height and length
    d.polygon([(x0, y - sh), (x1 - hl, y - sh), (x1 - hl, y - hd), (x1, y), (x1 - hl, y + hd), (x1 - hl, y + sh), (x0, y + sh)],
              fill=(255, 255, 255, 235))   # one polygon to prevent overlapping alpha

    note = "Opening Printou for the first time? See Read Me - Leia-me.txt"
    centered(note, 346, f(14), (255, 255, 255, 245))
    return img



if __name__ == "__main__":
    render(1).save(os.path.join(HERE, "background.png"), optimize=True)
    render(2).save(os.path.join(HERE, "background@2x.png"), optimize=True)
    print("ok:", os.path.join(HERE, "background.png"), "+ @2x")
