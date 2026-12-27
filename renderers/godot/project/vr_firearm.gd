extends Node3D
## VR firearm handling in the style of godot-nxr: the gun sits in the right hand on its grip
## pose, the left hand can support it (two-handed aim), rack the slide / charging handle,
## drop the magazine (B), take a new one from the belt pouch and push it into the well.
## The native game still fires the bullets: this keeps a chamber + magazine model and tells
## the native side how many rounds the gun can fire (magazine count request).
##
## Weapons without a VR model (grenades, Nikita, Stinger, PSG1...) keep the game's own model
## and its native reload.

const VrLens = preload("res://vr_lens.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrHand = preload("res://vr_hand.gd")
const VrLauncher = preload("res://vr_launcher.gd")
const VrRounds = preload("res://vr_rounds.gd")
const VrLaser = preload("res://vr_laser.gd")
const VrRecoil = preload("res://vr_recoil.gd")
const KEEP := -2
const REACH := 0.1
const SEAT_DISTANCE := 0.08
const SUPPORT_REACH := 0.12
const SLIDE_PRIORITY := 0.7
const RACK_THRESHOLD := 0.8
## A magazine (or missile) that leaves the gun and is not put back in the pouch falls and
## disappears: its rounds go straight back to the reserve, nothing is lost on the floor. It is
## gone when it reaches the floor, at the latest after FLOOR_LIFETIME seconds.
const FLOOR_LIFETIME := 1.5
## The magazine shown in the pouch is shrunk, when bigger, to this longest side (m): the long
## missiles no longer cover the chest. The one taken out of it is full size.
const POUCH_SIZE := 0.2
const TRACER_SPEED := 300.0
const TRACER_LIFE := 0.35
const TRACER_LENGTH := 1.2
## The streak starts well ahead of the muzzle: never a glowing dot at the gun.
const TRACER_FROM := 3.0
## One automatic cycle of the action (s): bolt or slide back, then forward again. It starts
## with the shot (the round leaving the muzzle) and is slow enough to be seen in the headset.
const CYCLE_BACK := 0.045
const CYCLE_FORWARD := 0.075
## How far back (part of the travel) the action throws the cartridge out.
const EJECT_AT := RACK_THRESHOLD
## The native game fires past this trigger pull (vr_inventory.gd); the hammer falls there.
const TRIGGER_BREAK := 0.6
## The laser comes on when the finger touches the trigger; controllers without a touch sensor
## turn it on with the first of the pull. It stays a moment so it does not flicker.
const LASER_PULL := 0.02
const LASER_LINGER := 0.1

var layer := 1
var guns := VrGuns.new()
var left: XRController3D
var right: XRController3D
var head: XRCamera3D
var weapon := -1
var native_magazine := 0
var magazine_max := 0
var ammo := 0
var held := false
## A hand whose controller loses its tracking keeps the gun this long (s), frozen where the
## tracking left it: a short dropout no longer throws the gun away and rebuilds it.
const TRACKING_GRACE := 0.3
var untracked_since := -1.0
## The shots of the gun in this hand, for the tracking log (vr_tracking_watch.gd).
var last_shot_at := -1.0
var burst_shots := 0
var gun: Node3D
var parts: Dictionary = {}
var settings: Dictionary = {}
var seated: Node3D
var seated_rounds := 0
var chambered := false
var slide_back := 0.0
## Action: 0 = closed, 1 = fully back (bolt, or the slide on guns without a bolt part).
var action := 0.0
var cycle := -1.0
var cases_due := 0
## The hand holds the action open: nothing fires until it closes.
var out_of_battery := false
var cocked := true
# Physical scope (MGS_VR_LENS, vr_lens.gd). `calm` = Diazepam: the sniper at the eye follows the
# hand at half speed. Offsets are limited so the gun never strays far from the hand.
const SNIPER := 9
const SCOPE_ON := 0.15
const SCOPE_OFF := 0.21
const CALM_RATE := 0.5
const CALM_ANGLE := 0.2
const CALM_DISTANCE := 0.03
const CALM_EASE := 0.25
## Scope steadiness: the hand's tremor (tracking noise and the small shake of a held controller,
## magnified by the scope) is the part of its rotation a slow filter does not follow. At the eye
## that part is cut by STEADY_REDUCTION, by STEADY_CALM_REDUCTION on Diazepam; the slow drift of
## the aim stays, a natural sway. The filter follows at STEADY_SLOW_RATE (1/s) and catches up at
## STEADY_FAST_RATE once it trails by STEADY_GAP (rad), so a deliberate swing never lags.
## The gun itself turns, so the shot still leaves where the scope looks.
const STEADY_REDUCTION := 0.5
const STEADY_CALM_REDUCTION := 1.0
const STEADY_SLOW_RATE := 2.5
const STEADY_FAST_RATE := 30.0
const STEADY_GAP := 0.035
## Held in one hand the PSG1 is 20% less steady: that share of the steadying is lost.
const STEADY_ONE_HAND := 0.8
var steady_rotation: Variant = null
var steady_weight := 0.0
## Two-handed aim filter: slow hand motion (tracking noise, the hands steadying each other)
## is smoothed at TWO_HAND_SLOW_RATE (1/s); swinging the gun quickly follows at TWO_HAND_FAST_RATE,
## reached at TWO_HAND_FAST_SPEED (rad/s), so turning never lags.
const TWO_HAND_SLOW_RATE := 12.0
const TWO_HAND_FAST_RATE := 60.0
const TWO_HAND_FAST_SPEED := 3.0
var two_hand_rotation: Variant = null
var lens: VrLens
var scoped := false
var off_trigger_was := false
var calm := false
var world_camera: Camera3D
var calm_weight := 0.0
var calm_anchor: Variant = null
# Nikita monitor (vr_lens.gd): the missile's view, in the tube and in flight.
const NIKITA := 3
const MISSILE_NOSE := 0.35
const MISSILE_LOST := 1.2
const MISSILE_STEP := 1.0 / 30.0
var missile_alive := false
var missile_from := Vector3.ZERO
var missile_at := Vector3.ZERO
var missile_way := Vector3.FORWARD
var missile_time := 0.0
var missile_lost_until := -1.0
# Stinger sight display: what the tube sees, with a red square on the target the game has locked.
const STINGER := 4
var lock_half := 0.0
var lock_from := Vector3.ZERO
var lock_at := Vector3.ZERO
var lock_time := 0.0
var world_up := Vector3.UP
var trigger_pull := 0.0
var trigger_was := 0.0
var round_view: MeshInstance3D
var laser: VrLaser
var laser_until := 0.0
var rounds := VrRounds.new()
var launcher := VrLauncher.new(self)
var slide_locked := false
var racking := false
var rack_start := 0.0
var rack_armed := false
var support := false
## The free hand holds the gun's grip (editor region "grip"): letting go with the gun hand then
## passes the gun over (vr_inventory.gd _hand_over through takes_over()).
var taking := false
## Two-handed guns: the gun hand let go of the grip while the free hand held the support. The
## gun stays in that hand, held at its support (it does not fire from there); the other hand
## taking the grip again makes it the gun hand once more, the support hand staying where it is.
var front := false
## The free hand took the grip while the gun is held only at its support: the rig passes the gun
## to it this frame (take_regrip, vr_inventory.gd pass_weapon).
var regrip := false
var hand_magazine: Node3D
var hand_rounds := 0
var floor_magazines: Array = []
var pouch: Node3D
var pouch_fit := 1.0
## Muzzle rise and push back of every shot, per gun (vr_recoil.gd).
var recoil := VrRecoil.new()
var request := KEEP
var awaiting := KEEP
var awaiting_frames := 0
## The native count last reported while the request was on its way.
var awaiting_seen := 0
## The gun is as the game loaded it: no shot, no hand on its magazine or action yet.
var fresh := false
## The MP5 SD's total (chara/snake/vr_dual.c): its rounds are not counted down.
const UNCOUNTED := 999
## The game puts the drawn gun away by itself while the hand still holds it (Snake knocked
## down, sna_init.c keeps it in field_A3A and draws it again when he stands up): the gun's
## chamber and magazine are kept here and given back when the same gun returns, instead of
## starting over (the Stinger and Nikita came back empty, the rifles refilled).
var kept: Dictionary = {}
var kept_seated := false
## The gun was drawn as a hand left it: its magazine is there only if it was (a chambered round
## alone, magazine dropped, stays without one).
var kept_restored := false
var world_parent: Node3D
var world_scale := 1.0
var left_grip_was := false
var b_was := false
var tracers: Array = []
var tracer_mesh: BoxMesh
## Muzzle flash, explosions and hits (vr_effects.gd); null without a headset.
var effects: Node3D

var left_hand: Node3D
var right_hand: Node3D
var hands_posed := false
## Suppressor (SOCOM): the native game says whether it is fitted (vr_rig.gd VIEW_SUPPRESSED).
## While the other hand holds the suppressor item, a see-through green copy shows where it
## goes, in front of the barrel (vr_inventory.gd fits it there).
## Highlights use the radar's wall green (radar_map_ui.gd wall_color, Color8(0, 160, 72)).
const SUPPRESSOR_FIT_COLOR := Color(0.0, 0.627, 0.282, 0.3)
const SUPPRESSOR_TOUCH_COLOR := Color(0.0, 0.627, 0.282, 0.6)
## Grab guides: a faint radar-green tint, 95% transparent.
const GUIDE_COLOR := Color(0.0, 0.627, 0.282, 0.05)
var suppressed := false
var suppressor_part: MeshInstance3D
var suppressor_ghost: MeshInstance3D
var suppressor_material: StandardMaterial3D
## The hand that holds the gun. `right` / `right_hand` are always that hand's controller and
## glove, `left` / `left_hand` the other one's (set_main swaps them).
var main_side := "right"
## Body zones (vr_inventory.gd zone_point / _reach): where the magazine pouch hangs and how near
## the hand must come (origin units). Unset: the built-in spot in front of the belt.
var zone_point: Callable
var zone_reach: Callable
## Green guides, in the suppressor guide's style (translucent green): the moving part of the
## region the free hand touches (grip not pressed), the support hand where it will sit, and the
## magazine's place while a magazine is in the hand.
var outline_material: StandardMaterial3D
var outlined: Array = []
var outlined_region := ""
var guide_material: StandardMaterial3D
var ghost_hand: Node3D
var ghost_magazine: Node3D
## A magazine just pulled out by hand is not seated again until the hand has left the well.
var pulled_out := false
## The handguard cut out of a body mesh (vr_guns "support_cut"), shown green over it.
var support_view: MeshInstance3D
## The gun's own faces inside its "grip" region, shown green over them while the free hand
## touches the grip of a two-handed gun (it takes the gun there). Built once per gun.
var grip_views: Array = []
var grip_views_built := false
## Guns whose magazine slides into the well with the hand (vr_guns "mag_travel": SOCOM), like the
## slide under _update_rack: from the mouth it runs on the well's axis as far as the hand has
## pushed. Past half of the way it locks and the reload counts; before that the hand can pull it
## back out, and letting go drops it.
const MAG_LOCK := 0.5
## How far off the axis the hand may meet the well, and where it takes the magazine out again
## (past the mouth, or far off to the side), metres.
const MAG_SIDE := 0.07
const MAG_LEAVE := 0.02
const MAG_LEAVE_SIDE := 0.15
## Seconds to line up with the well (or go back to the hand), and to run home once locked.
const MAG_ALIGN := 0.08
const MAG_HOME := 0.06
var mag_sliding := false
## How far out of its seated place the hand holds the magazine, along the well (metres).
var mag_out := 0.0
## Where the magazine was (gun frame) when it met or left the well, or locked.
var mag_from := Transform3D.IDENTITY
var mag_align := 0.0
var mag_home := 0.0
## Changing hands (set_main): the gun glides from where it was to the new hand's grip.
const SWAP_TIME := 0.12
var swap_from := Transform3D.IDENTITY
var swap_left := 0.0
## Dual wield: the firearm in the other hand (vr_rig.gd weapon_second) is fed here, not by the
## native magazine. Its trigger fires it at the gun's own pace (single shots, or the FA-MAS / MP5
## cadence); the rounds it fired go to the game in the VR reply (second_shots), which fires them
## along this gun's barrel and takes them from the gun's ammunition.
var self_fed := false
var shots_out := 0
var fire_at := 0.0
var ammo_hold_until := 0.0
const AUTO_INTERVAL := 1.0 / 15.0
const AUTO_GUNS := [1, 10]
const AMMO_HOLD := 0.3
## The other hand holds the other gun: it does nothing with this one (no support, slide,
## magazine or zoom), and this gun never passes over to it.
var off_busy := false
## Dual wield: only the gun taken last offers its magazines at the belt pouch (both guns would
## show theirs in the same place).
var pouch_shown := true

func off_side() -> String:
	return "left" if main_side == "right" else "right"

## The gun goes to the hand of `side` ("right" / "left").
func set_main(side: String) -> void:
	if side == main_side or not (side in ["left", "right"]): return
	if hand_magazine != null:
		_to_floor(hand_magazine, hand_rounds, Time.get_ticks_usec() / 1000000.0)
		hand_magazine = null
		hand_rounds = 0
	_end_mag_slide()
	# Let go of the grip with the support held: the support hand keeps the gun there. Taken
	# back at the grip from there: the old support hand goes on holding the support.
	var to_front: bool = support and settings.get("two_handed", false) and left_hand != null
	var from_front := front
	support = false
	taking = false
	front = false
	regrip = false
	racking = false
	rack_armed = false
	two_hand_rotation = null
	if gun != null:
		swap_from = gun.global_transform
		swap_left = SWAP_TIME
	main_side = side
	var controller := left
	left = right
	right = controller
	var glove := left_hand
	left_hand = right_hand
	right_hand = glove
	# A grip already held by the new free hand is not a new press.
	left_grip_was = left.get_float(&"grip") > 0.6
	off_trigger_was = left.get_float(&"trigger") > 0.6
	if from_front: support = true
	elif to_front: front = true

## Hand-over request of the frame (regrip), taken once by the rig.
func take_regrip() -> bool:
	var asked := regrip
	regrip = false
	return asked and held and gun != null and front

## The hand that holds the gun only at its support ("" when none): its trigger fires nothing.
func front_hand() -> String:
	return main_side if held and gun != null and front else ""

## A vr_grips.json pose of the gun for the hand that does it now (mirrored in the other hand).
func grip_pose(pose_name: String) -> Dictionary:
	var side := main_side if pose_name in ["primary", "trigger"] else off_side()
	# A charging handle on one side of the gun stays there: mirrored around the handle itself.
	var plane: float = (settings.get("slide_grab", Vector3.ZERO) as Vector3).x if pose_name == "slide" else 0.0
	return VrGrips.pose_for(settings.get("grips", ""), pose_name, side, Vector3.AXIS_X, plane)

func setup(vr_layer: int, camera: XRCamera3D, left_controller: XRController3D, right_controller: XRController3D, left_glove: Node3D = null, right_glove: Node3D = null, with_lens: bool = true) -> void:
	layer = vr_layer
	head = camera
	left = left_controller
	right = right_controller
	left_hand = left_glove
	right_hand = right_glove
	if with_lens and VrLens.requested():
		lens = VrLens.new()
		add_child(lens)
		lens.setup(layer)

## Native weapon state from the VR exchange.
func set_native(next_weapon: int, next_magazine: int, next_max: int, next_ammo: int) -> void:
	if next_weapon != weapon:
		if next_weapon < 0 and weapon >= 0 and held and VrGuns.has_model(weapon):
			kept = {"weapon": weapon, "chambered": chambered, "seated": seated != null, "rounds": seated_rounds if seated != null else 0,
				"slide_locked": slide_locked, "cocked": cocked}
		var saved := kept
		var back := next_weapon >= 0 and int(saved.get("weapon", -1)) == next_weapon
		if next_weapon >= 0: kept = {}
		kept_seated = false
		kept_restored = false
		_drop_gun()
		# A magazine count still on its way belonged to the old gun: the new one starts clean
		# (otherwise its first shots were read as that reply and never counted).
		request = KEEP
		awaiting = KEEP
		awaiting_frames = 0
		weapon = next_weapon
		magazine_max = next_max
		ammo = next_ammo
		native_magazine = next_magazine
		# A freshly drawn gun comes as the game loads it: magazine in, round chambered.
		chambered = next_magazine > 0
		seated_rounds = maxi(next_magazine - 1, 0)
		slide_locked = false
		cocked = true
		_reset_action()
		fresh = not back and next_max > 0
		if back:
			# The same gun back in the hand after the game put it away: as the hand left it.
			chambered = bool(saved.chambered) and next_ammo > 0
			seated_rounds = clampi(int(saved.rounds), 0, maxi(next_ammo - (1 if chambered else 0), 0))
			kept_seated = bool(saved.seated)
			kept_restored = true
			slide_locked = bool(saved.slide_locked)
			cocked = bool(saved.cocked)
			return
		# Launchers have no native magazine: a fresh draw has an empty tube until the hand
		# loads one, and the native side is told so.
		if next_max <= 0 and VrGuns.has_model(weapon):
			request = 0
			awaiting = KEEP
		return
	# Launchers (Nikita, Stinger): no native magazine; a drop in the total is the launch.
	if next_max <= 0 and VrGuns.has_model(weapon):
		awaiting = KEEP
		if next_ammo < ammo and chambered:
			_shot()
			_sync()
		magazine_max = next_max
		ammo = next_ammo
		return
	# While a magazine-count request is on its way, the native side still reports the old count:
	# that difference is never read as shots (it fired phantom rounds on every reload). Rounds
	# fired meanwhile are told by the total.
	if awaiting != KEEP:
		awaiting_frames += 1
		for shot in _fired_meanwhile(next_magazine, next_ammo): _shot()
		magazine_max = next_max
		ammo = next_ammo
		awaiting_seen = next_magazine
		if next_magazine == awaiting or next_magazine == _desired() or awaiting_frames > 20:
			awaiting = KEEP
			native_magazine = next_magazine
			_match_native()
		return
	# Rounds that left the native magazine and the total are shots: take them from the chamber,
	# then let the action cycle the next round from the magazine.
	if VrGuns.has_model(weapon):
		var fired := maxi(native_magazine - next_magazine, 0)
		if next_ammo < UNCOUNTED: fired = mini(fired, maxi(ammo - next_ammo, 0))
		for shot in fired: _shot()
	weapon = next_weapon
	magazine_max = next_max
	ammo = next_ammo
	native_magazine = next_magazine
	_match_native()

## Rounds fired while a magazine-count request was on its way. The total tells them; the MP5 SD's
## never falls, so there the count does, against the old one or the one asked for.
func _fired_meanwhile(next_magazine: int, next_ammo: int) -> int:
	if not VrGuns.has_model(weapon): return 0
	if next_ammo < UNCOUNTED: return clampi(ammo - next_ammo, 0, _loaded())
	if next_magazine == awaiting: return 0
	var short := awaiting - next_magazine
	var fell := awaiting_seen - next_magazine
	if fell > 0: return mini(fell, short) if short > 0 else fell
	return short if fell < 0 and short in [1, 2] else 0

## The game loads its gun by itself when it builds it, and builds it again under the hand (the
## PSG1 when a scripted scene begins or ends: 5 rounds the first time, 6 the next). The rounds of
## a gun just drawn follow it; once the hand has fired or handled it, the hand's count goes back
## to the game. Left apart, the gun fired more rounds than the hand (and the watch) counted.
func _match_native() -> void:
	if not VrGuns.has_model(weapon) or magazine_max <= 0 or native_magazine == _desired(): return
	if fresh:
		chambered = native_magazine > 0
		seated_rounds = maxi(native_magazine - 1, 0)
		if gun != null and seated == null and chambered:
			seated = guns.magazine(parts, layer)
			gun.add_child(seated)
		return
	# Never more in the gun than there is in all.
	if _loaded() > ammo:
		chambered = chambered and ammo > 0
		seated_rounds = maxi(ammo - (1 if chambered else 0), 0)
	if gun != null: _sync()

func uses_vr_model() -> bool:
	return VrGuns.has_model(weapon)

## Pending magazine-count request for the native side (KEEP when nothing changed).
func take_request() -> int:
	var value := request
	request = KEEP
	return value

## Where a shot leaves: the scope's line of sight at the eye, the muzzle otherwise.
func sight_line() -> Transform3D:
	if scoped and gun != null: return gun.global_transform * Transform3D(Basis.IDENTITY, (settings.scope_eye as Vector3) + Vector3(0, 0, -0.4))
	return muzzle()

## Diazepam at the scope: the frame the hand asks for, at half its movement since the anchor.
## Works in the tracking space, so walking and stick turning are never slowed.
func _calm_frame(frame: Transform3D, delta: float) -> Transform3D:
	if lens == null or weapon != SNIPER:
		calm_anchor = null
		calm_weight = 0.0
		return frame
	var on := calm and scoped
	calm_weight = move_toward(calm_weight, 1.0 if on else 0.0, delta / CALM_EASE)
	if calm_weight <= 0.0:
		calm_anchor = null
		return frame
	var space := (get_parent() as Node3D).global_transform
	var raw := (space.affine_inverse() * frame).orthonormalized()
	if calm_anchor == null: calm_anchor = raw
	var anchor: Transform3D = calm_anchor
	# The anchor trails so the gun stays within the limits (beyond them it follows 1:1).
	var away := raw.origin - anchor.origin
	var reach := CALM_DISTANCE * world_scale / (1.0 - CALM_RATE)
	if away.length() > reach: anchor.origin = raw.origin - away.normalized() * reach
	var from := anchor.basis.get_rotation_quaternion()
	var to := raw.basis.get_rotation_quaternion()
	var angle := from.angle_to(to)
	var most := CALM_ANGLE / (1.0 - CALM_RATE)
	if angle > most: from = from.slerp(to, 1.0 - most / angle)
	anchor.basis = Basis(from)
	calm_anchor = anchor
	var rate := lerpf(1.0, CALM_RATE, calm_weight)
	var rigid := space * Transform3D(Basis(from.slerp(to, rate)), anchor.origin.lerp(raw.origin, rate))
	return Transform3D(rigid.basis.orthonormalized(), rigid.origin)

## Scope steadiness: the frame with STEADY_REDUCTION (Diazepam: STEADY_CALM_REDUCTION) of the
## hand's tremor removed while the eye is at the scope. Rotation only, in the tracking space, so
## walking and stick turning are never filtered. The filter runs whenever the PSG1 is held, so
## the scope comes on without a jump.
func _steady_frame(frame: Transform3D, delta: float) -> Transform3D:
	if lens == null or weapon != SNIPER:
		steady_rotation = null
		steady_weight = 0.0
		return frame
	var wanted := (STEADY_CALM_REDUCTION if calm else STEADY_REDUCTION) if scoped else 0.0
	if not _both_hands(): wanted *= STEADY_ONE_HAND
	steady_weight = move_toward(steady_weight, wanted, delta / CALM_EASE)
	var space := (get_parent() as Node3D).global_transform
	var raw := space.affine_inverse() * frame
	var hand := raw.basis.orthonormalized().get_rotation_quaternion()
	if steady_rotation == null or delta <= 0.0:
		steady_rotation = hand
	else:
		var from: Quaternion = steady_rotation
		if from.dot(hand) < 0.0: hand = -hand
		var rate := lerpf(STEADY_SLOW_RATE, STEADY_FAST_RATE, clampf(from.angle_to(hand) / STEADY_GAP, 0.0, 1.0))
		steady_rotation = from.slerp(hand, 1.0 - exp(-rate * delta)).normalized()
	if steady_weight <= 0.0: return frame
	var rigid := space * Transform3D(Basis(hand.slerp(steady_rotation, steady_weight)), raw.origin)
	return Transform3D(rigid.basis.orthonormalized(), rigid.origin)

## Eye at the scope: on close behind the eyepiece and looking along the barrel.
func _update_scope(delta: float) -> void:
	if lens == null: return
	if gun != null and weapon == NIKITA:
		scoped = false
		_update_missile_display(delta)
		return
	if gun != null and weapon == STINGER:
		scoped = false
		_update_lock_display(delta)
		return
	if gun == null or weapon != SNIPER or not settings.has("scope_eye"):
		_end_scope()
		return
	var at := gun.global_transform * (settings.scope_eye as Vector3)
	var reach := (SCOPE_OFF if scoped else SCOPE_ON) * world_scale
	var along := -gun.global_transform.basis.z.normalized()
	scoped = head.global_transform.origin.distance_to(at) < reach and along.dot(-head.global_transform.basis.z.normalized()) > 0.6
	if not scoped:
		lens.hide_lens()
		return
	var scale := VrGuns.scale_of(settings)
	lens.show_lens("psg1", gun.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), settings.scope_eye), world_camera, delta)

