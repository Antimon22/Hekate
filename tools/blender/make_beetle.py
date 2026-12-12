"""Procedural rigged beetle for Shadowfeel: mesh + armature + animations -> GLB.

Run (no Blender UI needed):
  blender -b --factory-startup --python tools/blender/make_beetle.py -- <out.glb> [preview_dir|-] [length_m] [tex_res]

Textures: procedural Cycles shaders (beetle_materials.py) baked into a shared 2K atlas:
basecolor (+wing alpha), ORM (occlusion/roughness/metallic) and a tangent normal map, embedded in the GLB.

A stag-style ground beetle with a dark metallic shell. Faces -Y in Blender (glTF/Godot: +Z), left = +X.
Default body length 0.08 m (scale the node in Godot if you want it bigger).
Every insect part is rigid, so each vertex is weighted 1.0 to exactly one bone.

Bones: root > body > {abdomen, head > {mandible.*, antenna1.* > antenna2.*},
       elytron.*, wing.*, femur.<leg> > tibia.<leg> > tarsus.<leg>}   legs: front/mid/hind .L/.R
Animations (in place): idle, walk (tripod gait), fly (shell open, wings flapping), open_shell (pose).
"""
import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Quaternion
from mathutils.geometry import intersect_point_line

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("beetle.glb")
PREVIEW = argv[1] if len(argv) > 1 and argv[1] != "-" else None
S = float(argv[2]) if len(argv) > 2 else 0.08  # metres per unit of body length
TEX_RES = int(argv[3]) if len(argv) > 3 else 2048
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import beetle_materials as bm_tex  # noqa: E402

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30


def P(x, y, z):
    return Vector((x * S, y * S, z * S))


# ---------------------------------------------------------------- joints ----
# Designed in "body lengths" (nose of mandibles ~ -0.72, tail ~ +0.45), z up.
J = {
    "root": (0, 0, 0), "root_tip": (0, -0.2, 0),
    "body": (0, 0.12, 0.20), "body_tip": (0, -0.20, 0.20),
    "abd": (0, -0.08, 0.19), "abd_tip": (0, 0.42, 0.17),
    "head": (0, -0.33, 0.21), "head_tip": (0, -0.52, 0.21),
}
LEGS = {  # hip, knee, ankle, toe (left side; mirrored for right)
    "front": ((0.09, -0.27, 0.14), (0.28, -0.40, 0.25), (0.38, -0.54, 0.025), (0.42, -0.64, 0.008)),
    "mid": ((0.11, -0.11, 0.13), (0.35, -0.13, 0.25), (0.52, -0.10, 0.025), (0.62, -0.05, 0.008)),
    "hind": ((0.12, 0.02, 0.13), (0.33, 0.16, 0.23), (0.46, 0.40, 0.025), (0.50, 0.52, 0.008)),
}
for side, s in (("L", 1), ("R", -1)):
    def m(p):
        return (s * p[0], p[1], p[2])
    J[f"mand.{side}"] = m((0.06, -0.52, 0.17))
    J[f"mand_tip.{side}"] = m((0.035, -0.71, 0.19))
    J[f"ant0.{side}"] = m((0.08, -0.50, 0.235))
    J[f"ant1.{side}"] = m((0.17, -0.58, 0.30))
    J[f"ant2.{side}"] = m((0.27, -0.69, 0.33))
    J[f"ely.{side}"] = m((0.03, -0.16, 0.27))
    J[f"ely_tip.{side}"] = m((0.11, 0.42, 0.22))
    J[f"wing.{side}"] = m((0.035, -0.12, 0.245))
    J[f"wing_tip.{side}"] = m((0.10, 0.38, 0.245))
    for leg, pts in LEGS.items():
        for jn, p in zip(("hip", "knee", "ankle", "toe"), pts):
            J[f"{leg}_{jn}.{side}"] = m(p)

