"""Sculpts the 3D suspension's parts and writes SuspensionParts.bin for SuspensionStrutScene.swift.

Uses the solids, mesher and file format from ../brake-model/bake_brake.py; see that file for
the setup. Run it the same way:

    venv/bin/python bake_suspension.py "<path to>/SuspensionParts.bin" [part names to bake alone]

Metres, Y up, +X toward the outside of the car (the wheel), +Z forwards. Each part is shaped in
the frame of whatever carries it, so the scene can place it without any offsets:
    wheel parts   around the wheel's centre, spinning about X
    arm parts     from the pivot line (X = 0) out to the ball joint, along +X
    lower strut   up from the strut's bottom, along +Y
    upper strut   down from the top mount, along -Y
    knuckle and chassis   in the car's own coordinates, at rest
"""
import os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "brake-model"))
from bake_brake import (rbox, rounded, cyl, hexa, capsule, join, cut, spokes, sample, settle, relax, gradient,
                        occlusion, pack)
from skimage.measure import marching_cubes
import fast_simplification

# Layout at rest; keep in step with SuspensionStrutScene.
HUB_Y = 0.33
BALL = np.array([-0.03, 0.17, 0.0])
PIVOT = np.array([-0.36, 0.22, 0.0])
SPREAD = 0.15
ARM = float(np.linalg.norm(BALL - PIVOT))
BOTTOM, TOP = np.array([-0.09, 0.42, 0.0]), np.array([-0.185, 0.96, 0.0])
UP = (TOP - BOTTOM) / np.linalg.norm(TOP - BOTTOM)
OUT = np.array([UP[1], -UP[0], 0.0])
LOWER_SEAT, UPPER_SEAT = 0.26, 0.06

def along_strut(p, origin):
    d = p - origin
    return np.stack([d @ OUT, d @ UP, d[:, 2]], 1)

def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def ring(p, radius, height, half_w, half_h, r):
    """A band round the Y axis."""
    return rounded(np.abs(np.hypot(p[:, 0], p[:, 2]) - radius) - half_w, np.abs(p[:, 1] - height) - half_h, r)

# ---- Wheel ------------------------------------------------------------------------------
def tyre(p):
    x = p[:, 0]; r = np.hypot(p[:, 1], p[:, 2]); ang = np.arctan2(p[:, 2], p[:, 1])
    crown = r + 0.008 * (x / 0.1) ** 2
    width = 0.104 - 0.009 * ((r - 0.272) / 0.055) ** 2
    d = rounded(np.abs(crown - 0.273) - 0.057, np.abs(x) - width, 0.026)
    # Four straight channels to clear water, then slots between the tread blocks.
    for c in (-0.056, -0.019, 0.019, 0.056):
        d = cut(0.002, d, np.maximum(np.abs(x - c) - 0.0042, 0.3215 - crown))
    def slots(n, lo, hi, half, slant, turn):
        st = 2 * np.pi / n; a = ang + slant * np.abs(x) * np.sign(x if turn else 1) + (st / 2 if turn else 0)
        a = (a - np.round(a / st) * st) * r
        return np.max([np.abs(a) - half, lo - np.abs(x), np.abs(x) - hi, 0.3225 - crown - 0.010 * step(np.abs(x), 0.08, 0.1)], axis=0)
    d = cut(0.0015, d, slots(60, 0.060, 0.12, 0.0024, 2.2, False), slots(60, 0.023, 0.052, 0.0019, 4.0, True))
    # Fine rings moulded into the sidewall, and the bead that guards the rim.
    side = np.abs(x) - width
    for radius in (0.303, 0.2975):
        d = cut(0.0015, d, np.hypot(r - radius, side) - 0.0020)
    return join(0.006, d, np.hypot(r - 0.2355, side + 0.001) - 0.0042)