## Native state of the flying missile (Godot world), once per native frame.
func set_missile(alive: bool, at: Vector3, way: Vector3) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	if alive and way.length_squared() > 0.0:
		missile_from = _missile_point(now) if missile_alive else at
		missile_at = at
		missile_way = way.normalized()
		missile_time = now
	elif missile_alive:
		missile_lost_until = now + MISSILE_LOST
	missile_alive = alive

func _missile_point(now: float) -> Vector3:
	return missile_from.lerp(missile_at, clampf((now - missile_time) / MISSILE_STEP, 0.0, 1.0))

func _missile_view(now: float) -> Transform3D:
	var side := world_up if absf(missile_way.dot(world_up)) < 0.99 else Vector3.BACK
	return Transform3D(Basis.looking_at(missile_way, side), _missile_point(now) + missile_way * MISSILE_NOSE)

func _update_missile_display(delta: float) -> void:
	var monitor: Node3D = (parts.get("moving", {}) as Dictionary).get("monitor")
	if monitor == null:
		lens.hide_lens()
		return
	var now := Time.get_ticks_usec() / 1000000.0
	var frame := monitor.global_transform
	if missile_alive: lens.show_lens("nikita", frame, world_camera, delta, _missile_view(now))
	elif now < missile_lost_until: lens.show_lens("nikita", frame, world_camera, delta, null, 0)
	else: lens.show_lens("nikita", frame, world_camera, delta, muzzle().orthonormalized(), 1 if seated != null and chambered else -1)

