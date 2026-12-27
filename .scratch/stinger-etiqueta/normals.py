"""Runs stinger.py with kit.join hooked: outward test of sheets (by axis) and plates (signed volume)."""
import sys,runpy,collections
R="C:/Users/Bender/Desktop/MGS/mgs-reintegral/assets/vr_models/blender"; sys.path.insert(0,R)
import vr_model_kit as kit
from mathutils import Vector
res=collections.defaultdict(lambda:[0,0]); old=kit.join
def join(name,*objs):
    for o in objs:
        n=o.name.split(".")[0]; me=o.data
        if n in("Square","Stencil","BcuLabel","BcuPrint"):
            for p in me.polygons:
                c=p.center
                d=Vector((c.x,0,c.z-.075)) if n in("Square","Stencil") else Vector((c.x,c.y-BY(objs),0))
                res[n][0 if p.normal.dot(d)>0 else 1]+=1
        elif n.startswith("Tray") and n!="TrayLink":
            me.calc_loop_triangles(); v=sum(me.vertices[t.vertices[0]].co.dot(me.vertices[t.vertices[1]].co.cross(me.vertices[t.vertices[2]].co)) for t in me.loop_triangles)
            res[n][0 if v>0 else 1]+=1
    return old(name,*objs)
def BY(objs):
    v=[x.co.y for x in objs[0].data.vertices]; return (min(v)+max(v))/2
kit.join=join
runpy.run_path(R+"/weapons/stinger.py",run_name="__main__")
for k,v in res.items(): print("NORMALS",k,"out",v[0],"in",v[1])