def rim(p):
    x = p[:, 0]; r = np.hypot(p[:, 1], p[:, 2]); st = 2 * np.pi / 5
    a = np.arctan2(p[:, 2], p[:, 1]); a = a - np.round(a / st) * st
    lat, out = np.abs(r * np.sin(a)), r * np.cos(a)
    barrel = rounded(np.abs(r - 0.2075) - 0.0045, np.abs(x) - 0.1000, 0.002)
    lips = rounded(np.abs(r - 0.2150) - 0.0105, np.abs(np.abs(x) - 0.0965) - 0.0050, 0.0035)
    s = step(out, 0.055, 0.205)
    # Five pairs of spokes that spread and thin toward the rim.
    q = np.stack([np.abs(lat - 0.0125 - 0.0235 * s) - 0.0110 + 0.0025 * s,
                  np.abs(x - 0.0470 - 0.0330 * s) - 0.0150 + 0.0040 * s,
                  np.abs(out - 0.1300) - 0.0800], 1) + 0.006
    spoke = np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0) - 0.006
    pad = cyl(p, 0, (0, 0), 0.0770, 0.0285, 0.0600, 0.0060)
    d = join(0.014, join(0.006, barrel, lips), join(0.012, spoke, pad))
    pockets = rounded(spokes(p, 5, 0.0520, 0.0135), np.abs(x - 0.0700) - 0.0250, 0.002)
    d = cut(0.004, d, pockets)
    d = cut(0.003, d, cyl(p, 0, (0, 0), 0.0300, 0.0540, 0.1, 0.002))
    d = join(0.002, d, cyl(p, 0, (0, 0), 0.0280, 0.0400, 0.0610, 0.004))      # centre cap
    return cut(0.002, d, cyl(p, 0, (0, 0), 0.0300, 0.0, 0.0360, 0.002))

def nuts(p):
    d = rounded(spokes(p, 5, 0.0520, 0.0086), np.abs(p[:, 0] - 0.0540) - 0.0100, 0.0030)
    return join(0.001, d, rounded(spokes(p, 5, 0.0520, 0.0108), np.abs(p[:, 0] - 0.0470) - 0.0022, 0.001))