## Native state of the Stinger's lock (Godot world), once per native frame. `half`: half the side
## of the game's square around the target, 0 = no lock.
func set_lock(half: float, at: Vector3) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	lock_from = _lock_point(now) if lock_half > 0.0 and half > 0.0 else at
	lock_at = at
	lock_half = half
	lock_time = now

func _lock_point(now: float) -> Vector3:
	return lock_from.lerp(lock_at, clampf((now - lock_time) / MISSILE_STEP, 0.0, 1.0))

func _update_lock_display(delta: float) -> void:
	var locked := lock_half > 0.0
	var frame := gun.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * VrGuns.scale_of(settings)), Vector3.ZERO)
	# On with a missile in the tube; after the shot, as long as the game keeps the target for it.
	lens.show_lens("stinger", frame, world_camera, delta, muzzle().orthonormalized(), 1 if locked or (seated != null and chambered) else -1)
	if locked: lens.mark_target(_lock_point(Time.get_ticks_usec() / 1000000.0), lock_half)

func _end_scope() -> void:
	scoped = false
	calm_anchor = null
	calm_weight = 0.0
	steady_rotation = null
	steady_weight = 0.0
	if lens != null: lens.hide_lens()

func muzzle() -> Transform3D:
	if gun != null and settings.has("muzzle"):
		var point: Vector3 = settings.muzzle_suppressed if suppressed and settings.has("muzzle_suppressed") else settings.muzzle
		return gun.global_transform * Transform3D(Basis.IDENTITY, point)
	return right.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.15))

## Whether a left grip press belongs to the gun (support, slide, magazine), checked first.
func claims(side: String) -> bool:
	if side != off_side() or not held or gun == null or off_busy: return false
	if hand_magazine != null or racking or support or taking or regrip: return true
	var hand := _left_palm()
	return _near_grip(hand) or _near_support(hand) or _near_slide(hand) or _near_pouch(hand)

## Whether the free hand `side` holds the gun so that it takes it when the gun hand lets go:
## at the grip region when the gun has one (grip editor), else at the support (built-in).
## A two-handed gun also stays in the support hand (held at the support: front).
func takes_over(side: String) -> bool:
	if not held or gun == null or side != off_side() or off_busy: return false
	if VrGrips.has_colliders(settings.get("grips", "")): return taking or (support and settings.get("two_handed", false))
	return support

## Whether the trigger of hand `side` steps the PSG1 scope zoom: the free hand on the scope
## (grip editor region "scope"; without one, the Scope part's box).
func zoom_hand(side: String) -> bool:
	return held and gun != null and lens != null and not off_busy and weapon == SNIPER and side == off_side() and _on_scope(_left_palm())

func _on_scope(hand: Vector3) -> bool:
	var shapes := _scope_shapes()
	return not shapes.is_empty() and VrGrips.depth(shapes, gun.global_transform.affine_inverse() * hand, VrGrips.hand_reach()) < 1.0

## The scope region: the grip editor's "scope" shapes, else a box around the whole Scope part
## (1 cm larger), in the gun's frame. Only the PSG1 has one.
func _scope_shapes() -> Array:
	if gun == null or weapon != SNIPER: return []
	var shapes := VrGrips.colliders(settings.get("grips", ""), "scope")
	if not shapes.is_empty(): return shapes
	if not parts.has("scope_box"):
		var part := parts.model.find_child("Scope", true, false) as MeshInstance3D
		var box := AABB()
		if part != null:
			box = ((parts.model as Node3D).transform * _chain(part, parts.model) * part.get_aabb()).grow(0.01)
		parts.scope_box = box
	var found: AABB = parts.scope_box
	if found.size == Vector3.ZERO: return []
	return [{"shape": "box", "p": [found.get_center().x, found.get_center().y, found.get_center().z], "q": [0, 0, 0, 1], "half": [found.size.x / 2.0, found.size.y / 2.0, found.size.z / 2.0]}]

## A node's transform relative to `top` (one of its parents).
static func _chain(node: Node, top: Node) -> Transform3D:
	var chain := Transform3D.IDENTITY
	var current := node
	while current != null and current != top:
		chain = (current as Node3D).transform * chain
		current = current.get_parent()
	return chain

func fires() -> bool:
	return held and chambered and not slide_locked

## The off hand keeps the action from closing: pulled back past a quarter of its travel, or,
## on guns whose slide / charging handle rides with every shot (vr_guns "handle_rides": SOCOM,
## FA-MAS), merely held, since the hand stops it cycling. Nothing fires then.
func _action_held() -> bool:
	return racking and (action > 0.25 or bool(settings.get("handle_rides", false)))

func _capacity() -> int:
	return maxi(magazine_max - 1, 1)

## Rounds in the gun: the chambered one and the seated magazine's (a gun not drawn yet has it too).
func _loaded() -> int:
	return (1 if chambered else 0) + (seated_rounds if seated != null or gun == null else 0)

## Rounds not in the gun or the hand: a dropped magazine's are back here (_to_floor).
func _reserve() -> int:
	return maxi(ammo - _loaded() - hand_rounds, 0)

## What the native gun may fire: nothing until a round is chambered (rack the slide), then
## the chambered round plus the seated magazine.
func _desired() -> int:
	# Endless belt (M60): always one round ready.
	if settings.get("endless", false): return 0 if out_of_battery else 1
	if not chambered or out_of_battery: return 0
	return _loaded()

func _sync() -> void:
	fresh = false
	var wanted := _desired()
	if self_fed:
		# Nothing to ask the game: this script fires the gun (second_shots).
		native_magazine = wanted
		return
	if wanted != native_magazine:
		request = wanted
		awaiting_seen = native_magazine
		native_magazine = wanted
		awaiting = wanted
		awaiting_frames = 0

## The free hand steadies the gun: on the handguard, or cupping the grip of a pistol.
func _both_hands() -> bool:
	return support or (taking and not settings.get("two_handed", false))

## The gun in the hand for the wrist watch, {} without one: the "rounds" in it (magazine and
## chamber), its full load ("capacity", chamber included) and "endless" (M60).
func ammo_status() -> Dictionary:
	if not held or gun == null: return {}
	return {"rounds": _loaded(), "capacity": maxi(magazine_max, 1), "endless": bool(settings.get("endless", false))}

