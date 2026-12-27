# VR grip editor

Local web page to place the VR gloves on every VR weapon, charge and item and pose their
fingers. It edits `renderers/godot/project/vr_grips.json`, which the game reads through
`vr_grips.gd`.

```powershell
python tools/vr-grip-editor/server.py
```

The page opens at http://127.0.0.1:8765/ (three.js and three-mesh-bvh load from jsDelivr,
so the browser needs internet). The server only listens on 127.0.0.1.

## What it does

- Lists every grip: guns (main grip, trigger pulled, support hand, slide / charging handle,
  magazine in the left hand), grenades (hand and pin), C4 (charge and detonator), claymore,
  items (right and left hand) and the radar tablet.
- Camera: `W` `A` `S` `D` fly, `Q` / `E` down / up, `Shift` faster; mouse drag orbits, right
  drag pans, wheel zooms.
- Gizmo on the glove (`G` move, `R` rotate, `X` local / object axes) and exact numbers.
- Gun scale (%): the gun grows around its origin; hand poses, aim and markers move with it,
  the gloves keep their size. Stored as `scale` in the gun's entry; the game scales the model,
  muzzle, magazine well, support / slide points and slide travel.
- Per finger: curl slider, per joint bend / spread / twist, `encaixar` (rest the finger on the
  object: joints that go through it open, joints that float close until they touch).
- `Encaixar dedos`, `Tirar palma de dentro`, `Encostar palma`, `Ajustar posição`
  (search the hand position with the least clipping and most contact), `Posicionar`
  (object centre in the palm with chosen axes), `Copiar da mão direita` (left item pose = the right one mirrored: position, rotation, fingers).
- Clipping check per glove vertex and per object vertex (ray parity, 1.5 mm tolerance),
  for one pose or all of them; red dots show where the glove goes through.
- `4 lados` shows right, left, front and top views.

## Wrist limits (support hand)

On a gun's other poses that box has a button that opens the support pose. A support pose shows the forearm the game would draw with the gun aimed level, and the box over
the 3D view says how far the wrist bends: green within the game's limits, red past them. The second line is the worst of
the eight aims and heights of `rifles()` in `tests/vr_body_rig_test.gd` (a pistol is held further
out). `arm.js` solves the arm as `vr_body.gd` does and reads the limits from it; the model's bones
are copied there, so a change of the arm's solver or of the body model must be made there too.

## Swapped hand (left hand as the main one)

When a gun or charge changes hands in the game, the left hand holds it with the right hand's
poses mirrored. `+ poses da mão trocada` creates the object's own poses for that case,
starting from that mirror: `primary_left` / `trigger_left` (+ `aim_left`, the left controller's
aim pose), `secondary_right`, `slide_right`, `magazine_right`; ordnance `left`, `pin_right`,
`remote_right`. Edit them like any pose (e.g. to keep the watch out of the gun or straighten the
trigger hand); `Copiar espelho da outra mão` resets one to the mirror, `Apagar esta pose` makes
the game mirror again. The game's wrist watch (`relógio`) is drawn where the
game wears it with Snake's body on: on the left sleeve, moving with the forearm, in the gun's own place
round the wrist (read from `vr_watch.gd` and `vr_body.gd`). The clipping check reports watch points
inside the object.

## Colliders (grab regions)

`Colisores` shows the regions the game tests the palm against, one shape per region: on guns
the grip (the other hand holds it and takes the gun when the gun hand lets go), the support
(two-handed aim; one-handed guns like the SOCOM have none), the slide / charging handle and the
magazine well, and on the PSG1 the scope (the free hand on it steps the zoom with its
trigger; the game lights the whole scope green when the hand is near); on grenades the pin ring; on items the region where the other hand takes it. An
object without any regions keeps the game's built-in reach; the editor opens each one with
default shapes (saved with the next `Salvar`), and `Restaurar padrão` puts them back. Once an
object has regions, a deleted one (`Del`) means it has no such region. Click a shape in the view
or its button, then move (`G`), turn (`R`, boxes) or size it (`T`), or type the numbers. The
white dot is the palm of the selected pose and the panel says which regions it is in. Stored
per object as `colliders` (name -> `[{shape: sphere, p, r}]` or `[{shape: box, p, q, half}]`).

`Corpo -> Zonas do corpo` edits the body zones on a 1.70 m figure (eyes at the origin):
radar tablet, backpack, face (take a worn item off), mouth, face use (put on / to the eye),
chest (vest) and the hips (height as a share of the eye height). Stored in `zones`; missing
zones use vr_inventory.gd's defaults.

## Frames (same as the game)

- The object sits at the origin in its own frame (metres, Godot axes).
- A pose is the glove's hand node in that frame (`p`, quaternion `q`); the glove model sits
  at `hand_offset` from it. `fingers` are the glove bones' local rotations (no `_R` / `_L`).
- Guns: `aim` is the controller aim pose in the gun frame. The main grip is locked to the
  hand's rest on the controller (`primary = aim * rest`), so moving the glove on the gun moves
  the gun in the real hand; the blue dashed line is where the controller points.
- Items and charges: the glove stays at its rest on the controller and the object follows it.
- The index finger blends from `primary` to `trigger` with the trigger travel. The trigger pose
  copies everything else from the main grip; in the editor only its index finger is editable.

## Saving and live reload

`Salvar` (`Ctrl+S`) writes `vr_grips.json` (previous version in `vr_grips.json.bak`). The
launcher runs a copy of the Godot project, so the server also writes
`user://vr_grips.json` (`%APPDATA%\Godot\app_userdata\<project name>\vr_grips.json`); the game
reads the newer of the two and reloads it about once a second, so edits show up in the headset
while playing.
