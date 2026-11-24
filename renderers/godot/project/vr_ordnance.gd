extends Node3D
## VR grenades, C4 and claymores, handled like the real things (models: assets/vr_models).
##
##  - Grenades (frag, stun, chaff): held in the right hand. The left hand grabs the ring and
##    pulls the pin out; only then does the hand "hold the spoon" (Square held, the game
##    readies the throw). Opening the right hand lets the spoon fly and throws (Square
##    released). Without pulling the pin nothing happens.
##  - C4: the block is held in the right hand, the trigger sets it (Square). The remote sits in
##    the free left hand: flip the cover and press with the left trigger (Circle) to detonate.
##  - Claymore: legs fold while carried, the trigger plants it (Square).
##
## The game itself still places, throws and detonates; this only drives its buttons.

const VrGrips = preload("res://vr_grips.gd")
const PAD_CIRCLE := 1 << 5
const PAD_SQUARE := 1 << 7
const GRENADE := "grenade"
const C4 := "c4"
const CLAYMORE := "claymore"
const MODELS := {
	2: {"kind": GRENADE, "file": "vr_grenade_frag"},
	7: {"kind": GRENADE, "file": "vr_grenade_stun"},
	8: {"kind": GRENADE, "file": "vr_grenade_chaff"},
	6: {"kind": C4, "file": "vr_c4"},
	5: {"kind": CLAYMORE, "file": "vr_claymore"},
}
const RING_REACH := 0.07
const PIN_PULL := 0.05
const PULSE := 0.12

var layer := 1
var left: XRController3D
var right: XRController3D
var left_hand: Node3D
var right_hand: Node3D
var world_scale := 1.0

var weapon := -1
var held := false
var model: Node3D
var parts: Dictionary = {}
## Grenade state: "safe" (pin in), "pulling", "armed" (pin out, spoon held), "thrown".
var state := "safe"
var pull_start := Vector3.ZERO
var square_until := 0.0
var circle_until := 0.0
var remote: Node3D
var remote_cover_open := false
var flying: Array = []
var left_grip_was := false
var left_trigger_was := false
var right_trigger_was := false
var _materials: Dictionary = {}

static func has_model(id: int) -> bool:
	return MODELS.has(id)

func setup(vr_layer: int, left_controller: XRController3D, right_controller: XRController3D, left_glove: Node3D = null, right_glove: Node3D = null) -> void:
	layer = vr_layer
	left = left_controller
	right = right_controller
	left_hand = left_glove
	right_hand = right_glove

## Called every frame. active: gameplay and the right hand holds the equipped weapon.
## left_free: the left hand holds nothing (the C4 remote goes there).
func update(active: bool, native_weapon: int, left_free: bool, now: float, delta: float) -> void:
	_update_flying(delta)
	if native_weapon != weapon:
		_clear()
		weapon = native_weapon
		state = "safe"
	held = active and MODELS.has(weapon) and right != null and right.get_has_tracking_data()
	if not held:
		# Opening the hand with the pin out throws: the spoon flies off.
		if state == "armed" and model != null: _release_spoon()
		if model != null: model.visible = false
		if remote != null: remote.visible = false
		left_grip_was = false
		return
	if state == "thrown": state = "safe"
	if model == null: _build()
	if model == null: return
	model.visible = true
	var grip := VrGrips.pose(_grips_key(), "right")
	if not grip.is_empty() and right_hand != null:
		# vr_grips.json: the glove stays on the controller and the charge sits in it.
		right_hand.hold_fingers_at_rest(VrGrips.fingers(grip, "right"))
		model.global_transform = right_hand.rest_global() * VrGrips.hand(grip).affine_inverse()
	else:
		model.global_transform = _in_palm(right, right_hand) * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), Vector3.ZERO) * _hold_offset()
	match MODELS[weapon].kind:
		GRENADE: _update_grenade(now)
		C4: _update_c4(left_free, now)
		CLAYMORE: _update_claymore(now)

## Replace the hand's Square (and add Circle) while an ordnance weapon is held.
func filter(bits: int, now: float) -> int:
	if not held: return bits
	bits &= ~PAD_SQUARE
	var kind: String = MODELS[weapon].kind
	if kind == GRENADE and state == "armed": bits |= PAD_SQUARE
	if kind != GRENADE and now < square_until: bits |= PAD_SQUARE
	if now < circle_until: bits |= PAD_CIRCLE
	return bits

## True while the left hand is busy with the pin or the remote (other grabs keep off).
func claims(side: String) -> bool:
	if not held or side != "left": return false
	return state == "pulling" or (remote != null and remote.visible)

