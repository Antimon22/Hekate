"""Realistic first-person hands + forearms for Shadowfeel -> GLB.

Run (no Blender UI needed):
  blender -b --factory-startup --python tools/blender/make_hands.py -- <out.glb> [preview_dir|-] [tex_res] [voxel_m]

How it is built:
  1. Anatomical primitives (lofted finger tubes with knuckle bulges and pads, palm, forearm,
     thenar/hypothenar pads, thumb web, knuckle heads, dorsal tendons, nail plates) for the LEFT hand.
  2. Voxel remesh (fuses them into one skin) + smoothing  -> HIGH (~0.8 mm detail).
  3. Per-vertex attributes from the bone chains (nail, knuckle, flexion creases, palm lines,
     veins, fingerprints) drive a procedural skin shader on HIGH.
  4. HIGH is decimated to LOW, unwrapped, and HIGH is baked onto LOW (colour, roughness,
     tangent normal, AO) -> 2K textures, embedded in the GLB.
  5. Armature: forearm > hand > thumb_01..03 / <finger>_01..03, weights from the chains.
     The right hand is a mirror of the left (same textures).

Axes (Blender, left hand at rest): wrist at origin, fingers +Y, back of hand +Z, thumb +X.
Godot (glTF Y-up): fingers -Z, back +Y, left thumb +X (right thumb -X). Units: metres.
"""
import bpy
import bmesh
import math
import os
import sys
import numpy as np
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("hands.glb")
PREVIEW = argv[1] if len(argv) > 1 and argv[1] != "-" else None
TEX_RES = int(argv[2]) if len(argv) > 2 else 2048
VOXEL = float(argv[3]) if len(argv) > 3 else 0.0008
LOW_FACES = 11000  # per arm (hand + forearm)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
CM = 0.01


def V(x, y, z):
    return Vector((x, y, z)) * CM


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# =================================================================== skeleton ==
# Fingers: MCP joint (cm), splay (deg, + toward thumb), phalanx lengths, half widths at
# MCP/PIP/DIP/tip (cm), resting flex at MCP/PIP/DIP (deg, a relaxed hand is never flat).
FINGER_DEFS = {
    "index": ((2.6, 9.25, 0.05), 6.0, (4.0, 2.45, 1.75), (0.97, 0.89, 0.79, 0.71), (6, 9, 5)),
    "middle": ((0.72, 9.7, 0.2), 0.5, (4.45, 2.85, 1.85), (1.0, 0.92, 0.81, 0.72), (6, 10, 6)),
    "ring": ((-1.1, 9.3, 0.1), -5.0, (4.15, 2.7, 1.75), (0.94, 0.87, 0.77, 0.69), (7, 11, 6)),
    "little": ((-2.78, 8.4, -0.15), -11.0, (3.25, 2.05, 1.6), (0.82, 0.76, 0.68, 0.61), (8, 12, 7)),
}
THUMB_CMC = (1.9, 1.5, -1.0)
THUMB_MCP = (4.3, 5.45, -1.95)
THUMB_DIRS = ((0.40, 0.87, -0.30), (0.30, 0.89, -0.36))  # proximal, distal
THUMB_LEN = (3.1, 2.3)
THUMB_W = (1.05, 1.0, 0.93, 0.8)  # half widths at MCP, IP, mid distal, tip
THUMB_DORSAL = (0.8, 0.0, 0.6)  # nail faces mostly sideways (+X) and up
ELBOW_Y = -24.0


class Chain:
    """A digit: joints (cm), per-segment direction and dorsal vectors, width profile."""

    def __init__(self, name, joints, dorsals, widths, thick=0.88, start_back=1.3):
        self.name = name
        self.p = [Vector(j) for j in joints]  # base, j1, j2, tip  (base = MCP or CMC)
        self.d = [(self.p[i + 1] - self.p[i]).normalized() for i in range(len(self.p) - 1)]
        self.up = []
        for i, dv in enumerate(self.d):
            u = Vector(dorsals[i])
            u = (u - dv * u.dot(dv)).normalized()
            self.up.append(u)
        self.L = [(self.p[i + 1] - self.p[i]).length for i in range(len(self.d))]
        self.s = [0.0]
        for L in self.L:
            self.s.append(self.s[-1] + L)
        self.widths = widths
        self.thick = thick
        self.start_back = start_back

    def hw(self, s):
        """Half width (cm) at arclength s (s<0 inside the palm)."""
        js = self.s
        w = np.interp(s, js, self.widths)
        for j in (1, 2):  # knuckle bulges at PIP / DIP
            w = w + 0.025 * np.exp(-((s - js[j]) / 0.35) ** 2)
        return w


def finger_chain(name):
    mcp, splay, lens, widths, flex = FINGER_DEFS[name]
    a = math.radians(splay)
    d0 = Vector((math.sin(a), math.cos(a), 0.0))
    z = Vector((0, 0, 1))
    joints = [Vector(mcp)]
    dorsals = []
    phi = 0.0
    for L, f in zip(lens, flex):
        phi += math.radians(f)
        dv = d0 * math.cos(phi) - z * math.sin(phi)
        dorsals.append(z * math.cos(phi) + d0 * math.sin(phi))
        joints.append(joints[-1] + dv * L)
    return Chain(name, joints, dorsals, widths)


def thumb_chain():
    cmc, mcp = Vector(THUMB_CMC), Vector(THUMB_MCP)
    ip = mcp + Vector(THUMB_DIRS[0]).normalized() * THUMB_LEN[0]
    tip = ip + Vector(THUMB_DIRS[1]).normalized() * THUMB_LEN[1]
    widths = (1.0, THUMB_W[0], THUMB_W[1], THUMB_W[3])
    return Chain("thumb", [cmc, mcp, ip, tip], [THUMB_DORSAL] * 3, widths, thick=0.8, start_back=0.0)


CHAINS = [finger_chain(n) for n in FINGER_DEFS] + [thumb_chain()]
CH = {c.name: c for c in CHAINS}

# ============================================================== SDF sculpt ==
# The skin is one signed distance field (cm): every part is blended in with a smooth
# union, so pads, knuckles, webs and the wrist flow into each other like real tissue.
H = VOXEL / CM  # voxel size in cm
G_LO = np.array([-5.4, ELBOW_Y - 1.6, -4.2])
G_HI = np.array([8.2, 20.8, 4.2])
G_N = np.ceil((G_HI - G_LO) / H).astype(int) + 1
D = np.full(tuple(G_N), 10.0, np.float32)
print(f"[hands] SDF grid {tuple(G_N)} = {D.size / 1e6:.1f} M voxels")


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


