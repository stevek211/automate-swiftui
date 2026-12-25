"""Sculpts the 3D brake's parts and writes BrakeParts.bin for BrakeAssembly3DFigure.swift.

Each part is a signed-distance function: simple solids blended together, which gives the
soft fillets of a real casting. It is meshed, simplified, given exact normals, and baked
with ambient occlusion (how much open space each point can see).

    python3 -m venv venv && venv/bin/pip install numpy scipy scikit-image fast-simplification
    venv/bin/python bake_brake.py "<path to>/BrakeParts.bin"

Metres. The disc spins about X, +X is the wheel side, and the caliper sits on top (+Y).

File: "BRK1", part count (u32), then for each part:
    name (16 bytes, zero padded), vertex count, index count (u32), bounds min and size (6 x f32),
    positions (3 x u16, 0...65535 across the bounds), normals (3 x i8), occlusion (u8, 255 = open),
    indices (u16), padding to 4 bytes.
"""
import struct, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from scipy.ndimage import map_coordinates
from scipy.sparse import coo_matrix
from skimage.measure import marching_cubes
import fast_simplification

# ---- Solids -----------------------------------------------------------------------------
def rbox(p, lo, hi, r):
    lo, hi = np.array(lo), np.array(hi)
    q = np.abs(p - (lo + hi) / 2) - (hi - lo) / 2 + r
    return np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0) - r

def rounded(dr, dx, r):
    """A solid from its distance past the side and past the ends, with edges rounded by r."""
    a, b = dr + r, dx + r
    return np.hypot(np.maximum(a, 0), np.maximum(b, 0)) + np.minimum(np.maximum(a, b), 0) - r

def cyl(p, axis, c, rad, lo, hi, r=0.001):
    u, v = [i for i in range(3) if i != axis]
    dr = np.hypot(p[:, u] - c[0], p[:, v] - c[1]) - rad
    return rounded(dr, np.abs(p[:, axis] - (lo + hi) / 2) - (hi - lo) / 2, r)

def hexa(p, axis, c, flat, lo, hi, r=0.0006):
    """Hexagonal bar; flat = centre to flat."""
    u, v = [i for i in range(3) if i != axis]
    a, b = p[:, u] - c[0], p[:, v] - c[1]
    dr = np.max([np.abs(a * np.cos(t) + b * np.sin(t)) for t in (0, np.pi / 3, 2 * np.pi / 3)], axis=0) - flat
    return rounded(dr, np.abs(p[:, axis] - (lo + hi) / 2) - (hi - lo) / 2, r)

def arc(p, r0, r1, a0, a1, x0, x1, r):
    """Block bent around the disc's axis: radius r0...r1, angle a0...a1 from straight up."""
    rad, ang = np.hypot(p[:, 1], p[:, 2]), np.arctan2(p[:, 2], p[:, 1])
    q = np.stack([np.abs(rad - (r0 + r1) / 2) - (r1 - r0) / 2,
                  (np.abs(ang - (a0 + a1) / 2) - (a1 - a0) / 2) * np.minimum(rad, r1),
                  np.abs(p[:, 0] - (x0 + x1) / 2) - (x1 - x0) / 2], 1) + r
    return np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0) - r

def capsule(p, a, b, r):
    a, b = np.array(a), np.array(b)
    t = np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
    return np.linalg.norm(p - a - t[:, None] * (b - a), axis=1) - r

def join(k, *ds):
    d = ds[0]
    for e in ds[1:]:
        h = np.maximum(k - np.abs(d - e), 0) / k
        d = np.minimum(d, e) - h * h * k / 4
    return d

def cut(k, d, *es):
    for e in es:
        d = -join(k, -d, e)
    return d

def mirror(p):
    q = p.copy(); q[:, 2] = np.abs(q[:, 2]); return q

# ---- Parts ------------------------------------------------------------------------------
PIN_Y, PIN_Z, BORE_Y = 0.105, 0.068, 0.109

