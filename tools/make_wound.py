"""The wound where the guts hang out of the bound god: raw flesh that closes
every gap between his skin and the guts. A ball of RADIUS metres is rolled over
skin and guts; wherever it does not fit in, flesh fills the space.
Writes worlds/monster/wound/wound.glb and wound.bin (where nothing grows any more).
    python tools/make_wound.py   (numpy, scipy)"""
import json
import os
import struct

import numpy as np
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "worlds", "monster")
CELL = 0.5
RADIUS = 17.0
LOW, HIGH = np.array([-62.0, -4.0, 48.0]), np.array([50.0, 74.0, 128.0])


def read(path, only=""):
    b = open(path, "rb").read()
    n = struct.unpack("<I", b[12:16])[0]
    g = json.loads(b[20:20 + n])
    data = b[28 + n:]

    def get(i):
        a = g["accessors"][i]
        v = g["bufferViews"][a["bufferView"]]
        t = {5126: "f4", 5125: "u4", 5123: "u2"}[a["componentType"]]
        c = {"SCALAR": 1, "VEC3": 3}[a["type"]]
        x = np.frombuffer(data, "<" + t, a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0))
        return x.reshape(-1, c) if c > 1 else x

    for node in g["nodes"]:
        if "mesh" not in node or not node["name"].startswith(only):
            continue
        assert not {"matrix", "rotation", "scale", "translation"} & set(node), node["name"]
        for p in g["meshes"][node["mesh"]]["primitives"]:
            yield node["name"], get(p["attributes"]["POSITION"]), get(p["indices"]).astype(int).reshape(-1, 3)


def fill(grid, v, tri):
    """Marks the cells the triangles run through."""
    q = v[tri]
    mid = q.mean(1)
    q = q[((mid > LOW - 4) & (mid < HIGH + 4)).all(1)]
    size = np.linalg.norm(q - np.roll(q, 1, 1), axis=2).max(1)
    n = np.clip(np.ceil(size / (CELL * 0.7)).astype(int), 1, 40)
    for k in np.unique(n):
        t = q[n == k]
        for i in range(k + 1):
            for j in range(k + 1 - i):
                p = (t[:, 0] * i + t[:, 1] * j + t[:, 2] * (k - i - j)) / k
                c = np.floor((p - LOW) / CELL).astype(int)
                c = c[((c >= 0) & (c < grid.shape)).all(1)]
                grid[tuple(c.T)] = True


def smooth_noise(shape, size, rng):
    x = nd.gaussian_filter(rng.normal(size=shape), np.array(size) / CELL, mode="wrap")
    return (x / x.std()).astype("f4")


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def surface(f):
    """Surface nets: one vertex per cell that the surface f = 0 runs through."""
    s = f > 0
    corner = np.stack(np.meshgrid([0, 1], [0, 1], [0, 1], indexing="ij"), -1).reshape(-1, 3)
    shape = np.array(f.shape) - 1
    inside = np.stack([s[c[0]:c[0] + shape[0], c[1]:c[1] + shape[1], c[2]:c[2] + shape[2]] for c in corner], -1)
    on = inside.any(-1) & ~inside.all(-1)
    cells = np.argwhere(on)
    val = np.stack([f[tuple((cells + c).T)] for c in corner], -1)
    total, many = np.zeros((len(cells), 3)), np.zeros(len(cells))
    for a in range(8):
        for b in range(a + 1, 8):
            if np.abs(corner[a] - corner[b]).sum() != 1:
                continue
            cut = (val[:, a] > 0) != (val[:, b] > 0)
            t = np.where(cut, val[:, a] / np.where(cut, val[:, a] - val[:, b], 1), 0)
            total += np.where(cut[:, None], corner[a] + (corner[b] - corner[a]) * t[:, None], 0)
            many += cut
    place = total / many[:, None] + cells
    number = np.full(shape, -1)
    number[on] = np.arange(len(cells))
    tris = []
    for axis in range(3):
        u, w = (axis + 1) % 3, (axis + 2) % 3
        near = [slice(1, -1)] * 3
        near[axis] = slice(0, -1)
        far = list(near)
        far[axis] = slice(1, None)
        a, b = s[tuple(near)], s[tuple(far)]
        e = np.argwhere(a != b)
        e[:, u] += 1
        e[:, w] += 1
        out = s[tuple(e.T)]
        quad = []
        for du, dw in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
            c = e.copy()
            c[:, u] += du
            c[:, w] += dw
            quad.append(number[tuple(c.T)])
        quad = np.stack(quad, 1)
        quad[~out] = quad[~out][:, ::-1]
        quad = quad[(quad >= 0).all(1)]
        tris += [quad[:, [0, 1, 2]], quad[:, [0, 2, 3]]]
    return place, np.concatenate(tris)


