import sys
R=r"C:/Users/Bender/Desktop/MGS/mgs-reintegral/assets/vr_models/blender"; sys.path.insert(0,R)
import vr_model_kit as kit,bpy
a=sys.argv[sys.argv.index("--")+1:]
kit.reset(); bpy.ops.import_scene.gltf(filepath=a[0])
bpy.context.scene.display.shading.show_backface_culling=True
for n,k in {"q_left":dict(target=(-.03,0.06,.05),distance=1.35,azimuth=140,elevation=22),"q_right":dict(target=(0,0.03,.05),distance=1.45,azimuth=-35,elevation=22),"rear":dict(target=(-.05,-.1,.08),distance=1.15,azimuth=-112,elevation=18),"front":dict(target=(0,0.35,.05),distance=.7,azimuth=62,elevation=14)}.items():
    kit.render_preview(a[1]+n+".png",**k)
