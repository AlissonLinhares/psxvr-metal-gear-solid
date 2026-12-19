"""VR field manual: a stapled magazine the player picks up at the start, keeps in the backpack
and leafs through in the hands. Original model at real-world size (A4-ish magazine, 40 pages).

Run: blender -b --factory-startup --python manual.py -- <output dir> [--preview]
Writes vr_item_manual.glb (+ palette .png, .blend; previews with --preview).

Frame (Blender): closed and face up (+Z = cover), top edge towards +Y, spine on the left along
the Y axis at x = 0, pages towards +X. The origin is the middle of the spine, where the hand
holds it. Separate objects:
  "Back"      back cover + back half of the pages (static)
  "Front"     front cover + front half of the pages; origin on the hinge (spine line, half
              thickness). Rotate it about its local Y from 0 to -180 deg to open the magazine.
  "Leaf"      one loose page on top of the right-hand pages, origin on the hinge; rotate it
              about Y from 0 to -180 deg to animate a page turn (hidden when not turning).
Page surfaces (real UVs 0..1, u left->right and v bottom->top as the reader sees the page;
material "ManualPage", whose albedo the game swaps for a page texture):
  "CoverArt"  on Front, outside (page 00)          "BackArt"   on Back, outside (last page)
  "PageLeft"  on Front, inside (left page, open)   "PageRight" on Back, inside (right page)
  "LeafFront" on Leaf, up side (right page)         "LeafBack"  on Leaf, down side (left page)
Markers: "Hinge" (spine line at half thickness), "PageCentre" (middle of the right page,
open), "PageCorner" (its top outer corner).
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
PAGES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "manual_pages")

W, H, T = 0.210, 0.275, 0.0050      # page width, height, closed thickness (m)
COVER = 0.0003                      # cover board thickness
INSET = 0.0012                      # pages sit a little inside the cover edges
GUT = 0.0001                        # pages run almost into the spine fold
LIFT = 0.00006                      # page surfaces float just above their block
HINGE = (0.0, 0.0, T / 2)


def _quad(name, x0, x1, y0, y1, z, up, uv_of):
    """Flat page surface with real UVs; up = face normal along +Z (else -Z)."""
    bm = bmesh.new()
    pts = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    if not up:
        pts.reverse()
    face = bm.faces.new([bm.verts.new((x, y, z)) for x, y in pts])
    uv = bm.loops.layers.uv.new("UVMap")
    for loop in face.loops:
        loop[uv].uv = uv_of(loop.vert.co.x, loop.vert.co.y)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj["page"] = True
    return obj


def _v(y):
    return (y + H / 2) / H


def _block(name, z0, z1):
    """Paper block: slightly inset from the covers, square edges."""
    return kit.box(name, (GUT, -H / 2 + INSET, z0), (W - INSET, H / 2 - INSET, z1), "white")


def _staples(z):
    parts = []
    for y in (-H / 4, H / 4):
        parts.append(kit.box("Staple", (-0.0005, y - 0.009, z), (0.0005, y + 0.009, z + 0.0004), "steel"))
    return parts


def manual():
    # Back half: cover board, paper block, rounded spine fold, staples in the gutter.
    back_cover = kit.box("BackCover", (0.0, -H / 2, 0.0), (W, H / 2, COVER), "white", bevel=0.0004)
    # Rounded spine fold, split on the hinge line: the lower quarter stays with Back, the upper
    # quarter turns with Front, so neither sticks out of the gutter when the magazine lies open.
    def spine_quarter(name, z_lo, z_hi):
        q = kit.cylinder(name, (0.0, -H / 2, T / 2), (0.0, H / 2, T / 2), T / 2, "white", segments=24)
        kit.cut(q, kit.box(name + "Cut", (0.0, -H, -0.01), (0.02, H, 0.02), "white"))
        kit.cut(q, kit.box(name + "Cut2", (-0.02, -H, z_lo), (0.02, H, z_hi), "white"))
        return q
    back = kit.join("Back", back_cover, _block("BackBlock", COVER, T / 2), spine_quarter("SpineLow", T / 2, 0.02), *_staples(T / 2))
    page_right = _quad("PageRight", GUT, W - INSET, -H / 2 + INSET, H / 2 - INSET, T / 2 + LIFT, True,
                       lambda x, y: ((x - GUT) / (W - INSET - GUT), _v(y)))
    back_art = _quad("BackArt", 0.0, W, -H / 2, H / 2, -LIFT, False, lambda x, y: ((W - x) / W, _v(y)))

    # Front half: hinged on the spine line.
    front_cover = kit.box("FrontCover", (0.0, -H / 2, T - COVER), (W, H / 2, T), "white", bevel=0.0004)
    front = kit.join("Front", front_cover, _block("FrontBlock", T / 2, T - COVER), spine_quarter("SpineHigh", -0.02, T / 2))
    cover_art = _quad("CoverArt", 0.0, W, -H / 2, H / 2, T + LIFT, True, lambda x, y: (x / W, _v(y)))
    page_left = _quad("PageLeft", GUT, W - INSET, -H / 2 + INSET, H / 2 - INSET, T / 2 - LIFT, False,
                      lambda x, y: ((W - INSET - x) / (W - INSET - GUT), _v(y)))
    kit.set_origin(front, HINGE)
    for part in (cover_art, page_left):
        kit.parent(part, front)

    # Loose turning page.
    z = T / 2 + 2 * LIFT
    leaf = kit.box("Leaf", (GUT, -H / 2 + INSET, z), (W - INSET, H / 2 - INSET, z + 0.0001), "white")
    leaf_front = _quad("LeafFront", GUT, W - INSET, -H / 2 + INSET, H / 2 - INSET, z + 0.0001 + LIFT, True,
                       lambda x, y: ((x - GUT) / (W - INSET - GUT), _v(y)))
    leaf_back = _quad("LeafBack", GUT, W - INSET, -H / 2 + INSET, H / 2 - INSET, z - LIFT, False,
                      lambda x, y: ((W - INSET - x) / (W - INSET - GUT), _v(y)))
    kit.set_origin(leaf, HINGE)
    for part in (leaf_front, leaf_back):
        kit.parent(part, leaf)

    parts = [back, page_right, back_art, front, leaf]
    markers = [("Hinge", HINGE), ("PageCentre", (W / 2, 0.0, T / 2)), ("PageCorner", (W - INSET, H / 2 - INSET, T / 2))]
    return parts, markers


def page_material():
    mat = bpy.data.materials.new("ManualPage")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.86, 0.86, 0.82, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.55       # coated magazine paper
    return mat


def show_pages(spread=1, turning=None):
    """Preview renders only: put page images on the page surfaces."""
    def image(n):
        path = os.path.join(PAGES, f"manual_page_{n:02d}.png")
        return bpy.data.images.load(path, check_existing=True) if os.path.exists(path) else None
    last = max(int(f[12:14]) for f in os.listdir(PAGES) if f.startswith("manual_page_"))
    left, right = 2 * spread, 2 * spread + 1
    faces = {"CoverArt": 0, "BackArt": last, "PageLeft": left, "PageRight": right}
    if turning is not None:      # the leaf carries the next right page over to the left
        faces.update({"PageRight": right + 2, "LeafFront": right, "LeafBack": left + 2})
    for name, n in faces.items():
        obj, img = bpy.data.objects.get(name), image(n)
        if obj is None or img is None:
            continue
        mat = bpy.data.materials.new(f"Preview_{name}")
        mat.use_nodes = True
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = img
        mat.node_tree.links.new(tex.outputs["Color"], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
        mat.node_tree.nodes.active = tex
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    bpy.data.objects["Leaf"].hide_render = turning is None
    for name in ("LeafFront", "LeafBack"):
        bpy.data.objects[name].hide_render = turning is None


def pose(front_deg, leaf_deg=None):
    bpy.data.objects["Front"].rotation_euler = (0.0, math.radians(-front_deg), 0.0)
    bpy.data.objects["Leaf"].rotation_euler = (0.0, math.radians(-(leaf_deg or 0.0)), 0.0)
    bpy.context.view_layer.update()


kit.reset()
root = kit.empty("MANUAL", size=0.05)
parts, markers = manual()
for part in parts:
    kit.parent(part, root)
for marker, at in markers:
    kit.empty(marker, at, root)

prefix = "vr_item_manual"
images = kit.palette_images(prefix, out_dir)
kit.assign_material(kit.palette_material(prefix + "_palette", images))
paper = page_material()
for obj in bpy.data.objects:
    if obj.get("page"):
        obj.data.materials.clear()
        obj.data.materials.append(paper)
bpy.data.objects["Leaf"].hide_set(True)          # shown by the game only while a page turns
kit.report()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, prefix + ".blend"))
kit.export_glb(os.path.join(out_dir, prefix + ".glb"))

if "--preview" in sys.argv:
    shots = [
        ("closed", 1, None, 0, None, dict(target=(W / 2, 0, 0), distance=0.62, azimuth=-70, elevation=48)),
        ("open", 1, None, 180, None, dict(target=(0, 0, 0), distance=0.66, azimuth=-90, elevation=72)),
        ("open_body", 2, None, 180, None, dict(target=(0, 0, 0), distance=0.66, azimuth=-90, elevation=72)),
        ("open_weapons", 5, None, 180, None, dict(target=(0, 0, 0), distance=0.66, azimuth=-90, elevation=72)),
        ("turning", 1, True, 180, 70, dict(target=(0, 0, 0.03), distance=0.70, azimuth=-80, elevation=35)),
        ("opening", 1, None, 115, None, dict(target=(0.04, 0, 0.04), distance=0.72, azimuth=-60, elevation=30)),
    ]
    for suffix, spread, turning, front_deg, leaf_deg, view in shots:
        show_pages(spread, turning)
        pose(front_deg, leaf_deg)
        kit.render_preview(os.path.join(out_dir, f"{prefix}_preview_{suffix}.png"), **view)
print("BUILD_DONE", prefix)
