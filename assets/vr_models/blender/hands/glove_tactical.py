"""Black tactical glove texture for the VR glove (Blender, headless).

usage: blender -b --factory-startup --python glove_tactical.py -- in.gltf out.gltf out_dir name [size]
- builds the glove mesh from the glTF arrays (skeleton/skin untouched),
- unwraps it (Smart UV Project, one unique layout),
- bakes a procedural leather (object-space grain, so no seams) to albedo / normal /
  roughness, plus a ribbed knit cuff with a stitched seam at the wrist,
- writes a glTF whose mesh is re-split by the new UVs and has an embedded PBR material.
"""
import sys, os, json, base64, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import bpy
from gltfio import Gltf, COMP

argv = sys.argv[sys.argv.index("--") + 1:]
src, dst, out_dir, name = argv[:4]
SIZE = int(argv[4]) if len(argv) > 4 else 2048
os.makedirs(out_dir, exist_ok=True)

g = Gltf(src)
j = g.j
prim = j["meshes"][0]["primitives"][0]
A = prim["attributes"]
P = g.acc(A["POSITION"]).astype(np.float64)
JO = g.acc(A["JOINTS_0"])
WE = g.acc(A["WEIGHTS_0"])
T = g.acc(prim["indices"]).reshape(-1, 3)

# weld by position; drop unused vertices
key, weld = {}, np.zeros(len(P), int)
for i, p in enumerate(P):
    weld[i] = key.setdefault(tuple(np.round(p, 6)), len(key))
WP = np.zeros((len(key), 3)); WP[weld] = P
first = {}
for i in range(len(P)): first.setdefault(weld[i], i)
F = weld[T]
used = sorted(set(F.ravel()))
remap = {v: k for k, v in enumerate(used)}
F = np.vectorize(remap.get)(F)
VP = WP[used]
src_of = [first[v] for v in used]

bpy.ops.wm.read_factory_settings(use_empty=True)
me = bpy.data.meshes.new("glove")
me.from_pydata(VP.tolist(), [], F.tolist())
me.update()
for poly in me.polygons: poly.use_smooth = True
ob = bpy.data.objects.new("glove", me)
bpy.context.scene.collection.objects.link(ob)
bpy.context.view_layer.objects.active = ob
ob.select_set(True)

# unique UV layout
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.006, area_weight=0.0, scale_to_bounds=False)
bpy.ops.object.mode_set(mode="OBJECT")

# wrist geometry for the cuff (fingers point to -Z, the wrist opening is at +Z)
zmax = VP[:, 2].max()
cuff_z = zmax - 0.024
ring = VP[VP[:, 2] > zmax - 0.01]
wc = ring.mean(0)