def caliper(p):
    m = mirror(p)
    body = join(0.012,
                rbox(p, [-0.078, 0.088, -0.0385], [-0.0430, 0.150, 0.0385], 0.009),
                cyl(p, 0, (BORE_Y, 0), 0.0310, -0.0870, -0.0430, 0.005))
    # A shallow step round the closed end of the bore.
    body = cut(0.003, body, rounded(np.abs(np.hypot(p[:, 1] - BORE_Y, p[:, 2]) - 0.0205) - 0.0022,
                                    np.abs(p[:, 0] + 0.0870) - 0.0013, 0.0008))
    bridge = arc(p, 0.1445, 0.1575, -0.285, 0.285, -0.076, 0.044, 0.005)
    # Two broad stiffening ribs run over the bridge.
    ribs = arc(m, 0.150, 0.1605, 0.175, 0.255, -0.064, 0.034, 0.0045)
    fingers = rbox(p, [0.0295, 0.0870, -0.0385], [0.0440, 0.1500, 0.0385], 0.0060)
    d = join(0.012, body, bridge)
    d = join(0.010, d, fingers)
    d = join(0.007, d, ribs)
    # Lugs that ride on the guide pins.
    lug = join(0.010, cyl(m, 0, (PIN_Y, PIN_Z), 0.0105, -0.0850, -0.0735, 0.002),
               rbox(m, [-0.0840, 0.0965, 0.028], [-0.0745, 0.1165, PIN_Z], 0.004))
    d = join(0.010, d, lug)
    # Bosses for the bleeder screw and the hose.
    d = join(0.006, d, cyl(p, 1, (-0.064, -0.026), 0.0080, 0.145, 0.1640, 0.0015))
    d = join(0.006, d, cyl(p, 0, (0.137, 0.028), 0.0090, -0.0845, -0.070, 0.0015))
    # Machined openings: piston bore, gap between the fingers, inspection window, pin holes.
    gap = np.minimum(cyl(p, 0, (0.119, 0), 0.0125, 0.01, 0.06, 0.0001),
                     rbox(p, [0.01, 0.05, -0.0125], [0.06, 0.119, 0.0125], 0.0001))
    window = rbox(p, [-0.0170, 0.12, -0.0170], [0.0170, 0.19, 0.0170], 0.0060)
    d = cut(0.0060, d, gap, window)
    d = cut(0.0030, d, cyl(p, 0, (BORE_Y, 0), 0.0207, -0.0760, -0.02, 0.001))
    return cut(0.0025, d, cyl(m, 0, (PIN_Y, PIN_Z), 0.0053, -0.1, -0.06, 0.0001))

def bracket(p):
    m = mirror(p)
    inner = rbox(m, [-0.0460, 0.0960, 0.0475], [-0.0170, 0.1300, 0.0730], 0.0050)
    outer = rbox(m, [0.0170, 0.1045, 0.0475], [0.0310, 0.1300, 0.0660], 0.0045)
    over = arc(m, 0.1430, 0.1525, 0.345, 0.475, -0.0440, 0.0310, 0.0042)
    d = join(0.008, join(0.008, inner, over), outer)
    leg = join(0.010, capsule(m * [0.55, 1, 1], [-0.0215, 0.1050, 0.0640], [-0.0215, 0.0560, 0.0560], 0.0085),
               cyl(m, 0, (0.0520, 0.0560), 0.0125, -0.0470, -0.0335, 0.002))
    tie = arc(p * [1, 1, 1], 0.0500, 0.0640, -0.80, 0.80, -0.0455, -0.0350, 0.0035)
    d = join(0.012, d, leg)
    d = join(0.012, d, tie)
    d = join(0.006, d, cyl(m, 0, (PIN_Y, PIN_Z), 0.0105, -0.0620, -0.0400, 0.0018))
    # Slot each pad's ear slides in, then the pin and mounting-bolt holes.
    d = cut(0.0025, d, rbox(m, [-0.0355, 0.1090, 0.0400], [-0.0140, 0.1310, 0.0490], 0.0008),
            rbox(m, [0.0140, 0.1090, 0.0400], [0.0290, 0.1310, 0.0490], 0.0008))
    return cut(0.0025, d, cyl(m, 0, (PIN_Y, PIN_Z), 0.0060, -0.1, -0.0410, 0.0001),
               cyl(m, 0, (0.0520, 0.0560), 0.0060, -0.1, 0.0, 0.0001))

def spokes(p, n, rad, size):
    """Distance to n round holes or studs of a given size, spaced round the axis."""
    ang = np.arctan2(p[:, 2], p[:, 1]); step = 2 * np.pi / n
    a = ang - np.round(ang / step) * step; r = np.hypot(p[:, 1], p[:, 2])
    return np.hypot(r * np.cos(a) - rad, r * np.sin(a)) - size

def hat(p):
    r = np.hypot(p[:, 1], p[:, 2])
    solid = cyl(p, 0, (0, 0), 0.0740, 0.0030, 0.0430, 0.0040)
    hollow = cyl(p, 0, (0, 0), 0.0665, -0.05, 0.0355, 0.0040)
    neck = rounded(np.abs(r - 0.0735) - 0.0055, np.abs(p[:, 0] - 0.0088) - 0.0037, 0.0010)
    d = join(0.007, cut(0.001, solid, hollow), neck)
    d = cut(0.0050, d, np.hypot(p[:, 1], p[:, 2]) - 0.0300)
    return cut(0.0030, d, spokes(p, 5, 0.0520, 0.0068))

