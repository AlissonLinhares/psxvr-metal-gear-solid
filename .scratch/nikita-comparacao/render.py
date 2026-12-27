"""blender -b --factory-startup --python render.py -- <glb> <prefix> [view ...]"""
import sys, os
R=r"C:/Users/Bender/Desktop/MGS/mgs-reintegral/assets/vr_models/blender"
sys.path.insert(0,R)
import vr_model_kit as kit, bpy
a=sys.argv[sys.argv.index("--")+1:]
kit.reset()
bpy.ops.import_scene.gltf(filepath=a[0])
bpy.context.view_layer.update()
V={
"left":dict(target=(-.03,0.03,.06),distance=1.75,azimuth=180,elevation=6),
"right":dict(target=(.0,0.03,.06),distance=1.75,azimuth=0,elevation=6),
"q_left":dict(target=(-.03,0.06,.05),distance=1.35,azimuth=140,elevation=22),
"q_right":dict(target=(0,0.03,.05),distance=1.45,azimuth=-35,elevation=22),
"rear":dict(target=(-.05,-.1,.08),distance=1.15,azimuth=-112,elevation=18),
"aim":dict(target=(-.06,0.05,.13),distance=.75,azimuth=-90,elevation=10),
"front":dict(target=(0,0.35,.05),distance=.7,azimuth=62,elevation=14),
"under":dict(target=(0,0.05,0),distance=1.1,azimuth=20,elevation=-35),
"top":dict(target=(-.03,0.03,.08),distance=1.6,azimuth=-91,elevation=88),
"unit_l":dict(target=(-.02,0.12,.02),distance=.62,azimuth=170,elevation=4),
"unit_r":dict(target=(.02,0.10,.02),distance=.62,azimuth=10,elevation=4),
"grip_l":dict(target=(0,-0.03,-.01),distance=.6,azimuth=195,elevation=6),
"s_left":dict(target=(0,-.31,.02),distance=2.4,azimuth=180,elevation=6),
"s_q":dict(target=(0,-.2,.02),distance=1.9,azimuth=140,elevation=18),
"s_unit":dict(target=(0,.12,.0),distance=.75,azimuth=165,elevation=5),
}
for v in a[2:]:
    kit.render_preview(a[1]+"_"+v+".png",engine="CYCLES",**V[v])
tr=0
for o in bpy.data.objects:
    if o.type=="MESH":
        o.data.calc_loop_triangles();n=len(o.data.loop_triangles);tr+=n;print("TRIS",o.name,n)
print("TRIS total",tr)
