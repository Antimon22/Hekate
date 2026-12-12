"""Procedural beetle shaders, baked to game textures (used by make_beetle.py).

Each body part gets a Cycles shader built from math/noise/voronoi nodes in body-length object space
(elytra striae with punctures, coppery margins, abdominal segments, compound-eye facets, wing veins...).
bake() unwraps the joined mesh and bakes every part into one shared atlas:
  basecolor (RGB + wing alpha), ORM (R=ambient occlusion, G=roughness, B=metallic), tangent normal map.
final_materials() returns glTF-friendly materials that only sample those images.
"""
import bpy
import math
import os
import numpy as np

PI = math.pi


class Graph:
    """Tiny node-building helper for one material."""

    def __init__(self, mat, S):
        self.nt = mat.node_tree
        self.nodes, self.links = self.nt.nodes, self.nt.links
        tc = self.node("ShaderNodeTexCoord")
        sc = self.node("ShaderNodeVectorMath", operation="SCALE")
        self.links.new(tc.outputs["Object"], sc.inputs[0])
        sc.inputs["Scale"].default_value = 1.0 / S  # -> body-length units
        self.pos = sc.outputs[0]
        sep = self.node("ShaderNodeSeparateXYZ")
        self.links.new(self.pos, sep.inputs[0])
        self.x, self.y, self.z = sep.outputs["X"], sep.outputs["Y"], sep.outputs["Z"]

    def node(self, kind, **props):
        n = self.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def put(self, sock, v):
        if isinstance(v, bpy.types.NodeSocket):
            self.links.new(v, sock)
        else:
            sock.default_value = v

    def math(self, op, a, b=0.0, c=0.0):
        n = self.node("ShaderNodeMath", operation=op)
        for i, v in enumerate((a, b, c)):
            self.put(n.inputs[i], v)
        return n.outputs[0]

    def add(self, *terms):
        out = terms[0]
        for t in terms[1:]:
            out = self.math("ADD", out, t)
        return out

    def mul(self, a, b):
        return self.math("MULTIPLY", a, b)

    def lerp(self, f, a, b):  # constants a, b
        return self.math("MULTIPLY_ADD", f, b - a, a)

    def smooth(self, v, lo, hi):
        n = self.node("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
        self.put(n.inputs["Value"], v)
        n.inputs["From Min"].default_value = lo
        n.inputs["From Max"].default_value = hi
        return n.outputs["Result"]

    def noise(self, scale, detail=3.0, rough=0.55, vec=None):
        n = self.node("ShaderNodeTexNoise")
        self.put(n.inputs["Vector"], vec or self.pos)
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        return n.outputs["Fac"]

    def voronoi(self, scale, feature="F1", rand=1.0):
        n = self.node("ShaderNodeTexVoronoi", feature=feature)
        self.put(n.inputs["Vector"], self.pos)
        n.inputs["Scale"].default_value = scale
        n.inputs["Randomness"].default_value = rand
        return n.outputs["Distance"]

    def mixc(self, f, a, b):
        n = self.node("ShaderNodeMix", data_type="RGBA")
        self.put(n.inputs["Factor"] if "Factor" in n.inputs else n.inputs[0], f)
        sa = next(s for s in n.inputs if s.name == "A" and s.type == "RGBA")
        sb = next(s for s in n.inputs if s.name == "B" and s.type == "RGBA")
        self.put(sa, a if isinstance(a, bpy.types.NodeSocket) else (*a, 1.0))
        self.put(sb, b if isinstance(b, bpy.types.NodeSocket) else (*b, 1.0))
        return next(s for s in n.outputs if s.type == "RGBA")

    def rows(self, coord, period, sharp):
        """0 on evenly spaced lines, 1 between them (sharpness < 1 makes narrow grooves)."""
        t = self.math("ABSOLUTE", self.math("SINE", self.mul(coord, PI / period)))
        return self.math("POWER", t, sharp)


GREEN = (0.012, 0.035, 0.012)
BRONZE = (0.04, 0.045, 0.014)
COPPER = (0.13, 0.04, 0.012)
BLACK = (0.0, 0.0, 0.0)


def elytra(g):
    ax = g.math("ABSOLUTE", g.x)
    stria = g.rows(g.math("SUBTRACT", ax, 0.004), 0.021, 0.35)
    in_groove = g.smooth(g.math("SUBTRACT", 1.0, stria), 0.2, 0.8)
    pit = g.smooth(g.voronoi(95.0), 0.04, 0.32)  # 0 at puncture centres
    pits = g.math("MULTIPLY_ADD", g.math("SUBTRACT", pit, 1.0), in_groove, 1.0)  # punctures only in grooves
    micro = g.noise(320.0, 4.0)
    h = g.add(g.mul(stria, 0.55), g.mul(pits, 0.3), g.mul(micro, 0.15))
    margin = g.smooth(ax, 0.19, 0.215)
    tail = g.smooth(g.y, 0.42, 0.47)
    c = g.mixc(g.noise(14.0, 2.0), GREEN, BRONZE)
    c = g.mixc(g.mul(g.math("MAXIMUM", margin, tail), 0.6), c, COPPER)
    c = g.mixc(g.mul(g.math("SUBTRACT", 1.0, stria), 0.5), c, BLACK)
    rough = g.add(0.2, g.mul(g.noise(60.0), 0.12), g.mul(g.math("SUBTRACT", 1.0, stria), 0.18))
    return dict(color=c, rough=rough, metal=0.9, height=h, bump=0.004)


def pronotum(g, rugose=0.0, margin_lo=0.17, margin_hi=0.205):
    ax = g.math("ABSOLUTE", g.x)
    median = g.smooth(ax, 0.0, 0.009)
    pit = g.smooth(g.voronoi(150.0, rand=0.9), 0.0, 0.2)
    rug = g.noise(110.0, 5.0, 0.6)
    micro = g.noise(420.0, 2.0)
    h = g.add(g.mul(median, 0.45), g.mul(pit, 0.25), g.mul(micro, 0.15), g.mul(rug, 0.15 + rugose))
    c = g.mixc(g.noise(9.0, 2.0), GREEN, BRONZE)
    c = g.mixc(g.mul(g.smooth(ax, margin_lo, margin_hi), 0.6), c, COPPER)
    c = g.mixc(g.mul(g.math("SUBTRACT", 1.0, pit), 0.35 + rugose), c, BLACK)
    rough = g.add(0.22, g.mul(g.noise(45.0), 0.1), rugose * 0.3)
    return dict(color=c, rough=rough, metal=0.88, height=h, bump=0.003)


def head(g):
    return pronotum(g, rugose=0.25, margin_lo=0.2, margin_hi=0.3)


def abdomen(g):
    seg = g.rows(g.math("ADD", g.y, 0.1), 0.065, 0.25)
    hairs = g.noise(650.0, 2.0)
    h = g.add(g.mul(seg, 0.7), g.mul(hairs, 0.3))
    c = g.mixc(g.noise(18.0), (0.022, 0.018, 0.016), (0.05, 0.026, 0.016))
    c = g.mixc(g.mul(g.math("SUBTRACT", 1.0, seg), 0.6), c, BLACK)
    rough = g.add(0.32, g.mul(hairs, 0.15))
    return dict(color=c, rough=rough, metal=0.05, height=h, bump=0.003)


def leg(g):
    rug = g.noise(260.0, 4.0, 0.6)
    pit = g.smooth(g.voronoi(210.0), 0.0, 0.25)
    h = g.add(g.mul(rug, 0.6), g.mul(pit, 0.4))
    c = g.mixc(g.mul(g.noise(25.0, 2.0), 0.4), (0.009, 0.008, 0.007), (0.03, 0.016, 0.009))
    rough = g.add(0.26, g.mul(rug, 0.12))
    return dict(color=c, rough=rough, metal=0.05, height=h, bump=0.0015)


def mandible(g):
    tipward = g.smooth(g.y, -0.53, -0.72)
    c = g.mixc(tipward, (0.07, 0.022, 0.008), (0.012, 0.007, 0.004))
    c = g.mixc(g.mul(g.noise(80.0, 4.0), 0.3), c, BLACK)
    h = g.add(g.mul(g.noise(240.0, 3.0), 0.6), g.mul(g.smooth(g.voronoi(160.0), 0.0, 0.25), 0.4))
    rough = g.add(0.22, g.mul(g.noise(70.0), 0.12))
    return dict(color=c, rough=rough, metal=0.15, height=h, bump=0.002)


def eye(g):
    facet = g.voronoi(260.0, rand=0.25)
    h = g.math("SUBTRACT", 1.0, g.mul(facet, facet))
    c = g.mixc(g.noise(40.0), (0.002, 0.002, 0.002), (0.004, 0.004, 0.004))  # black compound eyes
    return dict(color=c, rough=0.14, metal=0.0, height=h, bump=0.0005)


def wing(g):
    ax = g.math("ABSOLUTE", g.x)
    long_coord = g.math("MULTIPLY_ADD", g.y, 0.22, ax)
    lv = g.math("SUBTRACT", 1.0, g.smooth(g.rows(long_coord, 0.045, 1.0), 0.04, 0.14))
    cv = g.math("SUBTRACT", 1.0, g.smooth(g.voronoi(28.0, "DISTANCE_TO_EDGE"), 0.0, 0.035))
    costa = g.smooth(ax, 0.15, 0.18)  # thick leading-edge vein
    vein = g.math("MAXIMUM", g.math("MAXIMUM", g.mul(lv, 0.85), g.mul(cv, 0.7)), costa)
    smoky = g.smooth(g.y, 0.0, 0.45)
    membrane = g.mixc(smoky, (0.34, 0.22, 0.10), (0.16, 0.10, 0.05))
    c = g.mixc(vein, membrane, (0.06, 0.035, 0.018))
    alpha = g.add(g.lerp(smoky, 0.28, 0.45), g.mul(vein, 0.55))
    return dict(color=c, rough=0.22, metal=0.0, height=vein, bump=0.0015, alpha=alpha)


PART_SHADERS = {"elytra": elytra, "pronotum": pronotum, "head": head, "abdomen": abdomen,
                "leg": leg, "mandible": mandible, "eye": eye, "wing": wing}
PREVIEW_TINT = {"elytra": (0.2, 0.32, 0.16), "pronotum": (0.25, 0.3, 0.15), "head": (0.2, 0.25, 0.12),
                "abdomen": (0.2, 0.17, 0.15), "leg": (0.25, 0.2, 0.17), "mandible": (0.45, 0.2, 0.1),
                "eye": (0.02, 0.02, 0.02), "wing": (0.7, 0.55, 0.4)}


def make_bake_materials(S):
    """One procedural material per part; each keeps handles to its channel sockets for baking."""
    mats = {}
    for part, fn in PART_SHADERS.items():
        mat = bpy.data.materials.new(f"Bake_{part}")
        mat.use_nodes = True
        mat.diffuse_color = (*PREVIEW_TINT[part], 1)
        g = Graph(mat, S)
        ch = fn(g)
        bsdf = next(n for n in g.nodes if n.type == "BSDF_PRINCIPLED")
        bump = g.node("ShaderNodeBump")
        bump.inputs["Distance"].default_value = ch["bump"] * S
        g.put(bump.inputs["Height"], ch["height"])
        g.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        g.put(bsdf.inputs["Base Color"], ch["color"] if isinstance(ch["color"], bpy.types.NodeSocket)
              else (*ch["color"], 1))
        g.put(bsdf.inputs["Roughness"], ch["rough"])
        g.put(bsdf.inputs["Metallic"], ch["metal"])
        emit = g.node("ShaderNodeEmission")
        target = g.node("ShaderNodeTexImage")
        mat["_ch"] = part
        mats[part] = (mat, g, ch, bsdf, emit, target)
    return mats


def _route(mats, channel):
    for part, (mat, g, ch, bsdf, emit, target) in mats.items():
        out = next(n for n in g.nodes if n.type == "OUTPUT_MATERIAL")
        if channel == "normal":
            g.links.new(bsdf.outputs[0], out.inputs["Surface"])
            continue
        v = ch.get(channel, 1.0)
        if channel != "color" and isinstance(v, bpy.types.NodeSocket):
            comb = g.node("ShaderNodeCombineXYZ")
            for i in range(3):
                g.links.new(v, comb.inputs[i])
            v = comb.outputs[0]
        if isinstance(v, bpy.types.NodeSocket):
            g.links.new(v, emit.inputs["Color"])
        else:
            for l in list(emit.inputs["Color"].links):
                g.links.remove(l)
            emit.inputs["Color"].default_value = (v, v, v, 1) if not isinstance(v, tuple) else (*v, 1)
        g.links.new(emit.outputs[0], out.inputs["Surface"])


def _setup_gpu(scene):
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
                print(f"[beetle] cycles on {kind}: {[d.name for d in gpus]}")
                return
    except Exception as e:  # noqa: BLE001 - fall back to CPU on any device trouble
        print(f"[beetle] gpu setup failed: {e}")
    scene.cycles.device = "CPU"


def bake(obj, mats, res, outdir, S):
    scene = bpy.context.scene
    _setup_gpu(scene)
    if scene.world is None:
        scene.world = bpy.data.worlds.new("BakeWorld")
    scene.world.light_settings.distance = 0.12 * S  # AO reach
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    obj.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0)
    bpy.ops.object.mode_set(mode="OBJECT")

    def image(name, noncolor):
        img = bpy.data.images.new(name, res, res, alpha=True)
        img.colorspace_settings.name = "Non-Color" if noncolor else "sRGB"
        return img

    passes = [("color", "EMIT", False, 4), ("rough", "EMIT", True, 4), ("metal", "EMIT", True, 1),
              ("alpha", "EMIT", True, 4), ("normal", "NORMAL", True, 8), ("ao", "AO", True, 48)]
    baked = {}
    for channel, kind, noncolor, samples in passes:
        img = image(f"bake_{channel}", noncolor)
        for mat, g, *_rest, target in mats.values():
            target.image = img
            g.nodes.active = target
        if channel != "ao":
            _route(mats, channel)
        scene.cycles.samples = samples
        kw = dict(type=kind, margin=12, use_clear=True)
        if kind == "NORMAL":
            kw["normal_space"] = "TANGENT"
        bpy.ops.object.bake(**kw)
        baked[channel] = img
        print(f"[beetle] baked {channel}")
    _route(mats, "normal")

    def px(img):
        a = np.empty(res * res * 4, np.float32)
        img.pixels.foreach_get(a)
        return a.reshape(-1, 4)

    os.makedirs(outdir, exist_ok=True)
    final = {}
    col = px(baked["color"])
    col[:, 3] = px(baked["alpha"])[:, 0]
    orm = np.ones_like(col)
    orm[:, 0] = np.clip(px(baked["ao"])[:, 0] * 0.85 + 0.15, 0, 1)
    orm[:, 1] = px(baked["rough"])[:, 0]
    orm[:, 2] = px(baked["metal"])[:, 0]
    for name, data, noncolor in (("beetle_basecolor", col, False), ("beetle_orm", orm, True),
                                 ("beetle_normal", px(baked["normal"]), True)):
        img = image(name, noncolor)
        img.pixels.foreach_set(data.ravel())
        img.filepath_raw = os.path.join(outdir, name + ".png")
        img.file_format = "PNG"
        img.save()
        final[name] = img
    return final


def _gltf_output_group():
    grp = bpy.data.node_groups.get("glTF Material Output")
    if grp is None:
        grp = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        grp.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    return grp


def final_material(name, imgs, alpha=False):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = imgs["beetle_basecolor"]
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    to = nt.nodes.new("ShaderNodeTexImage")
    to.image = imgs["beetle_orm"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(to.outputs["Color"], sep.inputs[0])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    occ = nt.nodes.new("ShaderNodeGroup")
    occ.node_tree = _gltf_output_group()
    nt.links.new(sep.outputs["Red"], occ.inputs["Occlusion"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = imgs["beetle_normal"]
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    if alpha:
        nt.links.new(tc.outputs["Alpha"], bsdf.inputs["Alpha"])
        try:
            mat.surface_render_method = "BLENDED"
        except (AttributeError, TypeError):
            pass
        mat.use_backface_culling = False
    return mat