def main():
    rng = np.random.default_rng(33)
    shape = np.ceil((HIGH - LOW) / CELL).astype(int)
    skin, guts = np.zeros(shape, bool), np.zeros(shape, bool)
    for file, grid, names in (("koerper", skin, ""), ("innereien_ketten", guts, "Innereien")):
        for name, v, tri in read(os.path.join(ROOT, "giant", "model", file + ".glb"), names):
            fill(grid, v, tri)
    both = skin | guts
    pad = int(RADIUS / CELL) + 3
    far = np.pad(nd.distance_transform_edt(~both) * CELL, pad, mode="linear_ramp", end_values=RADIUS * 2)
    near = nd.distance_transform_edt(far <= RADIUS) * CELL - RADIUS # > 0: flesh
    closed = near[pad:-pad, pad:-pad, pad:-pad]
    closed = nd.gaussian_filter(closed, 0.8)
    solid = nd.distance_transform_edt(~both) * CELL
    place = [LOW[i] + CELL * (np.arange(shape[i]) + 0.5).reshape([-1 if k == i else 1 for k in range(3)]) for i in range(3)]
    x, y, z = np.broadcast_arrays(*place)
    # The open wound: where the flesh's face is well away from skin and guts.
    region = (x > -46) & (x < 32) & (y > 3) & (y < 60) & (z > 58) & (z < 116)
    face = np.abs(closed) < CELL
    open_ = face & (solid > 2.2) & region
    label, n = nd.label(nd.binary_dilation(open_, iterations=2))
    sizes = np.bincount(label[open_], minlength=n + 1)
    print("open places (m2):", sorted((sizes[1:] * CELL * CELL / 2).astype(int))[::-1][:12])
    for i in np.argsort(sizes)[::-1][:5]:
        if sizes[i] > 100:
            w = np.argwhere(open_ & (label == i)) * CELL + LOW
            print("  ", (sizes[i] * CELL * CELL / 2).astype(int), w.min(0).round(), w.max(0).round(), w.mean(0).round())
    keep = (label == np.argmax(sizes)) & open_ # the others lie inside him
    away = nd.distance_transform_edt(~keep) * CELL
    lumps = smooth_noise(shape, 2.4, rng)
    ragged = smooth_noise(shape, 1.3, rng)
    # Muscle: ridges that run down the wound, thick ones and thin ones on them.
    cords = smooth_noise(shape, (1.3, 6.0, 1.3), rng)
    thin = smooth_noise(shape, (0.6, 3.5, 0.6), rng)
    muscle = 0.9 - 1.5 * np.abs(cords).clip(0, 1.2) - 0.45 * np.abs(thin).clip(0, 1.2)
    # Over the rim it creeps a little way onto the skin, in tongues; further out
    # it sinks below it.
    rim = step(0.5, 5.5, away + (1.5 * ragged + 0.8 * lumps) * step(0, 4, away))
    deep = np.where(away > 14, 9.0, -0.55 + 3.2 * rim)
    f = closed - deep + (1 - rim) * (0.35 * lumps + 0.12 * ragged + muscle * (0.45 + 0.55 * step(4, 0, away)) + 0.3)
    f = np.where(away > 12, np.minimum(f, -1), f).astype("f4")
    f[[0, -1]] = f[:, [0, -1]] = f[:, :, [0, -1]] = -1
    v, tri = surface(f)
    # Only the skin of the flesh, not what lies deep inside him.
    inner = nd.map_coordinates(closed, v.T + 0.5, order=1)
    tri = tri[(inner[tri] < 4.5).any(1)]
    c = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]]])
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    _, part = connected_components(coo_matrix((np.ones(len(c)), c.T), (len(v), len(v))))
    count = np.bincount(part[tri[:, 0]])
    tri = tri[count[part[tri[:, 0]]] > 400]
    used = np.unique(tri)
    new = np.full(len(v), -1)
    new[used] = np.arange(len(used))
    v, tri = v[used], new[tri]
    at = v.copy()
    v = (v + 0.5) * CELL + LOW
    n = np.zeros_like(v)
    flat = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]])
    for k in range(3):
        np.add.at(n, tri[:, k], flat)
    grad = np.stack([nd.map_coordinates(np.gradient(f, axis=i), at.T, order=1) for i in range(3)], 1)
    if (n * grad).sum() > 0: # outward is where f falls
        tri = tri[:, ::-1]
        n = -n
    n /= np.linalg.norm(n, axis=1)[:, None] + 1e-9
    # colour: r how far onto the rim, g hollow (blood gathers), b lump
    hollow = nd.gaussian_filter(f, 1.4 / CELL) - f
    col = np.stack([nd.map_coordinates(rim, at.T, order=1), 0.5 + 0.8 * nd.map_coordinates(hollow, at.T, order=1),
                    0.5 + 0.2 * nd.map_coordinates(lumps, at.T, order=1), np.ones(len(v))], 1).clip(0, 1)
    print("flesh:", len(v), "points,", len(tri), "triangles", v.min(0).round(), v.max(0).round())
    write(os.path.join(ROOT, "wound", "wound.glb"), v, n, col, tri)
    # Nothing grows inside the flesh or right before it.
    bare = (nd.distance_transform_edt(~((f > 0) & (away < 9))) * CELL < 4.5) & (away < 7.5 + ragged)
    coarse = bare[::3, ::3, ::3]
    with open(os.path.join(ROOT, "wound", "wound.bin"), "wb") as o:
        o.write(struct.pack("<4f3i", *LOW, CELL * 3, *coarse.shape))
        o.write(coarse.astype("u1").tobytes())


