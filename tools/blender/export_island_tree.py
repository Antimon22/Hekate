# Converts a Poly Haven island tree (.blend, 4k) for worlds/shadow/art/island_trees:
# keeps the LOD1 mesh as GLB (no images) and writes 2k textures. Afterwards the
# 16-bit PNGs were re-saved as JPEG (except leaves_diff.png, which carries the alpha).
# blender -b <tree.blend> --python export_tree.py -- <name> <out_dir> <tex_dir> <size>
import bpy, sys, os
argv = sys.argv[sys.argv.index("--") + 1:]
name, out_dir, tex_dir, size = argv[0], argv[1], argv[2], int(argv[3])
os.makedirs(out_dir, exist_ok=True)
keep = name + "_LOD1"
for o in list(bpy.data.objects):
    if o.name != keep:
        bpy.data.objects.remove(o, do_unlink=True)
o = bpy.data.objects[keep]
o.location = (0, 0, 0)
bpy.ops.export_scene.gltf(filepath=os.path.join(out_dir, name + ".glb"), export_format='GLB',
    export_image_format='NONE', export_tangents=True, export_yup=True, export_apply=True,
    export_animations=False, export_cameras=False, export_lights=False)

def load(fn):
    p = os.path.join(tex_dir, fn)
    return bpy.data.images.load(p) if os.path.exists(p) else None

def save(img, fn, fmt, w=size):
    if img is None:
        print("MISSING", fn); return
    img.scale(w, w)
    img.filepath_raw = os.path.join(out_dir, fn)
    img.file_format = fmt
    if fmt == 'JPEG':
        bpy.context.scene.render.image_settings.quality = 90
    img.save()
    print("SAVED", fn)

# leaves: put the alpha map into the colour's alpha channel
d = load(name + "_leaves_diff_4k.png"); a = load(name + "_leaves_alpha_4k.png")
if d and a:
    d.scale(size, size); a.scale(size, size)
    px = list(d.pixels); ap = list(a.pixels)
    for i in range(0, len(px), 4):
        px[i + 3] = ap[i]
    out = bpy.data.images.new("leaves", size, size, alpha=True)
    out.pixels = px
    out.filepath_raw = os.path.join(out_dir, name + "_leaves_diff.png"); out.file_format = 'PNG'; out.save()
    print("SAVED leaves")
save(load(name + "_leaves_nor_gl_4k.png"), name + "_leaves_nor.png", 'PNG')
save(load(name + "_leaves_rough_4k.png"), name + "_leaves_rough.jpg", 'JPEG', size // 2)
save(load(name + "_branches_diff_4k.png"), name + "_branches_diff.png", 'PNG')
save(load(name + "_branches_nor_gl_4k.png"), name + "_branches_nor.png", 'PNG')
save(load(name + "_branches_rough_4k.png"), name + "_branches_rough.jpg", 'JPEG', size // 2)
save(load(name + "_diff_4k.jpg"), name + "_bark_diff.jpg", 'JPEG')
save(load(name + "_nor_gl_4k.exr"), name + "_bark_nor.png", 'PNG')
save(load(name + "_rough_4k.exr"), name + "_bark_rough.jpg", 'JPEG', size // 2)
