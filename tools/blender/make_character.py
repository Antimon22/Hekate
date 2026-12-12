"""Procedural stylized human for Shadowfeel: mesh + armature + animations -> GLB.

Run (no Blender UI needed):
  blender -b --factory-startup --python tools/blender/make_character.py -- <out.glb> [preview_dir]

Character faces -Y in Blender (glTF/Godot: +Z). Height ~1.8 m. Left side = +X.
Animations (in place): idle, walk, run, sprint, jump, fall.
"""
import bpy
import math
import os
import sys
from mathutils import Vector, Quaternion

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("character.glb")
PREVIEW = argv[1] if len(argv) > 1 else None

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30

# ---------------------------------------------------------------- joints ----
J = {
    "pelvis": (0, 0.0, 0.97), "spine": (0, 0.0, 1.12), "chest": (0, -0.005, 1.29),
    "upper_chest": (0, 0.0, 1.42), "neck": (0, 0.0, 1.53), "head": (0, 0.0, 1.60),
    "head_top": (0, 0.0, 1.82),
}
for side, s in (("L", 1), ("R", -1)):
    J[f"clav.{side}"] = (s * 0.03, 0.0, 1.43)
    J[f"shoulder.{side}"] = (s * 0.19, 0.0, 1.42)
    J[f"elbow.{side}"] = (s * 0.355, 0.01, 1.205)
    J[f"wrist.{side}"] = (s * 0.52, 0.0, 1.01)
    J[f"hand.{side}"] = (s * 0.575, -0.005, 0.94)
    J[f"fingers.{side}"] = (s * 0.625, -0.01, 0.875)
    J[f"thumb.{side}"] = (s * 0.555, -0.055, 0.955)
    J[f"hip.{side}"] = (s * 0.095, 0.0, 0.93)
    J[f"knee.{side}"] = (s * 0.10, -0.015, 0.51)
    J[f"ankle.{side}"] = (s * 0.105, 0.02, 0.085)
    J[f"ball.{side}"] = (s * 0.11, -0.11, 0.032)
    J[f"toe.{side}"] = (s * 0.11, -0.18, 0.03)

# ------------------------------------------------------------- body mesh ----
# Skin-modifier skeleton: (joint, radius). Edges connect joints into a tree.
skin_r = {
    "pelvis": 0.155, "spine": 0.135, "chest": 0.16, "upper_chest": 0.145, "neck": 0.055, "head": 0.058,
}
for side in ("L", "R"):
    skin_r.update({
        f"shoulder.{side}": 0.072, f"elbow.{side}": 0.05, f"wrist.{side}": 0.035,
        f"hand.{side}": 0.04, f"fingers.{side}": 0.03, f"thumb.{side}": 0.017,
        f"hip.{side}": 0.098, f"knee.{side}": 0.062, f"ankle.{side}": 0.043,
        f"ball.{side}": 0.043, f"toe.{side}": 0.031,
    })
edges_named = [("pelvis", "spine"), ("spine", "chest"), ("chest", "upper_chest"),
               ("upper_chest", "neck"), ("neck", "head")]
for side in ("L", "R"):
    edges_named += [
        ("upper_chest", f"shoulder.{side}"), (f"shoulder.{side}", f"elbow.{side}"),
        (f"elbow.{side}", f"wrist.{side}"), (f"wrist.{side}", f"hand.{side}"),
        (f"hand.{side}", f"fingers.{side}"), (f"hand.{side}", f"thumb.{side}"),
        ("pelvis", f"hip.{side}"), (f"hip.{side}", f"knee.{side}"),
        (f"knee.{side}", f"ankle.{side}"), (f"ankle.{side}", f"ball.{side}"),
        (f"ball.{side}", f"toe.{side}"),
    ]
names = list(skin_r.keys())
index = {n: i for i, n in enumerate(names)}
mesh = bpy.data.meshes.new("BodySkin")
mesh.from_pydata([J[n] for n in names], [(index[a], index[b]) for a, b in edges_named], [])
body = bpy.data.objects.new("BodySkin", mesh)
scene.collection.objects.link(body)
skin = body.modifiers.new("Skin", "SKIN")
skin.branch_smoothing = 0.6
skin.use_smooth_shade = True
for n, r in skin_r.items():
    v = body.data.skin_vertices[0].data[index[n]]
    v.radius = (r, r)
