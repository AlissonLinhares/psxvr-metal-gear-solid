extends RefCounted
## VR gun models and layouts from godot-nxr (see vr_guns_LICENSE.md).
## SOCOM, FA-MAS and PSG1 use the scripted models from assets/vr_models (original geometry,
## real dimensions).
## Other weapons keep the game's own model.
##
## All points are in the gun model's frame (metres, barrel along -Z, sights +Y), taken from
## godot-nxr's demo/firearms scenes (grab points, HandPose nodes, FirearmSlide, mag zones).
## Hand placement and finger poses come from vr_grips.json ("grips" key, see vr_grips.gd);
## grab_point / *_pose / *_anim below are the fallback when the file has no entry.

const VrGrips = preload("res://vr_grips.gd")
const VrHand = preload("res://vr_hand.gd")
const VrRounds = preload("res://vr_rounds.gd")

## Action (vr_firearm.gd animates it): "calibre" (vr_rounds.gd), "chamber" = centre of the
## chambered cartridge, "eject" = ejection port, "magazine_round" = top round in the magazine.
## Guns with a "bolt" part show it in the port: it cycles on every shot and follows the
## charging handle, which stays still while firing. Without one the slide itself cycles.
## "handle_rides": the slide / charging handle moves with every real shot (SOCOM, FA-MAS), so a
## hand holding it stops the gun firing; without it (MP5, PSG1) only pulling it back does.
## "native_flash": the game itself burns a flash at the VR muzzle (patches/mgs-vr-muzzle-flash.patch);
## vr_firearm.gd then draws no second one of its own.
const MODELS := {
	# SOCOM: original Mk23-style model built by assets/vr_models/blender/weapons/socom_mk23.py (real
	# dimensions, separate Slide / Magazine / Trigger / Hammer / SlideStop / Safety / Decocker /
	# MagRelease / Suppressor / LAM). Its grip sits where the nxr Glock grip was, so the nxr
	# pistol grab point and hand poses are reused unchanged. Points below come from the
	# model's marker empties (Muzzle, SlideGrab, MagWell...).
	0: {"file": "res://vr_models/weapons/vr_gun_socom.glb", "grips": "weapon/socom", "native_flash": true, "poses": "res://vr_hand_poses_pistol.tres", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_socom_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_socom_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_socom_metallic.png",
		"grab_point": Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0.978188, 0.207724), Vector3(0, -0.207724, 0.978188)), Vector3(0, 0.0174059, -0.0222279)),
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, 0.0107525, -0.158911)), "primary_anim": "pgrip",
		"secondary_pose": Transform3D(Basis(Vector3(-2.44633e-08, 0.559656, 0.828725), Vector3(-1, -4.37114e-08, 0), Vector3(3.62247e-08, -0.828725, 0.559656)), Vector3(-0.12942, -0.0386162, -0.103121)), "secondary_anim": "sgrip",
		"two_handed": false,
		# Mk23 slide travel is about 5 cm; it is racked at the rear serrations.
		"slide": "Slide", "slide_frame": Transform3D(Basis.IDENTITY, Vector3(0, 0.0163067, 0.0042981)), "slide_travel": 0.05,
		"slide_pose": Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.189062)), "slide_anim": "slide",
		# The slide is the action: a hand holding it keeps the gun from firing (vr_firearm.gd).
		"handle_rides": true,
		"slide_grab": Vector3(0.0, 0.042, 0.06),
		# Palm 3.6 cm under the magazine base (as on the nxr Glock).
		"magazine": "Magazine", "well": Vector3(0.0, -0.121, 0.069), "mag_anim": "mag",
		"support": Vector3(0.0, -0.06, 0.02),
		# The suppressor is a separate item in the game: hidden until it is fitted.
		"hidden": ["Suppressor"],
		"calibre": "45", "chamber": Vector3(0.0, 0.039, -0.0078), "eject": Vector3(0.014, 0.046, 0.032),
		"magazine_round": Vector3(0.0, 0.0229, 0.0478), "magazine_round_pitch": -17.0,
		# Aiming laser (LaserOrigin of the module), on while the finger is on the trigger.
		"laser": Vector3(0.0062, -0.0018, -0.1076),
		"trigger_angle": 15.0, "trigger_offset": -0.0058, "trigger_travel": 0.0135, "hammer": "Hammer", "hammer_angle": 32.0,
		"recoil_rise": 7.0, "recoil_kick": 0.011,
		"muzzle": Vector3(0.0, 0.039, -0.1225), "muzzle_suppressed": Vector3(0.0, 0.039, -0.2885)},
	# FA-MAS: original FAMAS F1-style bullpup (assets/vr_models/blender/weapons/famas_f1.py). The trigger and
	# pistol grip sit where the nxr M4A1 ones were, so the nxr rifle grab point and poses fit.
	# Cocking lever under the carry handle; the bolt does not hold open when empty.
	1: {"file": "res://vr_models/weapons/vr_gun_famas.glb", "grips": "weapon/famas", "native_flash": true, "poses": "res://vr_hand_poses_rifle.res", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_famas_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_famas_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_famas_metallic.png",
		"grab_point": Transform3D.IDENTITY,
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
		"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.025, -0.10)), "secondary_anim": "secondary",
		"two_handed": true, "locks_open": false,
		# The hand at the support lights this part (support_part, or support_cut: the triangles of
		# "part" inside [min, max], model frame); the magazine can be pulled out by hand.
		"support_part": "Handguard", "pull_magazine": true,
		"slide": "Charging_Handle", "slide_frame": Transform3D(Basis.IDENTITY, Vector3(0, 0.072, -0.022)), "slide_travel": 0.09,
		"slide_pose": Transform3D.IDENTITY, "slide_anim": "charging_handle",
		"slide_grab": Vector3(0.0, 0.072, -0.022),
		# The cocking lever rides with the bolt on every shot: held, it keeps the rifle from firing.
		"handle_rides": true,
		"magazine": "Magazine", "well": Vector3(0.0, -0.15, 0.233), "mag_anim": "mag",
		"support": Vector3(0.0, -0.02, -0.083),
		"calibre": "556", "cycle_scale": 0.65, "bolt": "Bolt", "bolt_travel": 0.05, "chamber": Vector3(0.0135, 0.0040, 0.1878), "eject": Vector3(0.0235, 0.0054, 0.243),
		"magazine_round": Vector3(0.0, -0.0006, 0.2409), "magazine_round_pitch": 0.0, "trigger_angle": 14.0, "trigger_travel": 0.0121,
		"recoil_rise": 1.75, "recoil_kick": 0.0125,
		"muzzle": Vector3(0.0, 0.02, -0.316)},
	# Launchers (assets/vr_models/blender/weapons/nikita.py, stinger.py): no slide; the round is the "Magazine"
	# part and seating it chambers it. Nikita: the missile goes in at the rear of the tube.
	# Stinger: the missile goes in tail first through the muzzle ("hold" = where the hand takes it).
	3: {"file": "res://vr_models/weapons/vr_gun_nikita.glb", "grips": "weapon/nikita", "poses": "res://vr_hand_poses_rifle.res", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_nikita_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_nikita_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_nikita_metallic.png",
		"grab_point": Transform3D.IDENTITY,
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
		"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.05, -0.19)), "secondary_anim": "secondary",
		"two_handed": true, "chambers_on_seat": true, "locks_open": false,
		# The front grip / handguard block (part of the body mesh) lights when the hand touches the support.
		"support_cut": {"part": "Launcher", "min": Vector3(-0.025, -0.1, -0.225), "max": Vector3(0.025, -0.02, -0.165)},
		"magazine": "Magazine", "well": Vector3(0.0, 0.085, 0.40), "hold": Vector3(0.0, 0.085, -0.04), "pouch_upright": true, "mag_anim": "mag",
		"support": Vector3(0.0, -0.04, -0.192),
		"rail": {"out": 1.0, "length": 0.72, "rear": Vector3(0.0, 0.085, 0.42)},
		"recoil_rise": 1.0, "recoil_kick": 0.01, "trigger_angle": 14.0, "trigger_offset": 0.015, "trigger_travel": 0.0127,
		"muzzle": Vector3(0.0, 0.085, -0.48)},
	4: {"file": "res://vr_models/weapons/vr_gun_stinger.glb", "grips": "weapon/stinger", "poses": "res://vr_hand_poses_rifle.res", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_stinger_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_stinger_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_stinger_metallic.png",
		"grab_point": Transform3D.IDENTITY,
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
		"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.01, -0.25)), "secondary_anim": "secondary",
		"two_handed": true, "chambers_on_seat": true, "locks_open": false,
		# The front grip / handguard block (part of the body mesh) lights when the hand touches the support.
		"support_cut": {"part": "Gripstock", "min": Vector3(-0.033, -0.07, -0.37), "max": Vector3(0.033, 0.03, 0.02)},
		"magazine": "Magazine", "well": Vector3(0.0, 0.085, -0.45), "hold": Vector3(0.0, 0.085, -0.20), "pouch_upright": true, "mag_anim": "mag",
		"support": Vector3(0.0, -0.058, -0.25),
		"rail": {"out": -1.0, "length": 0.83, "rear": Vector3(0.0, 0.075, 1.07)},
		"recoil_rise": 0.75, "recoil_kick": 0.0075, "trigger_angle": 14.0, "trigger_travel": 0.0097,
		"sight_eye": Vector3(-0.08, 0.137, 0.168),
		"muzzle": Vector3(0.0, 0.075, -0.447)},
	# PSG1: original PSG1-style sniper rifle (assets/vr_models/blender/weapons/psg1.py). HK cocking lever on the
	# left of the cocking tube; no hold-open. "scope_eye" is the eyepiece (for a scope view).
	9: {"file": "res://vr_models/weapons/vr_gun_psg1.glb", "grips": "weapon/psg1", "native_flash": true, "poses": "res://vr_hand_poses_rifle.res", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_psg1_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_psg1_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_psg1_metallic.png",
		"grab_point": Transform3D.IDENTITY,
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
		"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.015, -0.235)), "secondary_anim": "secondary",
		"two_handed": true, "locks_open": false,
		# The hand at the support lights this part (support_part, or support_cut: the triangles of
		# "part" inside [min, max], model frame); the magazine can be pulled out by hand.
		"support_cut": {"part": "Handguard", "min": Vector3(-1, -1, -1), "max": Vector3(1, 0.055, 1)}, "pull_magazine": true,
		"slide": "Charging_Handle", "slide_frame": Transform3D(Basis.IDENTITY, Vector3(-0.045, 0.056, -0.381)), "slide_travel": 0.08,
		"slide_pose": Transform3D.IDENTITY, "slide_anim": "charging_handle",
		"slide_grab": Vector3(-0.045, 0.056, -0.381),
		"magazine": "Magazine", "well": Vector3(0.0, -0.135, -0.092), "mag_anim": "mag",
		"support": Vector3(0.0, -0.04, -0.235),
		"calibre": "762", "bolt": "Bolt", "bolt_travel": 0.075, "chamber": Vector3(0.003, 0.0482, -0.146), "eject": Vector3(0.018, 0.0482, -0.0723),
		"magazine_round": Vector3(0.0, 0.0094, -0.0857), "magazine_round_pitch": 0.0, "trigger_angle": 10.0, "trigger_travel": 0.0054,
		"recoil_rise": 3.0, "recoil_kick": 0.0175,
		"scope_eye": Vector3(0.0, 0.1, 0.223),
		"muzzle": Vector3(0.0, 0.028, -0.767)},
}