func _shot() -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	if last_shot_at < 0.0 or now - last_shot_at > SHOT_BURST_GAP: burst_shots = 0
	burst_shots += 1
	last_shot_at = now
	fresh = false
	var both := _both_hands()
	recoil.shot(both)
	# One hand takes the whole shot; two share it. Kept at half strength: a full-strength pulse
	# on every shot drew enough current to reset a Quest controller on a weak battery (it stops
	# reporting until the SteamVR menu is opened; MGS_VR_TRACKING log, 2026-12-18).
	right.trigger_haptic_pulse(&"haptic", 0.0, SHOT_HAPTIC_TWO if both else SHOT_HAPTIC_ONE, 0.05 if both else 0.06, 0.0)
	if both: left.trigger_haptic_pulse(&"haptic", 0.0, SHOT_HAPTIC_SUPPORT, 0.05, 0.0)
	if not settings.has("rail"): _fire_tracer()
	cocked = true
	# Not in the hand (the cinema screen): that shot shows the game's own casing.
	if settings.has("calibre") and gun != null: cases_due += 1
	# Automatic fire: a shot during the return goes back from where the action is now.
	cycle = action * CYCLE_BACK if cycle >= 0.0 else 0.0
	_play_fire_anim()
	# Endless belt (M60): the next round is always there, nothing runs dry.
	if settings.get("endless", false):
		chambered = true
		_throw_belt_parts(Time.get_ticks_usec() / 1000000.0)
		return
	if seated != null and seated_rounds > 0:
		seated_rounds -= 1
		chambered = true
	else:
		# Last round: guns with a hold-open (settings "locks_open", default true) lock the slide
		# back until a magazine is in and it is racked; the others close on an empty chamber.
		chambered = false
		# A launcher's missile left with the shot: the tube is empty.
		if settings.get("chambers_on_seat", false) and seated != null:
			launcher.launch(seated)
			seated = null
		slide_locked = settings.get("locks_open", true) and not settings.has("bolt") and settings.has("slide")
		if slide_locked:
			slide_back = settings.get("slide_travel", 0.0)
			action = 1.0

## The hand holding the gun is tracked, or lost it less than TRACKING_GRACE ago.
func _hand_tracked(now: float) -> bool:
	if right.get_has_tracking_data():
		untracked_since = -1.0
		return true
	if untracked_since < 0.0: untracked_since = now
	return now - untracked_since < TRACKING_GRACE

## For the tracking log: [seconds since this gun last fired (-1: never), shots in that burst],
## when `controller` is the hand holding it.
const SHOT_BURST_GAP := 0.4
## Haptic strength of a shot: gun hand alone, gun hand with support, support hand.
const SHOT_HAPTIC_ONE := 0.5
const SHOT_HAPTIC_TWO := 0.4
const SHOT_HAPTIC_SUPPORT := 0.25
func shot_report(controller: XRController3D, now: float) -> Array:
	if controller != right or last_shot_at < 0.0: return [-1.0, 0]
	return [now - last_shot_at, burst_shots]

func update(active: bool, now: float, delta: float, b_pressed: bool) -> void:
	_update_tracers(now)
	_update_floor(now, delta)
	_throw_due_cases(now)
	rounds.update(now, delta, world_scale)
	launcher.update_puffs(delta)
	var tracked := _hand_tracked(now)
	held = active and weapon >= 0 and VrGuns.has_model(weapon) and tracked
	if not held:
		_end_scope()
		_drop_gun()
		_release_hands()
		b_was = b_pressed
		return
	if gun == null: _build_gun()
	if gun == null: return
	var left_grip := left.get_float(&"grip") > 0.6 and not off_busy
	var pressed := left_grip and not left_grip_was
	var released := left_grip_was and not left_grip
	left_grip_was = left_grip
	var hand := _left_palm()
	if off_busy: _clear_outline()
	else: _update_outline(hand, left_grip)
	# B: magazine release.
	if b_pressed and not b_was and seated != null and not launcher.unloading:
		_eject(now)
	b_was = b_pressed
	# Left hand: support grip, slide, new magazine from the pouch, or one from the floor.
	if pressed:
		if hand_magazine == null and _near_slide(hand):
			racking = true
			rack_start = (gun.global_transform.affine_inverse() * hand).z - slide_back
			rack_armed = false
		elif _has_regions() and _can_pull() and _region_at(hand) == "well":
			_pull_magazine()
		elif hand_magazine == null and _near_grip(hand):
			# Held at the support only: the grip makes this hand the gun hand again at once.
			if front: regrip = true
			else: taking = true
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.2, 0.03, 0.0)
		elif hand_magazine == null and not front and _near_support(hand):
			support = true
		elif hand_magazine == null and _near_pouch(hand) and _reserve() > 0:
			hand_rounds = mini(_capacity(), _reserve())
			hand_magazine = guns.magazine(parts, layer)
			add_child(hand_magazine)
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)
	if released:
		support = false
		taking = false
		regrip = false
		if racking: _finish_rack()
		pulled_out = false
		# The last stretch of the push counts: past half of the well it locks.
		if hand_magazine != null and settings.has("mag_travel"): _slide_magazine(hand, 0.0)
		if hand_magazine != null and not mag_sliding and _near_pouch(hand):
			# Let go at the pouch: the magazine (picked up, pulled out or unused) goes back in.
			_stow_magazine()
		elif hand_magazine != null:
			# Let go of a magazine that is not in the gun: it falls.
			_to_floor(hand_magazine, hand_rounds, now)
			hand_magazine = null
			hand_rounds = 0
			_end_mag_slide()
	# PSG1: the front hand's trigger steps the scope zoom (1x, 2x, 3x).
	var off_trigger := left.get_float(&"trigger") > 0.6 and not off_busy
	if off_trigger and not off_trigger_was and zoom_hand(off_side()):
		lens.next_scope_zoom()
		left.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.03, 0.0)
	off_trigger_was = off_trigger
	if racking: _update_rack(hand, now)
	elif not slide_locked and cycle < 0.0: slide_back = move_toward(slide_back, 0.0, delta * 1.2)
	var trigger_before := trigger_was
	_update_trigger()
	if self_fed: _fire_self(trigger_before, now)
	_update_cycle(delta)
	var open := _action_held()
	if open != out_of_battery:
		out_of_battery = open
		_sync()
	_place_gun(delta)
	_place_action(now)
	_update_scope(delta)
	_update_laser(now)
	_pose_hands()
	if settings.has("rail"): launcher.update(now, delta)
	if hand_magazine != null and not (settings.has("rail") and launcher.guide(hand)):
		var mag_pose := grip_pose("magazine")
		if not mag_pose.is_empty() and left_hand != null:
			# vr_grips.json: the magazine sits in the left glove at its grip pose (gun frame,
			# seated magazine = identity).
			left_hand.hold_fingers_at_rest(VrGrips.fingers(mag_pose, off_side()))
			hand_magazine.global_transform = left_hand.rest_global() * VrGrips.hand(mag_pose).affine_inverse()
		else:
			var palm: Vector3 = (left_hand.palm_in_controller if left_hand != null else Vector3.ZERO) * world_scale
			hand_magazine.global_transform = left.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), palm) * Transform3D(Basis.IDENTITY, -(settings.well as Vector3))
		if settings.has("mag_travel"):
			_slide_magazine(hand, delta)
		else:
			# Push it into the well.
			var in_gun := gun.global_transform.affine_inverse() * hand
			var well_in := _collider_depth(hand, "well")
			var at_well := well_in < 1.0 if well_in >= 0.0 else in_gun.distance_to(settings.well) < SEAT_DISTANCE
			# Just pulled out: it goes back in only after the hand has left the well.
			if pulled_out and not at_well: pulled_out = false
			if seated == null and not settings.has("rail") and at_well and not pulled_out:
				_seat_magazine()
				_seat_haptic()
	elif mag_home > 0.0: _run_magazine_home(delta)
	if pouch != null:
		pouch.visible = pouch_shown and _reserve() > 0 and hand_magazine == null
		pouch.global_transform = _pouch_transform().scaled_local(Vector3.ONE * world_scale)

## The gloves snap onto the gun (grip, support, slide). Poses and fingers come from
## vr_grips.json (vr_grips.gd); without an entry, nxr's HandPose transforms and finger poses.
## A glove not held here is let go by the rig at the end of the frame.
func _pose_hands() -> void:
	if right_hand == null or left_hand == null: return
	hands_posed = true
	var primary := grip_pose("primary")
	if front:
		# Held only at the support: the gun hand holds it there (_place_gun hangs it from it).
		var at_front := _front_pose()
		if not at_front.is_empty():
			right_hand.hold_fingers(gun.global_transform * VrGrips.hand(at_front), VrGrips.fingers(at_front, main_side))
		else:
			right_hand.hold_pose(gun.global_transform * (settings.secondary_pose as Transform3D), VrGuns.pose_animation(weapon, settings.get("secondary_anim", "")))
	elif not primary.is_empty():
		# The index finger follows the trigger, like the trigger part itself (_place_action).
		var pulled := grip_pose("trigger")
		var fingers := VrGrips.blend(primary, pulled, main_side, trigger_pull) if not pulled.is_empty() else VrGrips.fingers(primary, main_side)
		right_hand.hold_fingers(gun.global_transform * VrGrips.hand(primary), fingers)
	else:
		var primary_anim: String = settings.get("primary_anim", "")
		if settings.has("trigger_anim") and trigger_pull > TRIGGER_BREAK: primary_anim = settings.trigger_anim
		right_hand.hold_pose(gun.global_transform * (settings.primary_pose as Transform3D), VrGuns.pose_animation(weapon, primary_anim))
	# One-handed guns (SOCOM): the free hand at the grip cups the gun hand (support pose).
	if _both_hands():
		var secondary := grip_pose("secondary")
		if not secondary.is_empty():
			left_hand.hold_fingers(gun.global_transform * VrGrips.hand(secondary), VrGrips.fingers(secondary, off_side()))
		else:
			left_hand.hold_pose(gun.global_transform * (settings.secondary_pose as Transform3D), VrGuns.pose_animation(weapon, settings.get("secondary_anim", "")))
	elif racking:
		# The hand rides the slide / charging handle back (along the gun's Z).
		var slide := grip_pose("slide")
		if not slide.is_empty():
			left_hand.hold_fingers(gun.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, slide_back)) * VrGrips.hand(slide), VrGrips.fingers(slide, off_side()))
		else:
			var slide_frame := (settings.slide_frame as Transform3D).translated(Vector3(0, 0, slide_back))
			left_hand.hold_pose(gun.global_transform * slide_frame * (settings.slide_pose as Transform3D), VrGuns.pose_animation(weapon, settings.get("slide_anim", "")))

## The free hand's touch ball centre (grip editor "hand_collider", else the palm), global.
func _left_palm() -> Vector3:
	var palm: Vector3 = left_hand.palm_in_controller if left_hand != null else Vector3.ZERO
	return left.global_transform * (VrGrips.hand_touch(off_side(), palm) * world_scale)

## The rig lets go of gloves nobody holds (vr_hand.gd end_frame).
func _release_hands() -> void:
	hands_posed = false