PRIMS = []


def blend(fn, lo, hi, k):
    """Smooth-union primitive fn(X, Y, Z) into D inside the box lo..hi (cm)."""
    PRIMS.append((fn, k, lo, hi))
    pad = k + 2 * H + 1.2  # generous: the elliptic SDFs under-estimate far distances
    i0 = np.clip(np.floor((np.array(lo) - pad - G_LO) / H).astype(int), 0, G_N - 1)
    i1 = np.clip(np.ceil((np.array(hi) + pad - G_LO) / H).astype(int) + 1, 1, G_N)
    xs = G_LO[0] + H * np.arange(i0[0], i1[0])
    ys = G_LO[1] + H * np.arange(i0[1], i1[1])
    zs = G_LO[2] + H * np.arange(i0[2], i1[2])
    X, Y, Z = np.meshgrid(xs, ys, zs, indexing="ij")
    sl = (slice(i0[0], i1[0]), slice(i0[1], i1[1]), slice(i0[2], i1[2]))
    D[sl] = smin(D[sl], fn(X, Y, Z).astype(np.float32), k)


def digit_profile(ch):
    """hw/hd/hp (half width, dorsal and palmar half height) sampled along the digit."""
    js = ch.s
    s = np.linspace(-ch.start_back - 0.6, js[-1], 400)
    hw = ch.hw(s)
    hd = hw * ch.thick * 0.94
    hp = hw * ch.thick
    last = len(ch.d) - 1
    for j in (1, 2):
        hp = hp - 0.09 * np.exp(-((s - js[j]) / 0.25) ** 2)  # flexion crease
        hd = hd + 0.05 * np.exp(-((s - js[j] + 0.12) / 0.3) ** 2)  # bony knuckle
    for j in range(len(ch.d)):
        mid = (js[j] + js[j + 1]) * 0.5 + (0.25 if j == last else 0.0)
        hp = hp + (0.17 if j == last else 0.07) * np.exp(-((s - mid) / (0.36 * ch.L[j])) ** 2)  # pads
    hd = np.where(s > js[-2], hd * 0.9, hd)  # flat under the nail
    # Behind the knuckle the digit root sinks and thins into the palm (no stub on the back).
    root = smoothstep(-ch.start_back - 0.6, 0.0, s)
    hd = hd * (0.35 + 0.65 * root)
    hw = hw * (0.75 + 0.25 * root)
    return s, hw, hd, hp


def digit_sdf(ch):
    ps, phw, phd, php = digit_profile(ch)

    def fn(X, Y, Z):
        best = None
        for i in range(len(ch.d)):
            a, dv, up = ch.p[i], ch.d[i], ch.up[i]
            side = dv.cross(up)
            rx, ry, rz = X - a.x, Y - a.y, Z - a.z
            t = rx * dv.x + ry * dv.y + rz * dv.z
            tc = np.clip(t, -ch.start_back if i == 0 else 0.0, ch.L[i])
            px, py, pz = rx - tc * dv.x, ry - tc * dv.y, rz - tc * dv.z
            x = px * side.x + py * side.y + pz * side.z
            z = px * up.x + py * up.y + pz * up.z
            w = t - tc  # past either end of the segment: rounded cap
            if i == len(ch.d) - 1:
                w = np.where(w > 0, w * 0.9, w)  # fingertip slightly longer than a hemisphere
            s = ch.s[i] + tc
            hw, hd, hp = np.interp(s, ps, phw), np.interp(s, ps, phd), np.interp(s, ps, php)
            hz = np.where(z > 0, hd, hp)
            d = (np.sqrt(x * x + (z * hw / hz) ** 2 + w * w) - hw) * np.minimum(1.0, np.minimum(hd, hp) / hw)
            best = d if best is None else smin(best, d, 0.12)
        return best
    pts = np.array([list(p) for p in ch.p])
    return fn, pts.min(0) - 1.6, pts.max(0) + 1.6


def tube_sdf(keys, expo, rho):
    """Lofted slab along +Y: keys (y, cx, hw, hd, hp, cz), rounded ends of radius rho."""
    k = np.array(keys)

    def fn(X, Y, Z):
        yc = np.clip(Y, k[0, 0], k[-1, 0])
        cx, hw, hd, hp, cz = (np.interp(yc, k[:, 0], k[:, i]) for i in range(1, 6))
        x = np.abs(X - cx)
        z = Z - cz
        h = np.where(z > 0, hd, hp)
        z = np.abs(z)
        m = np.minimum(hw, np.minimum(hd, hp))
        q = ((x / hw) ** expo + (z / h) ** expo) ** (1.0 / expo)
        a = (q - 1.0) * m + rho
        b = np.maximum(k[0, 0] - Y, Y - k[-1, 0]) + rho
        return np.sqrt(np.maximum(a, 0) ** 2 + np.maximum(b, 0) ** 2) + np.minimum(np.maximum(a, b), 0) - rho
    lo = (k[:, 1] - k[:, 2]).min(), k[0, 0], -max(k[:, 4].max(), 0) - abs(k[:, 5]).max()
    hi = (k[:, 1] + k[:, 2]).max(), k[-1, 0], k[:, 3].max() + abs(k[:, 5]).max()
    return fn, np.array(lo) - 0.2, np.array(hi) + 0.2


def ell_sdf(centre, radii, axes=None):
    c = Vector(centre)
    ax = axes or (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)))
    r = np.array(radii, float)

    def fn(X, Y, Z):
        rx, ry, rz = X - c.x, Y - c.y, Z - c.z
        u = [rx * a.x + ry * a.y + rz * a.z for a in ax]
        k0 = np.sqrt(sum((u[i] / r[i]) ** 2 for i in range(3)))
        k1 = np.sqrt(sum((u[i] / r[i] ** 2) ** 2 for i in range(3)))
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)
    m = r.max()
    return fn, np.array(c) - m, np.array(c) + m


def frame_from(fwd, up_hint):
    f = Vector(fwd).normalized()
    side = f.cross(Vector(up_hint)).normalized()
    up = side.cross(f).normalized()
    return side, f, up