body.data.skin_vertices[0].data[index["pelvis"]].use_root = True
sub = body.modifiers.new("Subsurf", "SUBSURF")
sub.levels = 2
sub.render_levels = 2

dg = bpy.context.evaluated_depsgraph_get()
body_mesh = bpy.data.meshes.new_from_object(body.evaluated_get(dg))
bpy.data.objects.remove(body)
body = bpy.data.objects.new("Body", body_mesh)
scene.collection.objects.link(body)
for p in body.data.polygons:
    p.use_smooth = True

# Head (ellipsoid) and eyes, joined into the body.
def add_sphere(name, loc, radius, scale, segs=24, rings=16):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    bpy.ops.object.shade_smooth()
    return o

head = add_sphere("Head", (0, 0.0, 1.685), 0.112, (0.88, 1.0, 1.08))
eye_l = add_sphere("EyeL", (0.04, -0.097, 1.70), 0.016, (1.2, 0.6, 0.8), 12, 8)
eye_r = add_sphere("EyeR", (-0.04, -0.097, 1.70), 0.016, (1.2, 0.6, 0.8), 12, 8)

mat_body = bpy.data.materials.new("ShadowCloth")
mat_body.use_nodes = True
bsdf = next(n for n in mat_body.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs["Base Color"].default_value = (0.035, 0.037, 0.05, 1)
bsdf.inputs["Roughness"].default_value = 0.8
mat_eyes = bpy.data.materials.new("EyeGlow")
mat_eyes.use_nodes = True
bsdf = next(n for n in mat_eyes.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
bsdf.inputs["Emission Color"].default_value = (0.45, 0.85, 1.0, 1)
bsdf.inputs["Emission Strength"].default_value = 6.0

for o in (body, head):
    o.data.materials.clear()
    o.data.materials.append(mat_body)
for o in (eye_l, eye_r):
    o.data.materials.clear()
    o.data.materials.append(mat_eyes)

bpy.ops.object.select_all(action="DESELECT")
for o in (body, head, eye_l, eye_r):
    o.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
body = bpy.context.active_object
body.name = "Body"

# -------------------------------------------------------------- armature ----
BONES = [  # name, head joint, tail joint, parent
    ("hips", "pelvis", "spine", None),
    ("spine", "spine", "chest", "hips"),
    ("chest", "chest", "upper_chest", "spine"),
    ("neck", "upper_chest", "head", "chest"),
    ("head", "head", "head_top", "neck"),
]
for s in ("L", "R"):
    BONES += [
        (f"shoulder.{s}", f"clav.{s}", f"shoulder.{s}", "chest"),
        (f"upper_arm.{s}", f"shoulder.{s}", f"elbow.{s}", f"shoulder.{s}"),
        (f"forearm.{s}", f"elbow.{s}", f"wrist.{s}", f"upper_arm.{s}"),
        (f"hand.{s}", f"wrist.{s}", f"fingers.{s}", f"forearm.{s}"),
        (f"thigh.{s}", f"hip.{s}", f"knee.{s}", "hips"),
        (f"shin.{s}", f"knee.{s}", f"ankle.{s}", f"thigh.{s}"),
        (f"foot.{s}", f"ankle.{s}", f"ball.{s}", f"shin.{s}"),
        (f"toe.{s}", f"ball.{s}", f"toe.{s}", f"foot.{s}"),
    ]

arm_data = bpy.data.armatures.new("Skeleton")
rig = bpy.data.objects.new("Skeleton", arm_data)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for name, h, t, parent in BONES:
    eb = arm_data.edit_bones.new(name)
    eb.head = J[h]
    eb.tail = J[t]
    eb.align_roll(Vector((0, -1, 0)) if abs(eb.vector.normalized().y) < 0.9 else Vector((0, 0, 1)))
    if parent:
        eb.parent = arm_data.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")

# Skin the body with automatic (heat) weights.
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
groups = {g.name for g in body.vertex_groups}
unweighted = sum(1 for v in body.data.vertices if not any(g.weight > 0.01 for g in v.groups))
print(f"[char] verts={len(body.data.vertices)} groups={len(groups)} unweighted={unweighted}")

# ------------------------------------------------------------- animation ----
X = Vector((1, 0, 0))  # pitch: + tilts up-pointing bones forward, swings down-pointing bones back
Y = Vector((0, 1, 0))  # roll sideways
Z = Vector((0, 0, 1))  # twist
for pb in rig.pose.bones:
    pb.rotation_mode = "QUATERNION"


def local_q(bone_name, axis, angle):
    rest = rig.data.bones[bone_name].matrix_local.to_3x3()
    return Quaternion((rest.inverted() @ axis).normalized(), angle)


def apply_pose(frame, rots, hips_up=0.0):
    for pb in rig.pose.bones:
        q = Quaternion()
        for axis, ang in rots.get(pb.name, []):
            q = q @ local_q(pb.name, axis, ang)
        pb.rotation_quaternion = q
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        if pb.name == "hips":
            pb.location = (0.0, hips_up, 0.0)  # bone-local Y is up for the hips bone
            pb.keyframe_insert("location", frame=frame)


def arms_relaxed(rots, down, elbow, swing_l=0.0, swing_r=0.0):
    rots.setdefault("upper_arm.L", []).extend([(Y, down), (X, -swing_l)])
    rots.setdefault("upper_arm.R", []).extend([(Y, -down), (X, -swing_r)])
    rots.setdefault("forearm.L", []).append((X, -elbow))
    rots.setdefault("forearm.R", []).append((X, -elbow))


def leg(rots, s, forward, knee, foot):
    rots.setdefault(f"thigh.{s}", []).append((X, -forward))
    rots.setdefault(f"shin.{s}", []).append((X, knee))
    rots.setdefault(f"foot.{s}", []).append((X, foot))


def gait(p):
    """Return pose for gait params p at phase phi (closure)."""
    def pose(phi):
        rots = {}
        for s, ph in (("L", phi), ("R", phi + math.pi)):
            f = p["thigh_bias"] + p["thigh"] * math.sin(ph)
            k = p["knee_base"] + p["knee"] * (0.5 + 0.5 * math.cos(ph - p["knee_lag"])) ** 2.5
            foot = 0.7 * (f - k) + p["toe_off"] * max(0.0, -math.sin(ph)) + p["knee_base"] * 0.5
            leg(rots, s, f, k, foot)
        swing = p["arm"] * math.sin(phi)
        arms_relaxed(rots, p["arm_down"], p["elbow"], swing_l=-swing, swing_r=swing)
        rots["hips"] = [(Z, 0.08 * p["twist"] * math.sin(phi)), (Y, 0.03 * math.cos(phi))]
        rots["spine"] = [(X, p["lean"]), (Z, -0.12 * p["twist"] * math.sin(phi))]
        rots["chest"] = [(X, p["lean"] * 0.5), (Z, -0.06 * p["twist"] * math.sin(phi))]
        rots["head"] = [(X, -p["lean"] * 0.9)]
        # Extra lift during the flight phase; ground contact itself is fitted in record().
        return rots, p["bob"] * max(0.0, math.cos(2 * phi))
    return pose


GAITS = {
    "walk": (34, dict(thigh=0.42, thigh_bias=0.03, knee=0.75, knee_base=0.06, knee_lag=0.25, toe_off=0.35,
                      arm=0.32, arm_down=0.55, elbow=0.25, lean=0.04, twist=0.8, bob=0.022, crouch=0.01)),
    "run": (22, dict(thigh=0.68, thigh_bias=0.32, knee=1.45, knee_base=0.62, knee_lag=0.35, toe_off=0.45,
                     arm=0.55, arm_down=0.45, elbow=1.4, lean=0.34, twist=1.0, bob=0.05, crouch=0.0)),
    "sprint": (19, dict(thigh=0.85, thigh_bias=0.4, knee=1.75, knee_base=0.7, knee_lag=0.35, toe_off=0.55,
                        arm=0.8, arm_down=0.4, elbow=1.5, lean=0.45, twist=1.1, bob=0.06, crouch=0.0)),
}

actions = {}


FOOT_POINTS = ["foot.L", "toe.L", "foot.R", "toe.R"]
REST_LOW = 0.03  # lowest foot-bone point in the rest pose (toe tips)


def ground_fit(rots):
    """Hips offset that puts the lowest foot point on the ground for this pose."""
    for pb in rig.pose.bones:
        q = Quaternion()
        for axis, ang in rots.get(pb.name, []):
            q = q @ local_q(pb.name, axis, ang)
        pb.rotation_quaternion = q
        pb.location = (0, 0, 0)
    bpy.context.view_layer.update()
    low = min(min(rig.pose.bones[n].head.z, rig.pose.bones[n].tail.z) for n in FOOT_POINTS)
    return REST_LOW - low


def record(name, length, pose_fn, step=1, fit=False):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    rig.animation_data_create()
    rig.animation_data.action = act
    for fr in range(0, length + 1, step):
        rots, up = pose_fn(fr / length)
        if fit:
            up += ground_fit(rots)
        apply_pose(fr, rots, up)
    actions[name] = (act, length)


for gname, (frames, params) in GAITS.items():
    fn = gait(params)
    record(gname, frames, lambda u, fn=fn: fn(u * 2 * math.pi), fit=True)


def idle(u):
    a = 2 * math.pi * u
    rots = {}
    arms_relaxed(rots, 0.62, 0.15 + 0.02 * math.sin(a), 0.03 * math.sin(a), 0.03 * math.sin(a))
    rots["chest"] = [(X, -0.025 * math.sin(a))]
    rots["spine"] = [(X, 0.02)]
    rots["head"] = [(X, 0.03 * math.sin(a + 1.0)), (Z, 0.06 * math.sin(a * 0.5 * 2))]
    leg(rots, "L", 0.03, 0.05, -0.02)
    leg(rots, "R", -0.02, 0.04, -0.02)
    rots["hips"] = [(Y, 0.02)]
    return rots, -0.005 + 0.004 * math.sin(a)


record("idle", 90, idle, step=3)


def jump(u):
    rots = {}
    leg(rots, "L", 0.95, 1.35, 0.3)
    leg(rots, "R", 0.25, 0.75, 0.45)
    arms_relaxed(rots, 0.15, 0.5, swing_l=0.9, swing_r=0.55)
    rots["spine"] = [(X, 0.08)]
    rots["head"] = [(X, -0.1)]
    return rots, 0.0


record("jump", 6, jump, step=6)


def fall(u):
    a = 2 * math.pi * u
    rots = {}
    leg(rots, "L", 0.45 + 0.08 * math.sin(a), 0.85, 0.2)
    leg(rots, "R", -0.05 - 0.08 * math.sin(a), 0.55, 0.3)
    arms_relaxed(rots, -0.15 + 0.08 * math.sin(a), 0.45, swing_l=0.35, swing_r=0.1)
    rots["spine"] = [(X, 0.05)]
    rots["head"] = [(X, 0.12)]
    return rots, 0.0


record("fall", 24, fall, step=2)

# Push each action to its own NLA track so the exporter emits one animation each.
ad = rig.animation_data
ad.action = None
for name, (act, length) in actions.items():
    tr = ad.nla_tracks.new()
    tr.name = name
    tr.strips.new(name, 0, act)
    tr.mute = True

# --------------------------------------------------------------- preview ----
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    cam_data = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam_data.lens = 50
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 4
    sun.rotation_euler = (0.9, 0.2, 0.6)
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.6, 0.7, 1)
    scene.world = world
    bpy.ops.mesh.primitive_plane_add(size=3.0, location=(0, 0, 0))  # ground, to judge foot contact
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "SINGLE"
    scene.display.shading.single_color = (0.6, 0.62, 0.7)
    scene.render.resolution_x = 360
    scene.render.resolution_y = 480
    shots = [("rest", None, 0), ("idle", "idle", 0), ("walk_a", "walk", 0), ("walk_b", "walk", 8),
             ("run_a", "run", 0), ("run_b", "run", 5), ("sprint_a", "sprint", 5), ("jump", "jump", 0),
             ("fall", "fall", 6)]
    views = {"side": ((3.6, 0.0, 1.0), (math.radians(88), 0, math.radians(90))),
             "front": ((0.4, -3.4, 1.0), (math.radians(88), 0, math.radians(7)))}
    for label, act_name, fr in shots:
        ad.action = actions[act_name][0] if act_name else None
        if not act_name:
            for pb in rig.pose.bones:
                pb.rotation_quaternion = Quaternion()
                pb.location = (0, 0, 0)
        scene.frame_set(fr)
        for vname, (loc, rot) in views.items():
            cam.location = loc
            cam.rotation_euler = rot
            scene.render.filepath = os.path.join(PREVIEW, f"{label}_{vname}.png")
            bpy.ops.render.render(write_still=True)
    ad.action = None

# ---------------------------------------------------------------- export ----
bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
body.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=OUT, export_format="GLB", use_selection=True,
    export_animations=True, export_animation_mode="NLA_TRACKS",
    export_skins=True, export_yup=True, export_apply=False)
print(f"[char] exported {OUT} with animations: {list(actions)}")
