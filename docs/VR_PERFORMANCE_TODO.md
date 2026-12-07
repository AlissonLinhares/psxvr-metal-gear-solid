# VR performance TODO

Measured on 2026-12-05, first area (s00a), headset at 72 Hz, so the frame budget is 13.9 ms.
Source: the `MGS_VR_PERF` lines in `godot-20261205-053743-560.log`.

## How to measure

- In VR, `runtime.gd` writes one `MGS_VR_PERF` line every 600 frames (about 7 s).
- The line has these fields:
  - frame avg/max;
  - `late=`: frames that went over 1.5x the budget;
  - CPU/GPU ms of every viewport: `XRViewport` is the headset, `RecorderViewport` the recorder, `@SubViewport@15` the flat world;
  - `parts`: CPU ms avg/max of each VR script part (`vr_perf.gd`), costliest first.
- The logs are in `%LOCALAPPDATA%\RE-INTEGRAL\logs\godot-*.log`.

## What the log showed

- About 43 fps on average. The frame took 22–24 ms, and 570 of 600 frames were late.
- The game is GPU bound, at about 18–19 ms of GPU per frame:

  | What | GPU ms |
  |---|---|
  | Headset world (`XRViewport`) | 13–14, peaks of 18 |
  | Gameplay recorder (`RecorderViewport`) | ~2.4 |
  | Flat world (`@SubViewport@15`) | ~1.8 |
  | Everything else | ~0.5 |

- The headset world draws about 2,000 draw calls, 75 lights and 5 shadowed lights (1 spot, 4 omni).
- CPU is not the limit:
  - all the VR scripts take about 0.7 ms;
  - the native scene update takes about 2.7 ms.
- There are one-off hitches:
  - about 340 ms the first time a gun model is built (`weapon`);
  - 20–60 ms spikes in `inventory`.

## Ideas, in expected gain order

1. **Turn off the recorder** (launcher "Record gameplay"; `VrRecordVideo` stayed ticked). This saves about 2.4 ms of GPU.
2. **Stop the flat world render during VR gameplay.** It renders behind the headset view and saves about 1.8 ms of GPU.
   - Turn it back on for the cinema screen, menus and Codec.
   - Check first that no VR effect needs its depth: `runtime.gd` says it "feeds world composition".
   - The flat monitor would stop showing gameplay.
3. **Estimate after 1 + 2:** about 14 ms of GPU. That is at the edge of 72 fps; heavy views would still drop to 36.
4. **Win about 2 ms more in the headset world**, to hold 72 fps:
   - fewer or cheaper shadows in VR (shadowed lights, atlas size, filter quality);
   - fewer lights;
   - about 10% lower headset render resolution. This must be set before the XR viewport enters the tree, because resizing it at runtime corrupts draw lists in Godot 4.8 beta.
5. **Hitches:**
   - preload or warm up the gun glTF models before the first draw (340 ms);
   - find the 20–60 ms `inventory` spikes.
6. **Compiler optimisation would not help** (GPU bound). The native build is already RelWithDebInfo, which is `-O2`, and Godot is an official optimised build.
   - A Godot release export template instead of the editor binary would only save some GDScript CPU.

## Done on 2026-12-05 (not yet measured in the headset)

- **Flat world off in VR gameplay** (`runtime.gd` `submit_commands`): the background, thermal,
  world and metadata viewports are not rendered while `flat_cheap=1`. One render is still made
  after a camera cut, a stage change or a rescale, and everything renders again for menus,
  Codec, cutscenes and the photo. The flat monitor shows a frozen world during VR gameplay.
- **Headset resolution stays full** (Alisson does not want it reduced). `vr_rig.gd` sets
  `scaling_3d_scale` before the XR viewport enters the tree: 1.0 unless `MGS_VR_RENDER_SCALE`
  (0.5 to 1.0) asks for less. The log line
  `MGS_VR eye profile` prints the value.
- **Omni shadows**: 2 dual-paraboloid shadows were tried and reverted (Alisson saw strong
  green light painting walls, and lights flickering). Back to the 4 nearest omni lights with
  cube shadows; a light already shadowed counts as 0.7x its distance (fewer swaps) and its
  shadow fades in/out over 0.4 s (`shadow_opacity`) instead of popping.
- **Gun hitch**: `vr_guns.gd` parses every gun glTF and its textures on a worker thread when
  VR starts (`warm_up`), and each copy duplicates the parsed scene.
- **Release template: not done.** The game is GPU bound and the template only saves GDScript
  CPU; it would also need a project export and launcher changes.
- Measured 2026-12-05 in s02a after these changes (recorder off): XRViewport GPU ~3.2 ms, no
  late frames; Alisson: "much better".
- Still to do: turn off "Record gameplay" in the launcher (~2.4 ms), the `inventory` spikes.

## Original look (2026-12-06, Alisson wants the game identical to the PS1)

- `reference_materials.gd` `force_original` (default on with `MGS_GODOT_VR=1`, or
  `MGS_ORIGINAL_LIGHTING=1/0`): every original mesh uses the native per-face lighting
  (`original_lighting`, unshaded PS1 colour math) instead of Godot PBR lights.
- `scene_view.gd`: map and event lights keep lighting only the VR hands/guns/items and cast
  no shadow; `runtime.gd` skips the VR shadow selection. Big GPU saving as a side effect.
- Blob shadows and halos (native, `MgsGodotOriginalLook()` in `src/mgs_godot_scene.c`, same
  env rule): `mgs_godot_effects.c` `AppendOriginalLook` sends the kage shadow model faces, the
  unregistered shadow FT4 packets (subtractive, floor bias) and the emitter halo prims
  (sfex0236, emissive) as world effects; native still skips drawing them in the flat image.
  Alarm beacons keep their glow cone (`mgs_godot_lights.c` no longer sets the legacy-glow
  flag). Godot skips an effect whose texture the stage lacks instead of failing.
  Covered by `mgs_godot_effects_test` (CheckOriginalLook); not yet seen in the headset.
- `alarm_glass_test` fails when run with `MGS_GODOT_VR=1` (it checks PBR emission); it passes
  in the normal test environment.
- Original look samples original textures with nearest texels (`reference_materials.gd`
  `nearest_shader`, mipmaps also nearest) instead of linear anisotropic: linear filtering
  blurred them and speckled the cut-out edges. Launcher "Native dithering" only affects the
  native 2D image (flat screen, VR cinema screen); "High-quality text" only affects fonts.
- Original look in VR interpolates the native shade in perspective (`nearest_shader`), not
  screen-linear like the flat PS1 path: up close, large polygons had their light smeared
  differently in each eye. (A "Smooth textures" launcher option was tried and removed on
  2026-12-06: it did not help.)
- Colours vs emulator (2026-12-06, Alisson: VR lights bluer and the game brighter than on
  the emulator). Two causes fixed, not yet seen in the headset:
  1. World effects (halos, smoke, glows) took `original_lighting` only from the stage mod,
     so in VR they were lit by the Godot map lights and the 0.6 ambient; now
     `world_effects.gd` also follows `force_original`, and the shader drops Godot specular.
  2. Semi-transparent faces and sprites blended in linear light: a PS1 quarter blend (B+F/4)
     came out about five times too bright and a half blend too light. In original look the
     texel is scaled before the sRGB decode and a half blend keeps 0.78 alpha (0.5 of the
     background's display value), `ReferenceShader.transparent` `gamma_blend` and
     `world_effect.gdshader`. Additive and subtractive stay linear (exact on black).