## VERY EASY replaces the FA-MAS with an MP5 SD (native weapon/famas.c: is_mp5 when
## GM_GameLevel < 0). Set `very_easy` from the native game level; config() then returns
## these layouts instead. Model: assets/vr_models/blender/weapons/mp5sd.py (original, real dimensions).
const VERY_EASY_MODELS := {
	1: {"file": "res://vr_models/weapons/vr_gun_mp5sd.glb", "grips": "weapon/mp5sd", "poses": "res://vr_hand_poses_rifle.res", "palette": true,
		"albedo": "res://vr_models/weapons/vr_gun_mp5sd_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_mp5sd_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_mp5sd_metallic.png",
		"grab_point": Transform3D.IDENTITY,
		"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
		"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.02, -0.20)), "secondary_anim": "secondary",
		"two_handed": true, "locks_open": false,
		# The hand at the support lights this part (support_part, or support_cut: the triangles of
		# "part" inside [min, max], model frame); the magazine can be pulled out by hand.
		"support_cut": {"part": "Suppressor", "min": Vector3(-1, -1, -0.244), "max": Vector3(1, 0.0485, 1)}, "pull_magazine": true,
		# HK cocking handle at the front left of the cocking tube.
		"slide": "Charging_Handle", "slide_frame": Transform3D(Basis.IDENTITY, Vector3(-0.026, 0.069, -0.169)), "slide_travel": 0.06,
		"slide_pose": Transform3D.IDENTITY, "slide_anim": "charging_handle",
		"slide_grab": Vector3(-0.026, 0.069, -0.169),
		"magazine": "Magazine", "well": Vector3(0.0, -0.205, -0.092), "mag_anim": "mag",
		"support": Vector3(0.0, 0.0, -0.205),
		"calibre": "9", "cycle_scale": 0.65, "bolt": "Bolt", "bolt_travel": 0.04, "chamber": Vector3(0.003, 0.0497, -0.0622), "eject": Vector3(0.017, 0.0497, -0.0274),
		"magazine_round": Vector3(0.0, 0.0213, -0.0517), "magazine_round_pitch": 0.0, "trigger_angle": 14.0, "trigger_travel": 0.0129,
		"recoil_rise": 1.25, "recoil_kick": 0.0075,
		# Integral suppressor: hardly any flame.
		"flash": 0.15,
		"muzzle": Vector3(0.0, 0.034, -0.405)},
}

