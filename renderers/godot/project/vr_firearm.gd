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
const VrLauncher = preload("res://vr_launcher.gd")
const VrRounds = preload("res://vr_rounds.gd")
const VrLaser = preload("res://vr_laser.gd")
const KEEP := -2
const REACH := 0.1
const SEAT_DISTANCE := 0.08
const SUPPORT_REACH := 0.12
const SLIDE_PRIORITY := 0.7
const RACK_THRESHOLD := 0.8
const FLOOR_LIFETIME := 45.0
const TRACER_SPEED := 300.0
const TRACER_LIFE := 0.35
const TRACER_LENGTH := 1.2
## The streak starts well ahead of the muzzle: never a glowing dot at the gun.
const TRACER_FROM := 3.0
## One automatic cycle of the action (s): bolt or slide back, then forward again.
const CYCLE_BACK := 0.03
const CYCLE_FORWARD := 0.06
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
var hand_magazine: Node3D
var hand_rounds := 0
var floor_magazines: Array = []
var pouch: Node3D
var recoil := 0.0
var request := KEEP
var awaiting := KEEP
var awaiting_frames := 0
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
## While the other hand holds the suppressor item, a see-through yellow copy shows where it
## goes, in front of the barrel (vr_inventory.gd fits it there).
const SUPPRESSOR_FIT_COLOR := Color(1.0, 0.85, 0.1, 0.3)
const SUPPRESSOR_TOUCH_COLOR := Color(1.0, 0.85, 0.1, 0.6)
var suppressed := false
var suppressor_part: MeshInstance3D
var suppressor_ghost: MeshInstance3D
var suppressor_material: StandardMaterial3D
## The hand that holds the gun. `right` / `right_hand` are always that hand's controller and
## glove, `left` / `left_hand` the other one's (set_main swaps them).
var main_side := "right"

func off_side() -> String:
	return "left" if main_side == "right" else "right"

## The gun goes to the hand of `side` ("right" / "left").
func set_main(side: String) -> void:
	if side == main_side or not (side in ["left", "right"]): return
	if hand_magazine != null:
		_to_floor(hand_magazine, hand_rounds, Time.get_ticks_usec() / 1000000.0)
		hand_magazine = null
		hand_rounds = 0
	support = false
	racking = false
	rack_armed = false
	main_side = side
	var controller := left
	left = right
	right = controller
	var glove := left_hand
	left_hand = right_hand
	right_hand = glove
	# A grip already held by the new free hand is not a new press.
	left_grip_was = left.get_float(&"grip") > 0.6

## A vr_grips.json pose of the gun for the hand that does it now (mirrored in the other hand).
func grip_pose(pose_name: String) -> Dictionary:
	var side := main_side if pose_name in ["primary", "trigger"] else off_side()
	# A charging handle on one side of the gun stays there: mirrored around the handle itself.
	var plane: float = (settings.get("slide_grab", Vector3.ZERO) as Vector3).x if pose_name == "slide" else 0.0
	return VrGrips.for_side(VrGrips.pose(settings.get("grips", ""), pose_name), side, Vector3.AXIS_X, plane)

func setup(vr_layer: int, camera: XRCamera3D, left_controller: XRController3D, right_controller: XRController3D, left_glove: Node3D = null, right_glove: Node3D = null) -> void:
	layer = vr_layer
	head = camera
	left = left_controller
	right = right_controller
	left_hand = left_glove
	right_hand = right_glove
	if VrLens.requested():
		lens = VrLens.new()
		add_child(lens)
		lens.setup(layer)

## Native weapon state from the VR exchange.
func set_native(next_weapon: int, next_magazine: int, next_max: int, next_ammo: int) -> void:
	if next_weapon != weapon:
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
	# While a magazine-count request is on its way, the native side still reports the old
	# count: never read that difference as shots (it fired phantom rounds on every reload).
	if awaiting != KEEP:
		awaiting_frames += 1
		if next_magazine == awaiting or awaiting_frames > 20:
			awaiting = KEEP
		magazine_max = next_max
		ammo = next_ammo
		native_magazine = next_magazine if awaiting == KEEP else native_magazine
		return
	# Rounds that left the native magazine are shots: take them from the chamber, then let
	# the action cycle the next round from the magazine.
	if next_magazine < native_magazine and VrGuns.has_model(weapon):
		for shot in native_magazine - next_magazine:
			_shot()
	weapon = next_weapon
	magazine_max = next_max
	ammo = next_ammo
	native_magazine = next_magazine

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
	if side != off_side() or not held or gun == null: return false
	if hand_magazine != null or racking or support: return true
	var hand := _left_palm()
	return _near_support(hand) or _near_slide(hand) or _near_pouch(hand) or _floor_magazine_at(hand) >= 0

