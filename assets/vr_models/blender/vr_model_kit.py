"""Shared helpers for the scripted VR models, weapons and items (run inside Blender, see
../README.md).

Conventions (Blender side): metres, +Y = muzzle direction, +Z = up, +X = right.
The glTF exporter turns that into Godot's gun frame: barrel along -Z, sights +Y.

Every part gets its colour from a small palette texture: all UVs of a part sit on the
centre of one palette cell, so one material (albedo / roughness / metallic PNGs) covers
the whole gun. This matches how renderers/godot/project/vr_guns.gd builds its material.
"""
import math
import bpy
import bmesh
from mathutils import Matrix, Vector

GRID = 8           # palette cells per side
CELL = 8           # pixels per cell
SIZE = GRID * CELL

# name: (sRGB albedo, roughness, metallic)
PALETTE = {
    "polymer": ((30, 30, 32), 0.78, 0.0),
    "slide": ((38, 39, 42), 0.55, 0.55),
    "steel": ((78, 80, 84), 0.38, 0.9),
    "dot": ((235, 235, 225), 0.5, 0.0),
    "brass": ((200, 152, 78), 0.32, 1.0),
    "suppressor": ((46, 47, 48), 0.62, 0.45),
    "lam": ((28, 30, 28), 0.7, 0.0),
    "lens": ((120, 10, 10), 0.08, 0.0),
    "bore": ((4, 4, 4), 0.9, 0.0),
    "olive": ((70, 74, 52), 0.8, 0.0),
    "rubber": ((22, 22, 22), 0.95, 0.0),
    "aluminium": ((120, 122, 126), 0.35, 0.85),
    "explosive": ((190, 180, 150), 0.85, 0.0),
    "warning": ((180, 150, 40), 0.6, 0.0),
    "kraft": ((165, 128, 84), 0.9, 0.0),
    "red": ((170, 25, 22), 0.45, 0.0),
    "white": ((225, 225, 218), 0.6, 0.0),
    "blue": ((40, 70, 140), 0.5, 0.0),
    "cloth": ((110, 100, 82), 0.95, 0.0),
    "glass": ((30, 45, 40), 0.05, 0.2),
    "green": ((40, 150, 70), 0.4, 0.0),
    "screen": ((6, 14, 10), 0.2, 0.0),
    "wood": ((86, 58, 38), 0.68, 0.0),
    "graphite": ((36, 37, 39), 0.58, 0.15),        # watch case/bezel: matt black, satin edges
    "engrave": ((178, 180, 178), 0.6, 0.0),
    "black_rubber": ((30, 30, 31), 0.9, 0.0),
    "watch_steel": ((50, 51, 54), 0.35, 0.55),   # watch screws, pushers, buckle: blackened steel
    "pal_black": ((14, 14, 15), 0.82, 0.0),      # PAL key: matt black card
    "pal_yellow": ((250, 196, 12), 0.35, 0.0),   # PAL key shapes: normal, hot, cold (glossy enamel)
    "pal_red": ((228, 58, 50), 0.35, 0.0),
    "pal_cyan": ((40, 178, 204), 0.35, 0.0),
    "copper": ((176, 96, 56), 0.3, 1.0),          # bullet jackets (M60 belt)
    "canvas": ((84, 88, 58), 0.95, 0.0),          # olive drab canvas (M60 ammo pouch)
    "parkerized": ((44, 46, 44), 0.7, 0.35),      # phosphated steel (M60 receiver)
    "launcher": ((40, 43, 35), 0.62, 0.1),        # Stinger launch tube: dark olive, nearly black
    "window": ((112, 84, 168), 0.08, 0.25),       # its infrared window: violet coating
    "marking": ((238, 160, 34), 0.55, 0.0),       # its orange squares
}
ORDER = list(PALETTE.keys())


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = 'METRIC'
    scene.unit_settings.scale_length = 1.0


def cell_uv(color):
    index = ORDER.index(color)
    col, row = index % GRID, index // GRID
    return ((col + 0.5) / GRID, 1.0 - (row + 0.5) / GRID)


