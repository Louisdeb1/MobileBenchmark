"""Archipel app icon — 'Marée lumineuse'. Renders at 2x and downsamples to 1024 px."""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 2048
OUT = sys.argv[1]
HZ = 0.635  # horizon height (fraction of canvas)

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


img = np.zeros((S, S, 3), np.float32)

# 1. Sky: zenith indigo to horizon gold.
sky = ramp(yy / HZ, [(0.0, '#120D36'), (0.30, '#33206A'), (0.55, '#7E3484'),
                     (0.76, '#D9566A'), (0.90, '#F58A4E'), (1.0, '#FFC35C')])
img[:] = sky

# Warm halo around the sun.
sun = np.array([0.355, HZ - 0.005])
d = np.sqrt((xx - sun[0]) ** 2 + ((yy - sun[1]) * 1.15) ** 2)
halo = np.exp(-(d / 0.20) ** 2) * 0.55 + np.exp(-(d / 0.42) ** 2) * 0.22
img += halo[..., None] * hexc('#FFB45E')[None, None] * (yy < HZ)[..., None]

# 2. Sun disk (clipped by the horizon later by the sea layer).
r_sun = 0.125
core = smooth(r_sun + 0.002, r_sun - 0.002, d)
sun_col = ramp(d / r_sun, [(0.0, '#FFF6D2'), (0.7, '#FFE19A'), (1.0, '#FFC069')])
img = img * (1 - core[..., None]) + sun_col * core[..., None]

# 3. Lighthouse beams (additive, soft).
lantern = np.array([0.735, 0.405])


def beam(tip, end, half_end, strength, blur):
    ex, ey = end
    dx, dy = ex - tip[0], ey - tip[1]
    L = np.hypot(dx, dy)
    nx, ny = -dy / L, dx / L
    poly = [P(*tip), P(ex + nx * half_end, ey + ny * half_end), P(ex - nx * half_end, ey - ny * half_end)]
    m = mask_from(lambda g: g.polygon(poly, fill=255), blur=blur)
    # Fade along the length.
    t = np.clip(((xx - tip[0]) * dx + (yy - tip[1]) * dy) / (L * L), 0, 1)
    return m * (1 - t) ** 1.4 * strength


bl = beam(lantern, (-0.08, 0.17), 0.13, 0.62, 18)
br = beam(lantern, (1.10, 0.30), 0.07, 0.30, 14)
beam_col = hexc('#FFF0C8')
img += (bl + br)[..., None] * beam_col[None, None] * (yy < HZ + 0.02)[..., None]

# 4. Distant islands, lighter as they recede, plus six tiny distant lights.
def island(pts, col, blur=1.2):
    m = mask_from(lambda g: g.polygon([P(x, y) for x, y in pts], fill=255), blur=blur)
    return m, hexc(col)


far = [
    ([(0.00, HZ), (0.00, HZ - 0.035), (0.05, HZ - 0.048), (0.11, HZ - 0.070), (0.16, HZ - 0.052),
      (0.22, HZ - 0.030), (0.27, HZ - 0.012), (0.29, HZ)], '#6A3F7E'),
    ([(0.47, HZ), (0.51, HZ - 0.016), (0.56, HZ - 0.026), (0.61, HZ - 0.014), (0.64, HZ)], '#7A4682'),
    ([(0.84, HZ), (0.88, HZ - 0.020), (0.95, HZ - 0.034), (1.00, HZ - 0.030), (1.00, HZ)], '#5E3878'),
]
for pts, col in far:
    m, c = island(pts, col)
    img = img * (1 - m[..., None]) + c[None, None] * m[..., None]

for (lx, ly) in [(0.095, HZ - 0.071), (0.205, HZ - 0.034), (0.555, HZ - 0.027),
                 (0.625, HZ - 0.008), (0.905, HZ - 0.025), (0.975, HZ - 0.032)]:
    dd = np.sqrt((xx - lx) ** 2 + (yy - ly) ** 2)
    glow = np.exp(-(dd / 0.0055) ** 2) * 1.1 + np.exp(-(dd / 0.016) ** 2) * 0.25
    img += glow[..., None] * hexc('#FFD98A')[None, None]

