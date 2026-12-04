#!/usr/bin/env python3
"""Generates the 1024x1024 app icons of the iPad apps (no alpha channel).

Usage: python3 iPadApps/tools/make_icons.py
"""
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 1024
SS = 2  # supersampling factor for vector drawings


def gradient(c0, c1, angle_deg=135, size=SIZE):
    y, x = np.mgrid[0:size, 0:size] / (size - 1)
    a = math.radians(angle_deg)
    t = (x * math.cos(a) + y * math.sin(a))
    t = (t - t.min()) / (t.max() - t.min())
    c0 = np.array(c0, dtype=float)
    c1 = np.array(c1, dtype=float)
    img = c0[None, None, :] * (1 - t[..., None]) + c1[None, None, :] * t[..., None]
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")


def particules():
    rng = np.random.default_rng(7)
    n = 220_000
    size = SIZE
    acc = np.zeros((size, size, 3), dtype=np.float64)
    arm = rng.integers(0, 3, n)
    r1 = rng.random(n)
    radius = (r1 ** 0.7) * size * 0.44 + 6
    spread = (rng.random(n) - 0.5) * (0.35 + 0.7 * (1 - r1))
    angle = arm * 2 * math.pi / 3 + radius / size * 7.5 + spread
    x = size / 2 + np.cos(angle) * radius + rng.normal(0, 7, n)
    y = size / 2 + np.sin(angle) * radius + rng.normal(0, 7, n)
    speed = 1 - np.clip(radius / (size * 0.46), 0, 1)
    c0 = np.array([0.05, 0.15, 0.95])
    c1 = np.array([0.85, 0.10, 0.85])
    c2 = np.array([1.0, 0.85, 1.0])
    s = speed[:, None]
    col = np.where(s < 0.5, c0 * (1 - s * 2) + c1 * (s * 2), c1 * (1 - (s - 0.5) * 2) + c2 * ((s - 0.5) * 2))
    xi = np.clip(x.astype(int), 0, size - 1)
    yi = np.clip(y.astype(int), 0, size - 1)
    for ch in range(3):
        np.add.at(acc[..., ch], (yi, xi), col[:, ch] * 0.9)
    glow = Image.fromarray(np.clip(acc * 40, 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(10))
    acc = acc + np.asarray(glow, dtype=float) / 255.0 * 1.2
    img = 1 - np.exp(-acc * 1.1)
    bg = np.asarray(gradient((8, 6, 30), (2, 2, 10)), dtype=float) / 255.0
    out = np.clip(bg + img, 0, 1)
    return Image.fromarray((out * 255).astype(np.uint8), "RGB")


def shaderlab():
    y, x = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    v = (np.sin(x * 9.0 + 1.0) + np.sin((y * 7.0 + x * 3.0)) + np.sin(np.hypot(x - 0.6, y - 0.4) * 14.0)) / 3.0
    r = 0.5 + 0.5 * np.sin(math.pi * v + 0.0)
    g = 0.5 + 0.5 * np.sin(math.pi * v + 2.1)
    b = 0.5 + 0.5 * np.sin(math.pi * v + 4.2)
    img = np.stack([r * 0.85 + 0.1, g * 0.55 + 0.1, b * 0.9 + 0.1], axis=-1)
    base = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGB")
    big = base.resize((SIZE * SS, SIZE * SS))
    d = ImageDraw.Draw(big)
    S = SIZE * SS
    w = int(S * 0.075)
    white = (255, 255, 255)
    # "<"
    d.line([(S * 0.36, S * 0.33), (S * 0.20, S * 0.50), (S * 0.36, S * 0.67)], fill=white, width=w, joint="curve")
    # ">"
    d.line([(S * 0.64, S * 0.33), (S * 0.80, S * 0.50), (S * 0.64, S * 0.67)], fill=white, width=w, joint="curve")
    # "/"
    d.line([(S * 0.56, S * 0.28), (S * 0.44, S * 0.72)], fill=white, width=w)
    for (px, py) in [(0.36, 0.33), (0.36, 0.67), (0.64, 0.33), (0.64, 0.67), (0.56, 0.28), (0.44, 0.72)]:
        rr = w / 2
        d.ellipse([S * px - rr, S * py - rr, S * px + rr, S * py + rr], fill=white)
    return big.resize((SIZE, SIZE), Image.LANCZOS)


def rotated_card(S, w, h, angle, fill, outline=None):
    card = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    x0, y0 = (S - w) / 2, (S - h) / 2
    d.rounded_rectangle([x0, y0, x0 + w, y0 + h], radius=int(S * 0.05), fill=fill, outline=outline,
                        width=int(S * 0.006) if outline else 0)
    return card.rotate(angle, resample=Image.BICUBIC, center=(S / 2, S / 2))


def revise():
    S = SIZE * SS
    big = gradient((255, 148, 64), (236, 64, 122)).resize((S, S))
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    for angle, dy in [(-14, 0.02), (8, 0.0)]:
        c = rotated_card(S, S * 0.56, S * 0.40, angle, (0, 0, 0, 70))
        shadow.alpha_composite(c, (0, int(S * (dy + 0.03))))
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.02))
    big = big.convert("RGBA")
    big.alpha_composite(shadow)
    big.alpha_composite(rotated_card(S, S * 0.56, S * 0.40, -14, (255, 224, 200, 255)), (0, int(S * 0.04)))
    big.alpha_composite(rotated_card(S, S * 0.56, S * 0.40, 8, (255, 255, 255, 255)))
    d = ImageDraw.Draw(big)
    # question lines on the front card
    for i, frac in enumerate([0.30, 0.22, 0.26]):
        yy = S * (0.44 + i * 0.065)
        d.rounded_rectangle([S * 0.34, yy, S * (0.34 + frac), yy + S * 0.028], radius=int(S * 0.014),
                            fill=(236, 64, 122, 255) if i == 0 else (250, 190, 170, 255))
    # sparkle (AI)
    cx, cy, r = S * 0.70, S * 0.27, S * 0.11
    pts = []
    for k in range(8):
        ang = k * math.pi / 4 - math.pi / 2
        rad = r if k % 2 == 0 else r * 0.28
        pts.append((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
    d.polygon(pts, fill=(255, 236, 120, 255))
    return big.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)


def cap():
    S = SIZE * SS
    big = gradient((45, 212, 191), (79, 70, 229), angle_deg=100).resize((S, S)).convert("RGBA")
    d = ImageDraw.Draw(big)
    # sun
    r = S * 0.09
    d.ellipse([S * 0.27 - r, S * 0.27 - r, S * 0.27 + r, S * 0.27 + r], fill=(255, 220, 120, 255))
    # back mountain
    d.polygon([(S * 0.08, S * 0.80), (S * 0.36, S * 0.46), (S * 0.62, S * 0.80)], fill=(186, 214, 250, 255))
    # main mountain
    peak = (S * 0.56, S * 0.30)
    d.polygon([(S * 0.22, S * 0.80), peak, (S * 0.92, S * 0.80)], fill=(255, 255, 255, 255))
    # snow line shading
    d.polygon([peak, (S * 0.92, S * 0.80), (S * 0.66, S * 0.80), (S * 0.60, S * 0.52)], fill=(226, 232, 255, 255))
    # flag on the summit
    pole_w = S * 0.012
    d.rectangle([peak[0] - pole_w / 2, peak[1] - S * 0.17, peak[0] + pole_w / 2, peak[1] + S * 0.01], fill=(30, 41, 59, 255))
    d.polygon([(peak[0] + pole_w / 2, peak[1] - S * 0.17), (peak[0] + S * 0.13, peak[1] - S * 0.135),
               (peak[0] + pole_w / 2, peak[1] - S * 0.10)], fill=(255, 92, 92, 255))
    # ground band
    d.rectangle([0, S * 0.80, S, S], fill=(49, 46, 129, 255))
    return big.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)