BONES = [  # name, head joint, tail joint, parent
    ("root", "root", "root_tip", None),
    ("body", "body", "body_tip", "root"),
    ("abdomen", "abd", "abd_tip", "body"),
    ("head", "head", "head_tip", "body"),
]
for s in ("L", "R"):
    BONES += [
        (f"mandible.{s}", f"mand.{s}", f"mand_tip.{s}", "head"),
        (f"antenna1.{s}", f"ant0.{s}", f"ant1.{s}", "head"),
        (f"antenna2.{s}", f"ant1.{s}", f"ant2.{s}", f"antenna1.{s}"),
        (f"elytron.{s}", f"ely.{s}", f"ely_tip.{s}", "body"),
        (f"wing.{s}", f"wing.{s}", f"wing_tip.{s}", "body"),
    ]
    for leg in LEGS:
        BONES += [
            (f"femur.{leg}.{s}", f"{leg}_hip.{s}", f"{leg}_knee.{s}", "body"),
            (f"tibia.{leg}.{s}", f"{leg}_knee.{s}", f"{leg}_ankle.{s}", f"femur.{leg}.{s}"),
            (f"tarsus.{leg}.{s}", f"{leg}_ankle.{s}", f"{leg}_toe.{s}", f"tibia.{leg}.{s}"),
        ]
SEG = {name: (P(*J[h]), P(*J[t])) for name, h, t, _ in BONES}

# ------------------------------------------------------------- materials ----
BAKE = bm_tex.make_bake_materials(S)
MAT = {part: entry[0] for part, entry in BAKE.items()}

# ------------------------------------------------------------------ parts ----
PARTS = []  # (object, candidate bones)


def finish(o, mat, bones, smooth=True):
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.ops.object.convert(target="MESH")  # bake modifiers (skin, subsurf, solidify)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for poly in o.data.polygons:
        poly.use_smooth = smooth
    o.data.materials.clear()
    o.data.materials.append(mat)
    PARTS.append((o, bones))
    return o


def ellipsoid(name, c, r, mat, bones, segs=28, rings=18, cut_below=None, thick=None, boxy=1.0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=1.0)
    o = bpy.context.active_object
    o.name = name
    if boxy != 1.0:  # superellipsoid: squarer silhouette from above
        for v in o.data.vertices:
            v.co.x = math.copysign(abs(v.co.x) ** boxy, v.co.x)
            v.co.y = math.copysign(abs(v.co.y) ** boxy, v.co.y)
    o.scale = Vector(r) * S
    o.location = P(*c)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if cut_below is not None:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < cut_below * S], context="VERTS")
        bm.to_mesh(o.data)
        bm.free()
    if thick:
        sol = o.modifiers.new("Solid", "SOLIDIFY")
        sol.thickness = thick * S
        sol.offset = -1
    return finish(o, mat, bones)


def chain(name, pts, radii, mat, bones, levels=1, edges=None):
    """Tube (or branching tree, via edges) through points using the skin modifier."""
    me = bpy.data.meshes.new(name)
    edges = edges or [(i, i + 1) for i in range(len(pts) - 1)]
    me.from_pydata([P(*p) for p in pts], edges, [])
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    sk = o.modifiers.new("Skin", "SKIN")
    sk.use_smooth_shade = True
    for i, r in enumerate(radii):
        rx, ry = r if isinstance(r, tuple) else (r, r)
        o.data.skin_vertices[0].data[i].radius = (rx * S, ry * S)
    o.data.skin_vertices[0].data[0].use_root = True
    sub = o.modifiers.new("Sub", "SUBSURF")
    sub.levels = sub.render_levels = levels
    return finish(o, mat, bones)


def beads(a, b, n, r0, r1, pinch=0.55):
    """n segments from a to b: alternating swollen / pinched points (segmented antennae, tarsi)."""
    a, b = Vector(a), Vector(b)
    pts, radii = [], []
    for i in range(1, 2 * n + 1):
        t = i / (2 * n)
        r = r0 + (r1 - r0) * t
        pts.append(tuple(a.lerp(b, t)))
        radii.append(r if i % 2 else r * pinch)
    return pts, radii


def flat(name, pts, mat, bones):
    me = bpy.data.meshes.new(name)
    me.from_pydata([P(*p) for p in pts], [], [list(range(len(pts)))])
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    sub = o.modifiers.new("Sub", "SUBSURF")
    sub.levels = sub.render_levels = 3
    return finish(o, mat, bones, smooth=True)