# 5. Sea.
sea_t = (yy - HZ) / (1 - HZ)
sea = ramp(sea_t, [(0.0, '#6A5E9E'), (0.06, '#3A5C98'), (0.22, '#1F4E86'), (0.55, '#113A66'), (1.0, '#061833')])
below = (yy >= HZ)[..., None]
img = np.where(below, sea, img)
# Haze line on the horizon.
img += (np.exp(-((yy - HZ) / 0.004) ** 2) * 0.35)[..., None] * hexc('#FFC9A0')[None, None]

# 6. Sun reflection: a measured stack of strokes, shorter and sparser with depth.
refl = Image.new('L', (S, S), 0)
g = ImageDraw.Draw(refl)
N = 30
for k in range(N):
    u = k / (N - 1)
    y = HZ + 0.008 + 0.33 * u ** 1.55
    half = (0.070 + 0.055 * u) * (0.80 + 0.20 * np.cos(k * 2.399))
    off = 0.012 * np.sin(k * 1.7)
    th = 0.0028 + 0.0075 * u
    a = int(255 * (1 - 0.62 * u ** 1.3))
    cx = sun[0] + off
    # Each row is broken into dashes, like readings of an instrument.
    rnd = np.random.default_rng(100 + k)
    segs = int(rnd.integers(2, 5))
    weights = rnd.uniform(0.5, 1.6, segs)
    gaps = rnd.uniform(0.006, 0.018 + 0.012 * u, segs - 1)
    usable = 2 * half - gaps.sum()
    lens = usable * weights / weights.sum()
    x0 = cx - half
    for s_i in range(segs):
        g.rounded_rectangle([P(x0, y - th / 2), P(x0 + lens[s_i], y + th / 2)], radius=th * S / 2, fill=a)
        x0 += lens[s_i] + (gaps[s_i] if s_i < segs - 1 else 0)
refl_m = np.asarray(refl.filter(ImageFilter.GaussianBlur(1.6)), np.float32) / 255
refl_col = ramp((yy - HZ) / 0.34, [(0.0, '#FFE49A'), (0.30, '#FFB45C'), (0.75, '#F2785E'), (1.0, '#C9577A')])
img = img * (1 - refl_m[..., None] * 0.75) + refl_col * (refl_m[..., None] * 0.82)

# 7. Foreground rock with a coral rim light.
rock_pts = [(0.47, 1.0), (0.53, 0.885), (0.60, 0.842), (0.66, 0.818), (0.71, 0.806), (0.80, 0.806),
            (0.87, 0.822), (0.93, 0.848), (1.0, 0.872), (1.0, 1.0)]
rock = mask_from(lambda g: g.polygon([P(x, y) for x, y in rock_pts], fill=255), blur=1.2)
rock_col = ramp((yy - 0.80) / 0.2, [(0.0, '#1E1A3E'), (1.0, '#0A0C1E')])
img = img * (1 - rock[..., None]) + rock_col * rock[..., None]
rim = mask_from(lambda g: g.line([P(x, y) for x, y in rock_pts[1:-1]], fill=255, width=int(0.006 * S)), blur=3)
img += (rim * rock * 0.55)[..., None] * hexc('#FF8C66')[None, None]

# 8. Lighthouse: tapered tower, two bands, gallery, glowing lantern, dark roof.
base_y, top_y = 0.815, 0.448
bx, bw, tw = 0.735, 0.056, 0.036  # centre, half widths at base / top


def tower_x(y):
    t = (y - top_y) / (base_y - top_y)
    return tw + (bw - tw) * t


tower = mask_from(lambda g: g.polygon([P(bx - tw, top_y), P(bx + tw, top_y), P(bx + bw, base_y), P(bx - bw, base_y)], fill=255), blur=0.8)
half_w = tower_x(np.clip(yy, top_y, base_y))
side = np.clip((xx - bx) / np.maximum(half_w, 1e-3), -1, 1)
shade = np.clip(0.5 + 0.5 * np.cos((side + 0.45) * 1.6), 0, 1) ** 0.8  # light from the sun side (left)
cream = hexc('#FFF6E6') * shade[..., None] + hexc('#B7A6A2') * (1 - shade[..., None])
red = hexc('#D2413C') * shade[..., None] + hexc('#8E2430') * (1 - shade[..., None])
bands = ((yy > 0.545) & (yy < 0.605)) | ((yy > 0.680) & (yy < 0.740))
tower_col = np.where(bands[..., None], red, cream)
img = img * (1 - tower[..., None]) + tower_col * tower[..., None]
# Warm sunset rim on the left edge of the tower.
edge = tower * np.exp(-((side + 1) / 0.12) ** 2)
img += (edge * 0.35)[..., None] * hexc('#FFB070')[None, None]