def archipel():
    S = SIZE * SS
    # Dusk sky to sea.
    sky = gradient((255, 170, 110), (60, 60, 140), angle_deg=270, size=S)
    big = sky.convert("RGBA")
    d = ImageDraw.Draw(big)
    horizon = S * 0.62
    # Sea.
    for k in range(int(horizon), S):
        t = (k - horizon) / (S - horizon)
        c = (int(30 + 20 * (1 - t)), int(90 + 40 * (1 - t)), int(140 + 30 * (1 - t)), 255)
        d.line([(0, k), (S, k)], fill=c)
    # Sun glow on the horizon.
    glow = Image.new("RGBA", (S, S), (255, 214, 140, 0))
    gd = ImageDraw.Draw(glow)
    r = S * 0.16
    gd.ellipse([S * 0.28 - r, horizon - r, S * 0.28 + r, horizon + r], fill=(255, 214, 140, 200))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.04))
    big = Image.alpha_composite(big, glow)
    d = ImageDraw.Draw(big)
    # Far islands.
    d.polygon([(S * 0.0, horizon), (S * 0.12, horizon - S * 0.05), (S * 0.26, horizon - S * 0.02), (S * 0.34, horizon)], fill=(70, 70, 120, 255))
    d.polygon([(S * 0.55, horizon), (S * 0.7, horizon - S * 0.09), (S * 0.86, horizon - S * 0.04), (S * 1.0, horizon - S * 0.06), (S, horizon)], fill=(60, 64, 112, 255))
    # Headland with lighthouse.
    d.polygon([(S * 0.38, S), (S * 0.5, S * 0.72), (S * 0.66, S * 0.66), (S * 0.86, S * 0.7), (S, S * 0.78), (S, S)], fill=(38, 52, 58, 255))
    d.polygon([(S * 0.5, S * 0.72), (S * 0.66, S * 0.66), (S * 0.86, S * 0.7), (S * 0.86, S * 0.73), (S * 0.5, S * 0.75)], fill=(70, 110, 70, 255))
    lx = S * 0.70
    base_y = S * 0.675
    top_y = S * 0.30
    w0, w1 = S * 0.055, S * 0.035
    bands = 5
    for b in range(bands):
        y0 = base_y - (base_y - top_y) * b / bands
        y1 = base_y - (base_y - top_y) * (b + 1) / bands
        wa = w0 + (w1 - w0) * b / bands
        wb = w0 + (w1 - w0) * (b + 1) / bands
        col = (245, 240, 232, 255) if b % 2 == 0 else (200, 60, 50, 255)
        d.polygon([(lx - wa, y0), (lx + wa, y0), (lx + wb, y1), (lx - wb, y1)], fill=col)
    # Lantern and roof.
    d.rectangle([lx - w1 * 1.3, top_y - S * 0.012, lx + w1 * 1.3, top_y], fill=(40, 40, 45, 255))
    d.rectangle([lx - w1 * 0.8, top_y - S * 0.06, lx + w1 * 0.8, top_y - S * 0.012], fill=(255, 226, 150, 255))
    d.polygon([(lx - w1 * 1.1, top_y - S * 0.06), (lx + w1 * 1.1, top_y - S * 0.06), (lx, top_y - S * 0.1)], fill=(200, 60, 50, 255))
    # Beams.
    beam = Image.new("RGBA", (S, S), (255, 236, 170, 0))
    bd = ImageDraw.Draw(beam)
    cy = top_y - S * 0.036
    bd.polygon([(lx, cy), (0, cy - S * 0.2), (0, cy + S * 0.02)], fill=(255, 236, 170, 120))
    bd.polygon([(lx, cy), (S, cy - S * 0.05), (S, cy + S * 0.08)], fill=(255, 236, 170, 80))
    beam = beam.filter(ImageFilter.GaussianBlur(S * 0.01))
    big = Image.alpha_composite(big, beam)
    halo = Image.new("RGBA", (S, S), (255, 240, 190, 0))
    hd = ImageDraw.Draw(halo)
    r = S * 0.05
    hd.ellipse([lx - r, cy - r, lx + r, cy + r], fill=(255, 240, 190, 220))
    halo = halo.filter(ImageFilter.GaussianBlur(S * 0.02))
    big = Image.alpha_composite(big, halo)
    # Glider in the sky.
    d = ImageDraw.Draw(big)
    gx, gy = S * 0.3, S * 0.25
    d.polygon([(gx, gy), (gx - S * 0.11, gy + S * 0.05), (gx - S * 0.02, gy + S * 0.035)], fill=(240, 236, 220, 255))
    d.polygon([(gx, gy), (gx + S * 0.11, gy + S * 0.05), (gx + S * 0.02, gy + S * 0.035)], fill=(220, 214, 196, 255))
    return big.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)


def write_icon(app, image):
    catalog = ROOT / app / "Resources" / "Assets.xcassets"
    iconset = catalog / "AppIcon.appiconset"
    iconset.mkdir(parents=True, exist_ok=True)
    (catalog / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    image.save(iconset / "icon.png", optimize=True)
    contents = {
        "images": [{"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    }
    (iconset / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    print("wrote", iconset / "icon.png")


ICONS = {
    "Particules": particules,
    "ShaderLab": shaderlab,
    "Revise": revise,
    "Cap": cap,
    "Archipel": archipel,
}

if __name__ == "__main__":
    import sys
    wanted = sys.argv[1:] or list(ICONS)
    for name in wanted:
        write_icon(name, ICONS[name]())
