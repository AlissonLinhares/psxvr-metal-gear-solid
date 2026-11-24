extends RefCounted
## Moving parts of the VR missile launchers (Nikita, Stinger): the missile the hand pushes along
## the tube, the launch with its back blast, and the launcher's own parts (breech, monitor,
## joystick, uncage bar). vr_firearm.gd owns one and calls it every frame.
##
## Settings (vr_guns.gd "rail"): "out" = which way along the gun's Z the missile comes out
## (+1 rear, -1 muzzle), "length" = travel until it is clear of the tube, "rear" = back blast.

const VrGrips = preload("res://vr_grips.gd")
## The hand meets the rail this far outside the tube mouth, this far off its axis.
const REACH_OUT := 0.28
const REACH_IN := 0.06
const REACH_SIDE := 0.11
const LEAVE_OUT := 0.36
const LEAVE_SIDE := 0.2
## Once the hand is at the mouth the missile runs home by itself.
const HOME_SPEED := 1.6
const UNLOAD_SPEED := 2.0
const LAUNCH_ACCELERATION := 160.0
const LAUNCH_LENGTH := 1.1
const BLAST_LIFE := 0.7
const BLAST_PUFFS := 14
const PART_SPEED := 4.0

static var _puff_mesh: QuadMesh
static var _puff_texture: GradientTexture2D

var firearm
## Hand missile on the rail: its distance out of the seated place, and that minus the hand's.
var railed := false
var out := 0.0
var hand_offset := 0.0
var homing := false
var unloading := false
var launched: Array = []
var puffs: Array = []
var breech := 0.0
var monitor := 0.0

func _init(owner) -> void:
	firearm = owner

func reset() -> void:
	railed = false
	homing = false
	unloading = false
	out = 0.0
	breech = 0.0
	monitor = 0.0
	for item in launched:
		if is_instance_valid(item.node): item.node.queue_free()
	launched.clear()

func _rail() -> Dictionary:
	return firearm.settings.get("rail", {})

## Missile in the left hand: true while it runs on the rail (the caller then leaves it alone).
func guide(hand: Vector3) -> bool:
	var way: float = _rail().out
	var well: Vector3 = firearm.settings.well
	var palm: Vector3 = firearm.gun.global_transform.affine_inverse() * hand
	var along := way * (palm.z - well.z)
	var side := Vector2(palm.x - well.x, palm.y - well.y).length()
	if not railed:
		if firearm.seated != null or along > REACH_OUT or along < -REACH_IN or side > REACH_SIDE: return false
		railed = true
		# The missile keeps its place in the palm along the tube.
		var held_at: Vector3 = (firearm.hand_magazine as Node3D).global_transform.affine_inverse() * hand
		hand_offset = maxf(way * (well.z - held_at.z), 0.05)
		firearm.left.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.03, 0.0)
	elif along > LEAVE_OUT or side > LEAVE_SIDE:
		railed = false
		return false
	out = clampf(hand_offset + along, 0.0, float(_rail().length))
	if along <= 0.005:
		# Hand at the mouth: the push sends the missile home.
		railed = false
		homing = true
		firearm.seat_missile()
		_place_seated()
		return true
	var place := Transform3D(Basis.IDENTITY, Vector3(0, 0, way * out))
	firearm.hand_magazine.global_transform = firearm.gun.global_transform * place
	var pose := VrGrips.pose(firearm.settings.get("grips", ""), "magazine")
	if firearm.left_hand != null and not pose.is_empty():
		firearm.left_hand.hold_fingers(firearm.gun.global_transform * place * VrGrips.hand(pose), VrGrips.fingers(pose, "left"))
	return true

func _place_seated() -> void:
	firearm.seated.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, float(_rail().out) * out))

## B: the missile slides out of the tube, then falls.
func unload() -> void:
	homing = false
	unloading = true

## The shot: the missile leaves through the muzzle and the rear blows.
func launch(node: Node3D) -> void:
	launched.append({"node": node, "speed": 0.0, "way": 0.0})
	_blast()

func update(now: float, delta: float) -> void:
	if firearm.seated == null:
		homing = false
		unloading = false
	if homing:
		out = move_toward(out, 0.0, HOME_SPEED * delta)
		_place_seated()
		if out <= 0.0:
			homing = false
			firearm.missile_home()
	elif unloading:
		out = move_toward(out, float(_rail().length), UNLOAD_SPEED * delta)
		_place_seated()
		if out >= float(_rail().length):
			unloading = false
			out = 0.0
			firearm.drop_seated(now)
	for item in launched.duplicate():
		item.speed += LAUNCH_ACCELERATION * delta
		item.way += item.speed * delta
		if item.way <= LAUNCH_LENGTH and is_instance_valid(item.node):
			item.node.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, -item.way))
			continue
		launched.erase(item)
		if is_instance_valid(item.node): item.node.queue_free()
	_update_parts(delta)

