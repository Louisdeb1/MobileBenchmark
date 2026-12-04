"""Icône de Prisme : « Grille sous tension ».

Rendu en lumière linéaire à 2048 px, réduit à 1024 px, puis tonemappé.
Usage : python3 icone.py chemin/vers/icon.png
"""
import math
import sys

import numpy as np
from PIL import Image, ImageDraw

S = 2048
OUT = sys.argv[1] if len(sys.argv) > 1 else "icon.png"
F = np.float32

img = np.zeros((S, S, 3), F)
CX, CY = 0.5 * S, 0.5 * S


def smooth(e0, e1, v):
    t = np.clip((v - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def rgb(r, g, b):
    return np.array([r, g, b], F)


def box_blur(a, r):
    out = a
    for _ in range(3):
        for axis in (0, 1):
            pad = [(0, 0)] * out.ndim
            pad[axis] = (r + 1, r)
            c = np.cumsum(np.pad(out, pad, mode="edge"), axis=axis, dtype=np.float64)
            hi = np.take(c, np.arange(2 * r + 1, c.shape[axis]), axis=axis)
            lo = np.take(c, np.arange(0, c.shape[axis] - 2 * r - 1), axis=axis)
            out = ((hi - lo) / (2 * r + 1)).astype(F)
    return out


def seg_field(x0, y0, x1, y1, ax, ay, bx, by):
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(F)
    xx += 0.5
    yy += 0.5
    dx, dy = bx - ax, by - ay
    l2 = max(dx * dx + dy * dy, 1e-6)
    t = np.clip(((xx - ax) * dx + (yy - ay) * dy) / l2, 0, 1)
    d = np.hypot(xx - (ax + t * dx), yy - (ay + t * dy))
    return d, t


def draw_seg(a, b, col, inten, width, glow, halo=0.5, taper=0.0):
    ext = width / 2 + glow * 2.3 + 2
    x0 = int(max(min(a[0], b[0]) - ext, 0))
    x1 = int(min(max(a[0], b[0]) + ext + 1, S))
    y0 = int(max(min(a[1], b[1]) - ext, 0))
    y1 = int(min(max(a[1], b[1]) + ext + 1, S))
    if x0 >= x1 or y0 >= y1:
        return
    d, t = seg_field(x0, y0, x1, y1, a[0], a[1], b[0], b[1])
    v = (1 - smooth(width / 2 - 0.8, width / 2 + 0.8, d)) + np.exp(-(d * d) / (glow * glow * 0.35)) * halo
    v *= inten
    if taper > 0:
        v *= t ** taper
    img[y0:y1, x0:x1] += v[..., None] * col


def draw_shape(points, center, angle, scale, col, inten, width, glow, halo=0.55):
    """Closed outline from local points (y up), rotated and placed in image space (y down)."""
    c, s = math.cos(angle), math.sin(angle)
    p = [(center[0] + (x * c - y * s) * scale, center[1] - (x * s + y * c) * scale) for x, y in points]
    for k in range(len(p)):
        draw_seg(p[k], p[(k + 1) % len(p)], col, inten, width, glow, halo)


# --- Background: violet ink, darker towards the edges -------------------------
Y, X = np.mgrid[0:S, 0:S].astype(F)
rr = np.hypot(X + 0.5 - CX, Y + 0.5 - CY) / S
img += smooth(0.75, 0.0, rr)[..., None] * rgb(0.028, 0.010, 0.050)
img += smooth(0.30, 0.0, rr)[..., None] * rgb(0.020, 0.008, 0.040)

# --- The grid, pushed outward by a wave ---------------------------------------
R0, SIG, AMP = 0.305 * S, 0.072 * S, 0.075 * S
S0, B = 0.10 * S, 0.05 * S


def push_at(r):
    return AMP * math.exp(-((r - R0) / SIG) ** 2) + B * (r / S0) * math.exp(-((r / S0) ** 2))


def warp(px, py):
    """Moves a grid point outward; the third value is how tightly lines are packed there (0 = at rest)."""
    dx, dy = px - CX, py - CY
    r = math.hypot(dx, dy)
    if r < 1e-3:
        return px, py, 0.0
    push = push_at(r)
    h = 2.0
    stretch = 1 + (push_at(r + h) - push_at(max(r - h, 0))) / (2 * h)
    squeeze = max(0.0, 1 - stretch)
    return px + dx / r * push, py + dy / r * push, squeeze


SP = S / 15
base = rgb(0.22, 0.30, 1.0)
hot = rgb(0.98, 0.40, 1.0)
k_range = range(-9, 10)
steps = 140


def grid_line(points):
    """One warped grid line: distance to the polyline (min over segments), coloured by local push."""
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    ext = 30
    x0, x1 = int(max(min(xs) - ext, 0)), int(min(max(xs) + ext + 1, S))
    y0, y1 = int(max(min(ys) - ext, 0)), int(min(max(ys) + ext + 1, S))
    if x0 >= x1 or y0 >= y1:
        return
    D = np.full((y1 - y0, x1 - x0), 1e9, F)
    H = np.zeros((y1 - y0, x1 - x0), F)
    for k in range(len(points) - 1):
        a, b = points[k], points[k + 1]
        sx0 = int(max(min(a[0], b[0]) - ext, x0))
        sx1 = int(min(max(a[0], b[0]) + ext + 1, x1))
        sy0 = int(max(min(a[1], b[1]) - ext, y0))
        sy1 = int(min(max(a[1], b[1]) + ext + 1, y1))
        if sx0 >= sx1 or sy0 >= sy1:
            continue
        d, t = seg_field(sx0, sy0, sx1, sy1, a[0], a[1], b[0], b[1])
        heat = a[2] + (b[2] - a[2]) * t
        sub = D[sy0 - y0:sy1 - y0, sx0 - x0:sx1 - x0]
        hsub = H[sy0 - y0:sy1 - y0, sx0 - x0:sx1 - x0]
        closer = d < sub
        sub[closer] = d[closer]
        hsub[closer] = heat[closer]
    heat = np.clip(H / 0.75, 0, 1)
    fade = smooth(0.78, 0.30, np.hypot(np.arange(x0, x1, dtype=F)[None, :] + 0.5 - CX,
                                       np.arange(y0, y1, dtype=F)[:, None] + 0.5 - CY) / S)
    width = 2.6 + 1.6 * heat
    core = 1 - smooth(width / 2 - 0.8, width / 2 + 0.8, D)
    halo = np.exp(-(D * D) / (11.0 ** 2 * 0.35)) * 0.45
    inten = (0.20 + 1.25 * heat ** 1.3) * (0.35 + 0.65 * fade)
    col = base[None, None, :] * (1 - heat[..., None]) + hot[None, None, :] * heat[..., None]
    img[y0:y1, x0:x1] += ((core + halo) * inten)[..., None] * col


for k in k_range:
    # Horizontal then vertical line through the grid point k cells from the centre.
    line_h, line_v = [], []
    for i in range(steps + 1):
        u = -0.1 * S + i / steps * 1.2 * S
        line_h.append(warp(u, CY + k * SP))
        line_v.append(warp(CX + k * SP, u))
    grid_line(line_h)
    grid_line(line_v)

# --- Sparks: white light split by direction ------------------------------------
stops = [rgb(0.25, 0.90, 1.00), rgb(0.40, 1.00, 0.50), rgb(1.00, 0.78, 0.25),
         rgb(1.00, 0.42, 0.22), rgb(1.00, 0.30, 0.78), rgb(0.58, 0.36, 1.00)]


def spectrum(theta):
    u = (theta / (2 * math.pi)) % 1.0 * len(stops)
    i = int(u)
    f = u - i
    f = f * f * (3 - 2 * f)
    return stops[i % len(stops)] * (1 - f) + stops[(i + 1) % len(stops)] * f


rng = np.random.default_rng(31)
count = 120
for n in range(count):
    theta = (n + rng.random() * 0.8) / count * 2 * math.pi + 0.35
    r0 = S * (0.115 + 0.075 * rng.random() ** 1.6)
    length = S * (0.025 + 0.085 * rng.random() ** 2)
    a = (CX + math.cos(theta) * r0, CY - math.sin(theta) * r0)
    b = (CX + math.cos(theta) * (r0 + length), CY - math.sin(theta) * (r0 + length))
    fall = math.exp(-((r0 + length) / S - 0.12) * 5.0)
    col = spectrum(theta)
    draw_seg(a, b, col, 2.4 * fall, 3.2, 9.0, halo=0.6, taper=1.4)
    draw_seg(b, b, col * 0.6 + rgb(0.4, 0.4, 0.4), 1.6 * fall, 4.0, 7.0, halo=0.5)

# --- The ship ------------------------------------------------------------------
ship = [(1.15, 0.0), (-0.75, 0.85), (-0.35, 0.0), (-0.75, -0.85)]
ship_c = (CX + 0.008 * S, CY + 0.01 * S)
SHIP_ANGLE, SHIP_SCALE = math.pi / 2 - 0.24, 0.085 * S
# A faint fill, so that at home-screen size the ship reads as one solid arrowhead.
ca, sa = math.cos(SHIP_ANGLE), math.sin(SHIP_ANGLE)
hull = [(ship_c[0] + (x * ca - y * sa) * SHIP_SCALE, ship_c[1] - (x * sa + y * ca) * SHIP_SCALE) for x, y in ship]
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).polygon(hull, fill=255)
fill = box_blur(np.asarray(mask, F) / 255, 3)
img += fill[..., None] * rgb(1.0, 0.93, 0.82) * 0.55
draw_shape(ship, ship_c, SHIP_ANGLE, SHIP_SCALE, rgb(1.0, 0.96, 0.88), 3.2, 8.5, 28.0, halo=0.7)

# --- Two enemies, far out ------------------------------------------------------
diamond = [(1, 0), (0, 0.7), (-1, 0), (0, -0.7)]
draw_shape(diamond, (0.15 * S, 0.165 * S), 0.5, 0.042 * S, rgb(0.25, 0.85, 1.0), 1.5, 5.5, 16.0)
draw_shape([(x * 0.42, y * 0.42) for x, y in diamond], (0.15 * S, 0.165 * S), 0.5, 0.042 * S,
           rgb(0.25, 0.85, 1.0), 1.0, 4.0, 10.0)
for k in range(4):
    a = k / 4 * 2 * math.pi
    tip = (math.cos(a), math.sin(a))
    back = (math.cos(a + 1.0) * 0.55, math.sin(a + 1.0) * 0.55)
    draw_shape([(0.0, 0.0), tip, back], (0.85 * S, 0.845 * S), 0.3, 0.046 * S, rgb(1.0, 0.5, 0.1), 1.4, 5.5, 16.0)

# --- Bloom, vignette, tone mapping ---------------------------------------------
bright = np.maximum(img - 0.7, 0)
img += box_blur(bright, 12) * 0.6 + box_blur(bright, 48) * 0.4
img *= (1 - 0.4 * smooth(0.40, 0.74, rr))[..., None]

small = img.reshape(S // 2, 2, S // 2, 2, 3).mean(axis=(1, 3))
mapped = 1 - np.exp(-small * 1.15)
srgb = np.where(mapped <= 0.0031308, 12.92 * mapped, 1.055 * np.power(np.maximum(mapped, 0), 1 / 2.4) - 0.055)
srgb += (np.random.default_rng(3).random(srgb.shape).astype(F) - 0.5) / 255
out = np.clip(srgb * 255 + 0.5, 0, 255).astype(np.uint8)
Image.fromarray(out, "RGB").save(OUT)
print("écrit", OUT, out.shape)
