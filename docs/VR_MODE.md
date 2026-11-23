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
- **Height.** Tracking is floor-level (OpenXR Stage). The game floor under Snake is the real
  floor and the player's own height is kept 1:1; crouching or crawling in the game lowers the
  view by the difference from Snake's standing eye height (learned while playing).
- **Room-scale.** Leaning up to about 15 cm only moves the view. Stepping further moves
  Snake (no walking animation) under your head, at most ~13 cm per frame, through the
  normal collision step in `GM_ActControl`, so walls stop him. The request is the absolute
  target (your head), so it converges instead of circling. His movement is subtracted from
  the view, and the view cannot get more than 45 cm from his eye. Disable with the launcher
  checkbox or `MGS_VR_ROOM_SCALE=0`.
- **Turning.** Right stick X turns the player (smooth 120°/s, or 30° snap). Turning
  changes only the VR rig; the movement reference follows the head automatically.
- **Flat window.** The native first-person view follows the headset direction, so the
  monitor mirrors roughly what the player sees, and listener/scripts see a sensible camera.
- **Virtual screen.** Title, menus, Codec, cutscenes, scripted event cameras and native
  subjective views (scope, binoculars) are shown on a 2.4 m virtual screen in a dark
  room. There is no HUD panel during gameplay (removed at the user's request).
- **Held weapon/item.** It stays visible and follows the right controller. Its barrel is
  first guessed as the model's longest axis and corrected to the axis that points along
  Snake's facing after 0.3 s of firing. Auto-aim is replaced by aiming with the right hand.
- **Height adjustment.** Launcher VR tab, `MGS_VR_HEIGHT_CM`: positive values lower the game
  floor if your feet sink into it.
- **Recentre.** Automatic when gameplay starts; right stick click or the runtime's own
  recentre at any time. It aligns the view to Snake's facing and maps the current head
  height to Snake's eye height (works seated or standing).

## Controls

Gameplay (first person):

| Quest Touch | Action |
| --- | --- |
| Left stick | analog movement (sneak / walk / run by tilt) |
| Right stick X | turn |
| Right stick click | recentre |
| Closed fist (trigger + grip) moved fast | punch (Circle): punch-punch-kick combo, wall tap, Ocelot's torture |
| A (hold) | press against the wall you touch; sideways stick slides along it; release to step off |
| B | reload (puts the weapon away and draws it again, which refills the magazine) |
| X | crouch / crawl (Cross) |
| Y | Codec (Select) |
| Left stick click | Start (pause). On the title screen any button is Start; in cutscenes any button skips. The menu button is left to SteamVR. |
| Grip alone (either hand) | grab: hold Square (choke from behind, drag); shake the hand to choke harder / snap the neck |
| Right trigger alone | Square (use weapon); with a weapon drawn and the stick released, Snake faces where the right hand points |
| Hand behind the head or hips + grip | right: weapon window (R2), left: item window (L2) while held; left stick picks, release equips |

Walking into a wall no longer presses Snake against it; only A does. The window gesture is
a step towards the backpack and hip holsters. While a window is open the flat image is shown
on a screen drawn over the world.

Menus, Codec and the cinema screen (the world is hidden while Codec, title, options or
saves are open): left stick navigates, A = Circle (confirm),
B = Cross (cancel), right grip = Triangle (fast-forward Codec), X/Y/left stick click as above.

Psycho Mantis: the controller moves to port 2 automatically while the game expects it,
and back afterwards. There is no manual port swap in VR.

Hands: animated CC0 glove models from Godot XR Tools (via godot-nxr). The trigger curls
the index finger, the grip curls the other fingers; see `vr_hands_LICENSE.md`.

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
- Snake's body is hidden; only the hands are shown.