# Forearm then palm (keys: y, cx, hw, hd, hp, cz).
blend(*tube_sdf([(ELBOW_Y - 1.0, 0.0, 3.45, 2.9, 2.9, 0.0), (-17.0, 0.1, 3.45, 2.55, 2.5, 0.0),
                 (-10.0, 0.1, 3.05, 2.0, 2.0, 0.0), (-4.0, 0.0, 2.8, 1.68, 1.62, 0.0),
                 (-1.0, 0.0, 2.72, 1.5, 1.45, 0.0), (0.4, 0.0, 2.75, 1.42, 1.38, 0.0)], 2.2, 1.0), 0.5)
blend(*tube_sdf([(-0.6, 0.0, 2.7, 1.25, 1.2, 0.0), (2.0, -0.1, 3.2, 1.05, 1.1, 0.0), (5.0, -0.25, 3.7, 0.95, 0.95, 0.0),
                 (8.0, -0.1, 3.9, 0.88, 0.82, -0.05), (9.2, 0.0, 3.8, 0.82, 0.75, -0.1)], 3.0, 0.8), 1.3)
th = CH["thumb"]
s_, f_, u_ = frame_from(th.p[1] - th.p[0], (0, 0, 1))
blend(*ell_sdf((th.p[0] + th.p[1]) * 0.5 + Vector((-0.7, -0.4, -0.3)), (1.7, 2.7, 1.25), (s_, f_, u_)), 1.0)  # thenar
blend(*ell_sdf((-2.75, 4.1, -0.5), (1.25, 3.4, 1.0)), 1.0)  # hypothenar
blend(*ell_sdf((-0.1, 9.55, -0.5), (3.85, 1.35, 0.72)), 0.8)  # pad under the finger roots
a_, b_ = th.p[1] + th.d[1] * 0.4, CH["index"].p[0] + Vector((0.2, 0.9, -0.15))
s_, f_, u_ = frame_from(b_ - a_, (0, 0, 1))
blend(*ell_sdf((a_ + b_) * 0.5 + Vector((-0.45, -0.45, -0.05)), (1.1, (b_ - a_).length * 0.55, 0.45), (s_, f_, u_)), 0.8)  # web
for ch in CHAINS:
    blend(*digit_sdf(ch), 0.55 if ch.name != "thumb" else 0.9)
for n in FINGER_DEFS:
    blend(*ell_sdf(CH[n].p[0] + Vector((0, -0.25, 0.3)), (0.66, 0.7, 0.56)), 0.45)  # knuckle heads
    a_ = Vector((CH[n].p[0].x * 0.35, 0.4, 0.86))
    b_ = CH[n].p[0] + Vector((0, -0.75, 0.64))
    s_, f_, u_ = frame_from(b_ - a_, (0, 0, 1))
    blend(*ell_sdf((a_ + b_) * 0.5, (0.16, (b_ - a_).length * 0.5, 0.16), (s_, f_, u_)), 0.35)  # tendons
blend(*ell_sdf((-2.3, -1.0, 0.35), (0.5, 0.55, 0.45)), 0.8)  # ulnar head

# Nail plates, a hair proud of the skin, free edge just past the fingertip.
NAILS = {}
for ch in CHAINS:
    i = len(ch.d) - 1
    L3 = ch.L[i]
    ps, phw, phd, php = digit_profile(ch)
    s_c = ch.s[i] + 0.66 * L3
    hw, hd = float(np.interp(s_c, ps, phw)), float(np.interp(s_c, ps, phd))
    centre = ch.p[i] + ch.d[i] * (0.66 * L3) + ch.up[i] * (hd - 0.075)
    side = ch.d[i].cross(ch.up[i]).normalized()
    radii = (0.78 * hw, 0.56 * L3, 0.11)
    NAILS[ch.name] = (centre, side, ch.d[i], ch.up[i], radii, s_c)
    blend(*ell_sdf(centre, radii, (side, ch.d[i], ch.up[i])), 0.03)

