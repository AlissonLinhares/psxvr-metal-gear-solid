# First-person gameplay view

Groundwork for a later 6DoF VR mode. Enabled by default; `--first-person 0`
restores the original camera.

## What changes

- `patches/mgs-first-person-view.patch` (`source/game/camera.c`): the recovered
  camera system still runs unchanged every frame. After it produces its final
  view, ordinary gameplay replaces that view with Snake's native subjective eye
  (`GM_SnakeCamera.position` height, head bone X/Z, `rotate2` facing, track 1000).
  Fixed, tracking, corner and wall-press cameras are all overridden, so the
  view stays first person while pressed against a wall or peeking a corner.
- Pad directions become relative to the view. The reference yaw is latched while
  a direction is held, so holding the stick into a wall keeps Snake pressed even
  after he turns his back to it; releasing the stick re-centres on his facing.
- The player body is hidden at draw time only (`DG_BoundChanl` and the Godot scene
  export consult `MgsFirstPersonHidesObjects`). `DG_FLAG_INVISIBLE` and every
  other gameplay state are untouched.

## What keeps the original camera

- Cutscenes (`STATE_DEMO`, the camera actor does not run) and scripted pad demos
  (`STATE_PADDEMO`), game over.
- Scripted event cameras: `GM_Camera.flag & 0x202` (alert cut-aways, elevators,
  event panels, vehicles, Liquid/Meryl scenes).
- Native subjective views (`GM_Camera.first_person != 0`): Triangle view, Nikita,
  scope, binoculars, camera. These already render first person.

## Validation status

Source present and patch stack verified to apply from the pinned commit. Native
compilation and human playability have not been checked yet.

## VR follow-up notes

The override point is `FirstPersonApplyView` in `camera.c`: an HMD pose can be
added to the eye position/rotation there, and the head model index (6) gives the
anchor. Controller aiming will need a separate input path from the pad origin.

VR head tracking and stick locomotion now build on this hook: see [VR_MODE.md](VR_MODE.md).
