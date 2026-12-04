"""Icône de Tracé : « Le trait juste ».

Rendu en lumière linéaire à 2048 px, réduit à 1024 px.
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


def lin(r, g, b):
    """sRGB triple to linear."""
    c = np.array([r, g, b], F)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).astype(F)


def value_noise(scale, seed):
    g = np.random.default_rng(seed).random((scale + 2, scale + 2)).astype(F)
    gx, gy = X / S * scale, Y / S * scale
    ix, iy = np.floor(gx).astype(np.int32), np.floor(gy).astype(np.int32)
    fx, fy = gx - ix, gy - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b, c, d = g[iy, ix], g[iy, ix + 1], g[iy + 1, ix], g[iy + 1, ix + 1]
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy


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


def over(img, colour, alpha):
    return img * (1 - alpha[..., None]) + colour * alpha[..., None]


# --- Paper --------------------------------------------------------------------
fibres = value_noise(180, 7) * 0.6 + value_noise(40, 8) * 0.4
img = np.ones((S, S, 3), F) * lin(0.975, 0.962, 0.925)
img *= (0.975 + 0.035 * fibres)[..., None]

# Seyès ruling: fine lines every quarter, strong lines and verticals every unit, red margin.
U = S / 9.5
def rule(coord, period, width, phase=0.0):
    d = np.abs(((coord - phase) % period) - period / 2) - period / 2
    return 1 - smooth(width * 0.5 - 1, width * 0.5 + 1, np.abs(d))

fine = rule(Y, U / 4, 2.2, U * 0.37)
strong = rule(Y, U, 3.4, U * 0.37)
vert = rule(X, U, 3.0, U * 0.21)
img = over(img, lin(0.62, 0.68, 0.9), fine * 0.32)
img = over(img, lin(0.5, 0.46, 0.85), np.maximum(strong, vert) * 0.42)
margin_x = 0.135 * S
margin = 1 - smooth(2.5, 5.0, np.abs(X - margin_x))
img = over(img, lin(0.88, 0.3, 0.36), margin * 0.75)

# --- The ink stroke: one gesture, pressed in the hollow ------------------------
P0, P1, P2, P3 = (0.2 * S, 0.24 * S), (0.3 * S, 0.95 * S), (0.66 * S, 0.88 * S), (0.81 * S, 0.47 * S)


def bezier(t):
    u = 1 - t
    x = u ** 3 * P0[0] + 3 * u * u * t * P1[0] + 3 * u * t * t * P2[0] + t ** 3 * P3[0]
    y = u ** 3 * P0[1] + 3 * u * u * t * P1[1] + 3 * u * t * t * P2[1] + t ** 3 * P3[1]
    return x, y


N = 400
ts = np.linspace(0, 1, N)
pts = [bezier(t) for t in ts]
half = lambda t: S * (0.006 + 0.021 * math.sin(math.pi * min(1.0, t * 1.08)) ** 0.7)

edge = np.full((S, S), 1e9, F)
for k in range(N - 1):
    (ax, ay), (bx, by) = pts[k], pts[k + 1]
    w = half(ts[k])
    ext = w + 8
    x0, x1 = int(max(min(ax, bx) - ext, 0)), int(min(max(ax, bx) + ext + 1, S))
    y0, y1 = int(max(min(ay, by) - ext, 0)), int(min(max(ay, by) + ext + 1, S))
    xx, yy = X[y0:y1, x0:x1], Y[y0:y1, x0:x1]
    dx, dy = bx - ax, by - ay
    l2 = max(dx * dx + dy * dy, 1e-6)
    t = np.clip(((xx - ax) * dx + (yy - ay) * dy) / l2, 0, 1)
    d = np.hypot(xx - (ax + t * dx), yy - (ay + t * dy)) - w
    np.minimum(edge[y0:y1, x0:x1], d, out=edge[y0:y1, x0:x1])

ragged = (value_noise(260, 21) - 0.5) * 3.0
ink = 1 - smooth(-1.4, 1.4, edge + ragged)
bleed = (1 - smooth(0, 7, edge + ragged * 1.5)) * 0.18
ink_col = lin(0.11, 0.24, 0.66)
pool = 0.85 + 0.15 * value_noise(30, 4)
img = over(img, ink_col * 0.85, np.clip(bleed, 0, 1))
img = over(img, ink_col * pool[..., None] * 1.0, ink)

# --- Graphite dots: the path already rolled ----------------------------------
GT = 0.62  # marble position along the stroke
for k, t in enumerate(np.linspace(0.34, GT - 0.075, 5)):
    x, y = bezier(t)
    dxp, dyp = bezier(t + 0.01)
    nx, ny = -(dyp - y), dxp - x
    nl = math.hypot(nx, ny)
    cx, cy = x - nx / nl * S * 0.055, y - ny / nl * S * 0.055
    r = S * (0.006 + 0.0025 * k)
    dot = 1 - smooth(r - 1.5, r + 1.5, np.hypot(X - cx, Y - cy))
    img = over(img, lin(0.32, 0.33, 0.36), dot * (0.35 + 0.1 * k))

# --- Target: a double red ring at the end of the stroke ----------------------
TX, TY = 0.815 * S, 0.325 * S
RT = 0.085 * S
rho = np.hypot(X - TX, Y - TY)
theta = np.arctan2(Y - TY, X - TX)
# Drawn by hand: the radius wanders a little and the pen presses harder on one side.
wobble = 1 + 0.035 * np.sin(theta * 2 + 0.8) + 0.015 * np.sin(theta * 5 + 2.0)
press = 0.8 + 0.2 * np.cos(theta - 2.4)
ring = 1 - smooth(0.0115 * S * press - 1.5, 0.0115 * S * press + 1.5, np.abs(rho - RT * wobble))
wobble2 = 1 + 0.05 * np.sin(theta * 2 - 1.1)
ring2 = 1 - smooth(0.0075 * S - 1.5, 0.0075 * S + 1.5, np.abs(rho - RT * 0.55 * wobble2))
red = lin(0.84, 0.15, 0.2)
img = over(img, red, ring * 0.95)
img = over(img, red, ring2 * 0.9)

# --- The marble, resting on the curve ------------------------------------------
mx, my = bezier(GT)
tx, ty = bezier(GT + 0.01)
nx, ny = -(ty - my), tx - mx
nl = math.hypot(nx, ny)
nx, ny = nx / nl, ny / nl
if ny > 0:
    nx, ny = -nx, -ny
RM = 0.088 * S
MX, MY = mx + nx * (RM + half(GT) * 0.9), my + ny * (RM + half(GT) * 0.9)

# Shadow on the paper, short and soft.
shadow_d = np.hypot((X - (MX + 0.02 * S)) / 1.15, (Y - (MY + 0.035 * S)))
shadow = (1 - smooth(RM * 0.55, RM * 1.25, shadow_d)) * 0.42
img *= (1 - shadow)[..., None]

dxm, dym = (X - MX) / RM, (Y - MY) / RM
r2 = dxm * dxm + dym * dym
inside = 1 - smooth(0.985, 1.015, np.sqrt(r2))
z = np.sqrt(np.clip(1 - r2, 0, 1))
light = np.array([-0.45, -0.6, 0.66], F)
light /= np.linalg.norm(light)
ndl = np.clip(dxm * light[0] + dym * light[1] + z * light[2], 0, 1)
deep, glass = lin(0.02, 0.22, 0.33), lin(0.25, 0.78, 0.86)
body = deep + (glass - deep) * (ndl ** 1.2)[..., None]
# Light gathered on the far side, as in real glass.
caustic = np.exp(-(((dxm - 0.38) ** 2 + (dym - 0.42) ** 2) / 0.09)) * 0.55
body += caustic[..., None] * lin(0.55, 0.95, 0.95)
# Orange swirl, bent by the sphere.
swirl_t = np.arctan2(dym, dxm)
band = np.abs(np.sin(swirl_t * 1.0 + r2 * 3.2 + 0.6))
swirl = (1 - smooth(0.05, 0.16, band)) * smooth(0.95, 0.4, np.sqrt(r2)) * (0.4 + 0.6 * z)
body = body * (1 - swirl[..., None] * 0.9) + lin(1.0, 0.5, 0.15) * swirl[..., None] * 0.9
spec = np.exp(-(((dxm + 0.38) ** 2 + (dym + 0.45) ** 2) / 0.012)) * 1.4
body += spec[..., None]
rim = smooth(0.75, 1.0, np.sqrt(r2)) * 0.35
body *= (1 - rim)[..., None]
img = over(img, body, inside)

# --- Finish --------------------------------------------------------------------
centre = np.hypot(X / S - 0.5, Y / S - 0.5)
img *= (1 - 0.12 * smooth(0.45, 0.75, centre))[..., None]
small = img.reshape(S // 2, 2, S // 2, 2, 3).mean(axis=(1, 3))
small = np.clip(small, 0, 1)
srgb = np.where(small <= 0.0031308, 12.92 * small, 1.055 * np.power(small, 1 / 2.4) - 0.055)
srgb += (np.random.default_rng(3).random(srgb.shape).astype(F) - 0.5) / 255
out = np.clip(srgb * 255 + 0.5, 0, 255).astype(np.uint8)
Image.fromarray(out, "RGB").save(OUT)
print("écrit", OUT, out.shape)