func _update_grenade(now: float) -> void:
	var left_grip := left.get_float(&"grip") > 0.6
	var pressed := left_grip and not left_grip_was
	left_grip_was = left_grip
	var pin: Node3D = parts.get("Pin")
	var hand := _palm(left, left_hand)
	if state == "safe" and pressed and pin != null and hand.distance_to(_marker_world("RingGrab")) < RING_REACH * world_scale:
		state = "pulling"
		pull_start = hand
	if state == "pulling":
		if not left_grip:
			state = "safe"
			pin.transform = parts.pin_rest
		else:
			var pulled := hand.distance_to(pull_start)
			# The pin slides out along its own axis as the hand pulls away.
			pin.transform = (parts.pin_rest as Transform3D).translated(Vector3(minf(pulled / world_scale, PIN_PULL), 0, 0))
			# The left glove pinches the ring and follows the pin (vr_grips.json "pin").
			var pin_grip := VrGrips.pose(_grips_key(), "pin")
			if not pin_grip.is_empty() and left_hand != null:
				var travel := (pin.get_parent() as Node3D).global_transform * pin.transform * (parts.pin_rest as Transform3D).affine_inverse() * (pin.get_parent() as Node3D).global_transform.affine_inverse()
				left_hand.hold_fingers(travel * model.global_transform * VrGrips.hand(pin_grip), VrGrips.fingers(pin_grip, "left"))
			if pulled > PIN_PULL * world_scale:
				state = "armed"
				_fly(pin, (hand - pull_start).normalized() * 0.5)
				parts.erase("Pin")
				left.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
				right.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)

func _release_spoon() -> void:
	var spoon: Node3D = parts.get("Spoon")
	if spoon != null:
		_fly(spoon, model.global_transform.basis.y.normalized() * 1.5)
		parts.erase("Spoon")
	state = "thrown"
	# A new grenade is drawn next time: rebuild the model with pin and spoon.
	model.queue_free()
	model = null

func _update_c4(left_free: bool, now: float) -> void:
	var trigger := right.get_float(&"trigger") > 0.6
	if trigger and not right_trigger_was:
		square_until = now + PULSE
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	right_trigger_was = trigger
	if remote == null: return
	remote.visible = left_free
	if not left_free: return
	var remote_grip := VrGrips.pose(_grips_key(), "remote")
	if not remote_grip.is_empty() and left_hand != null:
		# vr_grips.json "remote" is in the charge's model frame; the remote node is the Remote
		# part's frame inside it.
		left_hand.hold_fingers_at_rest(VrGrips.fingers(remote_grip, "left"))
		remote.global_transform = left_hand.rest_global() * VrGrips.hand(remote_grip).affine_inverse() * (parts.remote_at as Transform3D)
	else:
		remote.global_transform = _in_palm(left, left_hand) * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), Vector3.ZERO) * (parts.remote_offset as Transform3D)
	var left_trigger := left.get_float(&"trigger") > 0.6
	if left_trigger and not left_trigger_was:
		if not remote_cover_open:
			# First press flips the safety cover, the second one fires.
			remote_cover_open = true
		else:
			circle_until = now + PULSE
			left.trigger_haptic_pulse(&"haptic", 0.0, 0.8, 0.08, 0.0)
	left_trigger_was = left_trigger
	var cover: Node3D = parts.get("RemoteCover")
	if cover != null: cover.transform = (parts.cover_rest as Transform3D) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-110.0) if remote_cover_open else 0.0), Vector3.ZERO)
	var button: Node3D = parts.get("RemoteButton")
	if button != null: button.transform = (parts.button_rest as Transform3D).translated(Vector3(0, -0.003 if now < circle_until else 0.0, 0))

func _update_claymore(now: float) -> void:
	var trigger := right.get_float(&"trigger") > 0.6
	if trigger and not right_trigger_was:
		square_until = now + PULSE
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	right_trigger_was = trigger
	# Legs folded flat while carried.
	for name in ["LegLeft", "LegRight"]:
		var leg: Node3D = parts.get(name)
		if leg != null: leg.transform = (parts[name + "_rest"] as Transform3D) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(80.0)), Vector3.ZERO)

## vr_grips.json entry of the held charge.
func _grips_key() -> String:
	return "ordnance/" + String(MODELS[weapon].file).trim_prefix("vr_") if MODELS.has(weapon) else ""

## How each kind sits in the palm (model frame: Godot, fuze / top along +Y).
func _hold_offset() -> Transform3D:
	match MODELS[weapon].kind:
		GRENADE: return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)), Vector3(0, -0.01, 0))
		C4: return Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(0, -0.02, 0))
		_: return Transform3D(Basis.IDENTITY, Vector3(0, -0.06, 0.0))

