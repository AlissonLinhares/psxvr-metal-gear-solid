extends Node3D
## VR firearm handling in the style of godot-nxr: the gun sits in the right hand on its grip
## pose, the left hand can support it (two-handed aim), rack the slide / charging handle,
## drop the magazine (B), take a new one from the belt pouch and push it into the well.
## The native game still fires the bullets: this keeps a chamber + magazine model and tells
## the native side how many rounds the gun can fire (magazine count request).
##
## Weapons without a VR model (grenades, Nikita, Stinger, PSG1...) keep the game's own model
## and its native reload.

const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const KEEP := -2
const REACH := 0.1
const SEAT_DISTANCE := 0.08
const SUPPORT_REACH := 0.12
const RACK_THRESHOLD := 0.8
const FLOOR_LIFETIME := 45.0
const TRACER_SPEED := 300.0
const TRACER_LIFE := 0.35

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
var flash_mesh: SphereMesh

var left_hand: Node3D
var right_hand: Node3D
var hands_posed := false

func setup(vr_layer: int, camera: XRCamera3D, left_controller: XRController3D, right_controller: XRController3D, left_glove: Node3D = null, right_glove: Node3D = null) -> void:
	layer = vr_layer
	head = camera
	left = left_controller
	right = right_controller
	left_hand = left_glove
	right_hand = right_glove

## Native weapon state from the VR exchange.
func set_native(next_weapon: int, next_magazine: int, next_max: int, next_ammo: int) -> void:
	if next_weapon != weapon:
		_drop_gun()
		weapon = next_weapon
		magazine_max = next_max
		ammo = next_ammo
		native_magazine = next_magazine
		# A freshly drawn gun comes as the game loads it: magazine in, round chambered.
		chambered = next_magazine > 0
		seated_rounds = maxi(next_magazine - 1, 0)
		slide_locked = false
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

func muzzle() -> Transform3D:
	if gun != null and settings.has("muzzle"):
		return gun.global_transform * Transform3D(Basis.IDENTITY, settings.muzzle)
	return right.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.15))

## Whether a left grip press belongs to the gun (support, slide, magazine), checked first.
func claims(side: String) -> bool:
	if side != "left" or not held or gun == null: return false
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
	if not chambered: return 0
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
	_fire_tracer()
	if seated != null and seated_rounds > 0:
		seated_rounds -= 1
		chambered = true
		slide_back = settings.get("slide_travel", 0.0)
	else:
		# Last round: guns with a hold-open (settings "locks_open", default true) lock the slide
		# back until a magazine is in and it is racked; the others close on an empty chamber.
		chambered = false
		slide_locked = settings.get("locks_open", true)
		slide_back = settings.get("slide_travel", 0.0)