if os.environ.get("HANDS_SDF_DEBUG"):
    for ax in range(3):
        j = np.abs(np.diff(D, axis=ax))
        a0 = np.take(D, range(D.shape[ax] - 1), axis=ax)
        near = (a0 * (a0 + np.diff(D, axis=ax))) < 0  # sign change across the step
        bad = np.argwhere((j > H * 3.0) & near)
        print("[dbg] max jump/H", float(j.max() / H), "p99.99", float(np.quantile(j[near], 0.9999) / H))
        print(f"[dbg] axis {ax}: {len(bad)} jumps")
        if len(bad):
            pts_ = G_LO + bad * H
            for q in pts_[:: max(1, len(pts_) // 12)][:12]:
                print("   at cm", np.round(q, 2))
    for q in ([0.6, 20.64, -2.2], [6.44, 12.0, -3.24], [0.6, 6.48, 0.84], [3.3, 7.0, -1.4]):
        X, Y, Z = (np.array([[[v]]]) for v in q)
        vals = [(i, round(float(fn(X, Y, Z).ravel()[0]), 3), k) for i, (fn, k, lo, hi) in enumerate(PRIMS)]
        print("[dbg] probe", q, sorted(vals, key=lambda t: t[1])[:4])
        ii = np.round((np.array(q) - G_LO) / H).astype(int)
        print("[dbg]   D=", float(D[tuple(ii)]))
    sys.exit(0)

# ===================================================================== HIGH ==
import openvdb as vdb  # noqa: E402  (ships with Blender)

grid = vdb.FloatGrid(10.0)
grid.copyFromArray(D)
pts, quads = grid.convertToQuads(isovalue=0.0)
del D
pts = (np.asarray(pts, float) * H + G_LO) * CM
me = bpy.data.meshes.new("HandHigh")
me.from_pydata(pts.tolist(), [], np.asarray(quads).tolist())
me.update()
high = bpy.data.objects.new("HandHigh", me)
scene.collection.objects.link(high)
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(me)
bm.free()
bpy.ops.object.select_all(action="DESELECT")
high.select_set(True)
bpy.context.view_layer.objects.active = high
sm = high.modifiers.new("smooth", "SMOOTH")
sm.factor = 0.5
sm.iterations = 2
bpy.ops.object.modifier_apply(modifier=sm.name)
bpy.ops.object.shade_smooth()
print(f"[hands] HIGH verts={len(high.data.vertices)}")


# ================================================================ attributes ==
def chain_coords(P):
    """For every point (N,3 cm): best chain index, arclength s, radial dist r, dorsal cosine,
    lateral offset, segment index. Chain index -1 = palm/forearm."""
    N = len(P)
    best = np.full(N, -1)
    best_q = np.full(N, 9e9)
    out_s = np.zeros(N)
    out_r = np.full(N, 9e9)
    out_dz = np.zeros(N)
    out_lat = np.zeros(N)
    out_seg = np.zeros(N, int)
    per = []
    for ci, ch in enumerate(CHAINS):
        cs = np.full(N, 9e9)
        cr = np.full(N, 9e9)
        cseg = np.zeros(N, int)
        cdz = np.zeros(N)
        clat = np.zeros(N)
        for i in range(len(ch.d)):
            a = np.array(ch.p[i])
            dv = np.array(ch.d[i])
            up = np.array(ch.up[i])
            side = np.cross(dv, up)
            rel = P - a
            t = rel @ dv
            lo = -ch.start_back - 0.5 if i == 0 else 0.0
            hi = ch.L[i] + (2.0 if i == len(ch.d) - 1 else 0.0)
            tc = np.clip(t, lo, hi)
            perp = rel - np.outer(tc, dv)
            r = np.linalg.norm(perp, axis=1)
            better = r < cr
            cr = np.where(better, r, cr)
            cs = np.where(better, ch.s[i] + t, cs)
            cseg = np.where(better, i, cseg)
            cdz = np.where(better, (perp @ up) / np.maximum(r, 1e-6), cdz)
            clat = np.where(better, perp @ side, clat)
        q = cr / ch.hw(np.clip(cs, -ch.start_back, ch.s[-1]))
        gate = cs > (-0.4 if ch.name != "thumb" else 0.6)
        q = np.where(gate, q, 9e9)
        per.append((cs, cr, cdz, clat, cseg, q))
        better = q < best_q
        best = np.where(better & (q < 1.45), ci, best)
        best_q = np.where(better, q, best_q)
    for ci in range(len(CHAINS)):
        m = best == ci
        cs, cr, cdz, clat, cseg, q = per[ci]
        out_s[m], out_r[m], out_dz[m], out_lat[m], out_seg[m] = cs[m], cr[m], cdz[m], clat[m], cseg[m]
    return best, out_s, out_r, out_dz, out_lat, out_seg, per


def seg_dist2d(P2, poly):
    poly = np.array(poly, float)
    d = np.full(len(P2), 9e9)
    for a, b in zip(poly[:-1], poly[1:]):
        ab = b - a
        t = np.clip(((P2 - a) @ ab) / (ab @ ab), 0, 1)
        d = np.minimum(d, np.linalg.norm(P2 - (a + np.outer(t, ab)), axis=1))
    return d


PALM_LINES = [  # palm side, (x, y) cm
    [(3.4, 7.25), (2.5, 6.5), (1.75, 5.1), (1.45, 3.6), (1.6, 2.1), (2.1, 0.9)],  # life
    [(3.35, 7.15), (1.6, 6.35), (-0.4, 5.75), (-2.3, 5.2), (-3.3, 4.9)],  # head
    [(-4.1, 7.35), (-2.6, 7.75), (-0.9, 7.95), (0.5, 8.35), (1.7, 8.95)],  # heart
    [(-0.2, 1.0), (-0.35, 3.0), (-0.3, 5.2)],  # faint fate line
    [(-2.6, -0.25), (0.0, -0.15), (2.4, -0.3)], [(-2.4, -0.85), (0.0, -0.75), (2.2, -0.9)],  # wrist
]
VEINS = [  # back of hand / forearm, (x, y) cm
    [(-1.4, -12.0), (-1.0, -5.0), (-0.7, -1.0), (-0.2, 2.2), (0.15, 5.0), (-0.05, 7.6)],
    [(-0.2, 2.2), (1.4, 4.4), (1.75, 7.5)],
    [(1.8, -14.0), (1.6, -6.0), (1.7, -2.0), (2.3, 1.4), (2.9, 4.2)],
    [(-2.3, -9.0), (-2.2, -3.0), (-1.75, 1.0), (-1.95, 4.8), (-1.75, 7.5)],
    [(-1.95, 4.8), (-0.4, 5.6), (0.15, 5.0)],
    [(2.3, 1.4), (1.2, 2.6), (-0.2, 2.2)],
]


def compute_attributes(obj):
    me = obj.data
    N = len(me.vertices)
    P = np.empty(N * 3)
    me.vertices.foreach_get("co", P)
    P = P.reshape(-1, 3) / CM
    Nrm = np.empty(N * 3)
    me.vertices.foreach_get("normal", Nrm)
    Nrm = Nrm.reshape(-1, 3)
    best, s, r, dz, lat, seg, _per = chain_coords(P)
    finger = best >= 0
    attrs = {k: np.zeros(N) for k in ("dorsal", "kn", "cr", "pl", "vein", "nail", "lun", "fp", "fpa", "tip", "jd")}
    # dorsal: back-of-hand side, from the normal and the local dorsal direction.
    dors = np.tile(np.array([0, 0, 1.0]), (N, 1))
    for ci, ch in enumerate(CHAINS):
        m = best == ci
        ups = np.array([list(u) for u in ch.up])
        # Fade from the hand's "up" into the digit's own dorsal direction (no colour seam).
        cs, cr_, _dz, _lat, cseg, q = _per[ci]
        lo = 0.8 if ch.name == "thumb" else -0.6
        wgt = (1 - smoothstep(0.9, 1.5, q)) * smoothstep(lo, lo + 1.6, cs)
        cand = dors * (1 - wgt)[:, None] + ups[cseg] * wgt[:, None]
        dors = np.where((wgt > 0)[:, None] & (m | ~finger)[:, None], cand, dors)
    dors /= np.linalg.norm(dors, axis=1, keepdims=True)
    dot = np.sum(Nrm * dors, axis=1)
    attrs["dorsal"] = smoothstep(-0.35, 0.35, dot)
    pal = 1.0 - attrs["dorsal"]
    jd = np.full(N, 9.0)
    cr = np.full(N, 9.0)
    kn = np.zeros(N)
    for ci, ch in enumerate(CHAINS):
        m = best == ci
        js = ch.s
        joints = js[1:3] if ch.name != "thumb" else js[1:3]
        d_j = np.stack([s - j for j in joints], 1)
        k = np.argmin(np.abs(d_j), 1)
        jd[m] = d_j[np.arange(N), k][m]
        creases = ([js[0] + (1.75 if ch.name != "little" else 1.4), js[1] - 0.07, js[1] + 0.12, js[2] + 0.03]
                   if ch.name != "thumb" else [js[1] + 0.05, js[2] - 0.05, js[2] + 0.1])
        cd = np.min(np.abs(np.stack([s - c for c in creases], 1)), 1)
        cr[m] = cd[m]
        kn[m] = np.exp(-(d_j[np.arange(N), k][m] / 0.55) ** 2)
        # Nail: ellipse in (axial, lateral) on the dorsal side of the last segment.
        centre, side, dv, up, radii, s_c = NAILS[ch.name]
        rel = P - np.array(centre)
        ax = rel @ np.array(dv)
        la = rel @ np.array(side)
        nz = rel @ np.array(up)
        e = (ax / radii[1]) ** 2 + (la / radii[0]) ** 2
        nm = (1 - smoothstep(0.82, 1.0, e)) * smoothstep(-0.35, -0.05, nz) * (dot > -0.1)
        attrs["nail"] = np.maximum(attrs["nail"], np.where(m, nm, 0.0))
        lun = np.clip((ax + radii[1]) / (2 * radii[1]), 0, 1)
        attrs["lun"] = np.where(m & (nm > 0.01), lun, attrs["lun"])
        # Fingerprint whorl centred on the pad.
        i = len(ch.d) - 1
        pad = np.array(ch.p[i] + ch.d[i] * (0.55 * ch.L[i]) - ch.up[i] * 0.6)
        dist = np.linalg.norm((P - pad) * np.array([1.0, 1.0, 1.0]), axis=1)
        tipm = m & (seg == i)
        attrs["fp"] = np.where(tipm, dist * 10.0, attrs["fp"])  # mm
        attrs["fpa"] = np.where(tipm, smoothstep(0.5, 0.8, pal) * smoothstep(ch.s[i] - 0.1, ch.s[i] + 0.35, s), attrs["fpa"])
        attrs["tip"] = np.where(m, smoothstep(ch.s[i] - 0.3, ch.s[-1], s), attrs["tip"])
    # Knuckle heads on the back of the hand.
    for n in FINGER_DEFS:
        kp = np.array(CH[n].p[0] + Vector((0, -0.2, 0.6)))
        kn = np.maximum(kn, np.exp(-(np.linalg.norm(P - kp, axis=1) / 0.9) ** 2))
    attrs["kn"] = kn * attrs["dorsal"]
    attrs["jd"] = jd
    attrs["cr"] = np.where(pal > 0.4, cr, 9.0)
    # Palm lines and wrist creases: palm side of the palm, 2D distance.
    P2 = P[:, :2]
    pl = np.full(N, 9.0)
    for poly in PALM_LINES:
        pl = np.minimum(pl, seg_dist2d(P2, poly))
    palm_region = (~finger) & (P[:, 1] > -1.3) & (pal > 0.6)
    attrs["pl"] = np.where(palm_region, pl, 9.0)
    vein = np.full(N, 9.0)
    for poly in VEINS:
        vein = np.minimum(vein, seg_dist2d(P2, poly))
    attrs["vein"] = np.where((~finger) & (attrs["dorsal"] > 0.5), vein, 9.0)
    for name, vals in attrs.items():
        at = me.attributes.get(name) or me.attributes.new(name, "FLOAT", "POINT")
        at.data.foreach_set("value", vals.astype(np.float32))
    print("[hands] attributes:", {k: round(float(np.mean(v < 0.5 if k in ('cr', 'pl', 'vein') else v)), 3) for k, v in attrs.items()})


compute_attributes(high)


# ============================================================ skin material ==
class G:
    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nodes, self.links = self.nt.nodes, self.nt.links

    def node(self, kind, **inputs):
        n = self.nodes.new(kind)
        for k, v in inputs.items():
            self.put(n.inputs[k], v)
        return n

    def put(self, sock, v):
        if isinstance(v, bpy.types.NodeSocket):
            self.links.new(v, sock)
        else:
            sock.default_value = v

    def attr(self, name):
        n = self.node("ShaderNodeAttribute")
        n.attribute_name = name
        return n.outputs["Fac"]

    def math(self, op, a, b=0.0, c=0.0, clamp=False):
        n = self.node("ShaderNodeMath")
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b, c)):
            self.put(n.inputs[i], v)
        return n.outputs[0]

    def mul(self, *xs):
        out = xs[0]
        for x in xs[1:]:
            out = self.math("MULTIPLY", out, x)
        return out

    def add(self, *xs):
        out = xs[0]
        for x in xs[1:]:
            out = self.math("ADD", out, x)
        return out

    def ss(self, lo, hi, x):  # smoothstep via map range
        n = self.node("ShaderNodeMapRange")
        n.interpolation_type = "SMOOTHSTEP"
        self.put(n.inputs["Value"], x)
        n.inputs["From Min"].default_value = lo
        n.inputs["From Max"].default_value = hi
        return n.outputs["Result"]

    def line(self, dist, width):  # 1 on the line, 0 beyond width
        return self.math("SUBTRACT", 1.0, self.ss(0.0, width, dist))

    def noise(self, scale, detail=3.0, rough=0.5, dim="3D", vec=None):
        n = self.node("ShaderNodeTexNoise")
        n.noise_dimensions = dim
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        if vec is not None:
            self.put(n.inputs["Vector"], vec)
        return n.outputs["Fac"]

    def voronoi(self, scale, feature="F1"):
        n = self.node("ShaderNodeTexVoronoi")
        n.feature = feature
        n.inputs["Scale"].default_value = scale
        return n.outputs["Distance"]

    def mixc(self, f, a, b):
        n = self.node("ShaderNodeMix")
        n.data_type = "RGBA"
        self.put(n.inputs[0], f)
        self.put(n.inputs[6], a if isinstance(a, bpy.types.NodeSocket) else (*a, 1))
        self.put(n.inputs[7], b if isinstance(b, bpy.types.NodeSocket) else (*b, 1))
        return n.outputs[2]