# Core body
ellipsoid("Pronotum", (0, -0.25, 0.215), (0.20, 0.12, 0.095), MAT["pronotum"], ["body"], 40, 24, boxy=0.75)
ellipsoid("Abdomen", (0, 0.13, 0.17), (0.175, 0.30, 0.085), MAT["abdomen"], ["abdomen"], 32, 20)
ellipsoid("Head", (0, -0.43, 0.20), (0.135, 0.105, 0.08), MAT["head"], ["head"], 32, 20)
ellipsoid("Clypeus", (0, -0.51, 0.18), (0.075, 0.05, 0.04), MAT["head"], ["head"], 16, 10)

for side, s in (("L", 1), ("R", -1)):
    ellipsoid(f"Eye.{side}", (s * 0.12, -0.47, 0.215), (0.035, 0.04, 0.035), MAT["eye"], ["head"], 18, 12)
    ellipsoid(f"Elytron.{side}", (s * 0.098, 0.11, 0.19), (0.112, 0.34, 0.12), MAT["elytra"],
              [f"elytron.{side}"], 36, 28, cut_below=0.18, thick=0.012, boxy=0.7)
    chain(f"Mandible.{side}",
          [(s * 0.06, -0.50, 0.17), (s * 0.10, -0.59, 0.18), (s * 0.085, -0.67, 0.19), (s * 0.035, -0.72, 0.195),
           (s * 0.085, -0.62, 0.185), (s * 0.06, -0.625, 0.185)],  # inner tooth branch
          [(0.032, 0.024), (0.025, 0.018), (0.017, 0.013), 0.005, 0.01, 0.003], MAT["mandible"],
          [f"mandible.{side}"], edges=[(0, 1), (1, 2), (2, 3), (1, 4), (4, 5)])
    # Elbowed antenna: long scape, beaded funicle, lamellate club.
    a0, a1, a2 = Vector(J[f"ant0.{side}"]), Vector(J[f"ant1.{side}"]), Vector(J[f"ant2.{side}"])
    club0 = a1.lerp(a2, 0.62)
    f_pts, f_r = beads(a1, club0, 6, 0.008, 0.007)
    c_pts, c_r = beads(club0, a2, 3, 0.013, 0.02, pinch=0.4)
    chain(f"Antenna.{side}", [tuple(a0), tuple(a0.lerp(a1, 0.5)), tuple(a1)] + f_pts + c_pts,
          [0.012, 0.009, 0.008] + f_r + [(r * 0.55, r) for r in c_r], MAT["leg"],
          [f"antenna1.{side}", f"antenna2.{side}"])
    flat(f"Wing.{side}",
         [(s * 0.035, -0.12, 0.245), (s * 0.13, -0.06, 0.245), (s * 0.19, 0.16, 0.245),
          (s * 0.17, 0.42, 0.245), (s * 0.09, 0.47, 0.245), (s * 0.04, 0.14, 0.245)],
         MAT["wing"], [f"wing.{side}"])
    for leg in LEGS:
        hip, knee, ankle, toe = (Vector(J[f"{leg}_{j}.{side}"]) for j in ("hip", "knee", "ankle", "toe"))
        t_pts, t_r = beads(ankle, toe, 5, 0.012, 0.008, pinch=0.6)
        fwd = (toe - ankle).normalized()
        lat = fwd.cross(Vector((0, 0, 1))).normalized()
        claws = [tuple(toe + fwd * 0.03 + lat * k * 0.012 + Vector((0, 0, -0.004))) for k in (1, -1)]
        pts = [tuple(hip), tuple(hip.lerp(knee, 0.5)), tuple(knee), tuple(knee.lerp(ankle, 0.5)),
               tuple(ankle)] + t_pts + claws
        radii = [0.03, 0.037, 0.022, 0.02, 0.016] + t_r + [0.0025, 0.0025]
        n = len(pts)
        edges = [(i, i + 1) for i in range(n - 3)] + [(n - 3, n - 2), (n - 3, n - 1)]
        chain(f"Leg.{leg}.{side}", pts, radii, MAT["leg"],
              [f"femur.{leg}.{side}", f"tibia.{leg}.{side}", f"tarsus.{leg}.{side}"], edges=edges)

# Rigid weights: each vertex -> nearest candidate bone segment.
for o, bones in PARTS:
    groups = {b: o.vertex_groups.new(name=b) for b in bones}
    for v in o.data.vertices:
        best, bd = bones[0], 1e9
        for b in bones:
            a, t = SEG[b]
            cp, f = intersect_point_line(v.co, a, t)
            cp = a if f < 0 else t if f > 1 else cp
            d = (v.co - cp).length
            if d < bd:
                best, bd = b, d
        groups[best].add([v.index], 1.0, "REPLACE")

