#!/usr/bin/env python3
"""Gera os GIFs do robô (um por estado) a partir do mesmo grid/animação do app. Requer Pillow."""
import math, os
from PIL import Image, ImageDraw

GRID = [
    ".......LL.......", ".......oo.......", "..oooooooooooo..", ".ohhhhhhhhhhhho.",
    ".ohssssssssssho.", ".ohssssssssssho.", ".ohssssssssssho.", ".ohssssssssssho.",
    ".ohhhhhhhhhhhho.", "..oooooooooooo..", "....obbbbbbo....", "...obbbbbbbbo...",
    "...obbbbbbbbo...", "...oo.oooo.oo...",
]
COL = {"o": (31, 23, 20), "h": (217, 120, 87), "s": (26, 26, 41), "b": (191, 102, 71)}
ACCENT = {"idle": (178, 178, 178), "working": (89, 217, 242), "done": (89, 217, 115),
          "attention": (255, 204, 51), "error": (255, 89, 89)}
BG = (35, 35, 39)

def eyes(mood, phase):
    if mood == "working":
        x = phase % 2
        return [(4 + x, 5), (4 + x, 6), (10 + x, 5), (10 + x, 6)]
    if mood == "done": return [(4, 6), (5, 5), (6, 6), (9, 6), (10, 5), (11, 6)]
    if mood == "error": return [(4, 5), (6, 5), (5, 6), (4, 7), (6, 7), (9, 5), (11, 5), (10, 6), (9, 7), (11, 7)]
    if mood == "attention": return [(4, 5), (4, 6), (5, 5), (5, 6), (10, 5), (10, 6), (11, 5), (11, 6)]
    return [(5, 5), (5, 6), (10, 5), (10, 6)]

def frame(mood, t, px=10):
    W, H = 16 * px + 40, 14 * px + 40
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    acc = ACCENT[mood]
    bob = (math.sin(t * 6) * 2 if mood in ("working", "attention") else math.sin(t * 2) * 2) * (px / 6)
    for y, row in enumerate(GRID):
        for x, ch in enumerate(row):
            c = None
            if ch in COL: c = COL[ch]
            elif ch == "L":
                on = mood == "idle" or int(t * 3) % 2 == 0
                c = acc if on else tuple(int(BG[i] + (acc[i] - BG[i]) * 0.35) for i in range(3))
            if c: d.rectangle([20 + x * px, 20 + y * px + bob, 20 + (x + 1) * px - 1, 20 + (y + 1) * px - 1 + bob], fill=c)
    for x, y in eyes(mood, int(t * 2)):
        d.rectangle([20 + x * px, 20 + y * px + bob, 20 + (x + 1) * px - 1, 20 + (y + 1) * px - 1 + bob], fill=acc)
    return img

out = os.path.dirname(os.path.abspath(__file__))
for mood in ACCENT:
    frames = [frame(mood, i * 0.1) for i in range(21)]
    frames[0].save(os.path.join(out, f"robot-{mood}.gif"), save_all=True, append_images=frames[1:], duration=100, loop=0, optimize=True)
    print("ok", mood)