RING = dict(r0=0.0760, r1=0.1400, x0=0.0050, x1=0.0130)
def rings(p):
    dr = np.abs(np.hypot(p[:, 1], p[:, 2]) - 0.1080) - 0.0320
    return rounded(dr, np.abs(np.abs(p[:, 0]) - 0.0090) - 0.0040, 0.0010)

VANES = 40
def vanes(p):
    r = np.hypot(p[:, 1], p[:, 2]); step = 2 * np.pi / VANES
    a = np.arctan2(p[:, 2], p[:, 1]) + (r - 0.108) * 7.0           # swept back like a pump impeller
    a = (a - np.round(a / step) * step) * r * 0.80
    return rounded(rounded(np.abs(a) - 0.0021, np.abs(r - 0.1075) - 0.0275, 0.0018), np.abs(p[:, 0]) - 0.0055, 0.0002)

def disc(p): return np.minimum(np.minimum(rings(p), vanes(p)), hat(p))

def hub(p):
    d = join(0.010, cyl(p, 0, (0, 0), 0.0620, 0.0230, 0.0350, 0.0035),
             cyl(p, 0, (0, 0), 0.0350, -0.0500, 0.0300, 0.004))
    d = join(0.003, d, cyl(p, 0, (0, 0), 0.0275, 0.03, 0.0520, 0.0035))
    d = cut(0.003, d, cyl(p, 0, (0, 0), 0.0195, 0.0440, 0.08, 0.001))
    return join(0.003, d, cyl(p, 0, (0, 0), 0.0240, -0.0620, -0.04, 0.0035))

def studs(p):
    return rounded(spokes(p, 5, 0.0520, 0.0045), np.abs(p[:, 0] - 0.0455) - 0.0185, 0.0014)

def piston(p):
    d = cyl(p, 0, (BORE_Y, 0), 0.0200, -0.0590, -0.0272, 0.0016)
    d = cut(0.0015, d, cyl(p, 0, (BORE_Y, 0), 0.0150, -0.0500, -0.02, 0.003))
    r = np.hypot(p[:, 1] - BORE_Y, p[:, 2])
    return cut(0.0008, d, rounded(np.abs(r - 0.0205) - 0.0011, np.abs(p[:, 0] + 0.0325) - 0.0012, 0.0004))

def pins(p):
    m = mirror(p); c = (PIN_Y, PIN_Z)
    d = np.minimum(cyl(m, 0, c, 0.0050, -0.0880, -0.0420, 0.001), hexa(m, 0, c, 0.0070, -0.0930, -0.0870, 0.0013))
    return np.minimum(d, cyl(m, 0, c, 0.0092, -0.0882, -0.0856, 0.0011))

def boots(p):
    m = mirror(p); r = np.hypot(m[:, 1] - PIN_Y, m[:, 2] - PIN_Z); x = m[:, 0]
    wave = 0.0083 + 0.0011 * np.cos((x + 0.0678) * 2 * np.pi / 0.0036)
    d = rounded((r - wave) * 0.6, np.abs(x + 0.0678) - 0.0056, 0.0006)
    return np.maximum(d, 0.0054 - r)

def bleeder(p):
    c = (-0.064, -0.026)
    d = np.minimum(hexa(p, 1, c, 0.0052, 0.1640, 0.1690, 0.0010), cyl(p, 1, c, 0.0033, 0.16, 0.1780, 0.0006))
    return d

def bleedercap(p):
    c = (-0.064, -0.026)
    return np.minimum(cyl(p, 1, c, 0.0048, 0.1740, 0.1830, 0.0018), cyl(p, 1, c, 0.0056, 0.1738, 0.1756, 0.0007))

def fitting(p):
    c = (0.137, 0.028)
    return np.minimum(hexa(p, 0, c, 0.0072, -0.0905, -0.0840, 0.0013), cyl(p, 0, c, 0.0056, -0.1010, -0.0840, 0.0010))