func fires() -> bool:
	return held and chambered and not slide_locked

func _capacity() -> int:
	return maxi(magazine_max - 1, 1)

func _reserve() -> int:
	var on_floor := 0
	for item in floor_magazines: on_floor += int(item.rounds)
	return maxi(ammo - (1 if chambered else 0) - (seated_rounds if seated != null else 0) - hand_rounds - on_floor, 0)

## What the native gun may fire: nothing until a round is chambered (rack the slide), then
## the chambered round plus the seated magazine.
func _desired() -> int:
	if not chambered or out_of_battery: return 0
	return 1 + (seated_rounds if seated != null else 0)

func _sync() -> void:
	var wanted := _desired()
	if wanted != native_magazine:
		request = wanted
		native_magazine = wanted
		awaiting = wanted
		awaiting_frames = 0

func _shot() -> void:
	recoil = 1.0
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.9, 0.05, 0.0)
	if support: left.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.05, 0.0)
	if not settings.has("rail"): _fire_tracer()
	cocked = true
	if settings.has("calibre"): cases_due += 1
	cycle = 0.0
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

func update(active: bool, now: float, delta: float, b_pressed: bool) -> void:
	_update_tracers(now)
	_update_floor(now, delta)
	rounds.update(now, delta, world_scale)
	launcher.update_puffs(delta)
	held = active and weapon >= 0 and VrGuns.has_model(weapon) and right.get_has_tracking_data()
	if not held:
		_end_scope()
		_drop_gun()
		_release_hands()
		b_was = b_pressed
		return
	if gun == null: _build_gun()
	if gun == null: return
	var left_grip := left.get_float(&"grip") > 0.6
	var pressed := left_grip and not left_grip_was
	var released := left_grip_was and not left_grip
	left_grip_was = left_grip
	var hand := _left_palm()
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
		elif hand_magazine == null and _near_support(hand):
			support = true
		elif hand_magazine == null and _near_pouch(hand) and _reserve() > 0:
			hand_rounds = mini(_capacity(), _reserve())
			hand_magazine = guns.magazine(parts, layer)
			add_child(hand_magazine)
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)
		elif hand_magazine == null:
			var index := _floor_magazine_at(hand)
			if index >= 0:
				var item: Dictionary = floor_magazines[index]
				floor_magazines.remove_at(index)
				hand_magazine = item.node
				hand_rounds = item.rounds
	if released:
		support = false
		if racking: _finish_rack()
		if hand_magazine != null:
			# Let go of a magazine that is not in the gun: it falls.
			_to_floor(hand_magazine, hand_rounds, now)
			hand_magazine = null
			hand_rounds = 0
	if racking: _update_rack(hand, now)
	elif not slide_locked and cycle < 0.0: slide_back = move_toward(slide_back, 0.0, delta * 1.2)
	_update_trigger()
	_update_cycle(delta)
	var open := racking and action > 0.25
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
		# Push it into the well.
		var in_gun := gun.global_transform.affine_inverse() * hand
		if seated == null and not settings.has("rail") and in_gun.distance_to(settings.well) < SEAT_DISTANCE:
			seated = hand_magazine
			seated_rounds = hand_rounds
			hand_magazine = null
			hand_rounds = 0
			seated.get_parent().remove_child(seated)
			gun.add_child(seated)
			seated.transform = Transform3D.IDENTITY
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
			right.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
			_sync()
	if pouch != null:
		pouch.visible = _reserve() > 0 and hand_magazine == null
		pouch.global_transform = _pouch_transform().scaled_local(Vector3.ONE * world_scale)