# ---- Control arm ------------------------------------------------------------------------
def arm(p):
    x, y, z = p[:, 0], p[:, 1], np.abs(p[:, 2])
    # Outline seen from above: two legs that meet at the ball joint, with a tie across.
    a, b = np.array([0.0, SPREAD]), np.array([ARM, 0.0]); q = np.stack([x, z], 1)
    t = np.clip((q - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
    bow = 0.020 * np.sin(np.pi * t)[:, None] * np.array([[-0.41, -0.91]])       # legs curve gently inward
    leg = np.linalg.norm(q - a - t[:, None] * (b - a) - bow, axis=1) - (0.0225 + 0.004 * t)
    tie = np.maximum(np.abs(x - 0.118) - 0.016, z - 0.075)
    flat = join(0.040, leg, tie)
    d = rounded(flat, np.abs(y) - 0.0135, 0.0055)
    # Pressed-in pockets above and below leave a stiff rim, like a forged arm.
    pocket = rounded(flat + 0.0105, 0.0052 - np.abs(y), 0.002)
    pocket = np.maximum(pocket, np.maximum(0.045 - x, x - ARM + 0.050))
    d = cut(0.006, d, pocket)
    m = np.stack([x, y, z], 1)
    d = join(0.012, d, cyl(m, 2, (0, 0), 0.0315, SPREAD - 0.0280, SPREAD + 0.0280, 0.0035))
    d = join(0.014, d, cyl(p, 1, (ARM, 0), 0.0300, -0.0190, 0.0150, 0.0045))
    d = cut(0.0025, d, cyl(m, 2, (0, 0), 0.0258, 0.05, 0.25, 0.0001))
    return cut(0.002, d, cyl(p, 1, (ARM, 0), 0.0215, -0.03, -0.0150, 0.001))

def bushes(p):
    m = p.copy(); m[:, 2] = np.abs(m[:, 2]); r = np.hypot(p[:, 0], p[:, 1])
    d = cyl(m, 2, (0, 0), 0.0262, SPREAD - 0.0300, SPREAD + 0.0300, 0.004)
    d = cut(0.003, d, rounded(np.abs(r - 0.0195) - 0.0024, 0.0265 - np.abs(m[:, 2] - SPREAD), 0.001))
    return np.maximum(d, 0.0118 - r)

def armsteel(p):
    m = p.copy(); m[:, 2] = np.abs(m[:, 2])
    sleeve = cyl(m, 2, (0, 0), 0.0122, SPREAD - 0.0335, SPREAD + 0.0335, 0.001)
    plug = cyl(p, 1, (ARM, 0), 0.0205, -0.0180, -0.0120, 0.002)
    stud = cyl(p, 1, (ARM, 0), 0.0085, 0.0100, 0.0640, 0.001)
    return np.minimum(np.minimum(sleeve, plug), stud)

def armboot(p):
    r = np.hypot(p[:, 0] - ARM, p[:, 2]); y = p[:, 1]; s = (y - 0.0140) / 0.026
    shape = 0.0245 - 0.0125 * np.clip(s, 0, 1) ** 1.4 + 0.0022 * np.sin(np.clip(s, 0, 1) * 2 * np.pi * 2)
    return rounded((r - shape) * 0.75, np.abs(y - 0.0270) - 0.0130, 0.002)

# ---- Knuckle ----------------------------------------------------------------------------
CLAMP_X, BOLTS = 0.047, (0.022, 0.068)      # strut bolts, in the strut's own frame

def knuckle(p):
    h = np.array([0.0, HUB_Y, 0.0])
    d = cyl(p, 0, (HUB_Y, 0), 0.0500, -0.0220, 0.0360, 0.006)
    d = join(0.010, d, cyl(p, 0, (HUB_Y, 0), 0.0420, -0.0330, 0.0, 0.005))
    low = capsule(p, h + [0.002, -0.040, 0], BALL + [0.002, 0.052, 0], 0.0200)
    low = np.maximum(low, np.abs(p[:, 0] - 0.0) - 0.055)
    d = join(0.024, d, low)
    d = join(0.010, d, cyl(p, 1, (BALL[0], 0), 0.0210, BALL[1] + 0.0390, BALL[1] + 0.0680, 0.004))
    s = along_strut(p, BOTTOM)
    ear = rbox(s, [CLAMP_X - 0.0190, BOLTS[0] - 0.0170, -0.0150], [CLAMP_X + 0.0190, BOLTS[1] + 0.0170, 0.0150], 0.0060)
    neck = capsule(p, h + [0.0, 0.035, 0], BOTTOM + OUT * (CLAMP_X + 0.006) + UP * 0.020, 0.0210)
    d = join(0.026, d, neck)
    d = join(0.014, d, ear)
    # Arm the steering pushes on, behind the wheel's centre.
    d = join(0.022, d, capsule(p, h + [-0.010, -0.010, -0.030], h + [-0.040, -0.020, -0.112], 0.0125))
    d = join(0.010, d, cyl(p, 1, (-0.040, -0.120), 0.0170, HUB_Y - 0.0340, HUB_Y - 0.0080, 0.003))
    # Lugs that carry the brake, in front.
    for s2 in (-1, 1):
        e = [0.026, HUB_Y + s2 * 0.056, 0.052]
        d = join(0.020, d, capsule(p, h + [0.012, s2 * 0.026, 0.024], e, 0.0110))
        d = join(0.006, d, cyl(p, 0, (e[1], e[2]), 0.0125, 0.0140, 0.0380, 0.002))
    d = cut(0.003, d, cyl(p, 0, (HUB_Y, 0), 0.0290, -0.1, -0.0180, 0.002))
    return cut(0.002, d, cyl(p, 1, (-0.040, -0.120), 0.0075, 0.2, 0.4, 0.0001))

def knucklesteel(p):
    """Axle nut, strut bolts and the caliper's bolts."""
    r = np.hypot(p[:, 1] - HUB_Y, p[:, 2])
    d = np.minimum(cyl(p, 0, (HUB_Y, 0), 0.0245, -0.0215, 0.0, 0.002), hexa(p, 0, (HUB_Y, 0), 0.0165, -0.0330, -0.0200, 0.0022))
    d = cut(0.001, d, rounded(r - 0.0085, np.abs(p[:, 0] + 0.034) - 0.006, 0.001))
    s = along_strut(p, BOTTOM)
    for y in BOLTS:
        d = np.min([d, cyl(s, 2, (CLAMP_X, y), 0.0062, -0.0340, 0.0350, 0.001),
                    hexa(s, 2, (CLAMP_X, y), 0.0098, 0.0225, 0.0315, 0.0016), hexa(s, 2, (CLAMP_X, y), 0.0098, -0.0320, -0.0225, 0.0016),
                    cyl(s, 2, (CLAMP_X, y), 0.0128, 0.0208, 0.0232, 0.0008)], axis=0)
    for s2 in (-1, 1):
        d = np.minimum(d, hexa(p, 0, (HUB_Y + s2 * 0.056, 0.052), 0.0078, 0.0050, 0.0145, 0.0014))
    return d

# ---- Strut ------------------------------------------------------------------------------
def housing(p):
    r = np.hypot(p[:, 0], p[:, 2]); y = p[:, 1]
    d = cyl(p, 1, (0, 0), 0.0270, -0.0040, 0.3160, 0.0060)
    d = join(0.004, d, cyl(p, 1, (0, 0), 0.0290, 0.2960, 0.3130, 0.003))
    # Dished spring seat pressed onto the tube, with a turned-up lip.
    pan_y = LOWER_SEAT - 0.0040 - 0.020 * (1 - step(r, 0.030, 0.062))
    pan = rounded((np.abs(y - pan_y) - 0.0024) * 0.8, r - 0.0960, 0.0018)
    d = join(0.012, d, pan)
    d = join(0.004, d, ring(p, 0.0945, LOWER_SEAT + 0.0015, 0.0022, 0.0065, 0.0018))
    return join(0.010, d, cyl(p, 1, (0, 0), 0.0320, 0.2120, 0.2360, 0.004))

def bracket(p):
    """The folded steel clamp that bolts the strut to the knuckle."""
    r = np.hypot(p[:, 0], p[:, 2])
    lo, hi = BOLTS[0] - 0.0200, BOLTS[1] + 0.0200
    sleeve = rounded(np.abs(r - 0.0295) - 0.0032, np.abs(p[:, 1] - (lo + hi) / 2) - (hi - lo) / 2, 0.0015)
    m = p.copy(); m[:, 2] = np.abs(m[:, 2])
    cheek = rbox(m, [0.0080, lo, 0.0160], [CLAMP_X + 0.0185, hi, 0.0212], 0.0020)
    d = join(0.010, sleeve, cheek)
    d = cut(0.003, d, np.maximum(np.abs(p[:, 2]) - 0.0158, 0.012 - p[:, 0]))
    # A waist between the bolts, as pressed parts have.
    return cut(0.006, d, cyl(p, 2, (CLAMP_X + 0.0330, (lo + hi) / 2), 0.0200, -0.1, 0.1, 0.0001))

def seal(p):
    return join(0.002, cyl(p, 1, (0, 0), 0.0225, 0.3080, 0.3210, 0.003), cyl(p, 1, (0, 0), 0.0165, 0.3180, 0.3290, 0.004))

def upperseat(p):
    r = np.hypot(p[:, 0], p[:, 2]); y = p[:, 1]
    top = -UPPER_SEAT + 0.0040 + 0.014 * (1 - step(r, 0.036, 0.066))
    d = rounded((np.abs(y - top) - 0.0024) * 0.8, r - 0.0960, 0.0018)
    return join(0.004, d, ring(p, 0.0945, -UPPER_SEAT - 0.0010, 0.0022, 0.0060, 0.0018))

def bumpstop(p):
    r = np.hypot(p[:, 0], p[:, 2]); y = p[:, 1]
    wave = 0.0215 + 0.0026 * np.cos((y + 0.060) * 2 * np.pi / 0.0170) - 0.055 * np.clip(-0.075 - y, 0, 0.1)
    d = rounded((r - wave) * 0.7, np.abs(y + 0.0800) - 0.0300, 0.003)
    return np.maximum(d, 0.0120 - r)

def topmount(p):
    r = np.hypot(p[:, 0], p[:, 2])
    d = cyl(p, 1, (0, 0), 0.0560, -0.0420, -0.0120, 0.010)
    d = join(0.010, d, cyl(p, 1, (0, 0), 0.0700, -0.0170, 0.0000, 0.004))
    return cut(0.004, d, rounded(np.abs(r - 0.0600) - 0.0030, np.abs(p[:, 1] + 0.031) - 0.012, 0.001))

# ---- Body: wheel arch, strut tower and the subframe the arm hangs from --------------------
ARCH = 0.428

def chassis(p):
    x, y, z = p[:, 0], p[:, 1] - HUB_Y, p[:, 2]
    t = along_strut(p, TOP); r = np.hypot(t[:, 0], t[:, 2])
    # The arch over the tyre, a sheet bent round the wheel, with a rolled lip on the outside.
    rad = np.hypot(y, z); ang = np.arctan2(z, y)                       # 0 at the top, + to the front
    span = np.maximum(ang - 1.36, -1.72 - ang) * ARCH
    q = np.stack([np.abs(rad - ARCH) - 0.0042, np.abs(x - 0.076) - 0.124, span], 1) + 0.0035
    arch = np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0) - 0.0035
    lip = rounded(np.hypot(rad - ARCH + 0.003, x - 0.200) - 0.0085, span, 0.003)
    arch = cut(0.004, arch, r - 0.118 + 0.4 * np.maximum(-0.25 - t[:, 1], 0))
    # The tower: a cap the strut bolts under, and a wall round the wheel's side of the spring.
    cap = rounded(r - 0.1240, np.abs(t[:, 1] - 0.0070) - 0.0060, 0.0035)
    side = np.abs(np.arctan2(t[:, 2], t[:, 0]))
    wall = np.stack([np.abs(r - 0.1200) - 0.0042, np.abs(t[:, 1] + 0.110) - 0.122, (side - 1.50) * 0.12], 1) + 0.0035
    wall = np.linalg.norm(np.maximum(wall, 0), axis=1) + np.minimum(wall.max(1), 0) - 0.0035
    d = join(0.016, join(0.018, arch, wall), cap)
    d = join(0.010, d, lip)
    # From the back of the arch, a beam runs in and forward to carry the control arm.
    y1 = PIVOT[1] - 0.088
    beam = rbox(p, [-0.4420, y1 - 0.020, -0.2450], [-0.3720, y1 + 0.022, 0.2150], 0.016)
    a, b = np.array([-0.395, y1, -0.225]), np.array([-0.030, HUB_Y - 0.030, -0.4180])
    k = np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1); g = p - a - k[:, None] * (b - a)
    along = (b - a) / np.linalg.norm(b - a)
    out = np.array([along[2], 0, -along[0]]); out /= np.linalg.norm(out); up = np.cross(along, out)
    link = np.stack([np.abs(g @ out) - 0.0130, np.abs(g @ up) - 0.0165 - 0.012 * k, np.abs(g @ along) - 0.0110], 1) + 0.010
    link = np.linalg.norm(np.maximum(link, 0), axis=1) + np.minimum(link.max(1), 0) - 0.010
    d = join(0.045, d, join(0.040, beam, link))
    # A pair of cheeks round each of the arm's bushes.
    n = np.abs(np.abs(p[:, 2]) - SPREAD)
    cheek = np.stack([p[:, 0] - PIVOT[0], p[:, 1] - PIVOT[1]], 1)
    foot = np.array([-0.030, -0.085]); k = np.clip(cheek @ foot / (foot @ foot), 0, 1)
    face = np.linalg.norm(cheek - k[:, None] * foot, axis=1) - (0.0235 + 0.012 * k)
    d = join(0.010, d, rounded(face, np.abs(n - 0.0400) - 0.0042, 0.0020))
    # Openings: the mount's centre and slots that save weight.
    d = cut(0.004, d, rounded(r - 0.0340, np.abs(t[:, 1]) - 0.05, 0.001))
    slot = np.hypot(np.maximum(np.abs(p[:, 2]) - 0.035, 0), p[:, 1] - y1) - 0.0100
    return cut(0.006, d, rounded(slot, np.abs(p[:, 0] + 0.4) - 0.2, 0.0001))

