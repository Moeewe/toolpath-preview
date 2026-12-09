#!/usr/bin/env python3
"""App icon of Toolpath Preview: a wavy vase seen at an angle, layers blue (bottom) to red (top),
the way the viewer draws them. Writes App/Resources/AppIcon.icns and site/assets/icon.png.

    python3 tools/make_icon.py      (needs Pillow)
"""
import math
import os
import subprocess
import tempfile

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(__file__), "..")
S = 1024
Q = 2  # supersampling
stops = [(0.16, 0.42, 0.86), (0.10, 0.66, 0.64), (0.96, 0.66, 0.16), (0.86, 0.24, 0.22)]


def col(t, a=255):
    x = min(max(t, 0), 1) * (len(stops) - 1)
    i = min(int(x), len(stops) - 2)
    f = x - i
    return tuple(int(255 * (stops[i][k] * (1 - f) + stops[i + 1][k] * f)) for k in range(3)) + (a,)


img = Image.new("RGBA", (S * Q, S * Q), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
m = 100 * Q
d.rounded_rectangle([m, m, S * Q - m, S * Q - m], radius=185 * Q, fill=(250, 250, 248, 255), outline=(214, 214, 208, 255), width=5 * Q)

yaw, pitch = -0.65, 0.95


def P(x, y, z):
    u = x * math.cos(yaw) - y * math.sin(yaw)
    v = z * math.cos(pitch) + (x * math.sin(yaw) + y * math.cos(yaw)) * math.sin(pitch)
    return (S * Q / 2 + u * 2.8 * Q, S * Q / 2 + 70 * Q - v * 2.8 * Q)


# grid and vase are drawn on their own layers first, then moved together so the vase sits exactly in
# the middle of the card (by its drawn outline, not by its 3D centre, which lies lower on screen)
grid = Image.new("RGBA", img.size, (0, 0, 0, 0))
gd = ImageDraw.Draw(grid)
for g in range(-100, 101, 40):
    gd.line([P(g, -100, -60), P(g, 100, -60)], fill=(0, 0, 0, 26), width=2 * Q)
    gd.line([P(-100, g, -60), P(100, g, -60)], fill=(0, 0, 0, 26), width=2 * Q)

vase = Image.new("RGBA", img.size, (0, 0, 0, 0))
vd = ImageDraw.Draw(vase)
layers = 22
for L in range(layers):
    z = -60 + L * 6.2
    r0 = 62 + 14 * math.sin(L / layers * math.pi * 1.1)
    pts = []
    for i in range(0, 361, 4):
        a = math.radians(i) + L * 0.035
        r = r0 + 9 * math.cos(6 * a)
        pts.append(P(r * math.cos(a), r * math.sin(a), z))
    vd.line(pts, fill=col(L / (layers - 1)), width=9 * Q, joint="curve")

x0, y0, x1, y1 = vase.getbbox()
dx, dy = round(S * Q / 2 - (x0 + x1) / 2), round(S * Q / 2 - (y0 + y1) / 2)
grid = grid.transform(img.size, Image.AFFINE, (1, 0, -dx, 0, 1, -dy))
vase = vase.transform(img.size, Image.AFFINE, (1, 0, -dx, 0, 1, -dy))
mask = Image.new("L", img.size, 0)
ImageDraw.Draw(mask).rounded_rectangle([m + 8 * Q, m + 8 * Q, S * Q - m - 8 * Q, S * Q - m - 8 * Q], radius=178 * Q, fill=255)
img.paste(grid, (0, 0), Image.composite(grid, Image.new("RGBA", img.size, (0, 0, 0, 0)), mask))
img.alpha_composite(vase)
print("vase moved by", dx / Q, dy / Q, "px")

img = img.resize((S, S), Image.LANCZOS)
os.makedirs(os.path.join(ROOT, "site", "assets"), exist_ok=True)
img.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "site", "assets", "icon.png"), optimize=True)
img.resize((64, 64), Image.LANCZOS).save(os.path.join(ROOT, "site", "assets", "favicon.png"), optimize=True)
with tempfile.TemporaryDirectory() as tmp:
    iconset = os.path.join(tmp, "AppIcon.iconset")
    os.makedirs(iconset)
    for s in [16, 32, 128, 256, 512]:
        img.resize((s, s), Image.LANCZOS).save(f"{iconset}/icon_{s}x{s}.png")
        img.resize((2 * s, 2 * s), Image.LANCZOS).save(f"{iconset}/icon_{s}x{s}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(ROOT, "App", "Resources", "AppIcon.icns")], check=True)
print("icon written")
