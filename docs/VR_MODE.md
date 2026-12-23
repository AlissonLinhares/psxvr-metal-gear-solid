# VR mode (OpenXR, 6DoF head tracking, smooth locomotion)

The launcher always starts this mode. It requires an
OpenXR runtime running before you press *Play* (SteamVR, Meta Quest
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
- **Height and scale.** Tracking is floor-level (OpenXR Stage). The game floor under Snake is the
  real floor, and the world is shown at Solid Snake's real size: his standing eye height in
  game units maps to a real 1.70 m eye, independent of the player's height (a shorter player
  sees a bigger world). Crouching/crawling lower the view by stance. Launcher
  height adjustment: positive raises the player (if the feet sink into the floor).
- **Snake's body.** Launcher VR tab, *Snake's body* (`MGS_VR_BODY`, on by default); off leaves only
  the gloves. `vr_body.gd` poses `vr_models/body/vr_body.glb` every frame from the headset, the
  visible gloves, Snake's stance and his floor. It is fitted to the player's own standing eye height
  (1.42 to 2.05 m above the floor, learned while Snake stands), the arms reach the gloves by IK,
  and the feet stay planted and step as the hips leave them. Wrists keep to human angles: the forearm
  and the shoulder give way, and the glove supporting a two-handed gun turns up to 25 degrees on it.
  The watch is worn over the left sleeve's cuff. While that hand supports a gun, its display turns
  towards the player's upright (`turn_content`), and with the Nikita and the SOCOM the watch slides
  round the wrist to face the eyes (`turn_on_wrist`; both switches in `vr_watch.gd`).
  On the cinema screen (menus, Codec, cutscenes) the
  body stands on the player's own floor. Hidden in the torture; no legs on the escape jeep or in a
  cardboard box. The headset alone sees it. Tests: `tests/vr_body_test.gd`, `tests/vr_body_rig_test.gd`.
- **Guns.** SOCOM and FA-MAS use the godot-nxr Glock 17 and M4A1 models (`vr_guns.gd`,
  `vr_guns_LICENSE.md`), seated on the grip pose with their own magazine well and slide.
- **Grenades.** Hold the grenade in the right hand; pinch the ring with the left hand (grip or
  trigger, palm within ~11 cm of the ring) and pull it about 4.5 cm away. With the pin out
  Square is held (the game readies the throw and its fuse starts, as in the original), and a
  dotted arc with a landing ring shows where the grenade lands. Open the right hand or pull the
  right trigger to throw: `vr_ordnance.gd` sends the release point and velocity per game frame
  (`MGS_VR_LOB_VALID`, reply bytes 104-127), `weapon/grenade.c` starts the native grenade with
  them, and the native side predicts the first floor/wall hit of that arc (`HZD_OnlineHazardCheck`,
  state bytes 120-135) for the ring. The grenade stays equipped for 1.5 s after the release so
  Snake's throw animation can let go of it.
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
  In-game cinematics count too: script cut-in cameras (the Dock elevator ride) and any
  moment where the script takes the pad from the player. Punches still press Circle there.
- **Held weapon/item.** It stays visible and follows the right controller. Its barrel is
  first guessed as the model's longest axis and corrected to the axis that points along
  Snake's facing after 0.3 s of firing. Auto-aim is replaced by aiming with the right hand.
- **Height adjustment.** Launcher VR tab, `MGS_VR_HEIGHT_CM`: positive values lower the game
  floor if your feet sink into it.
- **Recentre.** Automatic when gameplay starts; right stick click or the runtime's own
  recentre at any time. It aligns the view to Snake's facing and maps the current head
  height to Snake's eye height (works seated or standing).
- **After a scene.** The view faces where Snake faces as soon as his eyes are back; the left
  stick is ignored for the first 3 game frames (0.1 s) so it cannot walk him along the old view.
  A camera cut that neither turned nor moved him keeps the player's view. Ocelot's torture has
  its own recentre.

## Controls

Gameplay (first person):

| Quest Touch | Action |
| --- | --- |
| Left stick | analog movement (sneak / walk / run by tilt) |
| Right stick X / click | turn / recentre |
| X | crouch / crawl (Cross) |
| Y | Codec (Select) |
| Left menu button | Start (pause; the pause screen shows on the flat screen). On the title screen and in cutscenes any button is Start. |
| A (hold) | press against the wall you touch; sideways stick slides along it |
| B | drop the magazine of the weapon in the right hand |

Hands (`vr_inventory.gd`, `vr_firearm.gd`, `vr_guns.gd`, `vr_hand.gd`):