def chassissteel(p):
    """Bolts through the arm's bushes, and the nuts that hold the top mount."""
    m = p.copy(); m[:, 2] = np.abs(np.abs(p[:, 2]) - SPREAD)
    c = (PIVOT[0], PIVOT[1])
    d = np.minimum(hexa(m, 2, c, 0.0125, 0.0440, 0.0540, 0.0020), cyl(m, 2, c, 0.0165, 0.0425, 0.0455, 0.001))
    t = along_strut(p, TOP); a = np.arctan2(t[:, 2], t[:, 0]); s = 2 * np.pi / 3
    a = a - np.round(a / s) * s; r = np.hypot(t[:, 0], t[:, 2])
    w = np.stack([r * np.cos(a) - 0.0640, t[:, 1], r * np.sin(a)], 1)
    d = np.min([d, hexa(w, 1, (0, 0), 0.0085, 0.0140, 0.0220, 0.0016), cyl(w, 1, (0, 0), 0.0052, 0.0100, 0.0300, 0.001)], axis=0)
    return np.min([d, hexa(t, 1, (0, 0), 0.0135, 0.0020, 0.0150, 0.0020), cyl(t, 1, (0, 0), 0.0075, 0.0, 0.0260, 0.0015),
                   cyl(t, 1, (0, 0), 0.0240, -0.0020, 0.0030, 0.001)], axis=0)