# ---------------------------------------------------------------- material
# Black tactical glove, procedural in object space (no seams across UV islands):
# woven cordura back, moulded rubber knuckle guard + finger joint pads, synthetic-leather
# palm with a dotted grip print, stitched panel seams, neoprene cuff with a velcro strap.
# Object space: fingers along -Z, wrist opening at +Z, back of the hand at +X (right glove;
# the left glove is mirrored, so X is flipped first).
MIRROR = 1.0 if "right" in name else -1.0
sk_ = j["skins"][0]
ibm_ = g.acc(sk_["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
jn_ = [j["nodes"][k]["name"] for k in sk_["joints"]]
H_ = {n: np.linalg.inv(ibm_[i])[:3, 3] for i, n in enumerate(jn_)}
sfx = "_R" if "right" in name else "_L"
KN = [H_[f + "_Proximal" + sfx] for f in ("Index", "Middle", "Ring", "Little")]     # knuckles
J2 = [H_[f + "_Intermediate" + sfx] for f in ("Index", "Middle", "Ring", "Little")]  # 2nd joints
kz = np.polyfit([k[1] for k in KN], [k[2] for k in KN], 2)                          # knuckle line z(y)

zmax = VP[:, 2].max()
cuff_z = zmax - 0.026

mat = bpy.data.materials.new("glove_tactical")
mat.use_nodes = True
nt = mat.node_tree
N, L = nt.nodes, nt.links
for n in list(N): N.remove(n)
out = N.new("ShaderNodeOutputMaterial")
bsdf = N.new("ShaderNodeBsdfPrincipled")
L.new(bsdf.outputs[0], out.inputs[0])
tc = N.new("ShaderNodeTexCoord")


def node(t, **kw):
    n = N.new(t)
    for k, v in kw.items():
        if k.startswith("in_"):
            n.inputs[int(k[3:]) if k[3:].isdigit() else k[3:]].default_value = v
        else:
            setattr(n, k, v)
    return n


def math(op, a, b=None, clamp=False):
    n = node("ShaderNodeMath", operation=op, use_clamp=clamp)
    for i, x in enumerate((a, b)):
        if x is None: continue
        if isinstance(x, (int, float)): n.inputs[i].default_value = float(x)
        else: L.new(x, n.inputs[i])
    return n.outputs[0]


def sm(x, a, b):
    """smoothstep from a (0) to b (1); a > b gives the inverted step"""
    n = node("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP", clamp=True)
    L.new(x, n.inputs["Value"])
    n.inputs["From Min"].default_value = a; n.inputs["From Max"].default_value = b
    return n.outputs[0]


def mixf(fac, a, b):
    n = node("ShaderNodeMix", data_type="FLOAT")
    for i, x in ((0, fac), (2, a), (3, b)):
        if isinstance(x, (int, float)): n.inputs[i].default_value = float(x)
        else: L.new(x, n.inputs[i])
    return n.outputs[0]


def rgb(c):
    n = node("ShaderNodeRGB"); n.outputs[0].default_value = (*c, 1.0); return n.outputs[0]


def mixc(fac, a, b):
    n = node("ShaderNodeMix", data_type="RGBA")
    if isinstance(fac, (int, float)): n.inputs["Factor"].default_value = fac
    else: L.new(fac, n.inputs["Factor"])
    L.new(a, n.inputs[6]); L.new(b, n.inputs[7])
    return n.outputs[2]


def vmul(v, s):
    n = node("ShaderNodeVectorMath", operation="MULTIPLY"); L.new(v, n.inputs[0]); n.inputs[1].default_value = s
    return n.outputs[0]


def maxf(a, b): return math("MAXIMUM", a, b)


co = vmul(tc.outputs["Object"], (MIRROR, 1.0, 1.0))
nrm = vmul(tc.outputs["Normal"], (MIRROR, 1.0, 1.0))
sep = node("ShaderNodeSeparateXYZ"); L.new(co, sep.inputs[0])
sn = node("ShaderNodeSeparateXYZ"); L.new(nrm, sn.inputs[0])
x, y, z = sep.outputs[0], sep.outputs[1], sep.outputs[2]
nx = sn.outputs[0]

# --- regions
cuff = sm(z, cuff_z - 0.0004, cuff_z + 0.0004)
back = sm(nx, -0.05, 0.25)                       # back panel vs palm
hand = math("SUBTRACT", 1.0, cuff)


def dist2(py, pz):
    return math("SQRT", math("ADD", math("POWER", math("SUBTRACT", y, py), 2.0), math("POWER", math("SUBTRACT", z, pz), 2.0)))


# knuckle guard: a band along the knuckle line on the back, with one moulded dome per knuckle
zk = math("ADD", math("ADD", math("MULTIPLY", math("POWER", y, 2.0), float(kz[0])), math("MULTIPLY", y, float(kz[1]))), float(kz[2]))
dk = math("SUBTRACT", z, zk)                     # + towards the wrist
yspan = math("MULTIPLY", sm(y, KN[3][1] - 0.011, KN[3][1] - 0.007), sm(y, KN[0][1] + 0.012, KN[0][1] + 0.008))
zspan = math("MULTIPLY", sm(dk, -0.0065, -0.0045), sm(dk, 0.0175, 0.0155))
guard = math("MULTIPLY", math("MULTIPLY", zspan, yspan), math("MULTIPLY", sm(nx, 0.2, 0.4), hand))
# moulded domes: rounded profile per knuckle, grooves between them
domes = None
for k in KN:
    d = dist2(float(k[1]), float(k[2]) + 0.0045)
    prof = math("POWER", math("SUBTRACT", 1.0, math("MINIMUM", math("DIVIDE", d, 0.0095), 1.0)), 0.6)
    domes = prof if domes is None else maxf(domes, prof)
grooves = None
for k0, k1 in zip(KN[:-1], KN[1:]):
    ym = float(k0[1] + k1[1]) / 2
    gr = sm(math("ABSOLUTE", math("SUBTRACT", y, ym)), 0.0009, 0.0003)
    grooves = gr if grooves is None else maxf(grooves, gr)
domes = math("MULTIPLY", domes, guard)
grooves = math("MULTIPLY", grooves, guard)
# second-joint flex pads: oval along the finger, ribbed across
pads = None
for k in J2:
    dy = math("DIVIDE", math("SUBTRACT", y, float(k[1])), 0.0068)
    dz = math("DIVIDE", math("SUBTRACT", z, float(k[2]) + 0.001), 0.011)
    d = math("SQRT", math("ADD", math("POWER", dy, 2.0), math("POWER", dz, 2.0)))
    p = sm(d, 1.0, 0.85)
    pads = p if pads is None else maxf(pads, p)
pads = math("MULTIPLY", math("MULTIPLY", pads, sm(nx, 0.2, 0.45)), hand)
ribs = math("MULTIPLY", math("ADD", math("SINE", math("MULTIPLY", z, 1400.0)), 1.0), 0.5)
rubber = maxf(guard, pads)
# edges of the rubber parts -> a sewn border just outside them
rub_edge = math("MULTIPLY", math("SUBTRACT", 1.0, math("ABSOLUTE", math("SUBTRACT", math("MULTIPLY", rubber, 2.0), 1.0))), 1.0)

# velcro strap on the back of the cuff
strap = math("MULTIPLY", math("MULTIPLY", sm(z, cuff_z + 0.0035, cuff_z + 0.005), sm(z, zmax - 0.004, zmax - 0.0055)),
             math("MULTIPLY", sm(nx, 0.0, 0.3), math("MULTIPLY", sm(y, -0.045, -0.038), sm(y, 0.036, 0.029))))

# --- stitches: dashed thread lines
dash_z = math("GREATER_THAN", math("SINE", math("MULTIPLY", z, 2600.0)), 0.0)
dash_y = math("GREATER_THAN", math("SINE", math("MULTIPLY", math("ADD", y, x), 2600.0)), 0.0)
side_seam = math("LESS_THAN", math("ABSOLUTE", math("SUBTRACT", nx, 0.1)), 0.035)          # back/palm join
side_stitch = math("MULTIPLY", math("MULTIPLY", math("LESS_THAN", math("ABSOLUTE", math("SUBTRACT", nx, 0.19)), 0.022), dash_z), hand)
cuff_seam = math("LESS_THAN", math("ABSOLUTE", math("SUBTRACT", z, cuff_z)), 0.0005)
cuff_stitch = math("MULTIPLY", math("LESS_THAN", math("ABSOLUTE", math("SUBTRACT", z, cuff_z - 0.0022)), 0.00045), dash_y)
rub_stitch = math("MULTIPLY", math("MULTIPLY", sm(rub_edge, 0.15, 0.35), math("SUBTRACT", 1.0, sm(rubber, 0.3, 0.5))), dash_y)
rub_stitch = math("MULTIPLY", math("GREATER_THAN", math("ADD", rub_stitch, 0.0), 0.5), 1.0)
strap_edge = math("MULTIPLY", math("SUBTRACT", 1.0, math("ABSOLUTE", math("SUBTRACT", math("MULTIPLY", strap, 2.0), 1.0))), 1.0)
strap_stitch = math("MULTIPLY", math("GREATER_THAN", strap, 0.9), math("LESS_THAN", strap, 0.985))
strap_stitch = math("MULTIPLY", strap_stitch, dash_y)
stitch = maxf(maxf(side_stitch, cuff_stitch), maxf(rub_stitch, strap_stitch))
stitch = math("MULTIPLY", stitch, math("SUBTRACT", 1.0, side_seam))
seams = maxf(math("MULTIPLY", side_seam, hand), cuff_seam)

# --- micro surfaces

# cordura weave: two crossing thread sets, ~0.7 mm
wa = math("SINE", math("MULTIPLY", math("ADD", y, z), 9000.0))
wb = math("SINE", math("MULTIPLY", math("SUBTRACT", y, z), 9000.0))
weave = math("MULTIPLY", math("ADD", math("MULTIPLY", wa, wb), 1.0), 0.5)
fib = node("ShaderNodeTexNoise", in_Scale=2200.0, in_Detail=2.0); L.new(co, fib.inputs["Vector"])
grip = node("ShaderNodeTexVoronoi", feature="F1", in_Scale=950.0, in_Randomness=0.0); L.new(co, grip.inputs["Vector"])
dots = sm(grip.outputs["Distance"], 0.32, 0.24)
pal = node("ShaderNodeTexNoise", in_Scale=700.0, in_Detail=5.0, in_Roughness=0.6); L.new(co, pal.inputs["Vector"])
mot = node("ShaderNodeTexNoise", in_Scale=30.0, in_Detail=3.0); L.new(co, mot.inputs["Vector"])
neo = node("ShaderNodeTexNoise", in_Scale=1500.0, in_Detail=1.0); L.new(co, neo.inputs["Vector"])
hook = node("ShaderNodeTexNoise", in_Scale=5000.0, in_Detail=0.0); L.new(co, hook.inputs["Vector"])

# --- height
h_back = math("MULTIPLY", math("ADD", math("MULTIPLY", weave, 0.6), math("MULTIPLY", fib.outputs["Fac"], 0.4)), 0.35)
h_palm = math("ADD", math("MULTIPLY", pal.outputs["Fac"], 0.25), math("MULTIPLY", dots, 0.45))
h_hand = mixf(back, h_palm, h_back)
h_hand = math("ADD", h_hand, math("MULTIPLY", rubber, 1.4))
h_hand = math("ADD", h_hand, math("MULTIPLY", domes, 2.2))
h_hand = math("SUBTRACT", h_hand, math("MULTIPLY", grooves, 1.2))
h_hand = math("ADD", h_hand, math("MULTIPLY", math("MULTIPLY", pads, ribs), 0.7))
h_cuff = math("ADD", math("MULTIPLY", neo.outputs["Fac"], 0.25), math("MULTIPLY", strap, 1.3))
h_cuff = math("ADD", h_cuff, math("MULTIPLY", math("MULTIPLY", strap, hook.outputs["Fac"]), 0.5))
h = mixf(cuff, h_hand, h_cuff)
h = math("ADD", h, math("MULTIPLY", stitch, 0.55))
h = math("SUBTRACT", h, math("MULTIPLY", seams, 0.9))
bump = node("ShaderNodeBump", in_Strength=0.8, in_Distance=0.0005)
L.new(h, bump.inputs["Height"])
L.new(bump.outputs[0], bsdf.inputs["Normal"])

# --- colour (linear), all near-black
c_back = mixc(mot.outputs["Fac"], rgb((0.0085, 0.009, 0.0095)), rgb((0.0125, 0.013, 0.0135)))
c_back = mixc(math("MULTIPLY", weave, 0.5), c_back, rgb((0.016, 0.0165, 0.017)))
c_palm = mixc(pal.outputs["Fac"], rgb((0.011, 0.0105, 0.010)), rgb((0.017, 0.016, 0.015)))
c_palm = mixc(math("MULTIPLY", dots, 0.6), c_palm, rgb((0.006, 0.006, 0.006)))
col = mixc(back, c_palm, c_back)
col = mixc(rubber, col, mixc(domes, rgb((0.014, 0.0145, 0.015)), rgb((0.021, 0.022, 0.023))))
col = mixc(grooves, col, rgb((0.004, 0.004, 0.004)))
c_cuff = mixc(neo.outputs["Fac"], rgb((0.007, 0.0072, 0.0075)), rgb((0.011, 0.011, 0.0115)))
c_cuff = mixc(strap, c_cuff, rgb((0.0105, 0.0105, 0.011)))
col = mixc(cuff, col, c_cuff)
col = mixc(seams, col, rgb((0.003, 0.003, 0.003)))
col = mixc(stitch, col, rgb((0.032, 0.032, 0.034)))
L.new(col, bsdf.inputs["Base Color"])

r_hand = mixf(back, math("SUBTRACT", 0.62, math("MULTIPLY", dots, 0.12)), 0.86)
r_hand = mixf(rubber, r_hand, mixf(domes, 0.5, 0.38))
r_cuff = mixf(strap, 0.78, 0.92)
rough = mixf(cuff, r_hand, r_cuff)
rough = mixf(stitch, rough, 0.7)
L.new(rough, bsdf.inputs["Roughness"])
bsdf.inputs["Metallic"].default_value = 0.0
me.materials.append(mat)

# ---------------------------------------------------------------- bake
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 16
sc.render.bake.margin = 12
img_node = N.new("ShaderNodeTexImage")
N.active = img_node


def bake(kind, colorspace, **kw):
    img = bpy.data.images.new(f"{name}_{kind}", SIZE, SIZE, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colorspace
    img_node.image = img
    N.active = img_node
    bpy.ops.object.bake(**kw)
    return img


albedo = bake("albedo", "sRGB", type="DIFFUSE", pass_filter={"COLOR"})
normal = bake("normal", "Non-Color", type="NORMAL", normal_space="TANGENT")
roughness = bake("roughness", "Non-Color", type="ROUGHNESS")
sc.cycles.samples = 64
ao = bake("ao", "Non-Color", type="AO")


def pixels(img):
    a = np.empty(SIZE * SIZE * 4, np.float32); img.pixels.foreach_get(a); return a.reshape(SIZE, SIZE, 4)

# fold a soft AO into the albedo (stored sRGB), roughness into G of an ORM image
alb = pixels(albedo); aov = pixels(ao)[..., :1]
alb[..., :3] *= 0.55 + 0.45 * aov
albedo.pixels.foreach_set(alb.ravel())
orm = np.ones((SIZE, SIZE, 4), np.float32)
orm[..., 0] = aov[..., 0]; orm[..., 1] = pixels(roughness)[..., 0]; orm[..., 2] = 0.0
ormi = bpy.data.images.new(f"{name}_orm", SIZE, SIZE, alpha=False)
ormi.colorspace_settings.name = "Non-Color"
ormi.pixels.foreach_set(orm.ravel())
files = {}
for kind, img in (("albedo", albedo), ("normal", normal), ("orm", ormi)):
    path = os.path.join(out_dir, f"{name}_{kind}.png")
    img.filepath_raw = path; img.file_format = "PNG"; img.save()
    files[kind] = path

# ---------------------------------------------------------------- re-split + write glTF
me.calc_loop_triangles() if hasattr(me, "calc_loop_triangles") else None
uvl = me.uv_layers.active.data
cn = me.corner_normals if hasattr(me, "corner_normals") else None
verts, vindex, tris = [], {}, []
for poly in me.polygons:
    assert len(poly.loop_indices) == 3
    t = []
    for li in poly.loop_indices:
        v = me.loops[li].vertex_index
        uv = tuple(uvl[li].uv)
        n = tuple(cn[li].vector) if cn is not None else tuple(me.vertices[v].normal)
        k = (v, round(uv[0], 6), round(uv[1], 6))
        if k not in vindex:
            vindex[k] = len(verts); verts.append((v, uv, n))
        t.append(vindex[k])
    tris.append(t)
POS = np.array([VP[v] for v, _, _ in verts], np.float32)
NOR = np.array([n for _, _, n in verts], np.float32)
NOR /= np.linalg.norm(NOR, axis=1, keepdims=True)
UV = np.array([(u, 1.0 - w) for _, (u, w), _ in verts], np.float32)   # glTF v points down
JJ = np.array([JO[src_of[v]] for v, _, _ in verts], JO.dtype)
WW = np.array([WE[src_of[v]] for v, _, _ in verts], WE.dtype)
IDX = np.array(tris, np.uint16 if len(verts) < 65536 else np.uint32).reshape(-1, 1)
IBM = g.acc(j["skins"][0]["inverseBindMatrices"])

buf = bytearray(); views = []; accs = []


def add_view(raw, target=None):
    while len(buf) % 4: buf.append(0)
    v = {"buffer": 0, "byteOffset": len(buf), "byteLength": len(raw)}
    if target: v["target"] = target
    buf.extend(raw); views.append(v); return len(views) - 1


def add_acc(arr, ctype, typ, target=None, minmax=False):
    a = {"bufferView": add_view(np.ascontiguousarray(arr).tobytes(), target), "componentType": ctype, "count": int(arr.shape[0]), "type": typ}
    if minmax: a["min"] = [float(x) for x in arr.min(0)]; a["max"] = [float(x) for x in arr.max(0)]
    accs.append(a); return len(accs) - 1


jtype = {np.dtype(np.uint8): 5121, np.dtype(np.uint16): 5123}[JJ.dtype]
wtype = {np.dtype(np.float32): 5126, np.dtype(np.uint8): 5121, np.dtype(np.uint16): 5123}[WW.dtype]
attrs = {"POSITION": add_acc(POS, 5126, "VEC3", 34962, True), "NORMAL": add_acc(NOR, 5126, "VEC3", 34962),
         "TEXCOORD_0": add_acc(UV, 5126, "VEC2", 34962), "JOINTS_0": add_acc(JJ, jtype, "VEC4", 34962),
         "WEIGHTS_0": add_acc(WW, wtype, "VEC4", 34962)}
ind = add_acc(IDX, 5123 if IDX.dtype == np.uint16 else 5125, "SCALAR", 34963)
ibm_acc = add_acc(IBM.astype(np.float32), 5126, "MAT4")
images = []
for kind in ("albedo", "normal", "orm"):
    images.append({"name": f"{name}_{kind}", "mimeType": "image/png", "bufferView": add_view(open(files[kind], "rb").read())})
j["meshes"][0]["primitives"] = [{"attributes": attrs, "indices": ind, "material": 0}]
j["skins"][0]["inverseBindMatrices"] = ibm_acc
j["accessors"] = accs
j["bufferViews"] = views
j["images"] = images
j["samplers"] = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}]
j["textures"] = [{"sampler": 0, "source": i} for i in range(3)]
j["materials"] = [{"name": "glove_tactical", "pbrMetallicRoughness": {
    "baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 2}, "metallicFactor": 1.0, "roughnessFactor": 1.0},
    "normalTexture": {"index": 1, "scale": 1.0}}]
j["asset"]["generator"] = "glove_tactical.py (mesh: Godot XR Tools glove, CC0)"
g.j = j; g.buf = buf
g.save(dst)
print("DONE verts", len(verts), "tris", len(tris), "bytes", len(buf))