def skin_material():
    mat = bpy.data.materials.new("SkinProcedural")
    mat.use_nodes = True
    g = G(mat)
    bsdf = next(n for n in g.nodes if n.type == "BSDF_PRINCIPLED")
    dorsal, kn, cr, pl = g.attr("dorsal"), g.attr("kn"), g.attr("cr"), g.attr("pl")
    vein, nail, lun, fp = g.attr("vein"), g.attr("nail"), g.attr("lun"), g.attr("fp")
    fpa, tip, jd = g.attr("fpa"), g.attr("tip"), g.attr("jd")
    m_scale = 1.0 / CM  # noise scales per cm

    # ---- colour (linear) ----
    back = (0.47, 0.30, 0.22)
    palm = (0.55, 0.37, 0.30)
    col = g.mixc(dorsal, palm, back)
    mott = g.noise(0.6 * m_scale, 4.0, 0.55)
    col = g.mixc(g.mul(g.ss(0.35, 0.75, mott), 0.35), col, (0.56, 0.27, 0.21))  # redder blotches
    col = g.mixc(g.mul(g.ss(0.5, 0.2, g.noise(1.7 * m_scale, 3.0)), 0.25), col, (0.47, 0.30, 0.22))  # sallow
    col = g.mixc(g.mul(kn, 0.55), col, (0.47, 0.22, 0.17))  # knuckles
    col = g.mixc(g.mul(tip, 0.45), col, (0.66, 0.30, 0.25))  # pink fingertips
    v_line = g.line(vein, 0.45)
    col = g.mixc(g.mul(v_line, 0.14), col, (0.30, 0.31, 0.36))  # veins under the skin
    frk = g.mul(g.ss(0.05, 0.0, g.voronoi(9.0 * m_scale)), dorsal, g.ss(0.55, 0.62, g.noise(0.9 * m_scale)))
    col = g.mixc(g.mul(frk, 0.35), col, (0.33, 0.18, 0.11))  # sparse freckles
    crease_c = g.line(cr, 0.11)
    pl = g.add(pl, g.mul(g.add(g.noise(1.2 * m_scale, 2.0), -0.5), 0.16))  # wavy, never ruler-straight
    pline = g.line(pl, 0.14)
    col = g.mixc(g.mul(g.math("MAXIMUM", crease_c, pline), 0.3), col, (0.40, 0.22, 0.17))
    # Nail: pink bed, pale lunula at the base, white free edge.
    nail_col = g.mixc(g.ss(0.20, 0.12, lun), (0.56, 0.34, 0.31), (0.68, 0.52, 0.48))
    nail_col = g.mixc(g.ss(0.90, 0.96, lun), nail_col, (0.78, 0.72, 0.64))
    col = g.mixc(nail, col, nail_col)

    # ---- roughness ----
    r_skin = g.add(0.5, g.mul(g.math("SUBTRACT", 1.0, dorsal), 0.12), g.mul(g.noise(3.0 * m_scale), 0.12))
    r_skin = g.math("ADD", r_skin, g.mul(g.math("MAXIMUM", crease_c, pline), 0.15))
    r_nail = 0.3
    rough = g.add(g.mul(r_skin, g.math("SUBTRACT", 1.0, nail)), g.mul(nail, r_nail))

    # ---- height (bump) ----
    pores = g.mul(g.ss(0.0, 0.08, g.voronoi(45.0 * m_scale)), 0.25)
    fine = g.mul(g.noise(18.0 * m_scale, 2.0), 0.35)
    # Fine crosshatched skin texture on the back of the hand.
    hatch = g.voronoi(7.0 * m_scale, "DISTANCE_TO_EDGE")
    hatch = g.mul(g.ss(0.0, 0.04, hatch), 0.35, dorsal)
    # Knuckle wrinkles: bands across the finger, warped by noise.
    warp = g.mul(g.noise(2.5 * m_scale, 2.0), 4.0)
    wr = g.math("SINE", g.add(g.mul(jd, 2 * math.pi / 0.13), warp))
    wr = g.mul(g.ss(-0.2, 1.0, wr), g.math("POWER", kn, 1.5), dorsal, 0.9)
    # Fingerprint ridges.
    ridge = g.math("SINE", g.add(g.mul(fp, 2 * math.pi / 0.47), g.mul(g.noise(4.0 * m_scale), 3.0)))
    ridge = g.mul(g.ss(-0.3, 0.8, ridge), fpa, 0.5)
    # Creases cut in; veins rise.
    cut = g.mul(g.add(g.mul(g.line(cr, 0.10), 1.4), g.mul(g.line(pl, 0.12), 1.2)), -1.0)
    vh = g.mul(g.line(vein, 0.42), 0.9)
    nail_h = g.mul(nail, 0.6)
    height = g.add(pores, fine, hatch, wr, ridge, cut, vh)
    height = g.add(g.mul(height, g.math("SUBTRACT", 1.0, nail)), g.mul(nail_h, 0.3))

    bump = g.node("ShaderNodeBump")
    bump.inputs["Distance"].default_value = 0.00022
    g.put(bump.inputs["Height"], height)
    g.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    g.put(bsdf.inputs["Base Color"], col)
    g.put(bsdf.inputs["Roughness"], rough)
    emit = g.node("ShaderNodeEmission")
    return mat, g, {"color": col, "rough": rough}, bsdf, emit