def paint(obj, color):
    """Point every UV of obj at its palette cell."""
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv = cell_uv(color)
    for loop in mesh.uv_layers.active.data:
        loop.uv = uv
    obj["palette"] = color
    return obj


def _link(obj, parent=None):
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def empty(name, location=(0, 0, 0), parent=None, size=0.01):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = 'PLAIN_AXES'
    obj.empty_display_size = size
    _link(obj, parent)
    obj.matrix_world = Matrix.Translation(Vector(location))
    return obj


def prism(name, outline, half_width, color, holes=(), bevel=0.0015, x=0.0, resolution=2):
    """Side profile (list of (y, z) points, plus optional hole outlines) extruded along X.

    half_width: half the thickness along X; x: centre of the part along X."""
    curve = bpy.data.curves.new(name + "_curve", 'CURVE')
    curve.dimensions = '2D'
    curve.fill_mode = 'BOTH'
    curve.extrude = max(half_width - bevel, 0.0001)
    curve.bevel_depth = bevel
    curve.bevel_resolution = resolution
    for points in (outline, *holes):
        spline = curve.splines.new('POLY')
        spline.points.add(len(points) - 1)
        for point, (y, z) in zip(spline.points, points):
            point.co = (y, z, 0.0, 1.0)
        spline.use_cyclic_u = True
    obj = bpy.data.objects.new(name, curve)
    _link(obj)
    # Curve local X -> world Y, local Y -> world Z, local Z (extrude) -> world X.
    obj.matrix_world = Matrix(((0, 0, 1, x), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    return _to_mesh(obj, color)


def inset(points, d):
    """Polygon offset inwards by d (negative: outwards). prism() bevels grow the outline by the
    bevel size, so an outline inset by it ends up exactly where it was drawn."""
    n = len(points)
    area = sum(points[i][0] * points[(i + 1) % n][1] - points[(i + 1) % n][0] * points[i][1] for i in range(n))
    turn = 1.0 if area > 0 else -1.0
    result = []
    for i in range(n):
        p0, p1, p2 = points[i - 1], points[i], points[(i + 1) % n]
        normals = []
        for q0, q1 in ((p0, p1), (p1, p2)):
            dx, dy = q1[0] - q0[0], q1[1] - q0[1]
            length = math.hypot(dx, dy)
            normals.append((-dy / length * turn, dx / length * turn))
        bx, by = normals[0][0] + normals[1][0], normals[0][1] + normals[1][1]
        scale = 2.0 * d / max(bx * bx + by * by, 0.5)
        result.append((p1[0] + bx * scale, p1[1] + by * scale))
    return result


def curve(p0, p1, p2, steps=5):
    """Points of a quadratic curve from p0 to p2 (both included)."""
    return [tuple((1 - t) ** 2 * a + 2 * t * (1 - t) * b + t * t * c for a, b, c in zip(p0, p1, p2))
            for t in (i / steps for i in range(steps + 1))]


def box(name, minimum, maximum, color, bevel=0.0):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    lo, hi = Vector(minimum), Vector(maximum)
    centre, size = (lo + hi) / 2, hi - lo
    for v in bm.verts:
        v.co = Vector((v.co.x * size.x, v.co.y * size.y, v.co.z * size.z)) + centre
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect='EDGES')
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    return paint(obj, color)


def cylinder(name, start, end, radius, color, segments=16, cap_radius=None):
    """Cylinder from start to end (points)."""
    start, end = Vector(start), Vector(end)
    axis = end - start
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius,
                          radius2=cap_radius if cap_radius is not None else radius, depth=axis.length)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    rot = Vector((0, 0, 1)).rotation_difference(axis.normalized()).to_matrix().to_4x4()
    obj.matrix_world = Matrix.Translation((start + end) / 2) @ rot
    apply_transform(obj)
    _smooth(obj)
    return paint(obj, color)


def sphere(name, centre, radius, color, segments=16, rings=8, scale=(1, 1, 1), flat=False):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=radius)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2])) + Vector(centre)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    if not flat:
        _smooth(obj)
    return paint(obj, color)


