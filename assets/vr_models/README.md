# VR models (scripted in Blender)

Weapons, items, the radar tablet and the backpack used by the VR mode. Every model is built
by a Python script from real-world dimensions (original geometry; nothing ripped from the
game or other games; the Nikita is an original design) and exported as glTF for Godot.

```
assets/vr_models/
  build.ps1                 build all (or some) models, optionally install them into Godot
  blender/                  the source: edit these scripts to change a model
    vr_model_kit.py         shared helpers: shapes, palette texture, export, preview renders
    weapons/                one script per weapon
      socom_mk23.py famas_f1.py mp5sd.py psg1.py nikita.py stinger.py
      grenades.py c4.py claymore.py m60.py
    items/items.py          all inventory items + tablet + backpack + wrist watch (one function each)
    items/manual.py         VR field manual (magazine: hinged cover, loose page, page surfaces)
    items/manual_pages/     its page images (00 cover, 02..21 inside, 22 back), copied into the game
    items/vr_item_watch_display.png   capture of the live watch display, used by its preview renders
    items/disc_art/         optical disc prints: disc_print.png atlas (cover, label, back inlay,
                            Meryl's note) and make_disc_art.py, the Pillow script that draws it
    items/cigs_art/         cigarette pack prints: cigs_print.png atlas and make_cigs_art.py (Pillow)
    hands/                  glove mesh/texture scripts (see hands/README.md)
    body/                   Snake's body behind the gloves (see body/README.md)
  build/                    output, ignored by git: .glb, palette .png, .blend, previews, logs
```

Only the scripts are kept in git. The `.blend` files and preview renders are rebuilt into
`build/` on every run (open `build/<model>.blend` in Blender to look at a model); the files the
game uses are the `.glb` + palette `.png` copies in the Godot project.

In the game the models live in `renderers/godot/project/vr_models/weapons` and
`renderers/godot/project/vr_models/items`, loaded by `vr_guns.gd`, `vr_ordnance.gd` and
`vr_items.gd`.

## Build

Blender 5.3 (Steam install on this PC). From the repository root:

```powershell
powershell -File assets/vr_models/build.ps1 -Install -Preview
```

`-Models famas_f1,items` builds only some scripts. Output goes to `assets/vr_models/build`
(ignored); `-Install` copies the `.glb` + palette `.png` files into the Godot project.

## Conventions

- Metres. Blender +Y = muzzle / front, +Z = up; the exporter turns that into Godot's frame
  (forward along -Z, up +Y), the frame `vr_guns.gd` expects.
- Moving parts are separate objects with their origin on the real pivot: `Slide` /
  `Charging_Handle`, `Magazine` (also missiles and launch tubes), `Trigger`, `Hammer`,
  `SlideStop`, `Safety`, `Decocker`, `MagRelease`, `Selector`, `Breech`, `Monitor`,
  `Joystick`, `Antenna`, `BCU`, grenade `Pin` / `Spoon`, C4 `Remote` / `RemoteButton` /
  `RemoteCover`, claymore legs, attachments (`Suppressor`, `LAM`).
- Empties mark game points (`Muzzle`, `SlideGrab`, `MagWell`, `Support`, `ScopeEye`,
  `RingGrab`, `Screen`...). Each script prints them in Godot coordinates; the values in
  `vr_guns.gd` come from there.
- Colours come from one palette texture (`PALETTE` in `vr_model_kit.py`): every part's UVs
  sit on one colour cell, so one material covers a whole model.
- The wrist watch keeps vr_watch.gd's frame instead (face up, 12 o'clock forward, case bottom at
  the origin). Its `Screen` mesh has real UVs (0..1 over the display, v = 0 at 12 o'clock) for the
  live display; its preview renders show a capture of that display
  (`blender/items/vr_item_watch_display.png`). Build it alone with
  `blender -b --factory-startup --python blender/items/items.py -- build watch --preview`.
- Animated models (so far the M60) export one glTF animation per NLA track name (`fire_cycle`,
  `trigger_pull`, `idle`). Godot's importer drops tracks that never leave the rest pose unless
  `remove_immutable_tracks` is off, so `idle` only resets anything with that setting off.
  `vr_m60_test.gd` (Godot tests) checks the parts, markers and animations the game looks up in the M60.
- Guns keep their trigger and grip where the godot-nxr hand poses expect them (pistol:
  Glock grip; rifles and launchers: M4A1 trigger), so the existing hand poses fit.

## In the game

| Game id | Model | Script | Interaction |
|---|---|---|---|
| Weapon 0 SOCOM | vr_gun_socom | socom_mk23.py | rack the slide, 12+1, slide locks open on empty |
| Weapon 1 FA-MAS | vr_gun_famas | famas_f1.py | cocking lever, 25+1, no hold-open |
| Weapon 1 on VERY EASY | vr_gun_mp5sd | mp5sd.py | HK cocking handle, 30+1, no hold-open |
| Weapon 2/7/8 grenades | vr_grenade_frag/stun/chaff | grenades.py | pull the pin with the other hand, open the hand to throw |
| Weapon 3 Nikita | vr_gun_nikita | nikita.py | load the missile at the rear |
| Weapon 4 Stinger | vr_gun_stinger | stinger.py | load the missile through the muzzle |
| Weapon 5 Claymore | vr_claymore | claymore.py | trigger plants it |
| Weapon 6 C4 | vr_c4 | c4.py | trigger sets it; remote in the other hand (cover, button) |
| Weapon 9 PSG1 | vr_gun_psg1 | psg1.py | HK cocking lever, no hold-open |
| M60 (unlock M60T1) | vr_gun_m60 | m60.py | belt-fed, infinite ammo, no reload |
| Items (vr_items.gd FILES) | vr_item_* | items.py | held / worn / used as before |
| Radar tablet | vr_item_tablet | items.py | the radar shows on its screen |
| Item 0 cigarettes | vr_item_cigs | items.py | soft pack; mesh `PackPrint` keeps its printed material (`CigsPrint`, atlas in the .glb), the foil uses the palette |
| Item 7 gas mask | vr_item_gas_mask | items.py | mesh `Lenses` keeps its own clear material (`MaskLens`, set up in vr_items.gd) |
| Item 20 optical disc | vr_item_disc | items.py | CD jewel case; printed surfaces (material `DiscPrint`, atlas in the .glb) and the clear case (`DiscCaseClear`) keep their own material in vr_items.gd; `Lid` hinges on Z |
| Wrist watch | vr_item_watch | items.py | on the left glove (vr_watch.gd); live display on its `Screen` mesh |
| VR field manual (VR only, not a game item) | vr_item_manual | manual.py | lies at the docks start; GRIP picks it up, backpack first card; the other hand turns pages (vr_manual.gd) |

The cigarettes and cardboard boxes keep the game's own models (loaded from the player's
disc). The backpack model is built but not shown (the player asked to keep the backpack
screen-only).