bpy.ops.object.select_all(action="DESELECT")
for o, _ in PARTS:
    o.select_set(True)
bpy.context.view_layer.objects.active = PARTS[0][0]
bpy.ops.object.join()
body = bpy.context.active_object
body.name = "Beetle"
print(f"[beetle] verts={len(body.data.vertices)} tris~{sum(len(p.vertices) - 2 for p in body.data.polygons)}")

# ------------------------------------------------------------ texturing ----
# Bake the procedural part shaders into one atlas, then swap to two image-only materials.
import tempfile  # noqa: E402
wing_slots = {i for i, m in enumerate(body.data.materials) if m == MAT["wing"]}
is_wing = [p.material_index in wing_slots for p in body.data.polygons]
tex_dir = os.path.join(PREVIEW, "textures") if PREVIEW else tempfile.mkdtemp(prefix="beetle_tex_")
imgs = bm_tex.bake(body, BAKE, TEX_RES, tex_dir, S)
body.data.materials.clear()
body.data.materials.append(bm_tex.final_material("Beetle", imgs))
body.data.materials.append(bm_tex.final_material("BeetleWing", imgs, alpha=True))
for p, w in zip(body.data.polygons, is_wing):
    p.material_index = 1 if w else 0

# -------------------------------------------------------------- armature ----
arm_data = bpy.data.armatures.new("BeetleSkeleton")
rig = bpy.data.objects.new("BeetleSkeleton", arm_data)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for name, h, t, parent in BONES:
    eb = arm_data.edit_bones.new(name)
    eb.head, eb.tail = SEG[name]
    eb.align_roll(Vector((0, 0, 1)) if abs(eb.vector.normalized().z) < 0.9 else Vector((0, -1, 0)))
    if parent:
        eb.parent = arm_data.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")

body.parent = rig
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = rig

# ------------------------------------------------------------- animation ----
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
for pb in rig.pose.bones:
    pb.rotation_mode = "QUATERNION"


def local_q(bone, axis, angle):
    rest = rig.data.bones[bone].matrix_local.to_3x3()
    return Quaternion((rest.inverted() @ axis).normalized(), angle)


def apply_pose(frame, rots, body_off=(0, 0, 0)):
    """rots: bone -> [(world axis, angle)], applied right-to-left (last entry first)."""
    for pb in rig.pose.bones:
        q = Quaternion()
        for axis, ang in rots.get(pb.name, []):
            q = q @ local_q(pb.name, axis, ang)
        pb.rotation_quaternion = q
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        if pb.name == "body":
            rest = rig.data.bones["body"].matrix_local.to_3x3()
            pb.location = rest.inverted() @ (Vector(body_off) * S)
            pb.keyframe_insert("location", frame=frame)


SIDES = (("L", 1), ("R", -1))


def leg_pose(rots, leg, side, s, sweep, lift, curl=0.0):
    """sweep>0 moves the foot backward, lift>0 raises the leg, curl folds tibia/tarsus under."""
    rots[f"femur.{leg}.{side}"] = [(Z, s * sweep), (Y, -s * lift)]
    rots[f"tibia.{leg}.{side}"] = [(Y, -s * curl)]
    rots[f"tarsus.{leg}.{side}"] = [(Y, -s * curl * 0.6)]


def antennae(rots, a, amt=0.15):
    for side, s in SIDES:
        rots[f"antenna1.{side}"] = [(Z, s * amt * math.sin(a + s)), (X, 0.1 * amt * math.sin(2 * a))]
        rots[f"antenna2.{side}"] = [(X, amt * math.sin(a * 2 + s))]


actions = {}


def record(name, length, pose_fn, step=1):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    rig.animation_data_create()
    rig.animation_data.action = act
    for fr in range(0, length + 1, step):
        rots, off = pose_fn(fr / length)
        apply_pose(fr, rots, off)
    actions[name] = (act, length)