- **Grip holds, trigger uses.** Weapons are held in the right hand and fire with the trigger
  (bullets follow the controller in 3D). Items are held in the left hand; the trigger switches
  them on/off (equip). Letting go of the grip returns the object to its hip holster (or to the
  backpack) and puts it away, so the hand is empty again.
- **Radar:** tablet on the chest. Grip on it to hold it; its screen turns on with the live radar
  only (a second radar UI drawn alone on black).
  Let go and it returns to the chest, screen off.
- **Backpack:** reach behind your head or hips and press the grip; it stays in that hand and its
  screen shows what you own, six per page. With the other hand hold the trigger and drag
  sideways to turn pages; grip on an entry to take it (weapons with the right hand, items with
  the left).
- **Holsters:** green box on the left hip (item), orange box on the right hip (weapon). Let go of
  a picked object inside its box to holster it; anywhere else it goes back to the backpack.
  Grip near a holster to draw what is in it.
- **Mouth / face:** rations, cold medicine and Diazepam are used by bringing them to the mouth.
  Goggles, gas mask, cardboard box, bandana, body armour and stealth camouflage are put on by
  bringing them to the face; the left trigger at the face takes off what is worn. Scope and camera
  are on only while held at the eye.
- **Firearms (`vr_firearm.gd`, godot-nxr style):** SOCOM = Glock 17, FA-MAS = M4A1, seated on
  the right hand with nxr's hand pose. Left grip on the handguard/under the grip = two-handed
  aim. B drops the magazine (it falls and stays on the floor for 45 s; grab it again with the
  left hand). Take a new one from the pouch at the front of the belt, push it into the well,
  then grab the slide / charging handle and pull it back to chamber a round. The gun can only
  fire with a chambered round; it cycles from the magazine and locks open when empty. Recoil
  (`vr_recoil.gd`, one row per gun: strong with one hand, light with two; it moves the aim),
  muzzle flash and tracers. Other weapons keep the game's model and native reload.
- **No inventory menu:** taking a weapon/item from a holster or the backpack equips it directly
  (native `GM_Weapon`/`GM_Item`); rations/medicine at the mouth use the native item effect.
- **Punch:** empty hand, closed fist (trigger + grip), fast push: punch-punch-kick combo,
  Ocelot's torture. If the fist reaches a wall (collision line from Snake's chest to the fist),
  it knocks on it with the wall's own sound and noise, no wall press needed.
- **Grab:** empty hand, grip or trigger while the hand touches a guard (within 45 cm of a
  native grabbable target): Snake turns to him and grabs (Square held). The other hand can
  hold him too (no punches while holding). Swing him: each swing adds three Square taps, so
  three or four swings snap the neck. Let go right after a swing to throw him (native throw).
- **Wall (A held):** Snake presses against the wall he touches; if he touches none, he walks to
  the nearest wall within about 1.2 m first.

Menus, Codec and the cinema screen (the world is hidden while Codec, title, options or
saves are open): left stick navigates, A = Circle (confirm),
B = Cross (cancel), right grip = Triangle (the launcher keeps Codec fast-forward off), X/Y/left menu button as above.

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
- The game's own Snake model is hidden; the VR body stands in for it (see *Snake's body*). It does
  not know when the game presses Snake against a wall: it keeps the player's own posture there.

## Recording gameplay video

Launcher **Extras** tab, *Record gameplay*: the whole session is recorded, 5-minute MP4 files in
the chosen folder (default `Videos\MGS`). Nothing to press. When the game closes, the launcher
gives the renderer up to 20 seconds to finish the last file.

- `vr_recorder.gd`: a camera on the left eye (position/rotation smoothed, horizon level)
  renders 1920x1080 at 30 fps into its own SubViewport; frames are read back asynchronously
  and piped raw to `mgs-vr-encoder.exe` (`src/mgs_vr_encoder.c`, Windows Media Foundation
  H.264 + AAC, built next to the launcher, nothing to install). Missing frames repeat the
  last one, so the video keeps wall-clock time.
- Sound: while the reply carries `MGS_VR_RECORD` (32768) with the part number in flags >> 16,
  the native side writes the samples it sends to the audio device
  (`patches/psyz-audio-tap.patch`, `src/mgs_vr_record.c`) to `.mgs-vr-audio-<part>.part`,
  renamed `.wav` when the part ends; that part's encoder reads it as it grows and deletes it.
- Test: `tests/vr_recorder_test.gd` (real renderer, `MGS_VR_ENCODER` set).
