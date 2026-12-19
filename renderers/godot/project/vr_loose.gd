extends Node3D
## Loose copies (Alisson 2026-12-19: "let the player throw or drop items; the item still goes
## to its holster when let go, and only leaves the floor when I take it from the backpack or
## the holster, so I can catch things in the air and throw them without losing them").
##
## Letting go of an object in the air puts it away as before (vr_inventory.gd _release: a free
## hip slot, else the backpack); a copy of it is thrown from the hand with the hand's speed and
## spin, falls and lies on the floor. Gripping the copy (in the air or on the floor) takes the
## object back into that hand. Taking the object from its slot or the backpack, or the object
## leaving the inventory (used up), makes the copy go. A new stage clears them all.
##
## The copies live in the world (scene_view, like the dropped magazines of vr_firearm.gd) and
## fall to the floor under the player's feet at the moment they were let go (the XROrigin).

## Gravity (real metres / s², scaled with the world).
const GRAVITY := 9.8
## Of the speed into the floor, what is left after a bounce; along the floor, after a hit.
const BOUNCE := 0.3
const SLIDE := 0.6
## Spin kept after a bounce.
const SPIN_KEPT := 0.5
## Below this speed (m/s, real) on the floor the copy lies still.
const REST_SPEED := 0.25
## A throw is never faster than this (m/s, real): tracking glitches give huge speeds.
const MAX_SPEED := 12.0
const MAX_SPIN := 25.0
## The hand takes a copy within this distance of its touch point (real metres) of the copy's
## centre or its box.
const REACH := 0.12

## Each copy: {side, id, node, velocity (global), spin (global axis * rad/s), floor (point),
## up, resting, box (the meshes' box in the node's frame)}.
var copies: Array = []
var stage := ""

## A copy of `view` (already built and placed at `at`, global, scale included) for the object
## (side, id): replaces the one the object had.
func drop(object_side: int, id: int, view: Node3D, at: Transform3D, velocity: Vector3, spin: Vector3, floor_point: Vector3, up: Vector3, parent: Node3D) -> void:
	remove(object_side, id)
	if view == null: return
	if view.get_parent() != null: view.get_parent().remove_child(view)
	(parent if parent != null else self).add_child(view)
	view.global_transform = at
	view.name = "Loose_%d_%d" % [object_side, id]
	if velocity.length() > MAX_SPEED: velocity = velocity.normalized() * MAX_SPEED
	if spin.length() > MAX_SPIN: spin = spin.normalized() * MAX_SPIN
	var normal := up.normalized() if up.length() > 1e-6 else Vector3.UP
	copies.append({"side": object_side, "id": id, "node": view, "velocity": velocity, "spin": spin,
		"floor": floor_point, "up": normal, "resting": false, "box": _box(view)})

func has(object_side: int, id: int) -> bool:
	return _find(object_side, id) >= 0

func remove(object_side: int, id: int) -> void:
	var index := _find(object_side, id)
	if index < 0: return
	var node: Node3D = copies[index].node
	if is_instance_valid(node): node.queue_free()
	copies.remove_at(index)

func clear() -> void:
	for copy in copies:
		if is_instance_valid(copy.node): (copy.node as Node3D).queue_free()
	copies.clear()

## Copies of objects `keep` (Callable(side, id) -> bool) no longer allows go; a new stage
## (scene_stage) clears them all.
func prune(keep: Callable, stage_now: String) -> void:
	if stage_now != stage:
		if not stage.is_empty(): clear()
		stage = stage_now
	for copy in copies.duplicate():
		if not is_instance_valid(copy.node) or not bool(keep.call(int(copy.side), int(copy.id))):
			remove(int(copy.side), int(copy.id))

## The copy the hand at `point` (global) reaches, nearest first: {side, id} or {}.
func reached(point: Vector3, world_scale: float) -> Dictionary:
	var best := {}
	var best_distance := INF
	for copy in copies:
		var node: Node3D = copy.node
		if not is_instance_valid(node): continue
		var distance := _distance(node, point)
		if distance < REACH * world_scale and distance < best_distance:
			best_distance = distance
			best = {"side": copy.side, "id": copy.id}
	return best

func update(delta: float, world_scale: float) -> void:
	if delta <= 0.0: return
	for copy in copies:
		var node: Node3D = copy.node
		if not is_instance_valid(node) or bool(copy.resting): continue
		var up: Vector3 = copy.up
		var velocity: Vector3 = copy.velocity
		var spin: Vector3 = copy.spin
		velocity -= up * GRAVITY * world_scale * delta
		var at := node.global_transform
		at.origin += velocity * delta
		if spin.length() > 1e-4:
			at.basis = Basis(spin.normalized(), spin.length() * delta) * at.basis
		# The floor: the lowest corner of the box stays on it.
		var box: AABB = copy.box
		var height := _bottom(box, at, copy.floor, up)
		if height < 0.0:
			at.origin -= up * height
			var into := velocity.dot(up)
			if into < 0.0:
				var along := velocity - up * into
				velocity = along * SLIDE - up * into * BOUNCE
				spin *= SPIN_KEPT
			if velocity.length() < REST_SPEED * world_scale:
				# Lies flat on its widest side (its thinnest extent stands up), on the floor.
				at.basis = _lying(at.basis, up, box)
				at.origin -= up * _bottom(box, at, copy.floor, up)
				velocity = Vector3.ZERO
				spin = Vector3.ZERO
				copy.resting = true
		node.global_transform = at
		copy.velocity = velocity
		copy.spin = spin

func _find(object_side: int, id: int) -> int:
	for index in copies.size():
		if int(copies[index].side) == object_side and int(copies[index].id) == id: return index
	return -1

## The meshes' box in the node's own frame (unscaled by the node itself).
static func _box(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		if instance.mesh == null: continue
		var chain := Transform3D.IDENTITY
		var current: Node = instance
		while current != null and current != node:
			chain = (current as Node3D).transform * chain
			current = current.get_parent()
		var part := chain * instance.mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	if first: box = AABB(Vector3(-0.03, -0.03, -0.03), Vector3(0.06, 0.06, 0.06))
	return box

## Height above the floor of the box's lowest corner, with the node at `at` (global).
static func _bottom(box: AABB, at: Transform3D, floor_point: Vector3, up: Vector3) -> float:
	var lowest := INF
	for corner in 8:
		lowest = minf(lowest, (at * box.get_endpoint(corner) - floor_point).dot(up))
	return lowest

## The basis turned the least way so that the box's thinnest axis (scale included) lies along
## `up`, pointing the way it already pointed.
static func _lying(basis: Basis, up: Vector3, box: AABB) -> Basis:
	var axes := [basis.x, basis.y, basis.z]
	var thinnest := 0
	for index in 3:
		if (axes[index] as Vector3).length() * box.size[index] < (axes[thinnest] as Vector3).length() * box.size[thinnest]: thinnest = index
	var unit := (axes[thinnest] as Vector3).normalized()
	if unit.dot(up) < 0.0: unit = -unit
	if unit.cross(up).length() < 1e-5: return basis
	return Basis(Quaternion(unit, up)) * basis

## Distance from `point` (global) to the copy: 0 inside its box.
static func _distance(node: Node3D, point: Vector3) -> float:
	var box := _box(node)
	var local := node.global_transform.affine_inverse() * point
	var nearest := local.clamp(box.position, box.end)
	return (node.global_transform * nearest).distance_to(point)