## True while the native game runs on VERY EASY.
static var very_easy := false

## M60 machine gun (no tripod), a VR bonus weapon (include/mgs_vr_m60.h): not one of the game's
## weapon slots. It always travels as the VR second weapon with the native code 11 and is fed
## here (vr_firearm.gd self_fed): endless, no magazine, no reload; full auto. The game fires
## its rounds with the escape jeep's mounted gun sound and a big muzzle flash.
## Model: assets/vr_models/blender/weapons/m60.py -> vr_models/weapons/vr_gun_m60.glb (parts
## Trigger, Charging_Handle, FeedCover, Bolt, Safety, Belt_Link_00..14 + Round_00..14, AmmoBox,
## Case, Link; animation "fire_cycle", 0.1 s = one round at 600 rpm: the belt advances a link,
## the bolt cycles, a case and a link leave; played on every shot). Without that file,
## M60_PLACEHOLDER (the PSG1 without its scope and magazine) stands in, with the same behaviour.
const M60 := 11
const M60_FILE := "res://vr_models/weapons/vr_gun_m60.glb"
const M60_MODEL := {"file": M60_FILE, "grips": "weapon/m60", "poses": "res://vr_hand_poses_rifle.res", "palette": true,
	"albedo": "res://vr_models/weapons/vr_gun_m60_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_m60_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_m60_metallic.png",
	"grab_point": Transform3D.IDENTITY,
	"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
	"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.03, -0.30)), "secondary_anim": "secondary",
	"two_handed": true, "locks_open": false,
	# Endless belt: no magazine, no pouch, nothing to rack (vr_firearm.gd "endless").
	"endless": true, "auto_interval": 0.1, "magazine": "",
	# Moving parts play the model's own animation on every shot (vr_firearm.gd "fire_anim").
	"fire_anim": "fire_cycle",
	# The cycle's own case leaves the gun and hands over to a real one at its last frame (where
	# and how fast it goes then, m60.py), which falls to the floor; the belt link is thrown from
	# LinkEjection (the cycle's own link is hidden) (vr_firearm.gd).
	"hidden": ["Link"], "case_calibre": "762", "throws_link": "Link",
	"case_handoff": {"time": 0.0958, "at": Vector3(0.2113, -0.0281, 0.0355), "speed": 3.4},
	# The model's empties (m60.py): Support under the handguard, Muzzle at the flash hider.
	# Its Trigger pivot sits where the PSG1's does; the trigger turns in code (its own
	# "trigger_pull" animation is not played on top of it).
	"support": Vector3(0.0, -0.017, -0.300),
	"trigger_angle": 14.0, "trigger_travel": 0.0,
	"recoil_rise": 1.25, "recoil_kick": 0.012,
	# A big flame (vr_effects.gd flash, strength over 1 grows it); the game burns its own too.
	"flash": 3.0,
	"muzzle": Vector3(0.0, 0.031, -0.725)}
