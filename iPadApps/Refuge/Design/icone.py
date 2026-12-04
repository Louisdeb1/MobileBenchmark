"""Refuge app icon — 'Braise et givre'. Renders at 2x and downsamples to 1024 px."""
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 2048
OUT = sys.argv[1]
rng = np.random.default_rng(7)

yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S


def hexc(h):
    h = h.lstrip('#')
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255


def ramp(t, stops):
    """Piecewise smooth gradient: stops = [(pos, '#hex'), ...]."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,), np.float32)
    for (p0, c0), (p1, c1) in zip(stops[:-1], stops[1:]):
        m = (t >= p0) & (t <= p1)
        u = ((t - p0) / max(p1 - p0, 1e-6))[m]
        u = u * u * (3 - 2 * u)
        out[m] = hexc(c0) * (1 - u)[:, None] + hexc(c1) * u[:, None]
    return out


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def mask_from(draw_fn, blur=0):
    m = Image.new('L', (S, S), 0)
    draw_fn(ImageDraw.Draw(m))
    if blur:
        m = m.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(m, np.float32) / 255


def P(x, y):
    return (x * S, y * S)


def over(img, color, alpha):
    a = np.clip(alpha, 0, 1)[..., None]
    c = color if color.ndim == 3 else color[None, None]
    return img * (1 - a) + c * a


def ridge(xs, base, peaks, rough, seed, sharp=1.35):
    """Height line (fraction of canvas, smaller = higher): pointed peaks plus fine roughness."""
    r = np.random.default_rng(seed)
    y = np.full_like(xs, base)
    for (px, ph, pw) in peaks:
        # Slightly asymmetric flanks: the right side falls a little faster.
        w = np.where(xs > px, pw * 0.85, pw)
        y -= ph * np.exp(-(np.abs(xs - px) / w) ** sharp)
    phase = r.uniform(0, 6.28, 6)
    for k in range(6):
        f = 3 + k * 4.3
        y += rough / (k + 1) * np.sin(xs * f * 6.283 + phase[k])
    return y


cols = np.linspace(0, 1, S, dtype=np.float32)

# 1. Blue-hour sky.
HZ = 0.60
img = ramp(yy / HZ, [(0.0, '#060A1A'), (0.30, '#0F1C38'), (0.62, '#26446A'),
                     (0.86, '#5E7E9E'), (1.0, '#9DB2C6')])

# 2. Star trails: concentric arcs around the celestial pole, all the same angular length.
pole = (0.16, 0.07)
trails = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(trails)
radius = 0.035
k = 0
while radius < 0.95:
    start = rng.uniform(0, 360)
    sweep = 34
    w = 2 if k % 3 else 3
    bright = int(rng.uniform(110, 235))
    box = [P(pole[0] - radius, pole[1] - radius), P(pole[0] + radius, pole[1] + radius)]
    g.arc([box[0], box[1]], start, start + sweep, fill=bright, width=w)
    radius += 0.0135 + 0.004 * math.sin(k * 1.7)
    k += 1
trail = np.asarray(trails.filter(ImageFilter.GaussianBlur(0.8)), np.float32) / 255
trail *= (1 - smooth(0.18, 0.55, yy))
img += trail[..., None] * hexc('#CFE0FF')[None, None] * 0.55

# 3. Far range with snowy summits.
far = ridge(cols, 0.585, [(0.17, 0.08, 0.09), (0.40, 0.05, 0.07), (0.87, 0.095, 0.075)], 0.008, 3, sharp=1.25)
far_mask = (yy > far[None, :]).astype(np.float32)
depth_far = np.clip((yy - far[None, :]) / 0.12, 0, 1)
far_col = ramp(depth_far, [(0.0, '#B9C9D8'), (0.25, '#7D95AE'), (1.0, '#34506E')])
img = over(img, far_col, far_mask)
# Haze in front of the far range.
img = over(img, hexc('#8FA6BE'), far_mask * smooth(0.05, 0.16, yy - far[None, :] + 0.0) * 0.25)

# 4. Near ridge, darkest plane, with the summit that carries the signal fire.
PEAK = (0.615, 0.455)
near = ridge(cols, 0.74, [(PEAK[0], 0.285, 0.17), (0.25, 0.06, 0.10)], 0.0055, 11, sharp=1.1)
near = np.minimum(near, 0.74)
near_mask = (yy > near[None, :]).astype(np.float32)
near_col = ramp(np.clip((yy - 0.45) / 0.35, 0, 1), [(0.0, '#121C2C'), (1.0, '#0A111C')])
img = over(img, near_col, near_mask)
peak_y = float(near[int(PEAK[0] * S)])

# 5. Foreground snow field.
snow_line = 0.80 + 0.018 * np.sin(cols * 5.1 + 0.6) + 0.01 * np.sin(cols * 13.0)
snow_mask = (yy > snow_line[None, :]).astype(np.float32)
snow_col = ramp(np.clip((yy - 0.78) / 0.22, 0, 1), [(0.0, '#7F98B2'), (0.4, '#A9BED1'), (1.0, '#D3E0EA')])
img = over(img, snow_col, snow_mask)

# 6. Footprints: a measured line leading from the viewer towards the ridge.
steps = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(steps)
n = 14
for i in range(n):
    t = i / (n - 1)
    y = 0.985 - t * (0.985 - 0.825)
    x = 0.50 + (t ** 1.4) * 0.07 + (0.016 if i % 2 else -0.016) * (1 - t * 0.7)
    w = 0.020 * (1 - t * 0.72)
    h = w * 0.42
    g.ellipse([P(x - w / 2, y - h / 2), P(x + w / 2, y + h / 2)], fill=255)
prints = np.asarray(steps.filter(ImageFilter.GaussianBlur(2.2)), np.float32) / 255
img = over(img, hexc('#5E7894'), prints * snow_mask * 0.85)

# 7. Spruces: tiers of drooping branches, darker than everything but the sky's zenith.


def spruce(g, x, base, height, width, tiers):
    for i in range(tiers):
        t = i / tiers
        top = base - height * (0.18 + t * 0.82)
        bottom = base - height * (t * 0.80)
        half = width * (1 - t * 0.78) / 2
        droop = half * 0.18
        g.polygon([P(x, top), P(x + half, bottom + droop), P(x + half * 0.55, bottom - droop * 0.3),
                   P(x - half * 0.55, bottom - droop * 0.3), P(x - half, bottom + droop)], fill=255)
    g.rectangle([P(x - width * 0.025, base - height * 0.06), P(x + width * 0.025, base + 0.01)], fill=255)


trees = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(trees)
for (x, base, h, w, tiers) in [(0.075, 0.93, 0.36, 0.17, 7), (0.185, 0.905, 0.27, 0.13, 6), (0.27, 0.885, 0.17, 0.085, 5),
                              (0.955, 0.94, 0.33, 0.16, 7), (0.86, 0.90, 0.20, 0.10, 6)]:
    spruce(g, x, base, h, w, tiers)
tree_mask = np.asarray(trees.filter(ImageFilter.GaussianBlur(1.0)), np.float32) / 255
img = over(img, hexc('#070C14'), tree_mask)

# 8. Signal tower on the summit.
tower = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(tower)
tx = float(cols[int(np.argmin(near))])
peak_y = float(near.min())
base = peak_y + 0.004
top = base - 0.040
for sx in (-1, 1):
    # Each leg reaches down to the flank it stands on.
    foot = float(near[int((tx + sx * 0.016) * S)]) + 0.003
    g.line([P(tx + sx * 0.016, foot), P(tx + sx * 0.010, top)], fill=255, width=7)
g.line([P(tx - 0.014, base - 0.013), P(tx + 0.012, top + 0.004)], fill=255, width=4)
g.line([P(tx + 0.014, base - 0.013), P(tx - 0.012, top + 0.004)], fill=255, width=4)
g.rectangle([P(tx - 0.017, top - 0.004), P(tx + 0.017, top + 0.002)], fill=255)
g.polygon([P(tx - 0.011, top - 0.004), P(tx + 0.011, top - 0.004), P(tx + 0.007, top - 0.013), P(tx - 0.007, top - 0.013)], fill=255)
tower_mask = np.asarray(tower, np.float32) / 255
img = over(img, hexc('#05080E'), tower_mask)
FIRE = (tx, top - 0.024)

# 9. Smoke column, lit from below, bending away with the wind.
smoke = np.zeros((S, S), np.float32)
warm = np.zeros((S, S), np.float32)
for i in range(240):
    t = i / 239
    y = FIRE[1] - t * (FIRE[1] + 0.05)
    x = FIRE[0] - (t ** 1.7) * 0.30 + 0.006 * math.sin(t * 19)
    r = 0.010 + t * 0.075
    # Work only inside the blob's bounding box.
    x0, x1 = max(int((x - 3 * r) * S), 0), min(int((x + 3 * r) * S) + 1, S)
    y0, y1 = max(int((y - 2 * r) * S), 0), min(int((y + 2 * r) * S) + 1, S)
    if x0 >= x1 or y0 >= y1:
        continue
    sx, sy = xx[y0:y1, x0:x1], yy[y0:y1, x0:x1]
    d2 = ((sx - x) ** 2 + ((sy - y) * 1.6) ** 2) / (r * r)
    blob = np.exp(-d2) * (0.065 * (1 - t) ** 0.6) * 9
    smoke[y0:y1, x0:x1] = np.maximum(smoke[y0:y1, x0:x1], blob)
    warm[y0:y1, x0:x1] = np.maximum(warm[y0:y1, x0:x1], blob * (1 - smooth(0.0, 0.22, t)))
smoke = np.clip(smoke, 0, 0.62)
img = over(img, hexc('#7C8A9A'), smoke * (1 - tree_mask))
img += warm[..., None] * hexc('#FF8A3C')[None, None] * 0.55

# 10. Fire glow: the only warm light of the picture.
d = np.sqrt((xx - FIRE[0]) ** 2 + ((yy - FIRE[1]) * 1.1) ** 2)
halo = np.exp(-(d / 0.035) ** 2) * 1.1 + np.exp(-(d / 0.11) ** 2) * 0.38 + np.exp(-(d / 0.28) ** 2) * 0.12
img += halo[..., None] * hexc('#FF8C38')[None, None] * (1 - tree_mask[..., None])

# Rim light along the crest near the fire.
crest = np.abs(yy - near[None, :]) < 0.0035
rim = crest * np.exp(-((xx - FIRE[0]) / 0.16) ** 2) * near_mask
img += rim[..., None] * hexc('#FFA25A')[None, None] * 0.9

# 11. Flame: a teardrop with a pale core.
def teardrop(cx, cy, w, h):
    pts = []
    for i in range(64):
        a = i / 64 * 2 * math.pi
        pts.append(P(cx + w * math.sin(a) * abs(math.sin(a / 2)) ** 1.3, cy - h * math.cos(a)))
    return pts


flame = mask_from(lambda g: g.polygon(teardrop(FIRE[0], FIRE[1] - 0.004, 0.017, 0.024), fill=255), blur=4)
core = mask_from(lambda g: g.polygon(teardrop(FIRE[0], FIRE[1] + 0.003, 0.009, 0.013), fill=255), blur=3)
img = over(img, hexc('#FFB04A'), flame)
img = over(img, hexc('#FFF4D6'), core)

# 12. Sparks: a series that thins as it rises.
sparks = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(sparks)
for i in range(16):
    t = ((i + 1) / 16) ** 1.15
    # Follow the smoke's centre line, scattering more as they rise.
    y = FIRE[1] - 0.035 - t * 0.22
    ts = (FIRE[1] - y) / (FIRE[1] + 0.05)
    x = FIRE[0] - (ts ** 1.7) * 0.30 + rng.uniform(-0.018, 0.018) * (0.3 + t)
    r = 0.0019 * (1 - t * 0.6)
    g.ellipse([P(x - r, y - r), P(x + r, y + r)], fill=int(255 * (1 - t * 0.7)))
spark = np.asarray(sparks.filter(ImageFilter.GaussianBlur(1.4)), np.float32) / 255
img += spark[..., None] * hexc('#FFC070')[None, None] * 0.9

# 13. Finish: gentle vignette and fine grain, then 2x downsample.
v = np.sqrt((xx - 0.5) ** 2 + (yy - 0.5) ** 2)
img *= (1 - smooth(0.45, 0.85, v) * 0.35)[..., None]
img += rng.normal(0, 0.006, img.shape[:2]).astype(np.float32)[..., None]
img = np.clip(img, 0, 1)
out = Image.fromarray((img * 255 + 0.5).astype(np.uint8), 'RGB').resize((1024, 1024), Image.LANCZOS)
out.save(OUT, optimize=True)
print('saved', OUT)