def idle(u):
    a = 2 * math.pi * u
    rots = {}
    antennae(rots, a, 0.18)
    rots["abdomen"] = [(X, 0.03 * math.sin(a * 2))]  # breathing pulse
    rots["head"] = [(Z, 0.06 * math.sin(a))]
    for side, s in SIDES:
        rots[f"mandible.{side}"] = [(Z, -s * 0.08 * max(0.0, math.sin(a * 2)))]
        for leg in LEGS:
            leg_pose(rots, leg, side, s, 0.0, 0.0)
    return rots, (0, 0, -0.004 * (1 + math.sin(a * 2)))


record("idle", 60, idle, step=2)

TRIPOD_A = {("front", "L"), ("mid", "R"), ("hind", "L")}


def walk(u):
    rots = {}
    antennae(rots, 2 * math.pi * u * 2, 0.08)
    for side, s in SIDES:
        rots[f"mandible.{side}"] = []
        for leg in LEGS:
            p = (u + (0.0 if (leg, side) in TRIPOD_A else 0.5)) % 1.0
            amp = 0.32
            if p < 0.5:  # stance: foot sweeps backward on the ground
                sweep, lift = -amp + 4 * amp * p, 0.0
            else:  # swing: lifted and carried forward
                t = (p - 0.5) * 2
                sweep = amp - 2 * amp * (0.5 - 0.5 * math.cos(math.pi * t))
                lift = 0.32 * math.sin(math.pi * t)
            leg_pose(rots, leg, side, s, sweep, lift, curl=0.5 * lift)
    a = 4 * math.pi * u
    rots["body"] = [(Y, 0.035 * math.sin(a / 2)), (Z, 0.03 * math.sin(a / 2))]
    rots["head"] = [(Z, -0.04 * math.sin(a / 2))]
    rots["abdomen"] = [(Z, -0.03 * math.sin(a / 2))]
    return rots, (0, 0, 0.006 * math.sin(a))


record("walk", 24, walk)


def shell_open(rots, flap=0.0):
    for side, s in SIDES:
        rots[f"elytron.{side}"] = [(X, 0.85), (Z, -s * 0.35)]
        rots[f"wing.{side}"] = [(Y, -s * flap), (X, 0.12), (Z, -s * 1.45)]


def fly(u):
    a = 2 * math.pi * u
    rots = {}
    shell_open(rots, flap=0.15 + 0.75 * math.sin(a))
    antennae(rots, a, 0.05)
    for side, s in SIDES:
        for i, leg in enumerate(LEGS):
            leg_pose(rots, leg, side, s, 0.15 + 0.25 * i, -0.15, curl=0.9)
        rots[f"mandible.{side}"] = [(Z, s * 0.05)]
    rots["body"] = [(X, -0.25 + 0.03 * math.sin(a))]  # nose up
    rots["abdomen"] = [(X, -0.12)]
    return rots, (0, 0, 0.35 + 0.02 * math.sin(a))


record("fly", 8, fly)


def open_shell(u):
    rots = {}
    shell_open(rots, flap=0.3)
    for side, s in SIDES:
        for leg in LEGS:
            leg_pose(rots, leg, side, s, 0.0, 0.0)
    return rots, (0, 0, 0)


record("open_shell", 1, open_shell)

ad = rig.animation_data
ad.action = None
for name, (act, length) in actions.items():
    tr = ad.nla_tracks.new()
    tr.name = name
    tr.strips.new(name, 0, act)
    tr.mute = True