func update(active: bool, now: float, delta: float, b_pressed: bool) -> void:
	_update_tracers(now)
	_update_floor(now, delta)
	held = active and weapon >= 0 and VrGuns.has_model(weapon) and right.get_has_tracking_data()
	if not held:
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
	if b_pressed and not b_was and seated != null:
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
	if racking: _update_rack(hand)
	elif not slide_locked: slide_back = move_toward(slide_back, 0.0, delta * 1.2)
	_place_gun(delta)
	_pose_hands()
	if hand_magazine != null:
		var mag_pose := VrGrips.pose(settings.get("grips", ""), "magazine")
		if not mag_pose.is_empty() and left_hand != null:
			# vr_grips.json: the magazine sits in the left glove at its grip pose (gun frame,
			# seated magazine = identity).
			left_hand.hold_fingers_at_rest(VrGrips.fingers(mag_pose, "left"))
			hand_magazine.global_transform = left_hand.rest_global() * VrGrips.hand(mag_pose).affine_inverse()
		else:
			var palm: Vector3 = (left_hand.palm_in_controller if left_hand != null else Vector3.ZERO) * world_scale
			hand_magazine.global_transform = left.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), palm) * Transform3D(Basis.IDENTITY, -(settings.well as Vector3))
		# Push it into the well.
		var in_gun := gun.global_transform.affine_inverse() * hand
		if seated == null and in_gun.distance_to(settings.well) < SEAT_DISTANCE:
			seated = hand_magazine
			seated_rounds = hand_rounds
			hand_magazine = null
			hand_rounds = 0
			seated.get_parent().remove_child(seated)
			gun.add_child(seated)
			seated.transform = Transform3D.IDENTITY
			# Launchers (settings "chambers_on_seat"): seating a loaded tube/missile chambers it.
			if settings.get("chambers_on_seat", false) and not chambered and seated_rounds > 0:
				seated_rounds -= 1
				chambered = true
				slide_locked = false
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
	var key: String = settings.get("grips", "")
	var primary := VrGrips.pose(key, "primary")
	if not primary.is_empty():
		# The index finger follows the trigger: from the main grip to the trigger pulled pose.
		var pulled := VrGrips.pose(key, "trigger")
		var fingers := VrGrips.blend(primary, pulled, "right", right.get_float(&"trigger")) if not pulled.is_empty() else VrGrips.fingers(primary, "right")
		right_hand.hold_fingers(gun.global_transform * VrGrips.hand(primary), fingers)
	else:
		var primary_anim: String = settings.get("primary_anim", "")
		if settings.has("trigger_anim") and right.get_float(&"trigger") > 0.6: primary_anim = settings.trigger_anim
		right_hand.hold_pose(gun.global_transform * (settings.primary_pose as Transform3D), VrGuns.pose_animation(weapon, primary_anim))
	if support:
		var secondary := VrGrips.pose(key, "secondary")
		if not secondary.is_empty():
			left_hand.hold_fingers(gun.global_transform * VrGrips.hand(secondary), VrGrips.fingers(secondary, "left"))
		else:
			left_hand.hold_pose(gun.global_transform * (settings.secondary_pose as Transform3D), VrGuns.pose_animation(weapon, settings.get("secondary_anim", "")))
	elif racking:
		# The hand rides the slide / charging handle back (along the gun's Z).
		var slide := VrGrips.pose(key, "slide")
		if not slide.is_empty():
			left_hand.hold_fingers(gun.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, slide_back)) * VrGrips.hand(slide), VrGrips.fingers(slide, "left"))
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
	# The native magazine starts as the game loaded it; mirror it.
	_sync()

func _drop_gun() -> void:
	if gun != null: gun.queue_free()
	if pouch != null: pouch.queue_free()
	if hand_magazine != null: hand_magazine.queue_free()
	gun = null
	pouch = null
	hand_magazine = null
	hand_rounds = 0
	seated = null
	support = false
	racking = false

func _place_gun(delta: float) -> void:
	var frame := right.global_transform * VrGuns.gun_in_hand(weapon)
	if support and settings.get("two_handed", false):
		# Two hands: aim from the right hand's grip towards the left hand on the handguard.
		var grip := right.global_transform.origin
		var target := _left_palm()
		if (target - grip).length() > 0.05:
			# nxr GetTwoHandXform: look from the primary grip towards the secondary hand, with the
			# two controllers' combined up vector.
			var up := (right.global_transform.basis.y + left.global_transform.basis.y).normalized()
			frame = Transform3D(Basis.looking_at((target - grip).normalized(), up), frame.origin)
	recoil = move_toward(recoil, 0.0, delta * 6.0)
	var kick := Transform3D(Basis(Vector3.RIGHT, recoil * deg_to_rad(float(settings.get("recoil_rise", 7.0)))), Vector3(0, 0, recoil * float(settings.get("recoil_kick", 0.025))))
	# Scaled with the world (XROrigin world scale), like the hands.
	gun.global_transform = (frame * kick).scaled_local(Vector3.ONE * world_scale)
	if parts.get("slide") != null:
		(parts.slide as Node3D).transform = (parts.slide_rest as Transform3D).translated((parts.slide_axis as Vector3) * slide_back)

func _update_rack(hand: Vector3) -> void:
	var travel: float = settings.get("slide_travel", 0.04)
	var pulled := clampf((gun.global_transform.affine_inverse() * hand).z - rack_start, 0.0, travel)
	slide_back = pulled
	if pulled >= travel * RACK_THRESHOLD: rack_armed = true
	# Let the slide go forward again past the start: chamber a round.
	if rack_armed and pulled < travel * 0.2: _finish_rack()

