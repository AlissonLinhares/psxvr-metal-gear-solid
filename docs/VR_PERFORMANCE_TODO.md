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
