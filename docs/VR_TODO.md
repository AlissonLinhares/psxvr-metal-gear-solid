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
| Magazines by hand: B drops it, spare in the front belt pouch, push into the well, rack the slide | built |
| Recoil haptics per shot | built |
| X crouch, Y Codec | built |
| Psycho Mantis: automatic controller port swap | built |
| Animated 3D gloves (CC0 XR Tools hands), trigger/grip finger curl | tested |
| Grip holds / trigger uses; weapons right hand, items left hand | built |
| Chest radar tablet (grab turns the screen on, returns to the chest) | built |
| Backpack behind head/hips, 6 per page, trigger-drag pages, grip picks | built |
| Backpack screen (vr_backpack_panel.gd): 3x2 cards with the game menu icon, lit textured VR model thumbnail, name, count/ammo, EQUIPPED tag, hover highlight; trigger tap on the arrows or trigger swipe turns pages, grip takes; weapons first | built, needs headset test |
| Only our VR models (vr_models/) for items and weapons, no game models; launcher copies vr_models/ into the run copy | built |
| Hip holsters (items left, weapons right); drop elsewhere returns to backpack | built |
| Items: mouth (ration, medicine, Diazepam), face (goggles, mask, box, bandana, armour, stealth), trigger equips | built |
| Grab on real contact with a guard (native targets), fling throw (native), shake neck snap | built |
| Wall knock when the fist reaches a wall (collision line) | built |
| A held walks to the nearest wall and presses | built |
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
- [ ] Tune magazine well / slide positions per weapon model (now one generic offset).
- [x] Visual recoil kick per weapon (`vr_recoil.gd`): clear with one hand, about a fifth with two;
  moves the aim, never the view. Not yet tested in the headset.
- [x] Grenades: thrown along an aimed arc (dotted preview + landing ring, native grenade uses
  the same release point and velocity). Not yet tested in the headset.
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

## Rework requested 2026-11-23 (deliver everything, then review)

User feedback: build the full agreed design before asking for review. Fix first:
- Holding a weapon uses the grip; the trigger fires (today trigger+grip = fist punch, so the
  trigger does nothing while holding). Punch only with an empty hand.
- Spare magazine must NOT be on the left hip (that is the item holster). Move it to the
  backpack / weapon side.
- Grab, throw and neck snap do not work: Snake's body faces the wrong way; turn him toward
  the hand/enemy on grab and verify the native choke/throw/tap logic.

Research notes for the implementation:
- Equip/use without the native menu: the Godot `inventory_actions` provider already drives
  the native inventory (`request("open", side)`, then `"equip"`/`"select"`/`"use"`; snapshot
  `entries` = side, id, quantity, flags; `item`/`weapon` = equipped). Native side:
  `vendor/mgs/source/menu/inventory_actions.h`.
- 3D models: in-hand models exist for weapons (socom, famas, grenade/can_gren, nikita,
  stinger, claymore, c4_bomb, rifle, mpfive) and some items (cb_box, cigar, gas_mask,
  goggles, nv_ggle, ir_ggle, camera, scope). Model identity = GV_StrCode(name). Other items
  (rations, medicine, cards) only have 2D inventory sprites (`inventory_art.gd` textures).
- Bullet ray override: `okajima/bullet.c` (`VrAimedWorld`); auto-reload disabled in
  `sna_init.c`; magazine events in `camera.c` (`FirstPersonApplyMagazineEvents`).