def _smooth(obj):
    for poly in obj.data.polygons:
        poly.use_smooth = True
    mod = obj.modifiers.new("smooth", 'SMOOTH_BY_ANGLE') if hasattr(bpy.types, "SmoothByAngleModifier") else None
    if mod is None:
        try:
            obj.data.set_sharp_from_angle(angle=math.radians(40))
        except AttributeError:
            pass
    else:
        apply_modifiers(obj)


def _to_mesh(obj, color):
    bpy.context.view_layer.objects.active = obj
    for other in bpy.context.selected_objects:
        other.select_set(False)
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    obj = bpy.context.view_layer.objects.active
    apply_transform(obj)
    try:
        obj.data.set_sharp_from_angle(angle=math.radians(35))
    except AttributeError:
        pass
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return paint(obj, color)


def apply_transform(obj):
    obj.data.transform(obj.matrix_world)
    obj.matrix_world = Matrix.Identity(4)


def apply_modifiers(obj):
    bpy.context.view_layer.objects.active = obj
    for other in bpy.context.selected_objects:
        other.select_set(False)
    obj.select_set(True)
    for mod in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def cut(target, *cutters):
    """Boolean-subtract cutters from target, then delete the cutters."""
    for cutter in cutters:
        mod = target.modifiers.new("cut", 'BOOLEAN')
        mod.operation = 'DIFFERENCE'
        mod.solver = 'EXACT'
        mod.object = cutter
        cutter.hide_set(True)
        apply_modifiers(target)
        bpy.data.objects.remove(cutter, do_unlink=True)
    return target


def join(name, *objs):
    """Join objs into the first one (each keeps its own palette UVs)."""
    base = objs[0]
    bpy.context.view_layer.objects.active = base
    for other in bpy.context.selected_objects:
        other.select_set(False)
    for obj in objs:
        obj.select_set(True)
    bpy.ops.object.join()
    base.name = name
    base.data.name = name
    return base


def set_origin(obj, point):
    """Move the object's origin to point (world) without moving its geometry."""
    point = Vector(point)
    obj.data.transform(Matrix.Translation(-point))
    obj.matrix_world = Matrix.Translation(point)
    bpy.context.view_layer.update()
    return obj


def parent(child, parent_obj):
    bpy.context.view_layer.update()
    world = child.matrix_world.copy()
    child.parent = parent_obj
    child.matrix_world = world
    return child


def rotate_about(obj, pivot, axis, degrees):
    """Rotate mesh data around a world pivot (for parts modelled in a local frame)."""
    rot = Matrix.Rotation(math.radians(degrees), 4, axis)
    m = Matrix.Translation(Vector(pivot)) @ rot @ Matrix.Translation(-Vector(pivot))
    obj.data.transform(m)
    return obj


def palette_images(prefix, out_dir):
    """Write <prefix>_albedo.png / _roughness.png / _metallic.png and return the albedo image."""
    import os
    images = {}
    for kind in ("albedo", "roughness", "metallic"):
        img = bpy.data.images.new(f"{prefix}_{kind}", SIZE, SIZE, alpha=False)
        if kind != "albedo":        # before the pixels: changing it afterwards clears them
            img.colorspace_settings.name = 'Non-Color'
        px = [0.0] * (SIZE * SIZE * 4)
        for index, name in enumerate(ORDER):
            rgb, rough, metal = PALETTE[name]
            if kind == "albedo":
                value = tuple(c / 255.0 for c in rgb)
            elif kind == "roughness":
                value = (rough,) * 3
            else:
                value = (metal,) * 3
            col, row = index % GRID, index // GRID
            for y in range(CELL):
                for x in range(CELL):
                    # Blender image rows go bottom-up.
                    py = SIZE - 1 - (row * CELL + y)
                    px_i = (py * SIZE + col * CELL + x) * 4
                    px[px_i:px_i + 4] = [value[0], value[1], value[2], 1.0]
        img.pixels = px
        path = os.path.join(out_dir, f"{prefix}_{kind}.png")
        img.filepath_raw = path
        img.file_format = 'PNG'
        img.save()
        images[kind] = img
    return images