## The gloves snap onto the gun (grip, support, slide). Poses and fingers come from
## vr_grips.json (vr_grips.gd); without an entry, nxr's HandPose transforms and finger poses.
## A glove not held here is let go by the rig at the end of the frame.
func _pose_hands() -> void:
	if right_hand == null or left_hand == null: return
	hands_posed = true
	var primary := grip_pose("primary")
	if not primary.is_empty():
		# The index finger follows the trigger, like the trigger part itself (_place_action).
		var pulled := grip_pose("trigger")
		var fingers := VrGrips.blend(primary, pulled, main_side, trigger_pull) if not pulled.is_empty() else VrGrips.fingers(primary, main_side)
		right_hand.hold_fingers(gun.global_transform * VrGrips.hand(primary), fingers)
	else:
		var primary_anim: String = settings.get("primary_anim", "")
		if settings.has("trigger_anim") and trigger_pull > TRIGGER_BREAK: primary_anim = settings.trigger_anim
		right_hand.hold_pose(gun.global_transform * (settings.primary_pose as Transform3D), VrGuns.pose_animation(weapon, primary_anim))
	if support:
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

func _left_palm() -> Vector3:
	var palm: Vector3 = left_hand.palm_in_controller if left_hand != null else Vector3.ZERO
	return left.global_transform * (palm * world_scale)

## The rig lets go of gloves nobody holds (vr_hand.gd end_frame).
func _release_hands() -> void:
	hands_posed = false

func _build_gun() -> void:
	settings = VrGuns.config(weapon)
	parts = guns.build(weapon, layer)
	if parts.is_empty(): return
	gun = Node3D.new()
	gun.name = "Firearm"
	gun.add_child(parts.model)
	add_child(gun)
	if seated_rounds > 0 or chambered:
		seated = guns.magazine(parts, layer)
		gun.add_child(seated)
	pouch = guns.magazine(parts, layer)
	add_child(pouch)
	if settings.has("laser"):
		laser = VrLaser.new()
		gun.add_child(laser)
		laser.position = settings.laser
		laser.build(layer)
	if settings.has("calibre"):
		round_view = VrRounds.view(settings.calibre, false, layer)
		gun.add_child(round_view)
	# The native magazine starts as the game loaded it; mirror it.
	_sync()
	_build_suppressor()

## The model's own Suppressor part (hidden by vr_guns.gd) and its yellow fitting guide.
func _build_suppressor() -> void:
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

## Where the suppressor goes (global, centre of the yellow guide), or null when the gun in the
## hand takes none or already has it.
func suppressor_fit() -> Variant:
	if not held or gun == null or suppressed or suppressor_ghost == null: return null
	var centre := suppressor_ghost.get_aabb().get_center()
	return suppressor_ghost.global_transform * Transform3D(Basis.IDENTITY, centre)

## The yellow guide: 0 hidden, 1 shown (the other hand holds the suppressor), 2 touching.
func show_suppressor_fit(state: int) -> void:
	if suppressor_ghost == null: return
	suppressor_ghost.visible = state > 0 and not suppressed
	suppressor_material.albedo_color = SUPPRESSOR_TOUCH_COLOR if state > 1 else SUPPRESSOR_FIT_COLOR

func _drop_gun() -> void:
	if gun != null: gun.queue_free()
	if pouch != null: pouch.queue_free()
	if hand_magazine != null: hand_magazine.queue_free()
	gun = null
	pouch = null
	hand_magazine = null
	hand_rounds = 0
	seated = null
	launcher.reset()
	round_view = null
	suppressor_part = null
	suppressor_ghost = null
	laser = null
	laser_until = 0.0
	support = false
	racking = false
	rack_armed = false
	_reset_action()