def wheel(p): return np.minimum(tyre(p), rim(p))
def lower(p): return np.minimum(housing(p), bracket(p))
def arms(p): return np.min([arm(p), bushes(p), armboot(p)], axis=0)

W = 0.336
A0, A1 = [-0.040, -0.040, -0.190], [ARM + 0.036, 0.070, 0.190]
K0, K1 = [-0.120, 0.190, -0.145], [0.050, 0.530, 0.080]
C0, C1 = [-0.470, 0.090, -0.450], [0.220, 1.030, 0.450]
#     name            shape         lower and upper corner                          voxel   triangles  occluder and its corners
PARTS = [
    ("tyre",         tyre,         [-0.110, -W, -W], [0.110, W, W],                 0.00150, 56000, None),
    ("rim",          rim,          [-0.106, -0.229, -0.229], [0.106, 0.229, 0.229], 0.00130, 36000, (wheel, [-0.11, -0.26, -0.26], [0.11, 0.26, 0.26])),
    ("nuts",         nuts,         [0.040, -0.066, -0.066], [0.068, 0.066, 0.066],  0.00060, 5000,  (rim, [0.0, -0.1, -0.1], [0.1, 0.1, 0.1])),
    ("arm",          arm,          A0, A1,                                          0.00110, 26000, None),
    ("bushes",       bushes,       [-0.030, -0.030, -0.184], [0.030, 0.030, 0.184], 0.00080, 8000,  (arms, A0, A1)),
    ("armsteel",     armsteel,     A0, A1,                                          0.00080, 6000,  (arms, A0, A1)),
    ("armboot",      armboot,      [ARM - 0.032, 0.010, -0.032], [ARM + 0.032, 0.044, 0.032], 0.00060, 5000, (arms, A0, A1)),
    ("knuckle",      knuckle,      K0, K1,                                          0.00110, 24000, None),
    ("knucklesteel", knucklesteel, K0, K1,                                          0.00070, 14000, (knuckle, K0, K1)),
    ("housing",      housing,      [-0.100, -0.008, -0.100], [0.100, 0.320, 0.100], 0.00100, 24000, None),
    ("bracket",      bracket,      [-0.036, -0.004, -0.036], [0.070, 0.094, 0.036], 0.00080, 12000, (lower, [-0.04, -0.01, -0.04], [0.07, 0.2, 0.04])),
    ("seal",         seal,         [-0.026, 0.304, -0.026], [0.026, 0.332, 0.026],  0.00060, 3000,  None),
    ("upperseat",    upperseat,    [-0.100, -0.072, -0.100], [0.100, -0.036, 0.100], 0.00090, 16000, None),
    ("bumpstop",     bumpstop,     [-0.028, -0.114, -0.028], [0.028, -0.046, 0.028], 0.00070, 6000, None),
    ("topmount",     topmount,     [-0.074, -0.046, -0.074], [0.074, 0.004, 0.074], 0.00100, 8000,  None),
    ("chassis",      chassis,      C0, C1,                                          0.00220, 40000, None),
    ("chassissteel", chassissteel, C0, C1,                                          0.00080, 9000,  (chassis, C0, C1)),
]

