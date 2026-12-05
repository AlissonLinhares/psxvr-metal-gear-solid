"""Extend the leather of the original XR Tools glove over the bare fingertips (Blender).

Only the mesh arrays change: nodes, skin and bind matrices stay as they are, so the
open/closed poses, the nxr pose libraries and finger tracking keep working.
Per finger, the bare part keeps its own faces up to the last joint (they bend like the
original), pushed out by the leather thickness and welded onto the glove's edge; only the
last phalanx (nail, open nail hole) becomes the convex hull of its vertices, stitched to the
ring below it: a closed, rounded fingertip. (A hull over several phalanges tears in a fist.)
Every vertex keeps its original skin weights.
usage: blender -b --factory-startup --python cover_tips.py -- in.gltf out.gltf R|L
"""
import sys, json, collections
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from gltfio import Gltf

argv = sys.argv[sys.argv.index('--') + 1:]
src, dst, side = argv[0], argv[1], argv[2]
g = Gltf(src)
j = g.j
prim = j["meshes"][0]["primitives"][0]
A = prim["attributes"]
P = g.acc(A["POSITION"]).astype(np.float64)
N = g.acc(A["NORMAL"]).astype(np.float64)
UV = g.acc(A["TEXCOORD_0"])
JO = g.acc(A["JOINTS_0"])
WE = g.acc(A["WEIGHTS_0"])
T = g.acc(prim["indices"]).reshape(-1, 3).astype(np.int64)
sk = j["skins"][0]
names = [j["nodes"][k]["name"] for k in sk["joints"]]
ibm = g.acc(sk["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
head = {names[i]: np.linalg.inv(ibm[i])[:3, 3] for i in range(len(names))}
dom = [names[JO[i, WE[i].argmax()]] for i in range(len(P))]

# weld split (seam) vertices
key = {}
weld = np.zeros(len(P), int)
for i, p in enumerate(P):
    weld[i] = key.setdefault(tuple(np.round(p, 6)), len(key))
nw = len(key)
WP = np.zeros((nw, 3)); WP[weld] = P
wdom = [None] * nw
for i in range(len(P)): wdom[weld[i]] = dom[i]
F = weld[T]


def face_normals(pos):
    n = np.cross(pos[F[:, 1]] - pos[F[:, 0]], pos[F[:, 2]] - pos[F[:, 0]])
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


FN = face_normals(WP)
FC = WP[F].mean(1)
edge_faces = collections.defaultdict(list)
for fi, t in enumerate(F):
    for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
        edge_faces[(min(a, b), max(a, b))].append(fi)
vert_faces = collections.defaultdict(list)
for fi, t in enumerate(F):
    for v in t: vert_faces[v].append(fi)
nbr = collections.defaultdict(set)
for a, b in edge_faces:
    nbr[a].add(b); nbr[b].add(a)

# boundary loops = the open fingertips
bd = {e for e, fs in edge_faces.items() if len(fs) == 1}
badj = collections.defaultdict(list)
for a, b in bd:
    badj[a].append(b); badj[b].append(a)
loops, seen = [], set()
for s in badj:
    if s in seen: continue
    comp, st = [], [s]
    while st:
        v = st.pop()
        if v in seen: continue
        seen.add(v); comp.append(v); st += badj[v]
    loops.append(comp)

FINGERS = ["Thumb", "Index", "Middle", "Ring", "Little"]
debug = {}
offset = np.zeros((nw, 3))
moved = set()
outer_rims = set()
new_faces = []
collapse = {}
removed = set()
RECESS = 0.0012
hulls = {}
to_hulls = {}
for f in FINGERS:
    loop = [l for l in loops if collections.Counter(wdom[v] for v in l).most_common(1)[0][0].startswith(f)]
    assert len(loop) == 1, (f, len(loop))
    loop = loop[0]
    tip = head[f"{f}_Tip_{side}"]
    base = head[f"{f}_Proximal_{side}"] if f == "Thumb" else head[f"{f}_Intermediate_{side}"]
    axis = (tip - base) / np.linalg.norm(tip - base)
    tip_s = max(np.dot(WP[v] - tip, axis) for v in loop)

    def mine(v):
        return wdom[v].startswith(f) and "Metacarpal" not in wdom[v]

    # flood the bare skin from the tip hole; the glove's edge (faces looking down the finger,
    # away from the tip) stops it
    start = {fi for v in loop for fi in vert_faces[v]}

    def flood(min_depth):
        region, st, lip = set(), list(start), set()
        while st:
            fi = st.pop()
            if fi in region or fi in lip: continue
            if not all(mine(v) for v in F[fi]):
                continue
            depth = tip_s - np.dot(FC[fi] - tip, axis)
            if depth > min_depth and np.dot(FN[fi], axis) > 0.55:
                lip.add(fi); continue
            region.add(fi)
            for a, b in ((F[fi][0], F[fi][1]), (F[fi][1], F[fi][2]), (F[fi][2], F[fi][0])):
                for o in edge_faces[(min(a, b), max(a, b))]:
                    if o not in region: st.append(o)
        return region, lip
    region, lip = flood(0.012)
    # the nail recess' back wall stops the flood too, but it lies wholly inside the bare part
    rv0 = {v for fi in region for v in F[fi]}
    recess = {fi for fi in lip if all(v in rv0 for v in F[fi])}
    region |= recess
    lip -= recess
    rverts = {v for fi in region for v in F[fi]}
    lverts = {v for fi in lip for v in F[fi]}
    inner = rverts & lverts  # bare-skin side of the glove's edge
    outer = lverts - rverts            # leather side
    outer_rims |= outer
    near = {v: min(outer, key=lambda o: np.linalg.norm(WP[o] - WP[v])) for v in inner}
    thick = float(np.median([np.linalg.norm(WP[near[v]] - WP[v]) for v in inner]))
    # the distal phalanx (nail, open nail hole) becomes a hull; the rest of the bare finger
    # keeps its own faces (they bend at the joints like the original) and is pushed out
    distal = {v for v in rverts if wdom[v].rsplit("_", 1)[0] in (f"{f}_Distal", f"{f}_Tip")}
    shaft_f = {fi for fi in region if not any(v in distal for v in F[fi])}
    tip_f = region - shaft_f
    # shaft vertex normals (shaft + lip faces) and offsets
    vn = collections.defaultdict(lambda: np.zeros(3))
    for fi in shaft_f:
        for v in F[fi]: vn[v] += FN[fi]
    sverts = {v for fi in shaft_f for v in F[fi]}
    for v in sverts:
        if v in near: offset[v] = WP[near[v]] - WP[v]
        else: offset[v] = vn[v] / np.linalg.norm(vn[v]) * thick
    # open loop between the shaft and the removed tip faces, directed as in the shaft faces
    loop_e = []
    for fi in shaft_f:
        t = F[fi]
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            if any(o in tip_f for o in edge_faces[(min(a, b), max(a, b))]): loop_e.append((a, b))
    loopv = {v for e in loop_e for v in e}
    ids = sorted(loopv | (distal - sverts))
    pos = {v: WP[v] + offset[v] if v in loopv else WP[v] for v in ids}
    bm = bmesh.new()
    for v in ids: bm.verts.new(pos[v])
    bm.verts.index_update(); bm.verts.ensure_lookup_table()
    bmesh.ops.convex_hull(bm, input=list(bm.verts))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    hull = [tuple(ids[x.index] for x in fc.verts) for fc in bm.faces]
    hull = [t for t in hull if not all(v in loopv for v in t)]
    hv = {v for t in hull for v in t}
    hn = collections.defaultdict(lambda: np.zeros(3))
    for t in hull:
        n = np.cross(pos[t[1]] - pos[t[0]], pos[t[2]] - pos[t[0]])
        for v in t: hn[v] += n
    for v in hv:
        if v not in loopv:
            offset[v] = hn[v] / np.linalg.norm(hn[v]) * thick
    ec = collections.Counter()
    for t in hull:
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])): ec[(min(a, b), max(a, b))] += 1
    open_e = {e for e, c in ec.items() if c == 1}
    want = {(min(a, b), max(a, b)) for a, b in loop_e}
    removed |= tip_f
    collapse.update(near)   # the bare edge joins the glove edge; the lip faces vanish
    new_faces += hull
    debug[f] = dict(region=len(region), shaft=len(shaft_f), tip=len(tip_f), thick_mm=round(thick * 1000, 2),
                    loop=len(loop_e), loop_on_hull=len(loopv & hv), hull=len(hull), open=len(open_e), open_matches_loop=open_e == want)