const M60_PLACEHOLDER := {"file": "res://vr_models/weapons/vr_gun_psg1.glb", "grips": "weapon/m60", "poses": "res://vr_hand_poses_rifle.res", "palette": true,
	"albedo": "res://vr_models/weapons/vr_gun_psg1_albedo.png", "roughness": "res://vr_models/weapons/vr_gun_psg1_roughness.png", "metallic": "res://vr_models/weapons/vr_gun_psg1_metallic.png",
	"grab_point": Transform3D.IDENTITY,
	"primary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.0576804, -0.0226481)), "primary_anim": "grip", "trigger_anim": "trigger",
	"secondary_pose": Transform3D(Basis.IDENTITY, Vector3(0, -0.015, -0.235)), "secondary_anim": "secondary",
	"two_handed": true, "locks_open": false, "placeholder": true,
	"endless": true, "auto_interval": 0.1, "magazine": "Magazine",
	"hidden": ["Scope", "ScopeEye"], "bolt": "Bolt", "bolt_travel": 0.075,
	"support": Vector3(0.0, -0.04, -0.235),
	"trigger_angle": 10.0, "trigger_travel": 0.0054,
	"recoil_rise": 1.25, "recoil_kick": 0.012,
	"flash": 3.0,
	"muzzle": Vector3(0.0, 0.028, -0.767)}