def shells(f, lo, hi, h):
    """Meshes f in bricks, skipping empty ones, so small bolts in a big space stay cheap."""
    lo, hi = np.array(lo), np.array(hi); n = 48
    counts = np.ceil((hi - lo) / h).astype(int)
    grid = np.full(counts + 1, 1.0, np.float32)
    size = n * h
    starts = np.stack(np.meshgrid(*[np.arange(0, c, n) for c in counts], indexing="ij"), -1).reshape(-1, 3)
    near = np.abs(f(lo + (starts + n / 2) * h)) < size * 0.5 * 3 ** 0.5 * 1.7 + 0.004
    for s in starts[near]:
        e = np.minimum(s + n, counts)
        ax = [np.arange(a, b + 1) for a, b in zip(s, e)]
        q = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
        grid[s[0]:e[0] + 1, s[1]:e[1] + 1, s[2]:e[2] + 1] = f(lo + q * h).reshape([len(a) for a in ax])
    v, t, _, _ = marching_cubes(grid, 0, spacing=(h, h, h), gradient_direction="ascent")
    return v + lo, t

def bake(part):
    name, f, lo, hi, h, faces, occluder = part
    v, t = shells(f, lo, hi, h)
    v = relax(f, settle(f, v), t, 3)
    if len(t) > faces:
        v, t = fast_simplification.simplify(v.astype(np.float32), t.astype(np.int32), target_count=faces, agg=2)
        v = relax(f, settle(f, v.astype(float), 2), t, 2)
    _, n = gradient(f, v)
    a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
    flip = np.einsum("ij,ij->i", np.cross(b - a, c - a), n[t].sum(1)) < 0
    t[flip] = t[flip][:, [0, 2, 1]]
    whole, b0, b1 = occluder or (f, lo, hi)
    span = max(np.array(b1) - np.array(b0))
    return name, v, n, occlusion(whole, b0, b1, v, n, reach=0.045 if span < 0.5 else 0.08, rays=48, exact=True), t

if __name__ == "__main__":
    only = set(sys.argv[2:])
    with ProcessPoolExecutor(6) as pool:
        done = [j.result() for j in [pool.submit(bake, p) for p in PARTS if not only or p[0] in only]]
    with open(sys.argv[1], "wb") as out:
        out.write(b"BRK1" + struct.pack("<I", len(done)))
        for part in done:
            out.write(pack(*part))
            print(f"{part[0]:13} {len(part[1]):6} vertices {len(part[4]):6} triangles  open {part[3].min():.2f}-{part[3].max():.2f}")