func _build_gun() -> void:
	settings = VrGuns.config(weapon)
	recoil.setup(settings.get("grips", ""))
	parts = guns.build(weapon, layer)
	if parts.is_empty(): return
	gun = Node3D.new()
	gun.name = "Firearm"
	gun.add_child(parts.model)
	add_child(gun)
	var endless: bool = settings.get("endless", false)
	if not endless and (kept_seated or (not kept_restored and (seated_rounds > 0 or chambered))):
		seated = guns.magazine(parts, layer)
		gun.add_child(seated)
	kept_seated = false
	kept_restored = false
	# Endless belt (M60): no magazine at all, so no pouch either.
	if endless:
		chambered = true
	else:
		pouch = guns.magazine(parts, layer)
		add_child(pouch)
		pouch_fit = _fit_scale(pouch, POUCH_SIZE)
	if settings.has("laser"):
		laser = VrLaser.new()
		gun.add_child(laser)
		laser.position = settings.laser
		laser.build(layer)
	if settings.has("calibre"):
		round_view = VrRounds.view(settings.calibre, false, layer)
		gun.add_child(round_view)
	# The native magazine starts as the game loaded it; a gun back in the hand gives it its own.
	if not fresh: _sync()
	_build_suppressor()

## The model's own Suppressor part (hidden by vr_guns.gd) and its green fitting guide.
func _build_suppressor() -> void:
	# Only a gun whose suppressor is a separate item (SOCOM: "hidden"); the MP5 SD's is part of it.
	if not "Suppressor" in settings.get("hidden", []): return
	suppressor_part = parts.model.find_child("Suppressor", true, false) as MeshInstance3D
	if suppressor_part == null: return
	suppressor_part.visible = suppressed
	suppressor_material = StandardMaterial3D.new()
	suppressor_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	suppressor_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	suppressor_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	suppressor_material.albedo_color = SUPPRESSOR_FIT_COLOR
	suppressor_ghost = MeshInstance3D.new()
	suppressor_ghost.name = "SuppressorFit"
	suppressor_ghost.mesh = suppressor_part.mesh
	suppressor_ghost.material_override = suppressor_material
	suppressor_ghost.transform = suppressor_part.transform
	suppressor_ghost.layers = layer
	suppressor_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	suppressor_ghost.visible = false
	suppressor_part.get_parent().add_child(suppressor_ghost)

## The native game fitted (or lost) the suppressor. Fitting it rebuilds the native SOCOM, which
## refills its magazine: the native count is set again from the gun in the hand.
func set_suppressed(fitted: bool) -> void:
	if fitted == suppressed: return
	suppressed = fitted
	if suppressor_part != null: suppressor_part.visible = fitted
	if fitted: show_suppressor_fit(0)
	if gun != null and weapon >= 0 and magazine_max > 0:
		native_magazine = -1
		_sync()

## Where the suppressor goes (global, centre of the green guide), or null when the gun in the
## hand takes none or already has it.
func suppressor_fit() -> Variant:
	if not held or gun == null or suppressed or suppressor_ghost == null: return null
	var centre := suppressor_ghost.get_aabb().get_center()
	return suppressor_ghost.global_transform * Transform3D(Basis.IDENTITY, centre)

## The green guide: 0 hidden, 1 shown (the other hand holds the suppressor), 2 touching.
func show_suppressor_fit(state: int) -> void:
	if suppressor_ghost == null: return
	suppressor_ghost.visible = state > 0 and not suppressed
	suppressor_material.albedo_color = SUPPRESSOR_TOUCH_COLOR if state > 1 else SUPPRESSOR_FIT_COLOR

func _drop_gun() -> void:
	if gun != null: gun.queue_free()
	if pouch != null: pouch.queue_free()
	if hand_magazine != null: hand_magazine.queue_free()
	_clear_outline()
	if ghost_hand != null: ghost_hand.queue_free()
	ghost_hand = null
	ghost_magazine = null
	support_view = null
	grip_views = []
	grip_views_built = false
	gun = null
	swap_left = 0.0
	pouch = null
	pouch_fit = 1.0
	hand_magazine = null
	hand_rounds = 0
	seated = null
	_end_mag_slide()
	launcher.reset()
	round_view = null
	suppressor_part = null
	suppressor_ghost = null
	laser = null
	laser_until = 0.0
	support = false
	taking = false
	front = false
	regrip = false
	racking = false
	rack_armed = false
	_reset_action()

func _place_gun(delta: float) -> void:
	# The gun sits in the glove on the controller (vr_hand.gd rest), at any world scale.
	var in_hand := VrGuns.gun_in_hand(weapon, main_side)
	in_hand.origin *= world_scale
	var frame := right.global_transform * in_hand
	var two_hands := false
	var at_front = _front_frame()
	if at_front != null:
		# Held only at the support: the gun hangs from that hand's glove at its support pose.
		frame = (at_front as Transform3D).scaled_local(Vector3.ONE / maxf(world_scale, 1e-4))
	elif support and settings.get("two_handed", false):
		# Two hands: aim from the right hand's grip towards the left hand on the handguard.
		# Both points are on the gloves (VrHand.fit), so the barrel keeps its line between the hands.
		var grip := right.global_transform * (VrHand.fit(main_side) * world_scale)
		var target := _left_palm()
		if (target - grip).length() > 0.05:
			frame = Transform3D(_two_hand_basis(frame.basis.orthonormalized(), (target - grip).normalized(), delta), frame.origin)
			two_hands = true
	if not two_hands: two_hand_rotation = null
	frame = _steady_frame(frame, delta)
	frame = _calm_frame(frame, delta)
	var kick := recoil.step(delta, _both_hands(), world_scale)
	# Scaled with the world (XROrigin world scale), like the hands.
	var placed := (frame * kick).scaled_local(Vector3.ONE * world_scale)
	if swap_left > 0.0:
		swap_left = maxf(swap_left - delta, 0.0)
		placed = swap_from.interpolate_with(placed, smoothstep(0.0, 1.0, 1.0 - swap_left / SWAP_TIME))
	gun.global_transform = placed
	if parts.get("slide") != null:
		(parts.slide as Node3D).transform = (parts.slide_rest as Transform3D).translated((parts.slide_axis as Vector3) * slide_back)

## The support pose (vr_grips.json "secondary") for the gun hand itself, while it holds the
## gun there (front).
func _front_pose() -> Dictionary:
	return VrGrips.pose_for(settings.get("grips", ""), "secondary", main_side)

## Where the gun is while the gun hand holds it only at the support (global, world scale
## applied), null otherwise: its glove's rest on the controller at the support pose.
func _front_frame() -> Variant:
	if not front or right_hand == null: return null
	var pose := _front_pose()
	var at_hand: Transform3D = VrGrips.hand(pose) if not pose.is_empty() else settings.secondary_pose
	return right_hand.rest_global() * at_hand.affine_inverse()

## The barrel points at the support hand; the roll stays the gun hand's, as most VR shooters
## do. Averaging both controllers' up vectors (nxr) let the support wrist, usually turned on
## the handguard, roll the gun, and the sum gets noisy or flips when the two nearly cancel.
## The rotation then goes through a light speed-adaptive filter (two_hand_rotation).
func _two_hand_basis(held: Basis, forward: Vector3, delta: float) -> Basis:
	var up := held.y - forward * held.y.dot(forward)
	# Barrel along the gun's own up (straight up or down): keep the roll from its back instead.
	if up.length_squared() < 1e-4: up = held.z - forward * held.z.dot(forward)
	var wanted := Basis.looking_at(forward, up.normalized()).get_rotation_quaternion()
	if two_hand_rotation == null or delta <= 0.0:
		two_hand_rotation = wanted
		return Basis(wanted)
	var from: Quaternion = two_hand_rotation
	if from.dot(wanted) < 0.0: wanted = -wanted
	var speed := from.angle_to(wanted) / delta
	var rate := lerpf(TWO_HAND_SLOW_RATE, TWO_HAND_FAST_RATE, clampf(speed / TWO_HAND_FAST_SPEED, 0.0, 1.0))
	two_hand_rotation = from.slerp(wanted, 1.0 - exp(-rate * delta)).normalized()
	return Basis(two_hand_rotation)

func _reset_action() -> void:
	cycle = -1.0
	cases_due = 0
	out_of_battery = false
	trigger_pull = 0.0
	trigger_was = 0.0
	if not slide_locked:
		slide_back = 0.0
		action = 0.0

## Trigger travel as the controller reports it; an empty chamber only drops the hammer.
func _update_trigger() -> void:
	# Held at the support only: that hand's trigger is not on the gun's trigger.
	trigger_pull = 0.0 if front else clampf(right.get_float(&"trigger"), 0.0, 1.0)
	if trigger_pull >= TRIGGER_BREAK and trigger_was < TRIGGER_BREAK and not chambered and cocked and not slide_locked and not out_of_battery and action < 0.1 and settings.has("calibre"):
		cocked = false
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.02, 0.0)
	trigger_was = trigger_pull

## Finger on the trigger: touch sensor, or the start of the pull.
func _finger_on_trigger() -> bool:
	if front: return false
	return right.is_button_pressed(&"trigger_touch") or right.get_float(&"trigger") > LASER_PULL

func _update_laser(now: float) -> void:
	if laser == null: return
	if _finger_on_trigger(): laser_until = now + LASER_LINGER
	var on := now < laser_until
	if on != laser.visible: laser.show_beam(on)
	if on: laser.aim(world_scale)

## The automatic cycle after a shot, or the action following the hand / the released slide.
func _update_cycle(delta: float) -> void:
	var travel: float = settings.get("slide_travel", 0.0)
	if cycle >= 0.0 and (racking or slide_locked): cycle = -1.0
	if cycle >= 0.0:
		cycle += delta / float(settings.get("cycle_scale", 1.0))
		action = clampf(cycle / CYCLE_BACK, 0.0, 1.0) if cycle < CYCLE_BACK else clampf(1.0 - (cycle - CYCLE_BACK) / CYCLE_FORWARD, 0.0, 1.0)
		if cycle >= CYCLE_BACK + CYCLE_FORWARD:
			cycle = -1.0
			action = 0.0
		# The charging handle rides with the bolt on every shot; a slide is the action itself.
		slide_back = action * minf(travel, float(settings.get("bolt_travel", travel)))
	elif travel > 0.0:
		action = clampf(slide_back / travel, 0.0, 1.0)
	else:
		action = 0.0

