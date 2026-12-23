# Snake's body for VR

`renderers/godot/project/vr_models/body/vr_body.glb`, posed by `vr_body.gd`. About 23,700 triangles,
21 bones, 5 meshes, 2 materials (2048 px colour and normal, 1024 px occlusion/roughness/metal).

Base mesh, skeleton and weights: MakeHuman community data, CC0 1.0. Everything worn is modelled here.

```
pip install bpy numpy scipy scikit-image pillow       (or Blender's own Python)
set MAKEHUMAN_DATA=<makehuman checkout>/makehuman/data
set VR_BODY_BUILD=<output folder>                      (default assets/vr_models/build/body)
python tex.py 4096          suit colour, roughness and height
python glove_ring.py        outline of the glove's wrist opening
python parts.py mode=high   detailed model        python parts.py mode=low   the game's model
python bake.py suit         python bake.py gear    detail baked onto the light model
python assemble.py          <output folder>/game/vr_body.glb
```

- Bones hold rest positions only; `vr_body.gd` sets every pose. `elbow`, `knee` and `wrist` turn by
  half of their joint. `hand` carries the glove's own frame.
- The cuff (`gaiter`) starts over the sleeve and ends around the glove's wrist opening, weighted to
  the hand: change the glove's wrist and `glove_ring.py` has to run again.
- The `Harness` mesh is hidden while the bulletproof vest is worn; `*_Lower` are the legs.