skin_mat, skin_g, skin_ch, skin_bsdf, skin_emit = skin_material()
high.data.materials.append(skin_mat)

# ====================================================================== LOW ==
low = high.copy()
low.data = high.data.copy()
low.name = "HandLow"
scene.collection.objects.link(low)
for name in list(low.data.attributes.keys()):
    if name in ("dorsal", "kn", "cr", "pl", "vein", "nail", "lun", "fp", "fpa", "tip", "jd"):
        low.data.attributes.remove(low.data.attributes[name])
low.data.materials.clear()
dec = low.modifiers.new("dec", "DECIMATE")
dec.ratio = LOW_FACES / max(len(low.data.polygons) * 2, 1)
bpy.context.view_layer.objects.active = low
bpy.ops.object.select_all(action="DESELECT")
low.select_set(True)
bpy.ops.object.modifier_apply(modifier=dec.name)
bpy.ops.object.shade_smooth()
print(f"[hands] LOW faces={len(low.data.polygons)}")

low.data.uv_layers.new(name="UVMap")
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(55), island_margin=0.003, area_weight=0.0)
bpy.ops.object.mode_set(mode="OBJECT")


# ===================================================================== bake ==
def setup_gpu():
    scene.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        for kind in ("OPTIX", "CUDA", "HIP", "ONEAPI", "METAL"):
            try:
                prefs.compute_device_type = kind
            except TypeError:
                continue
            prefs.get_devices()
            gpus = [d for d in prefs.devices if d.type != "CPU"]
            if gpus:
                for d in prefs.devices:
                    d.use = d.type != "CPU"
                scene.cycles.device = "GPU"
                print(f"[hands] cycles on {kind}")
                return
    except Exception as e:  # noqa: BLE001
        print(f"[hands] gpu setup failed: {e}")
    scene.cycles.device = "CPU"