gallery = mask_from(lambda g: g.rounded_rectangle([P(bx - 0.054, top_y - 0.014), P(bx + 0.054, top_y + 0.004)], radius=6, fill=255), blur=0.8)
img = img * (1 - gallery[..., None]) + hexc('#241A3C')[None, None] * gallery[..., None]

lan_top, lan_bot = 0.378, top_y - 0.014
lantern_m = mask_from(lambda g: g.rectangle([P(bx - 0.028, lan_top), P(bx + 0.028, lan_bot)], fill=255), blur=0.8)
img = img * (1 - lantern_m[..., None]) + hexc('#FFF4C2')[None, None] * lantern_m[..., None]
# Lantern mullions.
for mx in (-0.010, 0.010):
    mm = mask_from(lambda g: g.rectangle([P(bx + mx - 0.0018, lan_top), P(bx + mx + 0.0018, lan_bot)], fill=255), blur=0.6)
    img = img * (1 - mm[..., None] * 0.55) + hexc('#C79A55')[None, None] * (mm[..., None] * 0.55)
roof = mask_from(lambda g: g.polygon([P(bx - 0.040, lan_top + 0.002), P(bx + 0.040, lan_top + 0.002), P(bx, lan_top - 0.048)], fill=255), blur=0.8)
img = img * (1 - roof[..., None]) + hexc('#2A1D40')[None, None] * roof[..., None]
ball = mask_from(lambda g: g.ellipse([P(bx - 0.0065, lan_top - 0.060), P(bx + 0.0065, lan_top - 0.047)], fill=255), blur=0.6)
img = img * (1 - ball[..., None]) + hexc('#2A1D40')[None, None] * ball[..., None]
# Lantern glow.
dl = np.sqrt((xx - bx) ** 2 + (yy - (lan_top + lan_bot) / 2) ** 2)
img += (np.exp(-(dl / 0.035) ** 2) * 0.8 + np.exp(-(dl / 0.09) ** 2) * 0.25)[..., None] * hexc('#FFE7A8')[None, None]

# 9. Glider in the beam: a banked delta wing.
gx, gy, sp = 0.305, 0.255, 0.052
glider = [(gx - sp, gy + 0.010), (gx, gy - 0.012), (gx + sp * 0.92, gy + 0.004), (gx + 0.004, gy - 0.001)]
gm = mask_from(lambda g: g.polygon([P(x, y) for x, y in glider], fill=255), blur=1.0)
img = img * (1 - gm[..., None]) + hexc('#1B1238')[None, None] * gm[..., None]
pilot = mask_from(lambda g: g.line([P(gx + 0.001, gy - 0.002), P(gx + 0.002, gy + 0.020)], fill=255, width=int(0.0045 * S)), blur=0.8)
img = img * (1 - pilot[..., None]) + hexc('#1B1238')[None, None] * pilot[..., None]

# 10. Finish: gentle vignette and fine grain.
v = np.sqrt((xx - 0.5) ** 2 + (yy - 0.52) ** 2)
img *= (1 - 0.22 * smooth(0.45, 0.85, v))[..., None]
rng = np.random.default_rng(7)
img += (rng.normal(0, 0.006, (S, S)) )[..., None]
img = np.clip(img, 0, 1)

out = Image.fromarray((img * 255 + 0.5).astype(np.uint8), 'RGB').resize((1024, 1024), Image.LANCZOS)
out.save(OUT)
out.resize((120, 120), Image.LANCZOS).save(OUT.replace('.png', '_120.png'))
out.resize((60, 60), Image.LANCZOS).save(OUT.replace('.png', '_60.png'))
print('ok', OUT)