first_split = {}
for i in range(len(P)): first_split.setdefault(weld[i], i)
NP = WP + offset
faces_w = [tuple(F[fi]) for fi in range(len(T)) if fi not in removed] + [tuple(t) for t in new_faces]
faces_w = [tuple(collapse.get(v, v) for v in t) for t in faces_w]
faces_w = [t for t in faces_w if len(set(t)) == 3]
T2 = np.array([[first_split[v] for v in t] for t in faces_w])
P2 = NP[weld]
# smooth normals on the new surface and the glove next to it
F2 = weld[T2]
fn = np.cross(NP[F2[:, 1]] - NP[F2[:, 0]], NP[F2[:, 2]] - NP[F2[:, 0]])
vn = np.zeros((nw, 3))
for k in range(3): np.add.at(vn, F2[:, k], fn)
vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
touched = {v for t in new_faces for v in t} | set(collapse.values())
touched |= {u for v in list(touched) for u in nbr[v]}
N2 = N.copy()
for i in range(len(P2)):
    if weld[i] in touched: N2[i] = vn[weld[i]]

from gltfio import COMP
data = {A["POSITION"]: P2.astype(np.float32), A["NORMAL"]: N2.astype(np.float32), prim["indices"]: T2.reshape(-1, 1)}
blobs = []
for ai, a in enumerate(j["accessors"]):
    arr = data.get(ai)
    if arr is None: arr = g.acc(ai)
    arr = np.ascontiguousarray(arr, dtype=COMP[a["componentType"]])
    a["count"] = int(arr.shape[0])
    a.pop("byteOffset", None)
    if "min" in a:
        a["min"] = [float(x) for x in arr.min(0)]; a["max"] = [float(x) for x in arr.max(0)]
    blobs.append((a["bufferView"], arr.tobytes()))
buf = bytearray()
for bv, raw in sorted(blobs):
    while len(buf) % 4: buf.append(0)
    j["bufferViews"][bv]["byteOffset"] = len(buf)
    j["bufferViews"][bv]["byteLength"] = len(raw)
    buf += raw
g.buf = buf
g.save(dst)
for f in FINGERS: print(f, debug[f])
print("tris", len(T), "->", len(T2))