setup_gpu()
if scene.world is None:
    scene.world = bpy.data.worlds.new("BakeWorld")
scene.world.light_settings.distance = 0.012  # AO reach (1.2 cm)

bake_mat = bpy.data.materials.new("BakeTarget")
bake_mat.use_nodes = True
target = bake_mat.node_tree.nodes.new("ShaderNodeTexImage")
bake_mat.node_tree.nodes.active = target
low.data.materials.append(bake_mat)


def image(name, noncolor):
    img = bpy.data.images.new(name, TEX_RES, TEX_RES, alpha=True)
    img.colorspace_settings.name = "Non-Color" if noncolor else "sRGB"
    return img


def route(channel):
    out = next(n for n in skin_g.nodes if n.type == "OUTPUT_MATERIAL")
    if channel == "normal":
        skin_g.links.new(skin_bsdf.outputs[0], out.inputs["Surface"])
        return
    v = skin_ch[channel]
    if v.type == "VALUE":
        comb = skin_g.node("ShaderNodeCombineXYZ")
        for i in range(3):
            skin_g.links.new(v, comb.inputs[i])
        v = comb.outputs[0]
    skin_g.links.new(v, skin_emit.inputs["Color"])
    skin_g.links.new(skin_emit.outputs[0], out.inputs["Surface"])


bpy.ops.object.select_all(action="DESELECT")
high.select_set(True)
low.select_set(True)
bpy.context.view_layer.objects.active = low
baked = {}
for channel, kind, noncolor, samples in (("color", "EMIT", False, 4), ("rough", "EMIT", True, 4),
                                         ("normal", "NORMAL", True, 8), ("ao", "AO", True, 64)):
    img = image(f"bake_{channel}", noncolor)
    target.image = img
    if channel != "ao":
        route(channel)
    scene.cycles.samples = samples
    kw = dict(type=kind, margin=16, use_clear=True, use_selected_to_active=True,
              cage_extrusion=0.0025, max_ray_distance=0.006)
    if kind == "NORMAL":
        kw["normal_space"] = "TANGENT"
    bpy.ops.object.bake(**kw)
    baked[channel] = img
    print(f"[hands] baked {channel}")
route("normal")