#        name        shape    lower and upper corner                          voxel   triangles  occluder
PARTS = [
    ("caliper",    caliper,    [-0.092, 0.080, -0.082], [0.048, 0.170, 0.082], 0.00090, 40000, None),
    ("bracket",    bracket,    [-0.066, 0.034, -0.084], [0.040, 0.158, 0.084], 0.00090, 22000, None),
    ("hat",        hat,        [0.000, -0.082, -0.082], [0.047, 0.082, 0.082], 0.00090, 26000, disc),
    ("vanes",      vanes,      [-0.0075, -0.14, -0.14], [0.0075, 0.14, 0.14], 0.00090, 12000, disc),
    ("hub",        hub,        [-0.066, -0.066, -0.066], [0.056, 0.066, 0.066], 0.00090, 18000, None),
    ("studs",      studs,      [0.024, -0.060, -0.060], [0.067, 0.060, 0.060], 0.00060, 6000, None),
    ("piston",     piston,     [-0.062, 0.086, -0.023], [-0.024, 0.132, 0.023], 0.00050, 9000, None),
    ("pins",       pins,       [-0.096, 0.092, -0.080], [-0.039, 0.118, 0.080], 0.00038, 12000, None),
    ("boots",      boots,      [-0.076, 0.092, -0.080], [-0.060, 0.118, 0.080], 0.00045, 6000, None),
    ("bleeder",    bleeder,    [-0.072, 0.158, -0.034], [-0.056, 0.180, -0.018], 0.00032, 4000, None),
    ("bleedercap", bleedercap, [-0.072, 0.172, -0.034], [-0.056, 0.185, -0.018], 0.00035, 1200, None),
    ("fitting",    fitting,    [-0.103, 0.126, 0.017], [-0.082, 0.148, 0.039], 0.00036, 6000, None),
]

# ---- Meshing ----------------------------------------------------------------------------
def sample(f, lo, hi, h):
    axes = [np.arange(l, u + h, h) for l, u in zip(lo, hi)]
    out = np.empty([len(a) for a in axes], np.float32)
    yz = np.stack(np.meshgrid(axes[1], axes[2], indexing="ij"), -1).reshape(-1, 2)
    for i, x in enumerate(axes[0]):
        out[i] = f(np.column_stack([np.full(len(yz), x), yz])).reshape(out.shape[1:])
    return out

def gradient(f, p, e=0.00012):
    g = np.stack([f(p + e * v) - f(p - e * v) for v in np.eye(3)], 1) / (2 * e)
    return g, g / np.maximum(np.linalg.norm(g, axis=1, keepdims=True), 1e-9)

def settle(f, p, steps=3):
    """Slides vertices onto the exact surface."""
    for _ in range(steps):
        g, n = gradient(f, p)
        s = np.maximum(np.linalg.norm(g, axis=1), 0.4)
        p = p - n * np.clip(f(p) / s, -0.0008, 0.0008)[:, None]
    return p

def relax(f, v, t, rounds=4):
    """Evens out the triangles by sliding vertices sideways along the surface."""
    n = len(v)
    e = np.vstack([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
    links = coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n)).tocsr()
    links = ((links + links.T) > 0).astype(float)
    count = np.asarray(links.sum(1)).ravel()[:, None]
    for _ in range(rounds):
        _, normal = gradient(f, v)
        shift = links @ v / count - v
        v = settle(f, v + 0.6 * (shift - normal * np.sum(shift * normal, 1, keepdims=True)), 1)
    return settle(f, v, 2)

def occlusion(f, lo, hi, p, n, reach=0.045, rays=72, exact=False):
    """Share of the hemisphere above each point that is open, by marching rays through f.
    `exact` calls f itself instead of a grid of it, which big thin parts need."""
    if exact:
        dist = f
    else:
        h = 0.0016; lo = np.array(lo) - 4 * h
        grid = sample(f, lo, np.array(hi) + 4 * h, h)
        def dist(q): return map_coordinates(grid, ((q - lo) / h).T, order=1, mode="nearest")
    i = np.arange(rays) + 0.5
    z = np.sqrt(1 - i / rays); a = i * np.pi * (1 + 5 ** 0.5); s = np.sqrt(1 - z * z)     # cosine weighted
    up = np.where(np.abs(n[:, :1]) > 0.9, [[0, 1, 0]], [[1, 0, 0]])
    t = np.cross(n, up); t /= np.linalg.norm(t, axis=1, keepdims=True); b = np.cross(n, t)
    open_ = np.zeros(len(p))
    for k in range(rays):
        d = s[k] * np.cos(a[k]) * t + s[k] * np.sin(a[k]) * b + z[k] * n
        travel = np.full(len(p), 0.0022); vis = np.ones(len(p))
        for _ in range(12):
            q = dist(p + n * 0.0008 + d * travel[:, None])
            vis = np.minimum(vis, np.clip(q / (0.10 * travel) + 0.5, 0, 1))
            travel = np.minimum(travel + np.maximum(q, 0.0012), reach)
        open_ += vis
    return open_ / rays