func _update_parts(delta: float) -> void:
	var moving: Dictionary = firearm.parts.get("moving", {})
	var rests: Dictionary = firearm.parts.get("rests", {})
	var axes: Dictionary = firearm.parts.get("axes", {})
	if moving.has("breech"):
		# Open while a missile goes in or out of the rear, and as one is brought near.
		var open := railed or homing or unloading
		if not open and firearm.hand_magazine != null and firearm.seated == null:
			var rear: Vector3 = firearm.gun.global_transform * (firearm.settings.well as Vector3)
			open = rear.distance_to(firearm._left_palm()) < 0.45 * float(firearm.world_scale)
		breech = move_toward(breech, 1.0 if open else 0.0, delta * PART_SPEED)
		firearm._turn(moving.breech, rests.breech, axes.breech.up, smoothstep(0.0, 1.0, breech) * 115.0)
	if moving.has("monitor"):
		# Folded against the tube when drawn, then swings out to the shooter.
		monitor = move_toward(monitor, 1.0, delta * 1.6)
		firearm._turn(moving.monitor, rests.monitor, axes.monitor.up, (1.0 - smoothstep(0.0, 1.0, monitor)) * -75.0)
	if moving.has("joystick"):
		var stick: Vector2 = firearm.left.get_vector2(&"primary") if firearm.support else Vector2.ZERO
		var back: Vector3 = (axes.joystick.back as Vector3).normalized()
		# It points right: up and down follow the stick, right leans it forward.
		var lean := Basis(back, deg_to_rad(stick.y * 20.0)) * Basis(axes.joystick.up, deg_to_rad(stick.x * 20.0))
		var rest: Transform3D = rests.joystick
		moving.joystick.transform = Transform3D(lean * rest.basis, rest.origin)
	if moving.has("uncage"):
		# Uncage bar: pressed in as the finger starts the pull.
		var pressed := clampf(float(firearm.trigger_pull) * 2.0, 0.0, 1.0)
		moving.uncage.transform = (rests.uncage as Transform3D).translated((axes.uncage.right as Vector3) * -0.0035 * pressed)

## Flame and smoke thrown back from the rear of the tube.
func _blast() -> void:
	var frame: Transform3D = firearm.gun.global_transform
	var size := frame.basis.get_scale().x
	var back := frame.basis.z.normalized()
	var rear: Vector3 = frame * (_rail().rear as Vector3)
	if _puff_mesh == null:
		_puff_mesh = QuadMesh.new()
		_puff_texture = GradientTexture2D.new()
		_puff_texture.width = 64
		_puff_texture.height = 64
		_puff_texture.fill = GradientTexture2D.FILL_RADIAL
		_puff_texture.fill_from = Vector2(0.5, 0.5)
		_puff_texture.fill_to = Vector2(1.0, 0.5)
		_puff_texture.gradient = Gradient.new()
		_puff_texture.gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		_puff_texture.gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	var home: Node3D = firearm.world_parent if firearm.world_parent != null else firearm
	for index in BLAST_PUFFS:
		var flame := index < 3
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_texture = _puff_texture
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.billboard_keep_scale = true
		material.albedo_color = Color(1.0, 0.72, 0.32, 0.8) if flame else Color(0.72, 0.71, 0.68, 0.6)
		var node := MeshInstance3D.new()
		node.mesh = _puff_mesh
		node.material_override = material
		node.layers = firearm.layer
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		home.add_child(node)
		node.global_position = rear
		node.scale = Vector3.ONE * 0.02
		var spread := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (0.15 if flame else 0.45)
		var speed := randf_range(4.0, 6.5) if flame else randf_range(1.2, 4.0)
		puffs.append({"node": node, "age": 0.0, "life": 0.12 if flame else BLAST_LIFE * randf_range(0.7, 1.0),
			"velocity": (back * speed + spread) * size, "alpha": material.albedo_color.a,
			"from": (0.16 if flame else 0.14) * size, "to": (0.4 if flame else 0.8) * size})

func update_puffs(delta: float) -> void:
	for puff in puffs.duplicate():
		puff.age += delta
		var part: float = puff.age / puff.life
		if part >= 1.0 or not is_instance_valid(puff.node):
			puffs.erase(puff)
			if is_instance_valid(puff.node): puff.node.queue_free()
			continue
		puff.velocity *= exp(-3.0 * delta)
		puff.node.global_position += puff.velocity * delta
		puff.node.scale = Vector3.ONE * lerpf(puff.from, puff.to, sqrt(part))
		var material: StandardMaterial3D = puff.node.material_override
		material.albedo_color.a = float(puff.alpha) * (1.0 - part)
