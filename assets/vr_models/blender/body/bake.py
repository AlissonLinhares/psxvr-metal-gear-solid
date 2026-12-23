"""Bakes the detailed body onto the light meshes. usage: bake.py suit|gear"""
import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import bpy,sys,numpy as np
from mathutils import Vector
O=OUT; what=sys.argv[1]; N=int(sys.argv[2]) if len(sys.argv)>2 else 2048
bpy.ops.wm.open_mainfile(filepath=O+"low.blend"); low=[o for o in bpy.data.objects if o.type=='MESH']
with bpy.data.libraries.load(O+"high.blend") as (a,b): b.objects=[n for n in a.objects if n!="BodyRig"]
hi=[o for o in b.objects if o and o.type=='MESH']; C=bpy.context
for o in hi: C.scene.collection.objects.link(o)
sel=(lambda o:o["part"]==0) if what=="suit" else (lambda o:o["part"]!=0)
for o in low+hi:
    if not sel(o): bpy.data.objects.remove(o)
L=[o for o in bpy.data.objects if o.type=='MESH' and o in low] if 0 else [o for o in C.scene.objects if o.type=='MESH' and o not in hi]; H=[o for o in C.scene.objects if o.type=='MESH' and o in hi]
def only(o,sel_=()):
    bpy.ops.object.select_all(action='DESELECT'); [x.select_set(True) for x in (*sel_,o)]; C.view_layer.objects.active=o
for o in L+H:
    only(o); 
    for m in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=m.name)
S=C.scene; S.render.engine='CYCLES'; S.cycles.samples=1; S.cycles.use_denoising=False; S.cycles.device='CPU'
# triangulate before baking, so the game uses exactly the baked triangles
for o in L: only(o); m=o.modifiers.new("t","TRIANGULATE"); m.keep_custom_normals=True; bpy.ops.object.modifier_apply(modifier="t")
if what=="gear":
    # split angle normals on hard gear, smooth on straps and shells
    for o in L:
        only(o); bpy.ops.object.shade_smooth_by_angle(angle=1.05)
    L.sort(key=lambda o:(o["tag"],o["part"]))
    for o in L: o.data.uv_layers.new(name="UVMap") if not o.data.uv_layers else None
    bpy.ops.object.select_all(action='DESELECT'); [o.select_set(True) for o in L]; C.view_layer.objects.active=L[0]
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.smart_project(angle_limit=1.15,island_margin=.0015,area_weight=.6,scale_to_bounds=False)
    bpy.ops.uv.select_all(action='SELECT'); bpy.ops.uv.average_islands_scale(); bpy.ops.uv.pack_islands(margin=.0022,rotate=True); bpy.ops.object.mode_set(mode='OBJECT')
else:
    o=L[0]; old=o.data.uv_layers[0]; old.name="paint"; nw=o.data.uv_layers.new(name="UVMap",do_init=True); o.data.uv_layers.active=nw; only(o)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT'); bpy.ops.uv.average_islands_scale(); bpy.ops.uv.pack_islands(margin=.004,rotate=True); bpy.ops.object.mode_set(mode='OBJECT')
if what=="gear":
    for o in L+H: o.location=(0,o["part"]*2.0-60,0)
    bpy.ops.object.select_all(action='DESELECT'); [o.select_set(True) for o in L+H]; bpy.ops.object.transform_apply(location=True,rotation=False,scale=False)
def img(n,cs,fl=False):
    i=bpy.data.images.new(n,N,N,alpha=False,float_buffer=fl); i.colorspace_settings.name=cs; return i
I={"normal":img("n","Non-Color",True),"albedo":img("a","sRGB",True),"rough":img("r","Non-Color",True)}
bm=bpy.data.materials.new("bake"); bm.use_nodes=True; tn=bm.node_tree.nodes.new("ShaderNodeTexImage"); bm.node_tree.nodes.active=tn
keep=[(o,o.name) for o in L]
bpy.ops.object.select_all(action='DESELECT'); 
only(H[0],H[1:]); 
if len(H)>1: bpy.ops.object.join()
h=C.view_layer.objects.active
# low: temporary joined copy as bake target
tmp=[]
for o in L: c=o.copy(); c.data=o.data.copy(); C.scene.collection.objects.link(c); tmp.append(c)
only(tmp[0],tmp[1:]); 
if len(tmp)>1: bpy.ops.object.join()
t=C.view_layer.objects.active; t.data.materials.clear(); t.data.materials.append(bm); [setattr(p,'material_index',0) for p in t.data.polygons]
for o in L: o.hide_render=True
# metals have no diffuse colour: bake base colour through emission instead
def emit(on,sock="Base Color"):
    for m in {s.material for s in h.material_slots}:
        nt=m.node_tree; p=nt.nodes["Principled BSDF"]; out=[n for n in nt.nodes if n.type=='OUTPUT_MATERIAL'][0]
        e=nt.nodes.get("_e") or nt.nodes.new("ShaderNodeEmission"); e.name="_e"; [nt.links.remove(l) for l in list(e.inputs[0].links)]
        s=p.inputs[sock]
        if s.is_linked: nt.links.new(s.links[0].from_socket,e.inputs[0])
        else: v=s.default_value; e.inputs[0].default_value=v if hasattr(v,"__len__") else (v,v,v,1)
        nt.links.new((e if on else p).outputs[0],out.inputs[0])
kw=dict(use_selected_to_active=True,cage_extrusion=.006 if what=="suit" else .012,max_ray_distance=.016 if what=="suit" else .034,margin=12,use_clear=True)
I["metal"]=img("m","Non-Color",True)
for k in("normal","albedo","rough","metal"):
    tn.image=I[k]; only(t,(h,))
    if k=="normal": S.cycles.samples=4; bpy.ops.object.bake(type='NORMAL',normal_space='TANGENT',**kw)
    else: S.cycles.samples=2; emit(True,{"albedo":"Base Color","rough":"Roughness","metal":"Metallic"}[k]); bpy.ops.object.bake(type='EMIT',**kw)
    a=np.empty(N*N*4,np.float32); I[k].pixels.foreach_get(a); np.save(O+f"b_{what}_{k}.npy",a.reshape(N,N,4)[...,:3].astype(np.float16))
bpy.data.objects.remove(t); bpy.data.objects.remove(h)
if what=="gear":
    for o in L:
        o.data.transform(__import__("mathutils").Matrix.Translation((0,-(o["part"]*2.0-60),0)))
else:
    o=L[0]; o.data.uv_layers.remove(o.data.uv_layers["paint"])
for o in L: o.hide_render=False
bpy.ops.wm.save_as_mainfile(filepath=O+f"baked_{what}.blend")
