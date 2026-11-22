# VR mode (OpenXR, 6DoF head tracking, smooth locomotion)

Launcher: **VR** tab → *VR mode*. Requires the Godot renderer (scene mode) and an
OpenXR runtime running before you press *Save and play* (SteamVR, Meta Quest
Link/Air Link, Virtual Desktop, WMR). Direct launches: native `--vr 1`, Godot
`MGS_GODOT_VR=1` plus `xr/openxr/enabled` and `xr/shaders/enabled` (the launcher
writes them to the prepared project's `override.cfg` only for VR launches).

## How it works

The native runtime stays authoritative for Snake, collision, animation and timing.
Godot owns the OpenXR session.

- **Head tracking (6DoF).** A dedicated `use_xr` SubViewport (`vr_rig.gd`) renders the
  same `World3D` as the flat view, from Snake's eye, at the headset's refresh rate.
  Head rotation and position are applied on top of the eye. The eye itself updates at
  the native frame rate and is interpolated between native frames. Camera shake and
  noise are not applied to the headset. Head position is clamped to 0.45 m from
  Snake's eye (collision still belongs to Snake's body).
- **Locomotion.** Once per native frame, command 32 (`MGS_GODOT_VR`) returns the head
  direction, the movement reference (head or left controller) and the left stick in
  native world axes. `camera.c` turns the pad origin to the movement reference, and
  `pad.c` feeds the stick into pad 0 as an analog stick. Snake keeps the original
  sneak/walk/run thresholds (light tilt walks, more than half tilt runs), wall-press
  and collision. A held D-pad direction still wins.
- **Room-scale.** Leaning up to about 18 cm only moves the view. Stepping further
  makes Snake walk after you (sneaking; a large step walks faster) until his eye catches
  up with your head. While he follows, his movement is subtracted from the view so your
  head does not move twice. Walls stop him as usual, and the view cannot get more than
  45 cm from his eye, so you cannot walk through geometry. Pushing into a wall this way
  can trigger Snake's wall-press. Disable with the launcher checkbox or `MGS_VR_ROOM_SCALE=0`.
- **Turning.** Right stick X turns the player (smooth 120°/s, or 30° snap). Turning
  changes only the VR rig; the movement reference follows the head automatically.
- **Flat window.** The native first-person view follows the headset direction, so the
  monitor mirrors roughly what the player sees, and listener/scripts see a sensible camera.
- **Virtual screen.** Title, menus, Codec, cutscenes, scripted event cameras and native
  subjective views (scope, binoculars) are shown on a 2.4 m virtual screen in a dark
  room. During gameplay a small wrist panel on the left controller shows the flat
  window (life bar, radar).
- **Recentre.** Automatic when gameplay starts; right stick click or the runtime's own
  recentre at any time. It aligns the view to Snake's facing and maps the current head
  height to Snake's eye height (works seated or standing).

## Controls

| Controller | PlayStation |
| --- | --- |
| Left stick | analog movement; menus up/down/left/right |
| Right stick X | turn |
| Right stick click | recentre |
| Right A / B | Circle / Cross |
| Right trigger / grip | Square / Triangle |
| Left trigger / grip | R2 (weapons) / L2 (items) |
| Left X / Y | L1 / R1 |
| Left menu | Start |
| Left stick click | Select (Codec) |

Options (launcher VR tab, or environment): `MGS_VR_MOVE=head|controller`,
`MGS_VR_TURN=smooth|snap`, `MGS_VR_TURN_SPEED` (degrees/s), `MGS_VR_SNAP_DEGREES`.

## Status

- Source present; native, launcher and GDScript compile (`--check-only`); patch stack
  verified (`patches/mgs-vr-motion.patch`); `mgs_vr_test` and related CTest suites pass.
- Not yet run with a headset. Human playability is unverified.

## Known limits / next steps

- No weapons/hand aiming yet; Snake punches and shoots along his body facing.
- Night-vision/thermal compositor effects and stealth camouflage refraction are not
  applied to the stereo view.
- The native frame rate depends on Godot's main loop, which OpenXR paces to the headset
  rate. At 72–90 Hz this should keep 30/60 fps gameplay; check the debug overlay if not.
- Snake's body is hidden; there is no full-body or hand model beyond simple controllers.