def px(img):
    a = np.empty(TEX_RES * TEX_RES * 4, np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(-1, 4)


tex_dir = os.path.join(os.path.dirname(os.path.abspath(OUT)))
os.makedirs(tex_dir, exist_ok=True)
col = px(baked["color"])
col[:, 3] = 1.0
orm = np.ones_like(col)
orm[:, 0] = np.clip(px(baked["ao"])[:, 0] * 0.8 + 0.2, 0, 1)
orm[:, 1] = px(baked["rough"])[:, 0]
orm[:, 2] = 0.0
nrm = px(baked["normal"])
nrm[:, 3] = 1.0
final_imgs = {}
for name, data, noncolor in (("hands_basecolor", col, False), ("hands_orm", orm, True), ("hands_normal", nrm, True)):
    img = image(name, noncolor)
    img.pixels.foreach_set(data.ravel())
    img.filepath_raw = os.path.join(tex_dir, name + ".png")
    img.file_format = "PNG"
    img.save()
    final_imgs[name] = img


def gltf_output_group():
    grp = bpy.data.node_groups.get("glTF Material Output")
    if grp is None:
        grp = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        grp.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    return grp


def final_material():
    mat = bpy.data.materials.new("HandSkin")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = final_imgs["hands_basecolor"]
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    to = nt.nodes.new("ShaderNodeTexImage")
    to.image = final_imgs["hands_orm"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(to.outputs["Color"], sep.inputs[0])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    occ = nt.nodes.new("ShaderNodeGroup")
    occ.node_tree = gltf_output_group()
    nt.links.new(sep.outputs["Red"], occ.inputs["Occlusion"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = final_imgs["hands_normal"]
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    # Preview only (the glTF exporter ignores it): subsurface skin.
    try:
        bsdf.inputs["Subsurface Weight"].default_value = 0.35
        bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.35, 0.2)
        bsdf.inputs["Subsurface Scale"].default_value = 0.0015
    except KeyError:
        pass
    return mat


low.data.materials.clear()
low.data.materials.append(final_material())
bpy.data.objects.remove(high)

# ================================================================= armature ==
FINGER_BONES = {n: [f"{n}_01", f"{n}_02", f"{n}_03"] for n in FINGER_DEFS}
FINGER_BONES["thumb"] = ["thumb_01", "thumb_02", "thumb_03"]
HAND_TIP = CH["middle"].p[0]

arm_data = bpy.data.armatures.new("HandsRig")
rig = bpy.data.objects.new("HandsRig", arm_data)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")


def mirror(v, sx):
    return Vector((v.x * sx, v.y, v.z))


for side, sx in (("L", 1.0), ("R", -1.0)):
    def bone(name, head, tail, up, parent=None):
        eb = arm_data.edit_bones.new(f"{name}.{side}")
        eb.head = mirror(Vector(head), sx) * CM
        eb.tail = mirror(Vector(tail), sx) * CM
        eb.align_roll(mirror(Vector(up), sx))
        if parent:
            eb.parent = arm_data.edit_bones[f"{parent}.{side}"]
        return eb

    bone("forearm", (0, ELBOW_Y, 0), (0, 0, 0), (0, 0, 1))
    bone("hand", (0, 0, 0), HAND_TIP, (0, 0, 1), "forearm")
    for ch in CHAINS:
        names = FINGER_BONES[ch.name]
        for i in range(3):
            bone(names[i], ch.p[i], ch.p[i + 1], ch.up[i], names[i - 1] if i else "hand")
bpy.ops.object.mode_set(mode="OBJECT")


# ================================================================== weights ==
def skin_weights(obj):
    me = obj.data
    N = len(me.vertices)
    P = np.empty(N * 3)
    me.vertices.foreach_get("co", P)
    P = P.reshape(-1, 3) / CM
    W = {}
    w_hand = smoothstep(-2.2, 0.6, P[:, 1])
    W["forearm"] = 1.0 - w_hand
    _b, _s, _r, _dz, _lat, _seg, per = chain_coords(P)
    digit_total = np.zeros(N)
    digit_w = []
    for ci, ch in enumerate(CHAINS):
        cs, cr, cdz, clat, cseg, q = per[ci]
        hw = ch.hw(np.clip(cs, 0, ch.s[-1]))
        member = 1.0 - smoothstep(1.05, 1.55, cr / hw)
        if ch.name == "thumb":
            # The thumb metacarpal carries the thenar pad with it, fading into the palm.
            gate = smoothstep(0.3, 1.8, cs)
            member = 1.0 - smoothstep(1.1, 2.2, cr / hw)
        else:
            gate = smoothstep(-0.9, 0.35, cs)
        w = member * gate * w_hand
        digit_w.append((ch, cs, w))
        digit_total += w
    scale = np.where(digit_total > 1.0, 1.0 / np.maximum(digit_total, 1e-6), 1.0)
    W["hand"] = w_hand * 0.0
    for ch, cs, w in digit_w:
        w = w * scale
        js = ch.s
        b1 = smoothstep(js[1] - 0.4, js[1] + 0.35, cs)
        b2 = smoothstep(js[2] - 0.3, js[2] + 0.3, cs)
        names = FINGER_BONES[ch.name]
        W[names[0]] = w * (1 - b1)
        W[names[1]] = w * (b1 - b2 * b1)
        W[names[2]] = w * b2 * b1
    used = W["forearm"] + sum(W[n] for ns in FINGER_BONES.values() for n in ns)
    W["hand"] = np.clip(1.0 - used, 0.0, 1.0)
    return W


def assign_weights(obj, W, side):
    for name, w in W.items():
        vg = obj.vertex_groups.new(name=f"{name}.{side}")
        idx = np.nonzero(w > 0.002)[0]
        for i in idx:
            vg.add([int(i)], float(w[i]), "REPLACE")


W = skin_weights(low)
assign_weights(low, W, "L")
# Smooth the weights a little to remove any seam between regions.
bpy.context.view_layer.objects.active = low
bpy.ops.object.select_all(action="DESELECT")
low.select_set(True)
bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
try:
    bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.5, repeat=3)
    bpy.ops.object.vertex_group_normalize_all(lock_active=False)
except RuntimeError as e:
    print("[hands] weight smoothing skipped:", e)
bpy.ops.object.mode_set(mode="OBJECT")

# Mirror for the right hand (same UVs, so both hands share the textures).
right = low.copy()
right.data = low.data.copy()
scene.collection.objects.link(right)
bm = bmesh.new()
bm.from_mesh(right.data)
for v in bm.verts:
    v.co.x = -v.co.x
bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
bm.to_mesh(right.data)
bm.free()
for vg in right.vertex_groups:
    vg.name = vg.name.replace(".L", ".R")
bpy.ops.object.select_all(action="DESELECT")
low.select_set(True)
right.select_set(True)
bpy.context.view_layer.objects.active = low
bpy.ops.object.join()
hands = bpy.context.active_object
hands.name = "Hands"
bpy.ops.object.shade_smooth()
hands.parent = rig
mod = hands.modifiers.new("Armature", "ARMATURE")
mod.object = rig
print(f"[hands] final faces={len(hands.data.polygons)} groups={len(hands.vertex_groups)}")

# ================================================================== preview ==
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    rig.rotation_mode = "XYZ"

    def pose(curl_deg, spread=0.0, side_turn=0.0):
        for pb in rig.pose.bones:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = (0, 0, 0)
        for side, sx in (("L", 1), ("R", -1)):
            for n, ns in FINGER_BONES.items():
                for i, b in enumerate(ns):
                    pb = rig.pose.bones[f"{b}.{side}"]
                    pb.rotation_euler = (-math.radians(curl_deg * (0.6 if n == "thumb" else 1.0)), 0, 0)
            pb = rig.pose.bones[f"forearm.{side}"]
            pb.rotation_euler = (0, side_turn * sx, 0)

    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.lens = 45
    cam.data.clip_start = 0.01
    world = scene.world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.05, 0.055, 0.07, 1)
    bg.inputs["Strength"].default_value = 1.0

    def light(name, energy, loc, size, color=(1, 1, 1)):
        o = bpy.data.objects.new(name, bpy.data.lights.new(name, "AREA"))
        o.data.energy = energy
        o.data.color = color
        o.data.size = size
        o.location = loc
        o.rotation_euler = (Vector((0, 0.05, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(o)

    light("Key", 5, (-0.5, -0.4, 0.7), 0.5, (1.0, 0.95, 0.9))
    light("Rim", 4, (0.5, 0.6, 0.3), 0.4, (0.75, 0.85, 1.0))
    light("Fill", 1.5, (0.6, -0.5, -0.3), 0.8)
    scene.cycles.samples = 96
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 960
    vts = [i.identifier for i in bpy.types.ColorManagedViewSettings.bl_rna.properties["view_transform"].enum_items]
    scene.view_settings.view_transform = "AgX" if "AgX" in vts else "Standard"
    # Spread the two hands apart for the shots.
    rig.pose.bones["forearm.L"].location = (0, 0, 0)
    shots = [
        ("back", (0.0, -0.02, 0.42), (0.0, 0.05, 0.0), 8),
        ("palm", (0.0, -0.02, -0.42), (0.0, 0.05, 0.0), 8),
        ("side", (0.42, 0.02, 0.06), (0.0, 0.06, 0.0), 8),
        ("curl", (0.12, -0.12, 0.38), (0.0, 0.06, 0.0), 45),
        ("close_back", (0.03, 0.06, 0.16), (0.0, 0.085, 0.0), 8),
        ("close_palm", (0.03, 0.05, -0.17), (0.0, 0.07, -0.005), 8),
    ]
    for label, loc, tgt, curl in shots:
        pose(curl)
        # Only the left hand in shot: hide the right by moving it away via its forearm bone.
        rig.pose.bones["forearm.R"].location = (0, 0, 5.0)
        cam.location = loc
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(PREVIEW, f"hand_{label}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[hands] rendered {label}")
    pose(0)
    rig.pose.bones["forearm.R"].location = (0, 0, 0)

# =================================================================== export ==
for pb in rig.pose.bones:
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = (1, 0, 0, 0)
    pb.location = (0, 0, 0)
os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
hands.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=OUT, export_format="GLB", use_selection=True, export_animations=False,
    export_skins=True, export_yup=True, export_apply=False, export_tangents=True)
if PREVIEW:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(PREVIEW, "hands.blend"))
print(f"[hands] exported {OUT}")