## Trigger, hammer, bolt and the cartridge riding in the action.
func _place_action(now: float) -> void:
	var moving: Dictionary = parts.get("moving", {})
	var rests: Dictionary = parts.get("rests", {})
	var axes: Dictionary = parts.get("axes", {})
	if moving.has("trigger"):
		_turn(moving.trigger, rests.trigger, axes.trigger.right, -trigger_pull * float(settings.get("trigger_angle", 14.0)))
		# It also slides back, so at full pull it rests against the grip (vr_guns.gd "trigger_travel").
		(moving.trigger as Node3D).position += (axes.trigger.back as Vector3) * trigger_pull * float(settings.get("trigger_travel", 0.0))
	if moving.has("hammer"):
		var back := maxf(1.0 if cocked else 0.0, minf(action * 2.0, 1.0))
		_turn(moving.hammer, rests.hammer, axes.hammer.right, back * float(settings.get("hammer_angle", 30.0)))
	var travel: float = settings.get("bolt_travel", settings.get("slide_travel", 0.0))
	if moving.has("bolt"):
		(moving.bolt as Node3D).transform = (rests.bolt as Transform3D).translated((axes.bolt.back as Vector3) * action * travel)
	# Spent cases leave once the action is back (or the cycle was cut short).
	if cases_due > 0 and (cycle < 0.0 or cycle >= CYCLE_BACK * EJECT_AT):
		for index in cases_due: _eject_round(true, now)
		cases_due = 0
	VrGuns.set_rounds(seated, seated_rounds)
	VrGuns.set_rounds(hand_magazine, hand_rounds)
	if round_view == null: return
	# Fired case going back, then the next round riding forward; by hand, the chambered round
	# comes back with the action and the next one rides forward from the magazine.
	var feeding := rack_armed and seated != null and seated_rounds > 0
	var spent := cases_due > 0
	# The case clears the port before the next round shows.
	var clearing := cycle >= 0.0 and not spent and cycle < CYCLE_BACK + 0.012
	round_view.visible = spent or ((chambered or feeding) and not clearing)
	round_view.mesh = VrRounds.mesh(settings.calibre, spent)
	var scale := VrGuns.scale_of(settings)
	round_view.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), (settings.chamber as Vector3) + Vector3(0, 0, action * travel))

static func _turn(part: Node3D, rest: Transform3D, axis: Vector3, degrees: float) -> void:
	part.transform = Transform3D(Basis(axis, deg_to_rad(degrees)) * rest.basis, rest.origin)

## A case or a live round out of the ejection port: right, up and a little back.
func _eject_round(spent: bool, now: float) -> void:
	if gun == null or not settings.has("calibre"): return
	var frame := gun.global_transform
	var axes := frame.basis.orthonormalized()
	var strength := 1.0 if spent else 0.55
	var push := axes.x * randf_range(1.6, 2.2) + axes.y * randf_range(1.0, 1.5) + axes.z * randf_range(0.2, 0.7)
	var origin_xform := (get_parent() as Node3D).global_transform
	var size := frame.basis.get_scale().x * VrGuns.scale_of(settings)
	var at := Transform3D(axes.scaled(Vector3.ONE * size), frame * (settings.eject as Vector3))
	rounds.eject(world_parent if world_parent != null else self, settings.calibre, spent, layer, at, push * strength * world_scale, origin_xform.origin, origin_xform.basis.y.normalized(), now)

func _update_rack(hand: Vector3, now: float = 0.0) -> void:
	var travel: float = settings.get("slide_travel", 0.04)
	var pulled := clampf((gun.global_transform.affine_inverse() * hand).z - rack_start, 0.0, travel)
	slide_back = pulled
	if pulled >= travel * RACK_THRESHOLD and not rack_armed:
		rack_armed = true
		cocked = true
		# Pulled all the way: a round still in the chamber is thrown out (it goes back to the
		# reserve), the next one comes from the magazine as the action closes.
		if chambered and settings.has("calibre"):
			chambered = false
			_eject_round(false, now)
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.04, 0.0)
			_sync()
	# Let the slide go forward again past the start: chamber a round.
	if rack_armed and pulled < travel * 0.2: _finish_rack()

func _finish_rack() -> void:
	racking = false
	if not rack_armed: return
	rack_armed = false
	out_of_battery = false
	slide_locked = false
	if seated != null and seated_rounds > 0 and not chambered:
		seated_rounds -= 1
		chambered = true
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.7, 0.08, 0.0)
	_sync()

## The hand's magazine goes over to the gun, seated: its rounds are the gun's now.
func _seat_magazine() -> void:
	seated = hand_magazine
	seated_rounds = hand_rounds
	hand_magazine = null
	hand_rounds = 0
	seated.get_parent().remove_child(seated)
	gun.add_child(seated)
	seated.transform = Transform3D.IDENTITY
	_sync()

func _seat_haptic() -> void:
	left.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)

## Where the free hand's touch ball is (gun frame) with the magazine it holds fully seated.
func _seated_hand() -> Vector3:
	var palm: Vector3 = left_hand.palm_in_controller if left_hand != null else Vector3.ZERO
	var touch := VrGrips.hand_touch(off_side(), palm)
	var pose := grip_pose("magazine")
	if pose.is_empty() or left_hand == null: return (settings.well as Vector3) + touch - palm
	return VrGrips.hand(pose) * ((left_hand.rest as Transform3D).affine_inverse() * touch)

## The magazine in the free hand (already placed in it this frame) at the well: caught at the
## mouth, it follows the hand along the well's axis until it locks or comes out again.
func _slide_magazine(hand: Vector3, delta: float) -> void:
	var axis: Vector3 = settings.mag_axis
	var travel: float = settings.mag_travel
	var off := gun.global_transform.affine_inverse() * hand - _seated_hand()
	var before := mag_out
	mag_out = off.dot(axis)
	var side := (off - axis * mag_out).length()
	var lock_at := travel * MAG_LOCK
	if not mag_sliding:
		# From the mouth only: met in the outer half (or pushed right through it in one frame).
		if seated == null and side <= MAG_SIDE and mag_out <= travel and maxf(mag_out, before) > lock_at:
			mag_sliding = true
			mag_from = gun.global_transform.affine_inverse() * hand_magazine.global_transform
			mag_align = MAG_ALIGN
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.03, 0.0)
	elif mag_out > travel + MAG_LEAVE or side > MAG_LEAVE_SIDE:
		mag_sliding = false
		mag_from = Transform3D(Basis.IDENTITY, axis * clampf(before, 0.0, travel))
		mag_align = MAG_ALIGN
	mag_align = maxf(mag_align - delta, 0.0)
	if not mag_sliding and mag_align <= 0.0: return
	var place := gun.global_transform.affine_inverse() * hand_magazine.global_transform
	if mag_sliding: place = Transform3D(Basis.IDENTITY, axis * clampf(mag_out, 0.0, travel))
	if mag_align > 0.0: place = mag_from.interpolate_with(place, smoothstep(0.0, 1.0, 1.0 - mag_align / MAG_ALIGN))
	hand_magazine.global_transform = gun.global_transform * place
	_hold_magazine(hand_magazine)
	if mag_sliding and mag_out < lock_at:
		_end_mag_slide()
		_seat_magazine()
		seated.transform = place
		mag_from = place
		mag_home = MAG_HOME

## The glove stays on the magazine it pushes.
func _hold_magazine(magazine: Node3D) -> void:
	var pose := grip_pose("magazine")
	if left_hand == null or pose.is_empty(): return
	left_hand.hold_fingers(magazine.global_transform * VrGrips.hand(pose), VrGrips.fingers(pose, off_side()))

## Locked: the magazine covers the rest of the way by itself and clicks home.
func _run_magazine_home(delta: float) -> void:
	mag_home = maxf(mag_home - delta, 0.0)
	if seated == null:
		mag_home = 0.0
		return
	seated.transform = mag_from.interpolate_with(Transform3D.IDENTITY, 1.0 - mag_home / MAG_HOME)
	if left_grip_was: _hold_magazine(seated)
	if mag_home <= 0.0: _seat_haptic()

func _end_mag_slide() -> void:
	mag_sliding = false
	mag_out = 0.0
	mag_align = 0.0
	if mag_home > 0.0 and seated != null: seated.transform = Transform3D.IDENTITY
	mag_home = 0.0

## Launchers: the hand's missile goes over to the gun, running home (vr_launcher.gd).
func seat_missile() -> void:
	seated = hand_magazine
	seated_rounds = hand_rounds
	hand_magazine = null
	hand_rounds = 0
	seated.get_parent().remove_child(seated)
	gun.add_child(seated)
	left.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.15, 0.0)
	_sync()

## Launchers: the missile is home, the tube can fire.
func missile_home() -> void:
	if settings.get("chambers_on_seat", false) and not chambered and seated_rounds > 0:
		seated_rounds -= 1
		chambered = true
		slide_locked = false
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.7, 0.06, 0.0)
	_sync()

func _eject(now: float) -> void:
	# A launcher's chambered round is the missile itself: it slides out, then falls.
	if settings.has("rail"):
		if chambered:
			seated_rounds += 1
			chambered = false
		launcher.unload()
		_sync()
		return
	drop_seated(now)

## The free hand takes the seated magazine out (the B button still drops it).
func _pull_magazine() -> void:
	var magazine := seated
	hand_rounds = seated_rounds
	seated = null
	seated_rounds = 0
	var at := magazine.global_transform
	magazine.get_parent().remove_child(magazine)
	add_child(magazine)
	magazine.global_transform = at
	VrGuns.set_rounds(magazine, hand_rounds)
	hand_magazine = magazine
	pulled_out = true
	left.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	_sync()

## The magazine in the free hand goes back into the pouch: its rounds return to the reserve
## (_reserve counts the hand's rounds out), so the next one taken from the pouch carries them.
func _stow_magazine() -> void:
	hand_magazine.queue_free()
	hand_magazine = null
	hand_rounds = 0
	pulled_out = false
	_end_mag_slide()
	_show_ghost_magazine(false)
	left.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)

func drop_seated(now: float) -> void:
	var dropped := seated
	var left_over := seated_rounds
	seated = null
	seated_rounds = 0
	var at := dropped.global_transform
	dropped.get_parent().remove_child(dropped)
	add_child(dropped)
	dropped.global_transform = at
	VrGuns.set_rounds(dropped, left_over)
	_to_floor(dropped, left_over, now)
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	_sync()

## A dropped magazine belongs to the game world (it falls where it was let go while you walk on)
## towards the floor plane under Snake at the moment it was dropped, and disappears there. Its
## rounds are not kept on it: they are back in the reserve at once (_reserve).
func _to_floor(node: Node3D, _rounds: int, now: float) -> void:
	var origin_xform := (get_parent() as Node3D).global_transform
	if world_parent != null:
		var at := node.global_transform
		node.get_parent().remove_child(node)
		world_parent.add_child(node)
		node.global_transform = at
	floor_magazines.append({"node": node, "born": now, "velocity": 0.0,
		"floor": origin_xform.origin, "up": origin_xform.basis.y.normalized()})

func _update_floor(now: float, delta: float) -> void:
	for item in floor_magazines.duplicate():
		var node: Node3D = item.node
		if now - float(item.born) > FLOOR_LIFETIME or weapon < 0:
			floor_magazines.erase(item)
			node.queue_free()
			continue
		var up: Vector3 = item.up
		var height: float = (node.global_transform.origin - (item.floor as Vector3)).dot(up)
		if height <= 0.03:
			# On the floor: gone (its rounds are already back in the reserve).
			floor_magazines.erase(item)
			node.queue_free()
			continue
		item.velocity = float(item.velocity) + 9.8 * delta
		node.global_position -= up * minf(float(item.velocity) * delta, height - 0.03)

## The share (<= 1) that brings a node's longest side down to `size`: 1 when it already fits.
static func _fit_scale(node: Node3D, size: float) -> float:
	var box := AABB()
	var first := true
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var chain := Transform3D.IDENTITY
		var current: Node = mesh
		while current != null and current != node:
			chain = (current as Node3D).transform * chain
			current = current.get_parent()
		var aabb: AABB = chain * (mesh as MeshInstance3D).get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	var longest := box.get_longest_axis_size()
	return minf(size / longest, 1.0) if longest > 1e-4 else 1.0