## The M60 may be held: only on the escape jeep (native MGS_VR_VIEW_M60), on the chest.
static var m60_available := false
static var _m60_installed = null

## Whether the real M60 model is in the project (else the placeholder).
static func m60_installed() -> bool:
	if _m60_installed == null: _m60_installed = FileAccess.file_exists(M60_FILE)
	return _m60_installed

var _materials: Dictionary = {}

## The FA-MAS beside the MP5 SD (VERY EASY with all weapons): its own id on the VR side, the
## native slot 1 with FAMAS_REQUEST in the exchange.
const FAMAS := 10
const FAMAS_SLOT := 1
const FAMAS_REQUEST := 64
static var both_rifles := false
## The suppressor is fitted on the SOCOM (native state, set by vr_rig.gd): every copy shows it.
static var suppressed := false

## Key of a cached view (backpack, holsters, hands): the FA-MAS slot shows another gun on VERY EASY.
static func view_key(side: int, id: int) -> String:
	var variant := ":mp5" if side == 1 and id == FAMAS_SLOT and very_easy else ":suppressed" if side == 1 and id == 0 and suppressed else ""
	return "%d:%d%s" % [side, id, variant]

static func has_model(weapon: int) -> bool:
	return weapon == FAMAS or weapon == M60 or MODELS.has(weapon)

