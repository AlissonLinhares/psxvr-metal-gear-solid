import sys
sys.path.insert(0,"C:/Users/Bender/Desktop/MGS/mgs-reintegral/assets/vr_models/blender")
import vr_model_kit as kit,bpy
a=sys.argv[sys.argv.index("--")+1:]
kit.reset(); bpy.ops.import_scene.gltf(filepath=a[0]); bpy.context.scene.display.shading.show_backface_culling=True
for n,z in(("esq",165),("dir",15)): kit.render_preview(a[1]+n+".png",target=(0,.06,-.07),distance=.45,azimuth=z,elevation=5)