def write(path, v, n, col, tri):
    parts = [v.astype("<f4"), n.astype("<f4"), (col * 255).round().astype("u1"), tri.astype("<u4").ravel()]
    views, accs, at = [], [], 0
    for x, kind, t in zip(parts, ("VEC3", "VEC3", "VEC4", "SCALAR"), (5126, 5126, 5121, 5125)):
        views.append({"buffer": 0, "byteOffset": at, "byteLength": x.nbytes})
        accs.append({"bufferView": len(views) - 1, "componentType": t, "count": len(x), "type": kind})
        at += x.nbytes
    accs[0].update(min=parts[0].min(0).tolist(), max=parts[0].max(0).tolist())
    accs[2]["normalized"] = True
    g = {"asset": {"version": "2.0", "generator": "make_wound.py"}, "scene": 0, "scenes": [{"nodes": [0]}],
         "nodes": [{"name": "Wound-col", "mesh": 0}],
         "meshes": [{"name": "Wound", "primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "COLOR_0": 2}, "indices": 3}]}],
         "buffers": [{"byteLength": at}], "bufferViews": views, "accessors": accs}
    j = json.dumps(g).encode()
    j += b" " * (-len(j) % 4)
    body = b"".join(x.tobytes() for x in parts)
    with open(path, "wb") as o:
        o.write(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(body)))
        o.write(struct.pack("<I4s", len(j), b"JSON") + j + struct.pack("<I4s", len(body), b"BIN\0") + body)


if __name__ == "__main__":
    main()