## VR weapon id for the native one, and the request that equips a VR weapon.
static func from_native(weapon: int, famas_picked: bool) -> int:
	return FAMAS if weapon == FAMAS_SLOT and famas_picked else weapon

static func to_native(weapon: int) -> int:
	return FAMAS_SLOT | FAMAS_REQUEST if weapon == FAMAS else weapon

static var _scaled: Dictionary = {}
const SCALED_POINTS := ["muzzle", "muzzle_suppressed", "well", "support", "slide_grab", "sight_eye", "scope_eye", "chamber", "eject", "magazine_round", "laser"]

static func config(weapon: int) -> Dictionary:
	var base: Dictionary = MODELS.get(FAMAS_SLOT if weapon == FAMAS else weapon, {})
	if weapon == M60: base = M60_MODEL if m60_installed() else M60_PLACEHOLDER
	if very_easy and VERY_EASY_MODELS.has(weapon): base = VERY_EASY_MODELS[weapon]
	var scale := scale_of(base)
	if is_equal_approx(scale, 1.0): return base
	# vr_grips.json "scale" (set in the grip editor): the gun grows around its origin, so its
	# points, slide travel and model scale with it.
	var key := "%s:%d:%f" % [base.file, VrGrips.version, scale]
	if _scaled.has(key): return _scaled[key]
	var scaled := base.duplicate()
	for name in SCALED_POINTS:
		if scaled.has(name): scaled[name] = (scaled[name] as Vector3) * scale
	for name in ["slide_travel", "bolt_travel", "trigger_offset", "trigger_travel"]:
		if scaled.has(name): scaled[name] = float(scaled[name]) * scale
	if scaled.has("slide_frame"): scaled.slide_frame = Transform3D((scaled.slide_frame as Transform3D).basis, (scaled.slide_frame as Transform3D).origin * scale)
	scaled.model_xform = (base.get("model_xform", Transform3D.IDENTITY) as Transform3D).scaled(Vector3.ONE * scale)
	_scaled[key] = scaled
	return scaled

## Uniform size factor of a gun from vr_grips.json (1 = real size).
static func scale_of(settings: Dictionary) -> float:
	var value = VrGrips.grip(settings.get("grips", "")).get("scale", 1.0)
	return clampf(float(value), 0.25, 3.0) if value is float or value is int else 1.0

## Gun frame relative to the controller, as nxr's InteractableGrab places it: the primary
## grab point lies on the controller.
static func gun_in_hand(weapon: int, side: String = "right") -> Transform3D:
	if side == "left":
		# The gun's own left-hand grip (grip editor), else the right one mirrored.
		var own = VrGrips.aim(config(weapon).get("grips", ""), "left")
		if own is Transform3D: return (own as Transform3D).affine_inverse()
		return VrGrips.mirrored(gun_in_hand(weapon).affine_inverse()).affine_inverse()
	var aim = VrGrips.aim(config(weapon).get("grips", ""))
	if aim is Transform3D: return (aim as Transform3D).affine_inverse()
	return Transform3D(Basis.IDENTITY, VrHand.FIT) * (config(weapon).grab_point as Transform3D).affine_inverse()

## nxr finger pose animation by name from the gun's pose library.
static func pose_animation(weapon: int, name: String) -> Animation:
	var settings: Dictionary = config(weapon)
	if not settings.has("poses") or name.is_empty(): return null
	var library := load(settings.poses) as AnimationLibrary
	return library.get_animation(name) if library != null and library.has_animation(name) else null