def bake(part):
    name, f, lo, hi, h, faces, occluder = part
    grid = sample(f, lo, hi, h)
    v, t, _, _ = marching_cubes(grid, 0, spacing=(h, h, h), gradient_direction="ascent")
    v = relax(f, settle(f, v + np.array(lo)), t)
    if len(t) > faces:
        v, t = fast_simplification.simplify(v.astype(np.float32), t.astype(np.int32), target_count=faces, agg=2)
        v = relax(f, settle(f, v.astype(float), 2), t, 2)
    _, n = gradient(f, v)
    # Wind every triangle to face the way its normals point.
    a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
    flip = np.einsum("ij,ij->i", np.cross(b - a, c - a), n[t].sum(1)) < 0
    t[flip] = t[flip][:, [0, 2, 1]]
    whole = occluder or f
    b0, b1 = ([-0.02, -0.142, -0.142], [0.047, 0.142, 0.142]) if occluder else (lo, hi)
    return name, v, n, occlusion(whole, b0, b1, v, n), t

def lathe_rings():
    """The two friction rings, lathed directly so the big flat faces stay perfectly clean."""
    r0, r1, x0, x1 = RING.values(); c = 0.0010; ang = np.linspace(0, np.pi / 2, 5)
    prof, nor = [], []
    for cr, cx, start in [(r1 - c, x1 - c, 0), (r1 - c, x0 + c, 1), (r0 + c, x0 + c, 2), (r0 + c, x1 - c, 3)]:
        for u in ang:
            w = np.pi / 2 - u - start * np.pi / 2
            prof.append((cr + c * np.cos(w), cx + c * np.sin(w))); nor.append((np.cos(w), np.sin(w)))
    # Extra loops across the faces so occlusion near the hat and the rim has somewhere to live.
    def across(ra, rb, x, nx, k=7): return [((ra + (rb - ra) * i / k, x), (0, nx)) for i in range(1, k)]
    seq = list(zip(prof, nor))
    seq = seq[:10] + across(r1 - c, r0 + c, x0, -1) + seq[10:] + across(r0 + c, r1 - c, x1, 1) + seq[:1]
    N = 160; V, Nn, T = [], [], []
    for side in (1, -1):
        base = len(V)
        for j in range(N + 1):
            w = 2 * np.pi * j / N; cs, sn = np.cos(w), np.sin(w)
            for (r, x), (nr, nx) in seq:
                V.append((side * x, r * cs, r * sn)); Nn.append((side * nx, nr * cs, nr * sn))
        k = len(seq)
        for j in range(N):
            for i in range(k - 1):
                a, b = base + j * k + i, base + (j + 1) * k + i
                T += [(a, b, a + 1), (a + 1, b, b + 1)]
    V, Nn, T = np.array(V), np.array(Nn), np.array(T)
    a, b, c_ = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    flip = np.einsum("ij,ij->i", np.cross(b - a, c_ - a), Nn[T].sum(1)) < 0
    T[flip] = T[flip][:, [0, 2, 1]]
    return "rings", V, Nn, occlusion(disc, [-0.02, -0.142, -0.142], [0.047, 0.142, 0.142], V, Nn), T

def pack(name, v, n, ao, t):
    lo, size = v.min(0), np.maximum(v.max(0) - v.min(0), 1e-6)
    body = (np.round((v - lo) / size * 65535).astype("<u2").tobytes()
            + np.round(n * 127).astype("i1").tobytes() + np.round(np.clip(ao, 0, 1) * 255).astype("u1").tobytes())
    assert len(v) < 65536
    body += t.astype("<u2").tobytes()
    body += b"\0" * (-len(body) % 4)
    return (name.encode().ljust(16, b"\0") + struct.pack("<2I6f", len(v), t.size, *lo, *size) + body)

if __name__ == "__main__":
    only = set(sys.argv[2:])
    with ProcessPoolExecutor(6) as pool:
        jobs = [pool.submit(bake, p) for p in PARTS if not only or p[0] in only]
        if not only or "rings" in only: jobs.append(pool.submit(lathe_rings))
        done = [j.result() for j in jobs]
    with open(sys.argv[1], "wb") as out:
        out.write(b"BRK1" + struct.pack("<I", len(done)))
        for part in done:
            out.write(pack(*part))
            print(f"{part[0]:11} {len(part[1]):6} vertices {len(part[4]):6} triangles  "
                  f"open {part[3].min():.2f}-{part[3].max():.2f}")
