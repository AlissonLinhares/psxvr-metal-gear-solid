import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import bpy,numpy as np
from PIL import Image
O=OUT; G=O+"game/"; N=2048
bpy.ops.wm.open_mainfile(filepath=O+"baked_gear.blend"); C=bpy.context; S=C.scene
with bpy.data.libraries.load(O+"baked_suit.blend") as (a,b): b.objects=[n for n in a.objects if n!="BodyRig"]
for o in b.objects:
    if o: S.collection.objects.link(o)
rig=bpy.data.objects["BodyRig"]; M=[o for o in S.objects if o.type=='MESH']
def only(o,r=()):
    bpy.ops.object.select_all(action='DESELECT'); [x.select_set(True) for x in (*r,o)]; C.view_layer.objects.active=o
def dom(o):
    w={}
    for v in o.data.vertices:
        for g in v.groups: n=o.vertex_groups[g.group].name; w[n]=w.get(n,0)+g.weight
    return max(w,key=w.get)
sets={}
for o in M:
    if o["part"]==0: suit=o; continue
    k="Harness" if o["tag"]=="harness" else "Gear_Lower" if dom(o)[:-1] in("thigh","shin","foot") else "Gear_Upper"; sets.setdefault(k,[]).append(o)
mats={}
for w in("suit","gear"):
    m=bpy.data.materials.new("Body"+w.title()); m.use_nodes=True; mats[w]=m
out={}
for k,l in sets.items():
    only(l[0],l[1:]); bpy.ops.object.join() if len(l)>1 else 0; o=C.view_layer.objects.active; o.name=k; o.data.name=k; o.data.materials.clear(); o.data.materials.append(mats["gear"]); [setattr(p,'material_index',0) for p in o.data.polygons]; out[k]=o
suit.data.materials.clear(); suit.data.materials.append(mats["suit"])
# ambient occlusion on the assembled light body (arms away from the torso, as modelled)
S.render.engine='CYCLES'; S.cycles.samples=48; S.world=S.world or bpy.data.worlds.new("w")
im={w:bpy.data.images.new("ao_"+w,N//2,N//2,float_buffer=True) for w in mats}
for w,m in mats.items():
    t=m.node_tree.nodes.new("ShaderNodeTexImage"); t.image=im[w]; m.node_tree.nodes.active=t
S.world.light_settings.distance=.12
def aob(o,clear): only(o); bpy.ops.object.bake(type='AO',margin=8,use_clear=clear)
aob(suit,True); [aob(o,i==0) for i,o in enumerate(out.values())]
def rd(i,n=N//2): a=np.empty(n*n*4,np.float32); i.pixels.foreach_get(a); return a.reshape(n,n,4)[...,0]
srgb=lambda x:np.where(x<.0031308,12.92*x,1.055*np.clip(x,1e-6,1)**(1/2.4)-.055)
for w,m in mats.items():
    ao=np.asarray(Image.fromarray(rd(im[w])).resize((N,N),Image.BILINEAR)).clip(0,1)
    q={k:np.load(O+f"b_{w}_{k}.npy").astype(np.float32) for k in("normal","albedo","rough","metal")}
    lin=lambda x:np.where(x<=.04045,x/12.92,((np.clip(x,0,1)+.055)/1.055)**2.4); alb=lin(q["albedo"])*(.45+.55*ao)[...,None]; orm=np.stack([ao,q["rough"][...,0],q["metal"][...,0]],-1); nrm=q["normal"]
    nt=m.node_tree; nt.nodes.clear(); p=nt.nodes.new("ShaderNodeBsdfPrincipled"); mo=nt.nodes.new("ShaderNodeOutputMaterial"); nt.links.new(p.outputs[0],mo.inputs[0])
    def tex(n,a,cs):
        f=G+f"vr_body_{w}_{n}.png"; i_=Image.fromarray((np.clip(a[::-1],0,1)*255+.5).astype(np.uint8)); (i_.resize((N//2,N//2),Image.BOX) if n=="orm" else i_).save(f); i=bpy.data.images.load(f); i.colorspace_settings.name=cs; t=nt.nodes.new("ShaderNodeTexImage"); t.image=i; return t
    nt.links.new(tex("albedo",srgb(alb),"sRGB").outputs[0],p.inputs["Base Color"])
    sp=nt.nodes.new("ShaderNodeSeparateColor"); nt.links.new(tex("orm",orm,"Non-Color").outputs[0],sp.inputs[0]); nt.links.new(sp.outputs[1],p.inputs["Roughness"]); nt.links.new(sp.outputs[2],p.inputs["Metallic"])
    nm=nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex("normal",nrm,"Non-Color").outputs[0],nm.inputs["Color"]); nt.links.new(nm.outputs[0],p.inputs["Normal"])
# suit split at the belt, so the legs can be hidden on their own
only(suit); suit.name="Suit_Upper"; w=[p.center.z<.985 for p in suit.data.polygons]
arm_groups={g.index for g in suit.vertex_groups if g.name[:-1] in("arm","fore","clav")}
isarm=[any(g.group in arm_groups and g.weight>.3 for i in p.vertices for g in suit.data.vertices[i].groups) for p in suit.data.polygons]
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT'); bpy.ops.object.mode_set(mode='OBJECT')
for p in suit.data.polygons: p.select=w[p.index] and not isarm[p.index]
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.separate(type='SELECTED'); bpy.ops.object.mode_set(mode='OBJECT')
low=[o for o in S.objects if o.type=='MESH' and o.name.startswith("Suit_Upper.")][0]; low.name="Suit_Lower"; low.data.name="Suit_Lower"; suit.data.name="Suit_Upper"
for o in [x for x in S.objects if x.type=='MESH']:
    only(o); bpy.ops.object.vertex_group_limit_total(limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False)
    o.parent=rig; a=o.modifiers.new("Armature","ARMATURE"); a.object=rig
    for k in("part","tag","skip"): 
        if k in o: del o[k]
bpy.ops.wm.save_as_mainfile(filepath=O+"vr_body.blend")
bpy.ops.export_scene.gltf(filepath=G+"vr_body.glb",export_format='GLB',export_yup=True,export_tangents=True,export_image_format='AUTO',export_skins=True,export_animations=False)