## Distance from the palm to where a grip pose (vr_grips.json) puts it, and to the gun's own
## grab point: the closest counts.
func _grab_distance(hand: Vector3, pose_name: String, point: Vector3) -> float:
	var distance := (gun.global_transform * point).distance_to(hand)
	var pose := grip_pose(pose_name)
	if pose.is_empty() or left_hand == null: return distance
	var palm: Vector3 = (left_hand.rest as Transform3D).affine_inverse() * (left_hand.palm_in_controller as Vector3)
	return minf(distance, (gun.global_transform * (VrGrips.hand(pose) * palm)).distance_to(hand))

## The gun's editable grab regions (vr_grips.json "colliders", grip editor): how deep the hand
## is in the named one (< 1 inside), -1 when the gun has no regions at all (built-in reach
## then). A gun with regions but none of this name has no such region (INF: never inside).
func _collider_depth(hand: Vector3, name: String) -> float:
	if gun == null: return -1.0
	var key: String = settings.get("grips", "")
	if not VrGrips.has_colliders(key): return -1.0
	var shapes := VrGrips.colliders(key, name)
	if shapes.is_empty(): return INF
	return VrGrips.depth(shapes, gun.global_transform.affine_inverse() * hand, VrGrips.hand_reach())

## With editor regions: which of the gun's grab regions the hand's ball touches ("" none).
## When it touches several, the one whose centre is nearest the palm wins (what the hand aims at).
func _region_at(hand: Vector3) -> String:
	var key: String = settings.get("grips", "")
	var local := gun.global_transform.affine_inverse() * hand
	var best := ""
	var best_distance := INF
	for name in ["slide", "grip", "support", "well", "scope"]:
		if name == "slide" and not settings.has("slide_grab"): continue
		if name == "well" and not _can_pull(): continue
		var shapes := _scope_shapes() if name == "scope" else VrGrips.colliders(key, name)
		if shapes.is_empty() or VrGrips.depth(shapes, local, VrGrips.hand_reach()) >= 1.0: continue
		var distance := VrGrips.centre_distance(shapes, local)
		if distance < best_distance:
			best = name
			best_distance = distance
	return best

## Guns whose magazine the free hand pulls out (vr_guns "pull_magazine"), when one is seated.
func _can_pull() -> bool:
	return seated != null and hand_magazine == null and settings.get("pull_magazine", false)

func _has_regions() -> bool:
	return gun != null and VrGrips.has_colliders(settings.get("grips", ""))

## The free hand at the gun's grip region (hand swap). Only with editor regions.
func _near_grip(hand: Vector3) -> bool:
	return _has_regions() and _region_at(hand) == "grip"

func _near_support(hand: Vector3) -> bool:
	if gun == null: return false
	if _has_regions(): return _region_at(hand) == "support"
	return _grab_distance(hand, "secondary", settings.support) < SUPPORT_REACH and not _near_slide(hand)

## The handguard and the charging handle can be within reach of each other (MP5, PSG1): the
## handle only wins when the palm is clearly nearer to it.
func _near_slide(hand: Vector3) -> bool:
	# Guns without a slide / charging handle (launchers) have nothing to rack.
	if gun == null or not settings.has("slide_grab"): return false
	if _has_regions(): return _region_at(hand) == "slide"
	var handle := _grab_distance(hand, "slide", settings.slide_grab)
	if handle >= REACH: return false
	var support_at := _grab_distance(hand, "secondary", settings.support)
	return support_at >= SUPPORT_REACH or handle < support_at * SLIDE_PRIORITY

## The free hand touches a grab region without gripping: its parts get a green outline.
func _update_outline(hand: Vector3, gripping: bool) -> void:
	var region := ""
	if not gripping and hand_magazine == null and not racking and not support and not taking and _has_regions():
		region = _region_at(hand)
	# Held only at the support: that is the gun hand's place now, only the grip is offered.
	if front and region == "support": region = ""
	var cupped: bool = region == "grip" and not settings.get("two_handed", false)
	# One-handed gun (SOCOM): a green hand where the cupping hand sits; others light the part.
	_show_ghost_hand(cupped)
	_show_ghost_magazine(hand_magazine != null and seated == null and not mag_sliding and not settings.has("rail"))
	if region == outlined_region: return
	_clear_outline()
	outlined_region = region
	if region.is_empty(): return
	outlined = _region_meshes(region)
	for mesh in outlined:
		# A cut-out guide is its own green mesh: shown; a part gets the green drawn over it.
		if (mesh as Node).has_meta(&"guide"): (mesh as MeshInstance3D).visible = true
		else: (mesh as MeshInstance3D).material_overlay = _outline_material()

func _clear_outline() -> void:
	for mesh in outlined:
		if not is_instance_valid(mesh): continue
		if (mesh as Node).has_meta(&"guide"): (mesh as MeshInstance3D).visible = false
		else: (mesh as MeshInstance3D).material_overlay = null
	outlined = []
	outlined_region = ""

func _outline_material() -> StandardMaterial3D:
	if outline_material == null:
		# Drawn over the part: it turns translucent green, like the suppressor guide when touched.
		outline_material = _guide_tint(GUIDE_COLOR)
	return outline_material

static func _guide_tint(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

## A green glove where the free hand will sit (support pose) while it touches the support.
func _show_ghost_hand(on: bool) -> void:
	var pose: Dictionary = grip_pose("secondary") if on else {}
	if pose.is_empty():
		if ghost_hand != null: ghost_hand.visible = false
		return
	if ghost_hand != null and ghost_hand.hand_side != off_side():
		ghost_hand.queue_free()
		ghost_hand = null
	if ghost_hand == null:
		ghost_hand = preload("res://vr_hand.gd").new()
		if not String(ghost_hand.load_hand(off_side(), layer)).is_empty():
			ghost_hand.free()
			ghost_hand = null
			return
		if guide_material == null: guide_material = _guide_tint(GUIDE_COLOR)
		for mesh in ghost_hand.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).material_override = guide_material
			(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ghost_hand)
	ghost_hand.visible = true
	ghost_hand.hold_fingers(gun.global_transform * VrGrips.hand(pose), VrGrips.fingers(pose, off_side()))

## A green magazine in the well while the hand holds one (like the suppressor guide).
func _show_ghost_magazine(on: bool) -> void:
	if not on:
		if ghost_magazine != null: ghost_magazine.visible = false
		return
	if ghost_magazine == null:
		ghost_magazine = guns.magazine(parts, layer)
		if guide_material == null: guide_material = _guide_tint(GUIDE_COLOR)
		for mesh in ghost_magazine.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).material_override = guide_material
		gun.add_child(ghost_magazine)
		ghost_magazine.transform = Transform3D.IDENTITY
	ghost_magazine.visible = true

## The support_cut triangles of the body mesh (centre inside [min, max], model frame) as a
## green mesh over it, built once per gun.
func _support_view() -> MeshInstance3D:
	if support_view != null: return support_view
	var cut: Dictionary = settings.support_cut
	var part := parts.model.find_child(cut.part, true, false) as MeshInstance3D
	if part == null or part.mesh == null: return null
	var to_model: Transform3D = (parts.model as Node3D).global_transform.affine_inverse() * part.global_transform
	var box := AABB(cut.min, (cut.max as Vector3) - (cut.min as Vector3))
	support_view = _cut_view(part, func(centre: Vector3) -> bool: return box.has_point(to_model * centre))
	if support_view != null: support_view.name = "SupportGuide"
	return support_view

## Two-handed guns: the faces of the gun's visible parts inside its "grip" region (grip editor,
## gun frame) as green meshes over them, built once per gun. The free hand touching the grip
## lights them: letting go with the gun hand then passes the gun over.
func _grip_views() -> Array:
	if grip_views_built or gun == null: return grip_views
	grip_views_built = true
	var shapes := VrGrips.colliders(settings.get("grips", ""), "grip")
	if shapes.is_empty(): return grip_views
	var bounds := _shapes_bounds(shapes)
	for node in parts.model.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		if part.mesh == null or part.has_meta(&"guide") or part == suppressor_ghost or not part.is_visible_in_tree(): continue
		var to_gun: Transform3D = gun.global_transform.affine_inverse() * part.global_transform
		var inside := func(centre: Vector3) -> bool:
			var at := to_gun * centre
			return bounds.has_point(at) and VrGrips.depth(shapes, at) < 1.0
		var view := _cut_view(part, inside)
		if view == null: continue
		view.name = "GripGuide"
		grip_views.append(view)
	return grip_views

## A box around every shape of a region (gun frame): a quick test before the exact one.
static func _shapes_bounds(shapes: Array) -> AABB:
	var bounds := AABB()
	var first := true
	for shape in shapes:
		if not (shape is Dictionary): continue
		var centre := VrGrips._vector(shape.get("p"))
		var reach: float
		if String(shape.get("shape", "sphere")) == "box": reach = VrGrips._vector(shape.get("half"), Vector3.ONE * 0.05).length()
		else: reach = float(shape.get("r", 0.1))
		var box := AABB(centre - Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

## The triangles of `part` whose centre (part frame) passes `inside`, as a hidden green mesh
## just over the part's own faces (a child of it, so it moves with it); null when none does.
func _cut_view(part: MeshInstance3D, inside: Callable) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for surface in part.mesh.get_surface_count():
		if part.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES: continue
		var arrays := part.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vertices.size()))
		var kept := PackedInt32Array()
		for i in range(0, indices.size() - 2, 3):
			var centre := (vertices[indices[i]] + vertices[indices[i + 1]] + vertices[indices[i + 2]]) / 3.0
			if inside.call(centre): kept.append_array([indices[i], indices[i + 1], indices[i + 2]])
		if kept.is_empty(): continue
		var copy := []
		copy.resize(Mesh.ARRAY_MAX)
		copy[Mesh.ARRAY_VERTEX] = vertices
		copy[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
		copy[Mesh.ARRAY_INDEX] = kept
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, copy)
	if mesh.get_surface_count() == 0: return null
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.set_meta(&"guide", true)
	var material := _guide_tint(GUIDE_COLOR)
	# Just over the body's own faces (no flicker where they coincide).
	material.grow = true
	material.grow_amount = 0.0006
	view.material_override = material
	view.layers = layer
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.visible = false
	part.add_child(view)
	return view

## The part a region works (the region only says where the hand reaches it): the slide /
## charging handle, the handguard (vr_guns "support_part"), the seated magazine (pull_magazine).
func _region_meshes(name: String) -> Array:
	var part: Node3D = null
	if name == "slide": part = parts.get("slide")
	elif name == "support" and settings.has("support_cut"):
		var cut := _support_view()
		return [cut] if cut != null else []
	elif name == "grip" and settings.get("two_handed", false): return _grip_views()
	elif name == "support" and settings.has("support_part"): part = parts.model.find_child(settings.support_part, true, false) as Node3D
	elif name == "well": part = seated
	elif name == "scope": part = parts.model.find_child("Scope", true, false) as Node3D
	if part == null: return []
	var found: Array = []
	if part is MeshInstance3D: found.append(part)
	for node in part.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).is_visible_in_tree(): found.append(node)
	return found