## The model split into the gun body, its slide / charging handle and its magazine mesh.
func build(weapon: int, layer: int) -> Dictionary:
	if not has_model(weapon): return {}
	var settings: Dictionary = config(weapon)
	var template := _parsed(settings.file)
	if template == null: return {}
	var model := template.duplicate() as Node3D
	if model == null: return {}
	var material := _material(weapon)
	var slide: Node3D = null
	var moving := {}
	var magazine_node: MeshInstance3D = null
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.layers = layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mesh.name == settings.get("slide", ""): slide = mesh
		if mesh.name == settings.magazine: magazine_node = mesh
		if mesh.name == "Trigger": moving["trigger"] = mesh
		# Launcher parts (vr_launcher.gd).
		if settings.has("rail") and mesh.name in ["Breech", "Monitor", "Joystick", "Uncage"]: moving[String(mesh.name).to_lower()] = mesh
		if mesh.name == settings.get("bolt", ""): moving["bolt"] = mesh
		if mesh.name == settings.get("hammer", ""): moving["hammer"] = mesh
		if mesh.name in settings.get("hidden", []) and not (mesh.name == "Suppressor" and suppressed): mesh.visible = false
	var model_xform: Transform3D = settings.get("model_xform", Transform3D.IDENTITY)
	model.transform = model_xform
	var magazine_mesh: Mesh = null
	var magazine_transform := Transform3D.IDENTITY
	if magazine_node != null:
		magazine_mesh = magazine_node.mesh
		magazine_transform = model_xform * _relative(magazine_node, model)
		magazine_node.get_parent().remove_child(magazine_node)
		magazine_node.queue_free()
	# The slide moves along the gun's Z: convert that axis into the slide parent's local frame
	# (the M4A1 mesh parents are scaled and rotated).
	var slide_axis := Vector3(0, 0, 1)
	if slide != null:
		var parent_in_gun := model_xform * _relative(slide.get_parent(), model)
		slide_axis = parent_in_gun.basis.inverse() * Vector3(0, 0, 1)
	var rests := {}
	for name in moving: rests[name] = (moving[name] as Node3D).transform
	# The gun's axes in each moving part's parent frame (one metre of the gun's Z, its X axis).
	var axes := {}
	for name in moving:
		var part_parent := (model_xform * _relative((moving[name] as Node3D).get_parent(), model)).basis
		axes[name] = {"back": part_parent.inverse() * Vector3(0, 0, 1), "right": (part_parent.inverse() * Vector3(1, 0, 0)).normalized(), "up": (part_parent.inverse() * Vector3(0, 1, 0)).normalized()}
	# Trigger rest moved along the gun's Z (one finger between trigger and grip).
	if moving.has("trigger") and settings.has("trigger_offset"):
		var trigger_rest: Transform3D = rests.trigger
		trigger_rest.origin += (axes.trigger.back as Vector3) * float(settings.trigger_offset)
		rests.trigger = trigger_rest
		(moving.trigger as Node3D).transform = trigger_rest
	# Ports the gun throws its spent parts from (the M60's empties: case and belt link), gun frame.
	var ports := {}
	for port in ["Ejection", "LinkEjection"]:
		var empty := model.find_child(port, true, false) as Node3D
		if empty != null: ports[port] = (model_xform * _relative(empty, model)).origin
	return {"moving": moving, "rests": rests, "axes": axes, "settings": settings, "model": model, "ports": ports, "slide": slide, "slide_rest": slide.transform if slide != null else Transform3D.IDENTITY,
		"slide_axis": slide_axis, "magazine_mesh": magazine_mesh, "magazine_transform": magazine_transform, "material": material}

## A separate magazine object; its seated pose is the identity in gun space.
func magazine(parts: Dictionary, layer: int) -> Node3D:
	var root := Node3D.new()
	var view := MeshInstance3D.new()
	if parts.get("magazine_mesh") == null:
		var box := BoxMesh.new()
		box.size = Vector3(0.025, 0.11, 0.04)
		view.mesh = box
		view.position = Vector3(0, -0.08, 0)
	else:
		view.mesh = parts.magazine_mesh
		view.material_override = parts.material
		view.transform = parts.magazine_transform
	view.layers = layer
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(view)
	# Top round, shown while the magazine holds any (set_rounds).
	var settings: Dictionary = parts.get("settings", {})
	if settings.has("calibre"):
		var top := VrRounds.view(settings.calibre, false, layer)
		top.name = "TopRound"
		top.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(settings.magazine_round_pitch))).scaled(Vector3.ONE * scale_of(settings)), settings.magazine_round)
		root.add_child(top)
	return root