func _place_gun(delta: float) -> void:
	var frame := right.global_transform * VrGuns.gun_in_hand(weapon, main_side)
	var two_hands := false
	if support and settings.get("two_handed", false):
		# Two hands: aim from the right hand's grip towards the left hand on the handguard.
		var grip := right.global_transform.origin
		var target := _left_palm()
		if (target - grip).length() > 0.05:
			frame = Transform3D(_two_hand_basis(frame.basis.orthonormalized(), (target - grip).normalized(), delta), frame.origin)
			two_hands = true
	if not two_hands: two_hand_rotation = null
	frame = _steady_frame(frame, delta)
	frame = _calm_frame(frame, delta)
	recoil = move_toward(recoil, 0.0, delta * 6.0)
	var kick := Transform3D(Basis(Vector3.RIGHT, recoil * deg_to_rad(float(settings.get("recoil_rise", 3.5)))), Vector3(0, 0, recoil * float(settings.get("recoil_kick", 0.0125))))
	# Scaled with the world (XROrigin world scale), like the hands.
	gun.global_transform = (frame * kick).scaled_local(Vector3.ONE * world_scale)
	if parts.get("slide") != null:
		(parts.slide as Node3D).transform = (parts.slide_rest as Transform3D).translated((parts.slide_axis as Vector3) * slide_back)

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
	trigger_pull = clampf(right.get_float(&"trigger"), 0.0, 1.0)
	if trigger_pull >= TRIGGER_BREAK and trigger_was < TRIGGER_BREAK and not chambered and cocked and not slide_locked and action < 0.1 and settings.has("calibre"):
		cocked = false
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.02, 0.0)
	trigger_was = trigger_pull

## Finger on the trigger: touch sensor, or the start of the pull.
func _finger_on_trigger() -> bool:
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
		# Charging handles stay still while firing; a slide is the action itself.
		if not settings.has("bolt"): slide_back = action * travel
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

## A dropped magazine belongs to the game world (it stays where it fell while you walk on)
## and falls onto the floor plane under Snake at the moment it was dropped.
func _to_floor(node: Node3D, rounds: int, now: float) -> void:
	var origin_xform := (get_parent() as Node3D).global_transform
	if world_parent != null:
		var at := node.global_transform
		node.get_parent().remove_child(node)
		world_parent.add_child(node)
		node.global_transform = at
	floor_magazines.append({"node": node, "rounds": rounds, "born": now, "velocity": 0.0,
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
		if height > 0.03:
			item.velocity = float(item.velocity) + 9.8 * delta
			node.global_position -= up * minf(float(item.velocity) * delta, height - 0.03)

func _floor_magazine_at(hand: Vector3) -> int:
	for index in floor_magazines.size():
		var node: Node3D = floor_magazines[index].node
		var point: Vector3 = node.global_transform * _hold_point()
		if point.distance_to(hand) < REACH * 1.5: return index
	return -1

## Distance from the palm to where a grip pose (vr_grips.json) puts it, and to the gun's own
## grab point: the closest counts.
func _grab_distance(hand: Vector3, pose_name: String, point: Vector3) -> float:
	var distance := (gun.global_transform * point).distance_to(hand)
	var pose := grip_pose(pose_name)
	if pose.is_empty() or left_hand == null: return distance
	var palm: Vector3 = (left_hand.rest as Transform3D).affine_inverse() * (left_hand.palm_in_controller as Vector3)
	return minf(distance, (gun.global_transform * (VrGrips.hand(pose) * palm)).distance_to(hand))

func _near_support(hand: Vector3) -> bool:
	return gun != null and _grab_distance(hand, "secondary", settings.support) < SUPPORT_REACH and not _near_slide(hand)

## The handguard and the charging handle can be within reach of each other (MP5, PSG1): the
## handle only wins when the palm is clearly nearer to it.
func _near_slide(hand: Vector3) -> bool:
	# Guns without a slide / charging handle (launchers) have nothing to rack.
	if gun == null or not settings.has("slide_grab"): return false
	var handle := _grab_distance(hand, "slide", settings.slide_grab)
	if handle >= REACH: return false
	var support_at := _grab_distance(hand, "secondary", settings.support)
	return support_at >= SUPPORT_REACH or handle < support_at * SLIDE_PRIORITY

func _near_pouch(hand: Vector3) -> bool:
	return pouch != null and (_pouch_transform() * _hold_point()).distance_to(hand) < REACH * 1.4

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
	var pose := Transform3D(facing, position) * Transform3D(Basis.IDENTITY, -_hold_point() + Vector3(0, 0.12, 0))
	# Long missiles hang upright at the belt, nose up.
	if settings.get("pouch_upright", false):
		pose = Transform3D(facing, position + Vector3(0, 0.12, 0)) * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -_hold_point())
	return parent.global_transform * pose if parent != null else pose

## Visible shot: burning gas at the muzzle and a faint, quick streak along the barrel.
func _fire_tracer() -> void:
	var start := muzzle()
	if effects != null: effects.flash(start, world_scale, float(settings.get("flash", 1.0)))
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