func _build() -> void:
	var file: String = MODELS[weapon].file
	var document := GLTFDocument.new()
	var state_gltf := GLTFState.new()
	if document.append_from_file("res://vr_models/weapons/%s.glb" % file, state_gltf) != OK: return
	model = document.generate_scene(state_gltf) as Node3D
	if model == null: return
	var material := _material(file)
	parts = {}
	for node in model.find_children("*", "Node3D", true, false):
		parts[String(node.name)] = node
		if node is MeshInstance3D:
			node.material_override = material
			node.layers = layer
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for name in ["Pin", "RemoteCover", "RemoteButton", "LegLeft", "LegRight"]:
		if parts.has(name): parts[name + "_rest"] = (parts[name] as Node3D).transform
	if parts.has("Pin"): parts["pin_rest"] = parts.Pin_rest
	if parts.has("RemoteCover"): parts["cover_rest"] = parts.RemoteCover_rest
	if parts.has("RemoteButton"): parts["button_rest"] = parts.RemoteButton_rest
	add_child(model)
	# The C4 remote is its own object, carried by the left hand.
	if parts.has("Remote"):
		var remote_node: Node3D = parts.Remote
		var at := remote_node.transform
		# The Remote part in the model frame (its parents included).
		var remote_at := Transform3D.IDENTITY
		var current: Node = remote_node.get_parent()
		while current != null and current != model:
			remote_at = (current as Node3D).transform * remote_at
			current = current.get_parent()
		parts["remote_at"] = remote_at * at
		remote = Node3D.new()
		remote.name = "C4Remote"
		add_child(remote)
		for name in ["Remote", "RemoteButton", "RemoteCover"]:
			var node: Node3D = parts[name]
			var local := at.affine_inverse() * node.transform
			node.get_parent().remove_child(node)
			remote.add_child(node)
			node.transform = local
			parts[name + "_rest"] = local
		parts["cover_rest"] = parts.RemoteCover_rest
		parts["button_rest"] = parts.RemoteButton_rest
		parts["remote_offset"] = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60.0)), Vector3(0, 0, 0))
		remote_cover_open = false
		remote.visible = false

## Static display copy of an ordnance model (backpack thumbnails, holster), remote included.
func display(id: int, view_layer: int) -> Node3D:
	if not MODELS.has(id): return null
	var file: String = MODELS[id].file
	var document := GLTFDocument.new()
	var state_gltf := GLTFState.new()
	if document.append_from_file("res://vr_models/weapons/%s.glb" % file, state_gltf) != OK: return null
	var copy := document.generate_scene(state_gltf) as Node3D
	if copy == null: return null
	var material := _material(file)
	for mesh in copy.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.layers = view_layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return copy

func _clear() -> void:
	if model != null: model.queue_free()
	if remote != null: remote.queue_free()
	model = null
	remote = null
	parts = {}
	remote_cover_open = false

## Loose parts (pin, spoon) fall away and disappear.
func _fly(node: Node3D, velocity: Vector3) -> void:
	var at := node.global_transform
	node.get_parent().remove_child(node)
	add_child(node)
	node.global_transform = at
	flying.append({"node": node, "velocity": velocity, "life": 2.0})

func _update_flying(delta: float) -> void:
	for item in flying.duplicate():
		item.velocity += Vector3.DOWN * 9.8 * world_scale * delta
		(item.node as Node3D).global_position += item.velocity * delta
		(item.node as Node3D).rotate_object_local(Vector3.RIGHT, delta * 12.0)
		item.life -= delta
		if item.life <= 0.0:
			(item.node as Node3D).queue_free()
			flying.erase(item)

func _marker_world(name: String) -> Vector3:
	var node: Node3D = parts.get(name)
	return node.global_position if node != null else Vector3.INF

func _palm(controller: XRController3D, glove: Node3D) -> Vector3:
	var palm: Vector3 = glove.palm_in_controller if glove != null else Vector3.ZERO
	return controller.global_transform * (palm * world_scale)

func _in_palm(controller: XRController3D, glove: Node3D) -> Transform3D:
	return Transform3D(controller.global_transform.basis, _palm(controller, glove))

func _material(file: String) -> StandardMaterial3D:
	if _materials.has(file): return _materials[file]
	var material := StandardMaterial3D.new()
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.albedo_texture = _texture("res://vr_models/weapons/%s_albedo.png" % file)
	material.roughness_texture = _texture("res://vr_models/weapons/%s_roughness.png" % file)
	material.roughness = 1.0
	material.metallic_texture = _texture("res://vr_models/weapons/%s_metallic.png" % file)
	material.metallic = 1.0
	_materials[file] = material
	return material

static func _texture(path: String) -> Texture2D:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null: return null
	return ImageTexture.create_from_image(image)