def palette_material(name, images):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bsdf = nodes.get("Principled BSDF")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = images["albedo"]
    tex.interpolation = 'Closest'
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    rough = nodes.new("ShaderNodeTexImage")
    rough.image = images["roughness"]
    rough.interpolation = 'Closest'
    mat.node_tree.links.new(rough.outputs["Color"], bsdf.inputs["Roughness"])
    metal = nodes.new("ShaderNodeTexImage")
    metal.image = images["metallic"]
    metal.interpolation = 'Closest'
    mat.node_tree.links.new(metal.outputs["Color"], bsdf.inputs["Metallic"])
    return mat


def assign_material(mat):
    """Palette material on every mesh, except those flagged obj["own_material"] (printed or
    clear surfaces that carry their own material)."""
    for obj in bpy.data.objects:
        if obj.type == 'MESH' and not obj.get("own_material"):
            obj.data.materials.clear()
            obj.data.materials.append(mat)


def export_glb(path, **options):
    """options: extra glTF exporter settings (e.g. export_animation_mode='NLA_TRACKS')."""
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True,
                              export_apply=True, export_extras=True, use_visible=False, **options)


def report():
    """Print each part's bounds in Godot gun-frame coordinates (x, z, -y)."""
    bpy.context.view_layer.update()
    for obj in sorted(bpy.data.objects, key=lambda o: o.name):
        m = obj.matrix_world
        if obj.type == 'MESH':
            pts = [m @ Vector(c) for c in obj.bound_box]
            lo = Vector((min(p.x for p in pts), min(p.z for p in pts), min(-p.y for p in pts)))
            hi = Vector((max(p.x for p in pts), max(p.z for p in pts), max(-p.y for p in pts)))
            print(f"PART {obj.name:14s} tris~{len(obj.data.polygons):5d} godot min {tuple(round(v, 4) for v in lo)} max {tuple(round(v, 4) for v in hi)}")
        else:
            t = m.translation
            print(f"POINT {obj.name:14s} godot {(round(t.x, 4), round(t.z, 4), round(-t.y, 4))}")


def render_preview(path, target=(0, 0, 0), distance=0.55, azimuth=-60, elevation=15, lens=50, engine='BLENDER_WORKBENCH'):
    """engine 'CYCLES' for models with clear or printed surfaces (soft studio light)."""
    scene = bpy.context.scene
    scene.render.engine = engine
    scene.display.shading.light = 'STUDIO'
    scene.display.shading.color_type = 'TEXTURE'
    scene.display.shading.show_cavity = True
    scene.display.shading.show_shadows = False
    lights = []
    if engine == 'CYCLES':
        scene.cycles.device = 'CPU'
        scene.cycles.samples = 48
        scene.cycles.use_denoising = True
        scene.view_settings.view_transform = 'Standard'
        az0 = math.radians(azimuth)
        for name, energy, size, daz, el0, dist in (("Key", 16.0, 0.6, 35, 50, 0.9), ("Fill", 6.0, 0.9, -70, 15, 0.9), ("Rim", 10.0, 0.4, 170, 40, 0.9)):
            light = bpy.data.lights.new(name, 'AREA')
            light.energy, light.size = energy, size
            obj = bpy.data.objects.new("Preview" + name, light)
            a, e = az0 + math.radians(daz), math.radians(el0)
            obj.location = Vector(target) + Vector((math.cos(e) * math.cos(a), math.cos(e) * math.sin(a), math.sin(e))) * dist
            obj.rotation_euler = (Vector(target) - obj.location).to_track_quat('-Z', 'Y').to_euler()
            scene.collection.objects.link(obj)
            lights.append(obj)
    scene.render.resolution_x = 1400
    scene.render.resolution_y = 900
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("w") if scene.world is None else scene.world
    scene.world = world
    if engine == 'CYCLES':
        world.use_nodes = True
        world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.16, 0.16, 0.17, 1.0)
        world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
    cam_data = bpy.data.cameras.new("preview")
    cam_data.lens = lens
    cam_data.clip_start = 0.002
    cam = bpy.data.objects.new("PreviewCamera", cam_data)
    scene.collection.objects.link(cam)
    az, el = math.radians(azimuth), math.radians(elevation)
    t = Vector(target)
    if distance is None:
        # Frame the whole model: centre of its bounds, distance from its size.
        bpy.context.view_layer.update()
        pts = [o.matrix_world @ Vector(c) for o in bpy.data.objects if o.type == 'MESH' for c in o.bound_box]
        lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        t = (lo + hi) / 2
        size = hi - lo
        distance = max(size.length * 1.6, max(size.z, 0.6 * max(size.x, size.y)) * 2.6, 0.12)
    cam.location = t + Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))) * distance
    direction = t - cam.location
    cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    for obj in lights:
        bpy.data.objects.remove(obj, do_unlink=True)