# --------------------------------------------------------------- preview ----
# Cycles renders using only the baked textures, i.e. what the game receives.
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.lens = 60
    cam.data.clip_start = 0.001
    world = scene.world or bpy.data.worlds.new("W")
    scene.world = world
    world.use_nodes = True
    wn = world.node_tree.nodes
    bg = next(n for n in wn if n.type == "BACKGROUND")
    grad = wn.new("ShaderNodeTexGradient")  # bright sky above, dark ground: gives metal something to reflect
    tc = wn.new("ShaderNodeTexCoord")
    sep = wn.new("ShaderNodeSeparateXYZ")
    ramp = wn.new("ShaderNodeValToRGB")
    world.node_tree.links.new(tc.outputs["Generated"], sep.inputs[0])
    world.node_tree.links.new(sep.outputs["Z"], ramp.inputs["Fac"])
    ramp.color_ramp.elements[0].position = 0.45
    ramp.color_ramp.elements[0].color = (0.05, 0.045, 0.04, 1)
    ramp.color_ramp.elements[1].position = 0.6
    ramp.color_ramp.elements[1].color = (0.75, 0.82, 0.95, 1)
    world.node_tree.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.35

    def light(name, kind, energy, loc, size, color=(1, 1, 1)):
        o = bpy.data.objects.new(name, bpy.data.lights.new(name, kind))
        o.data.energy = energy
        o.data.color = color
        if kind == "AREA":
            o.data.size = size
        o.location = loc
        o.rotation_euler = (Vector((0, 0, 0)) - loc).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(o)

    light("Key", "AREA", 1.6, P(-1.2, -1.4, 2.0), 0.6 * S * 3, (1.0, 0.95, 0.88))
    light("Rim", "AREA", 1.6, P(1.0, 2.0, 1.2), 0.5 * S * 3, (0.8, 0.88, 1.0))
    light("Fill", "AREA", 0.35, P(2.0, -1.0, 0.6), 1.0 * S * 3)

    bpy.ops.mesh.primitive_plane_add(size=6.0 * S, location=(0, 0, 0))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("Soil")
    gm.use_nodes = True
    gb = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    gn = gm.node_tree.nodes.new("ShaderNodeTexNoise")
    gn.inputs["Scale"].default_value = 8.0 / S
    gn.inputs["Detail"].default_value = 8.0
    gr = gm.node_tree.nodes.new("ShaderNodeValToRGB")
    gr.color_ramp.elements[0].color = (0.05, 0.035, 0.022, 1)
    gr.color_ramp.elements[1].color = (0.16, 0.12, 0.08, 1)
    gm.node_tree.links.new(gn.outputs["Fac"], gr.inputs["Fac"])
    gm.node_tree.links.new(gr.outputs["Color"], gb.inputs["Base Color"])
    gbump = gm.node_tree.nodes.new("ShaderNodeBump")
    gbump.inputs["Distance"].default_value = 0.01 * S
    gm.node_tree.links.new(gn.outputs["Fac"], gbump.inputs["Height"])
    gm.node_tree.links.new(gbump.outputs["Normal"], gb.inputs["Normal"])
    gb.inputs["Roughness"].default_value = 0.9
    ground.data.materials.append(gm)

    scene.render.engine = "CYCLES"
    scene.cycles.samples = 160
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 960
    scene.view_settings.view_transform = next(
        (t for t in ("AgX", "Filmic") if t in [i.identifier for i in
         bpy.types.ColorManagedViewSettings.bl_rna.properties["view_transform"].enum_items]), "Standard")
    views = {"three_quarter": (P(1.4, -1.5, 1.0), P(0, -0.15, 0.17)),
             "front": (P(0.35, -1.9, 0.45), P(0, -0.3, 0.2)),
             "top": (P(0.0, -0.12, 2.6), P(0, -0.12, 0.0))}
    shots = [("rest", None, 0, ("three_quarter", "front", "top")), ("walk", "walk", 6, ("three_quarter",)),
             ("fly", "fly", 2, ("three_quarter",))]
    for label, act_name, fr, vnames in shots:
        ad.action = actions[act_name][0] if act_name else None
        if not act_name:
            for pb in rig.pose.bones:
                pb.rotation_quaternion = Quaternion()
                pb.location = (0, 0, 0)
        scene.frame_set(fr)
        lift = P(0, 0, 0.35) if act_name == "fly" else Vector()
        for vname in vnames:
            loc, target = views[vname]
            cam.location = loc + lift
            cam.rotation_euler = (target - loc).to_track_quat("-Z", "Y").to_euler()
            if vname == "top":
                cam.rotation_euler = (0, 0, 0)
            scene.render.filepath = os.path.join(PREVIEW, f"{label}_{vname}.png")
            bpy.ops.render.render(write_still=True)
            print(f"[beetle] rendered {label}_{vname}")
    ad.action = None
    bpy.data.objects.remove(ground)

# ---------------------------------------------------------------- export ----
os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
body.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=OUT, export_format="GLB", use_selection=True,
    export_animations=True, export_animation_mode="NLA_TRACKS",
    export_skins=True, export_yup=True, export_apply=False)
if PREVIEW:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(PREVIEW, "beetle.blend"))
print(f"[beetle] exported {OUT} with animations: {list(actions)}")
