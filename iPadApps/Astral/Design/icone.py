"""Icône d'Astral : « Lumière courbe ».

Rendu en lumière linéaire à 2048 px, réduit à 1024 px, puis tonemappé.
Usage : python3 icone.py chemin/vers/icon.png
"""
import math
import sys

import numpy as np
from PIL import Image

S = 2048
OUT = sys.argv[1] if len(sys.argv) > 1 else "icon.png"
F = np.float32

Y, X = np.mgrid[0:S, 0:S].astype(F)
X += 0.5
Y += 0.5


def smooth(e0, e1, v):
    t = np.clip((v - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def value_noise(scale, seed):
    g = np.random.default_rng(seed).random((scale + 2, scale + 2)).astype(F)
    gx = X / S * scale
    gy = Y / S * scale
    ix = np.floor(gx).astype(np.int32)
    iy = np.floor(gy).astype(np.int32)
    fx = gx - ix
    fy = gy - iy
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    a, b = g[iy, ix], g[iy, ix + 1]
    c, d = g[iy + 1, ix], g[iy + 1, ix + 1]
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy


def fbm(base, octaves, seed):
    total = np.zeros((S, S), F)
    amp, norm = 0.5, 0.0
    for o in range(octaves):
        total += amp * value_noise(base * 2 ** o, seed + o)
        norm += amp
        amp *= 0.5
    return total / norm


def box_blur(img, r):
    """Three box passes per axis approximate a gaussian of sigma ~ r."""
    out = img
    for _ in range(3):
        for axis in (0, 1):
            pad = [(0, 0)] * out.ndim
            pad[axis] = (r + 1, r)
            c = np.cumsum(np.pad(out, pad, mode="edge"), axis=axis, dtype=np.float64)
            hi = np.take(c, np.arange(2 * r + 1, c.shape[axis]), axis=axis)
            lo = np.take(c, np.arange(0, c.shape[axis] - 2 * r - 1), axis=axis)
            out = ((hi - lo) / (2 * r + 1)).astype(F)
    return out


def rgb(r, g, b):
    return np.array([r, g, b], F)


img = np.zeros((S, S, 3), F)

# --- Geometry -----------------------------------------------------------
CX, CY = 0.5 * S, 0.47 * S
RS = 0.128 * S                      # shadow radius
R_IN, R_OUT = 1.5 * RS, 3.6 * RS    # accretion disk
TILT = -0.17                        # disk tilt on screen (radians)
K = 0.17                            # apparent minor/major ratio of the disk

dx, dy = X - CX, Y - CY
rho = np.hypot(dx, dy)
ct, st = math.cos(TILT), math.sin(TILT)
u = dx * ct + dy * st
v = -dx * st + dy * ct
centre = np.hypot(X / S - 0.5, Y / S - 0.5)

# --- Background: ink violet fading to black, layered dust ----------------
base = smooth(0.75, 0.0, centre)
img += base[..., None] * rgb(0.030, 0.016, 0.060)
dust = fbm(3, 6, 11)
dust2 = fbm(5, 5, 41)
veil = smooth(0.48, 0.82, dust) * smooth(0.72, 0.15, centre)
img += veil[..., None] * rgb(0.120, 0.045, 0.210) * 0.4
ember = smooth(0.62, 0.9, dust2) * smooth(0.7, 0.25, np.hypot(X / S - 0.22, Y / S - 0.8))
img += ember[..., None] * rgb(0.30, 0.13, 0.05) * 0.10

# --- Stars: a power law, pushed away from the hole ----------------------
rng = np.random.default_rng(1977)
stars = np.zeros((S, S), F)
tints = np.zeros((S, S, 3), F)
count = 0
while count < 1400:
    sx, sy = rng.random() * S, rng.random() * S
    d = math.hypot(sx - CX, sy - CY) / RS
    if d < 1.15:
        continue
    if d < 3.2 and rng.random() < (3.2 - d) / 2.4:
        continue
    count += 1
    b = 0.035 + 1.8 * rng.random() ** 12
    sigma = 0.9 + 1.7 * min(b, 1.0)
    r = int(sigma * 3) + 1
    x0, x1 = max(int(sx) - r, 0), min(int(sx) + r + 1, S)
    y0, y1 = max(int(sy) - r, 0), min(int(sy) + r + 1, S)
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(F)
    splat = b * np.exp(-((xx + 0.5 - sx) ** 2 + (yy + 0.5 - sy) ** 2) / (2 * sigma * sigma))
    t = rng.random()
    tint = rgb(0.75, 0.85, 1.0) if t < 0.55 else (rgb(1.0, 0.85, 0.65) if t < 0.85 else rgb(0.9, 0.75, 1.0))
    tints[y0:y1, x0:x1] += splat[..., None] * tint
img += tints

# --- Accretion disk ------------------------------------------------------
ring_r = np.linspace(0, 6, 400)
ring_v = np.convolve(np.random.default_rng(5).random(400), np.ones(5) / 5, mode="same")


def disk_light(rd, beta):
    """Emission of the disk at radius rd (pixels), beta = velocity towards the viewer."""
    e = smooth(R_IN * 0.96, R_IN * 1.12, rd) * (R_IN / np.maximum(rd, 1)) ** 3.1
    e *= 1 - smooth(R_OUT * 0.35, R_OUT, rd)
    e *= 0.72 + 0.4 * np.interp(rd / RS, ring_r, ring_v).astype(F)
    boost = np.clip(1 + 0.62 * beta, 0.25, 2.0) ** 3
    heat = smooth(R_OUT * 0.8, R_IN, rd)
    col = (heat[..., None] * rgb(1.0, 0.82, 0.55) + (1 - heat)[..., None] * rgb(0.95, 0.40, 0.11))
    blue = np.clip(beta, 0, 1)[..., None] * 0.35
    red = np.clip(-beta, 0, 1)[..., None] * 0.35
    col = col * (1 - blue) + blue * rgb(0.92, 0.95, 1.0)
    col = col * (1 - red) + red * rgb(0.85, 0.28, 0.06)
    return (e * boost)[..., None] * col


rd = np.hypot(u, v / K)
beta_direct = -u / np.maximum(rd, 1)
direct = disk_light(rd, beta_direct) * 3.4
front = (v > 0)[..., None]

# Far half of the disk, lensed up and over the shadow (and a faint lower image).
theta_up = np.clip(-v / np.maximum(rho, 1), -1, 1)
lens_r = R_IN + (rho - RS * 1.04) / (0.62 * RS) * (R_OUT * 0.75 - R_IN)
lens_w = smooth(RS * 1.02, RS * 1.08, rho) * (1 - smooth(RS * 1.32, RS * 1.75, rho))
upper = smooth(-0.25, 0.55, theta_up)
lower = smooth(0.1, -0.7, theta_up) * 0.3 * (1 - smooth(RS * 1.1, RS * 1.35, rho))
beta_lens = -u / np.maximum(rho, 1)
lensed = disk_light(np.maximum(lens_r, 1), beta_lens) * ((upper + lower) * lens_w * 1.9)[..., None]

img += lensed
img += np.where(front, 0, direct)

# Photon ring.
photon = np.exp(-((rho - RS * 1.012) ** 2) / (2 * (0.0035 * S) ** 2)) * 1.7
photon += np.exp(-((rho - RS * 1.045) ** 2) / (2 * (0.002 * S) ** 2)) * 0.5
img += photon[..., None] * rgb(1.0, 0.86, 0.66) * (1 + 0.5 * np.clip(-u / np.maximum(rho, 1), 0, 1))[..., None]

# The shadow swallows everything behind it.
hole = smooth(RS * 0.996, RS * 1.004, rho)
img *= hole[..., None]
img += np.where(front, direct, 0)

# --- The orbit and its five cyan points ---------------------------------
OT, OK, OA = -0.36, 0.33, 0.405 * S
co, so = math.cos(OT), math.sin(OT)
ou = dx * co + dy * so
ov = -dx * so + dy * co
ell = np.hypot(ou, ov / OK)
line = np.exp(-((ell - OA) * OK * 1.6) ** 2 / 2.2)
phi = np.arctan2(ov / OK, ou)
sweep = smooth(-0.4, 0.6, np.sin(phi + 0.35)) * 0.1
hidden = (ov < 0) & (rho < RS * 1.01)
img += np.where(hidden, 0, line * sweep)[..., None] * rgb(0.35, 0.95, 0.9)

cyan = rgb(0.25, 1.0, 0.88)
angle = 0.38
step = 0.34
for k, size in enumerate([9.0, 7.0, 5.4, 4.2, 3.3]):
    px = CX + OA * math.cos(angle) * co - OA * OK * math.sin(angle) * so
    py = CY + OA * math.cos(angle) * so + OA * OK * math.sin(angle) * co
    d2 = (X - px) ** 2 + (Y - py) ** 2
    core = np.exp(-d2 / (2 * (size * 0.55) ** 2)) * 4.0
    glow = np.exp(-d2 / (2 * (size * 3.2) ** 2)) * 0.35
    img += (core + glow)[..., None] * cyan * (1.0 - k * 0.12)
    angle += step
    step *= 1.22

# --- Bloom, vignette, tone mapping ----------------------------------------
bright = np.maximum(img - 0.6, 0)
bloom = box_blur(bright, 10) * 0.55 + box_blur(bright, 40) * 0.3
# Keep the shadow dark: only a trace of the glow spills inside it.
img += bloom * (hole + (1 - hole) * 0.12)[..., None]
img *= (1 - 0.45 * smooth(0.42, 0.75, centre))[..., None]

small = img.reshape(S // 2, 2, S // 2, 2, 3).mean(axis=(1, 3))
mapped = 1 - np.exp(-small * 1.25)
srgb = np.where(mapped <= 0.0031308, 12.92 * mapped, 1.055 * np.power(np.maximum(mapped, 0), 1 / 2.4) - 0.055)
srgb += (np.random.default_rng(3).random(srgb.shape).astype(F) - 0.5) / 255
out = np.clip(srgb * 255 + 0.5, 0, 255).astype(np.uint8)
Image.fromarray(out, "RGB").save(OUT)
print("écrit", OUT, out.shape)
