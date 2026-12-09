#!/usr/bin/env python3
"""Gera assets/AppIcon.icns a partir do mesmo grid do robô (só a carinha). Requer Pillow e iconutil (macOS)."""
import os, subprocess, shutil
from PIL import Image, ImageDraw

HEAD = [
    ".......LL.......", ".......oo.......", "..oooooooooooo..", ".ohhhhhhhhhhhho.",
    ".ohssssssssssho.", ".ohssssssssssho.", ".ohssssssssssho.", ".ohssssssssssho.",
    ".ohhhhhhhhhhhho.", "..oooooooooooo..",
]
COL = {"o": (31, 23, 20), "h": (217, 120, 87), "s": (26, 26, 41), "L": (89, 217, 242)}
EYES = [(5, 5), (5, 6), (10, 5), (10, 6)]
BG = (35, 35, 39)

def render(size):
    S = 1024
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.225), fill=BG + (255,))
    px = 52
    w, h = 16 * px, len(HEAD) * px
    ox, oy = (S - w) // 2, (S - h) // 2 + 20
    for y, row in enumerate(HEAD):
        for x, ch in enumerate(row):
            if ch in COL:
                d.rectangle([ox + x * px, oy + y * px, ox + (x + 1) * px - 1, oy + (y + 1) * px - 1], fill=COL[ch] + (255,))
    for x, y in EYES:
        d.rectangle([ox + x * px, oy + y * px, ox + (x + 1) * px - 1, oy + (y + 1) * px - 1], fill=COL["L"] + (255,))
    return img.resize((size, size), Image.NEAREST if size >= S else Image.LANCZOS)

here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(here, "..", "..", "assets")
iset = os.path.join(out, "AppIcon.iconset")
os.makedirs(iset, exist_ok=True)
for base in (16, 32, 128, 256, 512):
    render(base).save(os.path.join(iset, f"icon_{base}x{base}.png"))
    render(base * 2).save(os.path.join(iset, f"icon_{base}x{base}@2x.png"))
subprocess.check_call(["iconutil", "-c", "icns", iset, "-o", os.path.join(out, "AppIcon.icns")])
render(512).save(os.path.join(out, "AppIcon.png"))
shutil.rmtree(iset)