def torus(name, centre, axis, major, minor, color, segments=20, ring=6):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=segments, minor_segments=ring)
    obj = bpy.context.active_object
    obj.name = name
    rot = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized()).to_matrix().to_4x4()
    obj.matrix_world = Matrix.Translation(Vector(centre)) @ rot
    apply_transform(obj)
    _smooth(obj)
    return paint(obj, color)


def suppressor(y0, z0=0.0, thread=False):
    """Parts of the pistol suppressor (174 mm, 35 mm across) from y0 forwards, axis at height z0:
    knurled coupling ring, two-piece dimpled body, bevelled front cap with a real bore."""
    radius, length = 0.0175, 0.174
    profile = [(0.0, 0.0), (0.0146, 0.0), (0.0156, 0.0010), (0.0156, 0.0150), (0.0146, 0.0160), (0.0142, 0.0160), (0.0142, 0.0190),
               (0.0158, 0.0190), (0.0162, 0.0196), (0.0162, 0.0330), (radius, 0.0360), (radius, 0.0995), (0.0168, 0.1000), (0.0168, 0.1024),
               (radius, 0.1029), (radius, 0.1680), (0.0158, length), (0.0075, length), (0.0062, length - 0.0012), (0.0062, 0.1500), (0.0, 0.1500)]
    body = lathe("SupBody", profile, "suppressor", segments=40)
    body.data.transform(Matrix.Translation((0, y0, z0)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
    parts = [body, cylinder("SupBore", (0, y0 + 0.1500, z0), (0, y0 + 0.1510, z0), 0.0062, "bore", segments=24)]
    for k in range(32):     # knurled coupling ring
        a = 2 * math.pi * k / 32
        c, s = math.cos(a) * 0.0156, math.sin(a) * 0.0156
        parts.append(cylinder("SupKnurl", (c, y0 + 0.0020, z0 + s), (c, y0 + 0.0140, z0 + s), 0.0009, "suppressor", segments=4))
    for row, y in enumerate((0.046, 0.068, 0.090, 0.112, 0.136, 0.158)):
        for k in range(8):
            a = 2 * math.pi * (k + 0.5 * (row % 2)) / 8
            c, s = math.cos(a), math.sin(a)
            parts.append(cylinder("SupDimple", (c * (radius - 0.0010), y0 + y, z0 + s * (radius - 0.0010)),
                                  (c * (radius + 0.00025), y0 + y, z0 + s * (radius + 0.00025)), 0.0023, "bore", segments=12))
    if thread:
        parts.append(cylinder("SupStub", (0, y0 - 0.0090, z0), (0, y0 + 0.0010, z0), 0.0084, "steel", segments=28))
        parts += [torus("SupThread", (0, y0 - 0.0080 + k * 0.0015, z0), (0, 1, 0), 0.0084, 0.0006, "steel", segments=28, ring=5) for k in range(5)]
        parts.append(cylinder("SupStubBore", (0, y0 - 0.0090, z0), (0, y0 - 0.0094, z0), 0.0060, "bore", segments=20))
    return parts


def text(name, body, centre, size, depth, color, rotation=(math.radians(90), 0, 0), bold=0.0):
    """Raised lettering (factual markings such as warning text); bold thickens the strokes (m)."""
    curve = bpy.data.curves.new(name, 'FONT')
    curve.body = body
    curve.size = size
    curve.extrude = depth
    curve.offset = bold
    curve.align_x = 'CENTER'
    curve.align_y = 'CENTER'
    obj = bpy.data.objects.new(name, curve)
    _link(obj)
    obj.matrix_world = Matrix.Translation(Vector(centre)) @ Matrix.Rotation(rotation[2], 4, 'Z') @ Matrix.Rotation(rotation[0], 4, 'X')
    return _to_mesh(obj, color)


def finish(prefix, out_dir, previews=(), before_preview=None, export_options=None):
    """Palette material, report, .blend + .glb, optional preview renders [(suffix, kwargs)].
    before_preview(out_dir) may dress the scene for the renders only (after the export);
    export_options go to the glTF exporter (animated models)."""
    import os
    images = palette_images(prefix, out_dir)
    assign_material(palette_material(prefix + "_palette", images))
    report()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, prefix + ".blend"))
    export_glb(os.path.join(out_dir, prefix + ".glb"), **(export_options or {}))
    import sys
    if "--preview" in sys.argv:
        if before_preview is not None:
            before_preview(out_dir)
        for suffix, kwargs in previews:
            render_preview(os.path.join(out_dir, f"{prefix}_preview_{suffix}.png"), **kwargs)
    print("BUILD_DONE", prefix)


