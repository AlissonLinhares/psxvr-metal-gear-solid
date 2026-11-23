# VR mod: what is done and what is left

Goal (user): full-motion VR for RE:INTEGRAL — 6DoF head, analog-stick locomotion, real
hands, and VR-shooter style interaction (items and weapons handled like real objects,
in the style of godot-nxr). Updated 2026-11-23.

Status labels: **built** = compiles and automated tests pass; **tested** = the user played it
in the headset. Nothing below is a full playthrough.

## Done

| Feature | State |
| --- | --- |
| OpenXR stereo view on Snake's eye, 6DoF head, smoothing between native frames | tested |
| Floor-level tracking, real height 1:1, crouch/crawl lowers the view | tested, needs fine tuning |
| Height adjustment in the launcher (cm) | built |
| Left stick analog walk/run, head- or controller-relative; smooth/snap turn | tested |
| Room-scale: Snake moved under the head with collision (no orbiting) | tested |
| Cinema screen for title, menus, Codec, cutscenes, event cameras, scope | tested |
| Any button on the title and in cutscenes = Start; left stick click = Start | built |
| Fist punch → Circle, queued (punch-punch-kick), Ocelot torture | tested |
| A hold = wall press (walking into walls no longer presses) | built |
| B = reload (weapon put away and drawn again) | built |
| X crouch, Y Codec | built |
| Psycho Mantis: automatic controller port swap | built |
| Animated 3D gloves (CC0 XR Tools hands), trigger/grip finger curl | tested |
| Grip alone = grab/choke (Square held), shaking = extra presses | built, user could not grab yet |
| Hand behind back + grip = weapon (right) / item (left) window | built, no screen any more |
| Held weapon/item drawn in the right hand | tested, orientation heuristic |
| Weapons aim with the right hand: body yaw + no auto-aim | tested (horizontal only) |
| Bullets fly along the full 3D controller ray from the muzzle (FAMAS, SOCOM) | built |
| Crash fix: guard zone search stack overflow (`mgs-near-zones-buffer.patch`) | built |

## Left to do

### 1. Weapons like a VR shooter (godot-nxr style)
- [ ] Verify 3D bullet ray in game (shooting the floor, up, at feet); laser sight / tracer
      and hit sparks along the new ray.
- [ ] Correct gun orientation per weapon (SOCOM, FAMAS, grenades, Nikita, Stinger, PSG1,
      Claymore, C4): a per-model grip/barrel offset table instead of the heuristic.
- [ ] Two-handed support grip (left hand on the FAMAS/PSG1/Stinger steadies the aim).
- [ ] Magazine: B ejects it as a physical object; insert a new one from the hip/backpack
      with the left hand; native ammo counter (`GM_Magazine`) driven by that instead of
      the R2 double-tap.
- [ ] Charging handle / slide rack after a new magazine.
- [ ] Recoil kick and haptics per weapon.
- [ ] Grenades: throw with the real hand velocity (native throw strength and direction).
- [ ] Claymore / C4: place where the hand puts it; C4 detonation button.
- [ ] Nikita: steer the missile with the right hand.
- [ ] Scopes (PSG1, Stinger, binoculars, camera): bring to the eye to enter the native
      scope view; Diazepam steadies the PSG1.

### 2. Inventory as real objects
- [ ] Chest radar: 3D tablet on the chest with the live radar image; grab with grip,
      screen turns on, returns to the chest on release.
- [ ] Backpack: polygonal backpack grabbed behind the head or hips; screen with every item
      and weapon in 3D; carousel of 6 per page dragged with the trigger; pick with grip.
- [ ] Hip holsters: two visible boxes (left items, right weapons); dropping elsewhere
      returns the object to the backpack.
- [ ] Items and weapons on the hips at in-game size, grabbable from there.
- [ ] Use items with the trigger; rations/medicine by bringing them to the mouth.
- [ ] Wearables (goggles, gas mask, box, bandana, armour, stealth) put on by bringing them
      to the face/head, taken off by grabbing from the face.
- [ ] Decide ration auto-use at zero life (original: only when equipped).
- [ ] Replace the temporary "hand behind back" windows once the backpack works.

### 3. Close combat with the hands
- [ ] Grab only when the hand touches an enemy (hand collision with guard models).
- [ ] Throw by flinging the held guard in a direction.
- [ ] Neck snap by shaking (verify the native press count while choking).
- [ ] Wall tap when the fist hits a wall (knock sound and noise without wall press).

### 4. Comfort and presentation
- [ ] Night-vision / thermal goggles and stealth camouflage effects in the stereo view.
- [ ] Optional small HUD (life/ammo) on the weapon or wrist, off by default.
- [ ] Comfort vignette while moving/turning (option).
- [ ] Physical crouch → Snake crouch (option).
- [ ] Classic layout inside the cinema screen for vehicle/turret scenes (jeep).
- [ ] Performance check at 72/90/120 Hz (native exchange paced by OpenXR).

### 5. Housekeeping
- [ ] Commit the work after commit `9e3f25a` (branch `vr-mode`), when the user asks.
- [ ] Rebuild the launcher once it is closed (height option, help texts).
- [ ] Integration test for the VR wire layout (native 44-byte state / 68-byte reply).