func _near_pouch(hand: Vector3) -> bool:
	if pouch == null or not pouch_shown: return false
	if zone_point.is_valid():
		var parent := get_parent_node_3d()
		var centre: Vector3 = zone_point.call("pouch")
		return (parent.global_transform * centre if parent != null else centre).distance_to(hand) < float(zone_reach.call("pouch"))
	return (_pouch_transform() * _hold_point()).distance_to(hand) < REACH * 1.4

## Where the hand takes a magazine (its seated frame); guns seat it at "well".
func _hold_point() -> Vector3:
	return settings.get("hold", settings.get("well", Vector3.ZERO))

## Magazine pouch at the front of the belt (the hips hold the item and weapon holsters).
func _pouch_transform() -> Transform3D:
	var local := head.transform
	var forward := -local.basis.z
	forward.y = 0
	forward = forward.normalized() if forward.length_squared() > 1e-4 else Vector3.FORWARD
	var position := Vector3(local.origin.x, maxf(local.origin.y * 0.55, 0.3), local.origin.z) + forward * 0.1
	var parent := get_parent_node_3d()
	var facing := Basis.looking_at(forward, Vector3.UP)
	# A magazine bigger than the pouch shows shrunk around its hold point (pouch_fit).
	var fit := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * pouch_fit), Vector3.ZERO)
	var pose := Transform3D(facing, position) * Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0)) * fit * Transform3D(Basis.IDENTITY, -_hold_point())
	if zone_point.is_valid():
		# The grip editor's "pouch" zone: the magazine's hold point at its centre.
		var centre: Vector3 = zone_point.call("pouch")
		pose = Transform3D(facing, centre) * fit * Transform3D(Basis.IDENTITY, -_hold_point() * world_scale)
		if settings.get("pouch_upright", false):
			pose = Transform3D(facing, centre) * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO) * fit * Transform3D(Basis.IDENTITY, -_hold_point() * world_scale)
		return parent.global_transform * pose if parent != null else pose
	# Long missiles hang upright at the belt, nose up.
	if settings.get("pouch_upright", false):
		pose = Transform3D(facing, position + Vector3(0, 0.12, 0)) * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO) * fit * Transform3D(Basis.IDENTITY, -_hold_point())
	return parent.global_transform * pose if parent != null else pose

## Visible shot: burning gas at the muzzle and a faint, quick streak along the barrel.
func _fire_tracer() -> void:
	var start := muzzle()
	# The game draws the flash of guns that have one (settings.native_flash): only one flash.
	if effects != null and not settings.get("native_flash", false): effects.flash(start, world_scale, float(settings.get("flash", 1.0)))
	if tracer_mesh == null:
		tracer_mesh = BoxMesh.new()
		tracer_mesh.size = Vector3(0.004, 0.004, TRACER_LENGTH)
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.albedo_color = Color(1.0, 0.8, 0.5, 0.3)
		tracer_mesh.material = glow
	var tracer := MeshInstance3D.new()
	tracer.mesh = tracer_mesh
	tracer.layers = layer
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tracer)
	tracer.global_transform = start.translated_local(Vector3(0, 0, -TRACER_FROM))
	tracer.set_meta("born", Time.get_ticks_usec() / 1000000.0)
	tracer.set_meta("start", start)
	tracers.append(tracer)

func _update_tracers(now: float) -> void:
	for tracer in tracers.duplicate():
		var age: float = now - float(tracer.get_meta("born"))
		if age > TRACER_LIFE:
			tracers.erase(tracer)
			tracer.queue_free()
			continue
		var start: Transform3D = tracer.get_meta("start")
		tracer.global_transform = start.translated_local(Vector3(0, 0, -TRACER_FROM - age * TRACER_SPEED))

## ---------------------------------------------------------------- dual wield (second gun)

## The second gun (VR id, -1 none), its total rounds and magazine size from the VR state
## (second_ammo / second_max). `state` is the gun as the other handler left it (snapshot), so a
## gun passing between the roles keeps its magazine, chamber and slide.
func set_second(next_weapon: int, next_ammo: int, next_max: int, state: Dictionary = {}) -> void:
	self_fed = true
	var now := Time.get_ticks_usec() / 1000000.0
	if next_weapon != weapon:
		if next_weapon >= 0 and not state.is_empty() and int(state.get("weapon", -1)) == next_weapon: kept = state.duplicate()
		elif next_weapon >= 0: kept = {}
		set_native(next_weapon, mini(next_max, next_ammo) if next_weapon >= 0 else 0, next_max, next_ammo)
		request = KEEP
		awaiting = KEEP
		native_magazine = _desired()
		ammo_hold_until = 0.0
		return
	magazine_max = next_max
	# A round fired here reaches the game's count a frame or two later: a higher count is taken
	# only once that has had time to arrive (the bandana keeps it full: it is).
	if next_ammo <= ammo or now >= ammo_hold_until: ammo = next_ammo
	native_magazine = _desired()

## Trigger of the second gun: one shot per pull, the automatic rifles every AUTO_INTERVAL.
func _fire_self(trigger_before: float, now: float) -> void:
	if trigger_pull < TRIGGER_BREAK: return
	var fresh := trigger_before < TRIGGER_BREAK
	var endless: bool = settings.get("endless", false)
	var automatic: bool = weapon in AUTO_GUNS or settings.has("auto_interval")
	if not fresh and not (automatic and now >= fire_at): return
	if not chambered or slide_locked or out_of_battery or _action_held() or (ammo <= 0 and not endless): return
	var interval := float(settings.get("auto_interval", AUTO_INTERVAL))
	# Endless (M60): its cadence keeps time across frames (not rounded up to whole frames).
	fire_at = fire_at + interval if endless and not fresh and now - fire_at < interval else now + interval
	shots_out += 1
	# Endless (M60): nothing is counted down.
	if endless:
		_shot()
		return
	ammo -= 1
	ammo_hold_until = Time.get_ticks_usec() / 1000000.0 + AMMO_HOLD
	_shot()

## The M60's spent case and belt link, thrown out of its ports (model empties Ejection and
## LinkEjection) to the right, up and a little forward; they fall, bounce and rest on the floor
## (vr_rounds.gd: a few seconds, a cap on how many).
func _throw_belt_parts(now: float) -> void:
	if gun == null or parts.is_empty(): return
	var ports: Dictionary = parts.get("ports", {})
	var frame := gun.global_transform
	var axes := frame.basis.orthonormalized()
	var size := frame.basis.get_scale().x * VrGuns.scale_of(settings)
	var origin_xform := (get_parent() as Node3D).global_transform
	var floor_at := origin_xform.origin
	var floor_up := origin_xform.basis.y.normalized()
	var parent: Node3D = world_parent if world_parent != null else self
	# The cycle shows its own case leaving: the real one takes over where it ends.
	if settings.has("case_calibre") and settings.has("case_handoff"):
		cases_handed.append(now + float(settings.case_handoff.time))
	elif settings.has("case_calibre") and ports.has("Ejection"):
		var push := axes.x * randf_range(1.8, 2.6) + axes.y * randf_range(0.9, 1.4) + axes.z * randf_range(-0.4, 0.1)
		rounds.eject(parent, settings.case_calibre, true, layer, Transform3D(axes.scaled(Vector3.ONE * size), frame * (ports.Ejection as Vector3)),
			push * world_scale, floor_at, floor_up, now)
	var link_name: String = settings.get("throws_link", "")
	if link_name.is_empty() or not ports.has("LinkEjection"): return
	var template := (parts.model as Node).find_child(link_name, true, false) as MeshInstance3D
	if template == null: return
	var link := MeshInstance3D.new()
	link.mesh = template.mesh
	link.material_override = template.material_override
	link.layers = template.layers
	link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var link_push := axes.x * randf_range(1.2, 1.8) + axes.y * randf_range(0.3, 0.7) + axes.z * randf_range(-0.2, 0.2)
	rounds.throw_node(parent, link, Transform3D(template.global_transform.basis, frame * (ports.LinkEjection as Vector3)), link_push * world_scale, floor_at, floor_up, now)

## Shot times + the hand-over delay of the cases still in the cycle (M60).
var cases_handed: Array = []

## The cycle's case reaches its last frame: a real case goes on from there, at its speed.
func _throw_due_cases(now: float) -> void:
	if cases_handed.is_empty(): return
	if gun == null or not settings.has("case_handoff"):
		cases_handed.clear()
		return
	var handoff: Dictionary = settings.case_handoff
	var frame := gun.global_transform
	var axes := frame.basis.orthonormalized()
	var size := frame.basis.get_scale().x * VrGuns.scale_of(settings)
	var origin_xform := (get_parent() as Node3D).global_transform
	var parent: Node3D = world_parent if world_parent != null else self
	while not cases_handed.is_empty() and now >= float(cases_handed[0]):
		cases_handed.pop_front()
		var push := axes.x * float(handoff.speed) * randf_range(0.9, 1.1) + axes.y * randf_range(0.6, 1.1) + axes.z * randf_range(-0.3, 0.1)
		rounds.eject(parent, settings.case_calibre, true, layer, Transform3D(axes.scaled(Vector3.ONE * size), frame * (handoff.at as Vector3)),
			push * world_scale, origin_xform.origin, origin_xform.basis.y.normalized(), now)

## The model's own firing animation (vr_guns "fire_anim", e.g. the M60's "fire_cycle": belt,
## bolt, case and link), from its start on every shot.
func _play_fire_anim() -> void:
	var name: String = settings.get("fire_anim", "")
	if name.is_empty(): return
	var player := _anim_player()
	if player == null or not player.has_animation(name): return
	# One cycle per shot: the model's cycle comes looping (glTF import), which kept the belt
	# feeding forever after the trigger was let go. Each shot starts it again from its start.
	var cycle := player.get_animation(name)
	if cycle.loop_mode != Animation.LOOP_NONE: cycle.loop_mode = Animation.LOOP_NONE
	player.stop()
	player.play(name)

func _anim_player() -> AnimationPlayer:
	if parts.is_empty() or parts.get("model") == null: return null
	var found := (parts.model as Node).find_children("*", "AnimationPlayer", true, false)
	return found[0] as AnimationPlayer if not found.is_empty() else null

## Rounds fired since the last reply (at most `most`; the rest wait for the next one).
func take_shots(most: int = 8) -> int:
	var taken := mini(shots_out, most)
	shots_out -= taken
	return taken

## The gun as the hand left it, for the other handler (dual wield role swap).
func snapshot() -> Dictionary:
	if weapon < 0 or not VrGuns.has_model(weapon): return {}
	return {"weapon": weapon, "chambered": chambered, "seated": seated != null or (gun == null and seated_rounds > 0),
		"rounds": seated_rounds if (seated != null or gun == null) else 0, "slide_locked": slide_locked, "cocked": cocked}