def out_dir_from_args(default):
    import os, sys
    out = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv and len(sys.argv) > sys.argv.index("--") + 1 else default
    os.makedirs(out, exist_ok=True)
    return out


def lathe(name, profile, color, segments=24, axis_point=(0, 0, 0)):
    """Surface of revolution around Z: profile = [(radius, z), ...] from bottom to top."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segments):
            a = 2 * math.pi * i / segments
            ring.append(bm.verts.new((axis_point[0] + math.cos(a) * r, axis_point[1] + math.sin(a) * r, axis_point[2] + z)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(segments):
            bm.faces.new((a[i], a[(i + 1) % segments], b[(i + 1) % segments], b[i]))
    for ring, flip in ((rings[0], True), (rings[-1], False)):
        if profile[0 if flip else -1][0] > 1e-5:
            bm.faces.new(list(reversed(ring)) if flip else ring)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    _smooth(obj)
    return paint(obj, color)


def sheet(name, nu, nv, fn, color, thickness=0.0):
    """Grid surface: fn(u, v) -> (x, y, z) for u, v in [0, 1]; optional solidify."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    verts = [[bm.verts.new(fn(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
    for i in range(nu):
        for j in range(nv):
            bm.faces.new((verts[i][j], verts[i + 1][j], verts[i + 1][j + 1], verts[i][j + 1]))
    if thickness > 0:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        res = bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thickness)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    _smooth(obj)
    return paint(obj, color)


def tube(name, points, radius, color):
    """Round tube along points (poly curve with bevel)."""
    curve = bpy.data.curves.new(name, 'CURVE')
    curve.dimensions = '3D'
    curve.bevel_depth = radius
    curve.bevel_resolution = 2
    curve.use_fill_caps = True
    spline = curve.splines.new('POLY')
    spline.points.add(len(points) - 1)
    for point, co in zip(spline.points, points):
        point.co = (co[0], co[1], co[2], 1.0)
    obj = bpy.data.objects.new(name, curve)
    _link(obj)
    return _to_mesh(obj, color)


def strap(name, points, width, thick, color, up=(0, 0, 1), across=None):
    """Flat strap (rectangular cross-section) along points. `across` fixes the direction of
    the strap's width (e.g. (1, 0, 0) for a strap running over a shoulder); otherwise the
    width lies along tangent x up."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    pts = [Vector(p) for p in points]
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        if across is not None:
            side = Vector(across) - t * t.dot(Vector(across))
        else:
            side = t.cross(Vector(up))
        if side.length < 1e-6:
            side = t.cross(Vector((1, 0, 0)))
        side.normalize()
        n = side.cross(t).normalized()
        ring = [bm.verts.new(p + side * sx * width / 2 + n * sy * thick / 2) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(4):
            bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    _link(obj)
    return paint(obj, color)