func _finish_rack() -> void:
	racking = false
	if not rack_armed: return
	rack_armed = false
	slide_locked = false
	if seated != null and seated_rounds > 0 and not chambered:
		seated_rounds -= 1
		chambered = true
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.7, 0.08, 0.0)
	_sync()

func _eject(now: float) -> void:
	var dropped := seated
	var rounds := seated_rounds
	seated = null
	seated_rounds = 0
	var at := dropped.global_transform
	dropped.get_parent().remove_child(dropped)
	add_child(dropped)
	dropped.global_transform = at
	_to_floor(dropped, rounds, now)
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
		var point: Vector3 = node.global_transform * (settings.get("well", Vector3.ZERO) as Vector3)
		if point.distance_to(hand) < REACH * 1.5: return index
	return -1

func _near_support(hand: Vector3) -> bool:
	return gun != null and (gun.global_transform * (settings.support as Vector3)).distance_to(hand) < SUPPORT_REACH

func _near_slide(hand: Vector3) -> bool:
	# Guns without a slide / charging handle (launchers) have nothing to rack.
	return gun != null and settings.has("slide_grab") and (gun.global_transform * (settings.slide_grab as Vector3)).distance_to(hand) < REACH

func _near_pouch(hand: Vector3) -> bool:
	return pouch != null and (_pouch_transform() * (settings.well as Vector3)).distance_to(hand) < REACH * 1.4

## Magazine pouch at the front of the belt (the hips hold the item and weapon holsters).
func _pouch_transform() -> Transform3D:
	var local := head.transform
	var forward := -local.basis.z
	forward.y = 0
	forward = forward.normalized() if forward.length_squared() > 1e-4 else Vector3.FORWARD
	var position := Vector3(local.origin.x, maxf(local.origin.y * 0.55, 0.3), local.origin.z) + forward * 0.1
	var parent := get_parent_node_3d()
	var pose := Transform3D(Basis.looking_at(forward, Vector3.UP), position) * Transform3D(Basis.IDENTITY, -(settings.get("well", Vector3.ZERO) as Vector3) + Vector3(0, 0.12, 0))
	return parent.global_transform * pose if parent != null else pose

## Visible shot: a muzzle flash and a tracer streak flying along the barrel.
func _fire_tracer() -> void:
	if tracer_mesh == null:
		tracer_mesh = BoxMesh.new()
		tracer_mesh.size = Vector3(0.012, 0.012, 1.2)
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color(1.0, 0.85, 0.45)
		tracer_mesh.material = glow
		flash_mesh = SphereMesh.new()
		flash_mesh.radius = 0.05
		flash_mesh.height = 0.1
		flash_mesh.material = glow
	var now := Time.get_ticks_usec() / 1000000.0
	var start := muzzle()
	var tracer := MeshInstance3D.new()
	tracer.mesh = tracer_mesh
	tracer.layers = layer
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tracer)
	tracer.global_transform = start.translated_local(Vector3(0, 0, -0.6))
	tracer.set_meta("born", now)
	tracer.set_meta("start", start)
	tracers.append(tracer)
	var flash := MeshInstance3D.new()
	flash.mesh = flash_mesh
	flash.layers = layer
	add_child(flash)
	flash.global_transform = start
	flash.set_meta("born", now)
	flash.set_meta("flash", true)
	tracers.append(flash)

func _update_tracers(now: float) -> void:
	for tracer in tracers.duplicate():
		var age: float = now - float(tracer.get_meta("born"))
		var limit: float = 0.04 if tracer.get_meta("flash", false) else TRACER_LIFE
		if age > limit:
			tracers.erase(tracer)
			tracer.queue_free()
			continue
		if not tracer.get_meta("flash", false):
			var start: Transform3D = tracer.get_meta("start")
			tracer.global_transform = start.translated_local(Vector3(0, 0, -0.6 - age * TRACER_SPEED))
