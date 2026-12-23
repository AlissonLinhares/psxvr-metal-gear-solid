import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import bpy,numpy as np
P=REPO+"renderers/godot/project/"
for s in("right","left"):
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=P+f"vr_hand_{s}.gltf")
    o=[o for o in bpy.data.objects if o.name.startswith("mesh_Glove")][0]; ar=o.parent
    v=np.array([o.matrix_world@x.co for x in o.data.vertices]); v=np.column_stack([v[:,0],v[:,2],-v[:,1]]); v[:,2]+=.160566
    import collections
    # merge verts by position, boundary edges
    key={}; ids=[key.setdefault(tuple(x),len(key)) for x in v.round(5)]
    c=collections.Counter(tuple(sorted((ids[a],ids[b]))) for p in o.data.polygons for a,b in p.edge_keys); bd=[e for e,n in c.items() if n==1]
    inv={i:k for k,i in key.items()}; print(s,"boundary",len(bd)); q=np.array([inv[i] for i in {i for e in bd for i in e}]); 
    if len(q): print(q[np.argsort(np.arctan2(q[:,1],q[:,0]))].round(4).tolist())
    for z in(.165,.17,.175,.18,.185):
        r=v[abs(v[:,2]-z)<.004]; print(z,len(r),"x",r[:,0].min().round(4),r[:,0].max().round(4),"y",r[:,1].min().round(4),r[:,1].max().round(4))
    for g in o.vertex_groups:
        if "Wrist" in g.name:
            w=[(x.co,[e.weight for e in x.groups if e.group==g.index]) for x in o.data.vertices]; print("wrist weight near cuff",np.mean([k[0] if k else 0 for (_,k),p in zip(w,v) if p[2]>.165]))
    # thumb side
    for b in ar.data.bones:
        if "Metacarpal" in b.name or "Proximal" in b.name: h=b.head_local; print(b.name,round(h.x,3),round(h.z,3),round(-h.y+.1606,3))
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=P+"vr_hand_right.gltf")
o=[o for o in bpy.data.objects if o.name.startswith("mesh_Glove")][0]
# sample the triangles, not only the corners
T=[]; o.data.calc_loop_triangles(); W=np.array([o.matrix_world@x.co for x in o.data.vertices]); W=np.column_stack([W[:,0],W[:,2],-W[:,1]+.160566])
r=np.random.default_rng(1)
for t in o.data.loop_triangles:
    q=W[list(t.vertices)]
    if q[:,2].max()<.165: continue
    u=r.dirichlet((1,1,1),60); T.append(u@q); T.append(q)
q=np.concatenate(T); q=q[(q[:,2]>.170)]; c=np.array([-.0038,-.0024]); d=q[:,:2]-c
from scipy.spatial import ConvexHull
h=d[ConvexHull(d).vertices]; a=np.linspace(0,2*np.pi,128,endpoint=False); n=np.column_stack([np.cos(a),np.sin(a)]); rr=np.zeros(128)
for i,k in enumerate(n):
    for m in range(len(h)):
        p=h[m]; e=h[(m+1)%len(h)]-p; den=k[0]*e[1]-k[1]*e[0]
        if abs(den)<1e-12: continue
        s=(p[0]*e[1]-p[1]*e[0])/den; u_=(p[0]*k[1]-p[1]*k[0])/den
        if s>0 and -1e-9<=u_<=1+1e-9: rr[i]=max(rr[i],s)
np.save(OUT+"glove_ring.npy",rr); print("ring",rr[::16].round(4))