## Shows or hides the top round of a magazine object.
static func set_rounds(magazine_node: Node3D, rounds: int) -> void:
	if magazine_node == null: return
	var top := magazine_node.get_node_or_null("TopRound") as Node3D
	if top != null: top.visible = rounds > 0

## Static display copy (holster, backpack).
func display(weapon: int, layer: int) -> Node3D:
	var parts := build(weapon, layer)
	if parts.is_empty(): return null
	var root := Node3D.new()
	root.add_child(parts.model)
	root.add_child(magazine(parts, layer))
	return root

static func _relative(node: Node3D, top: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != top:
		result = (current as Node3D).transform * result
		current = current.get_parent()
	return result

func _material(weapon: int) -> StandardMaterial3D:
	var settings: Dictionary = config(weapon)
	if _materials.has(settings.file): return _materials[settings.file]
	var material := StandardMaterial3D.new()
	material.albedo_color = settings.get("color", Color.WHITE)
	# Palette-textured models: each part samples one flat colour cell, keep it crisp.
	if settings.get("palette", false): material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.metallic = 0.6
	material.roughness = 0.5
	if settings.has("albedo"): material.albedo_texture = _texture(settings.albedo)
	if settings.has("roughness"):
		material.roughness_texture = _texture(settings.roughness)
		material.roughness = 1.0
	if settings.has("metallic"):
		material.metallic_texture = _texture(settings.metallic)
		material.metallic = 1.0
	_materials[settings.file] = material
	return material

static func _texture(path: String) -> Texture2D:
	_cache_lock.lock()
	var cached: Texture2D = _textures.get(path)
	_cache_lock.unlock()
	if cached != null: return cached
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null: return null
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_cache_lock.lock()
	_textures[path] = texture
	_cache_lock.unlock()
	return texture

# Parsed glTF files and loaded textures, shared by every copy (hand, holsters, backpack).
# Parsing a gun the first time it is drawn stalled the headset for ~340 ms; warm_up() parses
# them all on a worker thread when VR starts. Each build duplicates the parsed scene (a second
# generate_scene on one GLTFState renames the nodes), sharing its meshes.
## The guns' animations are made at 240 fps (assets/vr_models, m60.py fire_cycle: 25 keys in 0.1 s).
const ANIMATION_FPS := 240.0
static var _parsed_files: Dictionary = {}
static var _textures: Dictionary = {}
static var _cache_lock := Mutex.new()

static func _parsed(file: String) -> Node3D:
	_cache_lock.lock()
	var cached: Node3D = _parsed_files.get(file)
	_cache_lock.unlock()
	if cached != null: return cached
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(file, state) != OK: return null
	# Animations at the model's own rate: the default 30 fps baking left the M60's 0.1 s
	# cycle 4 keys, so its case cut across its flight and stopped half way.
	var scene := document.generate_scene(state, ANIMATION_FPS) as Node3D
	if scene == null: return null
	_cache_lock.lock()
	if _parsed_files.has(file): scene.free()
	else: _parsed_files[file] = scene
	var result: Node3D = _parsed_files[file]
	_cache_lock.unlock()
	return result

## Parses every gun model and its textures on a worker thread (call once when VR starts).
static func warm_up() -> void:
	var settings_list: Array = MODELS.values() + VERY_EASY_MODELS.values() + [config(M60)]
	WorkerThreadPool.add_task(func() -> void:
		for settings: Dictionary in settings_list:
			_parsed(settings.file)
			for key in ["albedo", "roughness", "metallic"]:
				if settings.has(key): _texture(settings[key])
	, false, "VR gun warm-up")
