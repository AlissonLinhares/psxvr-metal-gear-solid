# VR glove

`renderers/godot/project/vr_hand_{right,left}.gltf` are the CC0 Godot XR Tools glove
(see `vr_hands_LICENSE.md`) with two edits, both made only on the mesh (nodes, skeleton,
bind matrices and skin weights stay the same, so the open/closed poses, the nxr pose
libraries, `vr_grips.json` and Touch finger tracking keep working):

1. `cover_tips.py`: the leather runs on to closed fingertips. Per finger the bare part
   keeps its own faces up to the last joint (so it bends at the joints like the original)
   and is pushed out by the leather thickness (~1 mm); its edge is welded onto the glove's
   edge. Only the last phalanx (nail and open nail hole) is replaced by the convex hull of
   its own vertices, stitched to the ring of the finger below it. A hull spanning several
   phalanges must be avoided: its long triangles tear when the fingers close.
2. `glove_tactical.py`: new UV layout (Smart UV Project) and a baked procedural black
   tactical glove: woven cordura back, moulded knuckle guard with one dome per knuckle,
   ribbed flex pads on the middle finger joints, synthetic-leather palm with a dotted grip
   print, stitched seams between back and palm, neoprene cuff with a velcro strap. Textures
   (2048 px albedo with soft AO, normal, ORM) are embedded in the glTF.

Rebuild from the original glove (git `2fecf76` versions of the two glTF files):

```
blender -b --factory-startup --python cover_tips.py -- vr_hand_right_orig.gltf tips_right.gltf R
blender -b --factory-startup --python glove_tactical.py -- tips_right.gltf vr_hand_right.gltf out_dir vr_hand_right 2048
```

(and the same with `L` / `left`). Blender 5.3; the scripts use Blender's own Python (numpy).
