extends Node3D
## Animated VR hand: the CC0 Godot XR Tools glove covering the fingertips and a baked
## black tactical-glove texture (assets/vr_models/blender/hands, see vr_hands_LICENSE.md).
## Free hands follow the controller's finger sensors like modern VR games (set_tracking): the
## index rests on the trigger and curls with it or points when lifted off, the thumb rests on
## the buttons / stick / thumb rest or lifts (thumbs up), the other three fingers follow the
## grip. Each finger blends between the open ("Grip 5") and closed ("Grip") poses per bone.
## Holding something (hold_pose / hold_fingers) overrides all of this with the grip pose.

# Same layout as godot-nxr: the glove model sits 0.1606 m along the hand node's Z, and the
# hand node rests at nxr's controller offset (set_rest). Poses can snap the hand node onto a
# held object (hold_pose), exactly like nxr's HandPose RemoteTransform3D.
const OFFSET := Vector3(0.0, 0.0, 0.160566)
# nxr_player.tscn: HandRight PhysicsHand. The left hand is its exact mirror image across the
# controller's YZ plane (OpenXR controller poses are mirror-symmetric and our left glove is a
# mirrored mesh), so the palm sits in the same place relative to each real hand.
# FIT moves it from there onto the controller's handle (right hand, metres; mirrored for the
# left): nxr's own offset leaves the glove beside the Touch controller, about 5 cm towards the
# body's middle and low, while the real palm holds it. The hand is the reference: vr_grips.json
# ("rest", "palm", "aim", "hand_collider") has the same offset, so guns, items and the touch ball
# sit in this palm and the hand never moves to them.
const FIT := Vector3(0.047, 0.024, 0.008)
const REST_RIGHT := Transform3D(Basis(Vector3(0.96266, -0.132707, 0.235956), Vector3(0.0989945, 0.983804, 0.149432), Vector3(-0.251965, -0.120494, 0.960206)), Vector3(FIT.x, FIT.y - 0.048, FIT.z))
const REST_LEFT := Transform3D(Basis(Vector3(0.96266, 0.132707, -0.235956), Vector3(-0.0989945, 0.983804, 0.149432), Vector3(0.251965, -0.120494, 0.960206)), Vector3(-FIT.x, FIT.y - 0.048, FIT.z))

# Middle of the Touch controller's handle (controller frame, metres; the same for both hands).
const HANDLE := Vector3(0.0, -0.0301, 0.095)

# Finger curl blend per finger group (0 open .. 1 closed).
enum { FINGER_OTHER, FINGER_INDEX, FINGER_THUMB }
# Index resting on the trigger without pulling it; thumb resting on the controller's face,
# open hand (it closes all the way with the grip).
const INDEX_ON_TRIGGER := 0.3
const THUMB_DOWN_OPEN := 0.55
# Curl speed (full range per second) so touches lift and land smoothly instead of snapping.
const CURL_SPEED := 9.0

var skeleton: Skeleton3D
var bones: Dictionary = {}
var trigger := 0.0
var grip := 0.0
var thumb := 0.0
var rest := Transform3D.IDENTITY
# The empty glove's rest: `rest` turned about the controller's handle until the hand points where the controller does.
# `rest` stays for whatever the hand holds (vr_grips.json is made with it).
var empty_rest := Transform3D.IDENTITY
var posed: Animation
var hand_side := "right"
# XROrigin world scale: the gloves keep their real size when the world is scaled.
var world_scale := 1.0
# Palm centre in the controller frame: interactions (grabs, holsters, magazines) use the
# visible palm, not the controller's aim-pose origin in front of the fingers.
var palm_in_controller := Vector3.ZERO
# Between the index and middle fingertips of the empty hand resting on the controller (controller
# frame, metres): what touches the backpack's items. Fixed, so closing the grip never moves it.
var fingertips_in_controller := Vector3.ZERO
var holding := false
# Grip poses from vr_grips.json (hold_fingers): the finger set on the glove now.
var posed_fingers: Dictionary = {}
# Set by every hold this frame; end_frame() lets go of a hand nobody held (see vr_rig.gd).
var claimed := false
# Stealth camouflage: the gloves fade into the game's see-through cloak (camouflage.gdshader).
const CLOAK_FADE := 0.4
# Nylon of the glove (glove.py TONES fabric), the cloak's base colour.
const GLOVE_TINT := Color(0.18, 0.196, 0.224)
var glove_material: StandardMaterial3D
var cloak_material: ShaderMaterial
var cloak := 0.0
var glove_meshes: Array = []
var legacy_material: StandardMaterial3D

## The rest on the controller at the current world scale (the hand node's local transform): the
## whole offset scales, as the tracked controller does, so the palm stays on the handle.
func rest_local() -> Transform3D:
	return Transform3D(rest.basis, rest.origin * world_scale).scaled_local(Vector3.ONE * world_scale)

## The same for the empty hand.
func empty_rest_local() -> Transform3D:
	return Transform3D(empty_rest.basis, empty_rest.origin * world_scale).scaled_local(Vector3.ONE * world_scale)

## `held` turned about the controller's handle, which stays in the closed hand, so that the hand points
## along the controller.
static func straightened(held: Transform3D, handle: Vector3) -> Transform3D:
	var turn := Basis(Quaternion(held.basis.z.normalized(), Vector3.BACK))
	return Transform3D(turn * held.basis, handle + turn * (held.origin - handle))

## How far FIT puts the glove of `side` from nxr's offset (controller frame, metres).
static func fit(side: String) -> Vector3:
	return Vector3(-FIT.x, FIT.y, FIT.z) if side == "left" else FIT

func load_hand(side: String, layer: int) -> String:
	var path := "res://vr_hand_%s.gltf" % side
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return "Cannot load VR hand model " + path
	var model := document.generate_scene(state) as Node3D
	if model == null:
		return "Cannot build VR hand model " + path
	model.position = OFFSET
	add_child(model)
	hand_side = side
	rest = REST_RIGHT if side == "right" else REST_LEFT
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return "VR hand model has no skeleton: " + path
	skeleton = skeletons[0]
	var palm := skeleton.find_bone("Palm_R" if side == "right" else "Palm_L")
	var palm_point := model.transform * (skeleton.get_bone_global_rest(palm).origin if palm >= 0 else Vector3.ZERO)
	palm_in_controller = rest * palm_point
	empty_rest = straightened(rest, HANDLE)
	transform = empty_rest
	# The glove's own materials when the model has them; the old dark grey otherwise.
	# glove_material is only the cloak's base tint.
	var material := StandardMaterial3D.new()
	material.albedo_color = GLOVE_TINT
	material.roughness = 0.85
	glove_material = material
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = layer
		glove_meshes.append(mesh)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var surfaces: Mesh = (mesh as MeshInstance3D).mesh
		for surface in surfaces.get_surface_count():
			var surface_material := surfaces.surface_get_material(surface) as StandardMaterial3D
			if surface_material == null:
				# A glove model without materials (the old XR Tools glove): the old flat dark grey.
				if legacy_material == null:
					legacy_material = StandardMaterial3D.new()
					legacy_material.albedo_color = Color(0.11, 0.12, 0.12)
					legacy_material.roughness = 0.85
				surfaces.surface_set_material(surface, legacy_material)
				continue
			# The wrist opening's lining disc is seen from both sides.
			if surface_material.resource_name.contains("lining"): surface_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var open := load("res://vr_hand_%s_open.res" % side) as Animation
	var closed := load("res://vr_hand_%s_closed.res" % side) as Animation
	if open == null or closed == null:
		return "Cannot load VR hand poses for " + side
	for track in open.get_track_count():
		if open.track_get_type(track) != Animation.TYPE_ROTATION_3D: continue
		var track_path := open.track_get_path(track)
		var bone := skeleton.find_bone(String(track_path.get_subname(0)))
		var closed_track := closed.find_track(track_path, Animation.TYPE_ROTATION_3D)
		if bone < 0 or closed_track < 0: continue
		var bone_name := skeleton.get_bone_name(bone)
		var finger := FINGER_INDEX if bone_name.begins_with("Index") else FINGER_THUMB if bone_name.begins_with("Thumb") else FINGER_OTHER
		bones[bone] = [open.rotation_track_interpolate(track, 0.0),
			closed.rotation_track_interpolate(closed_track, 0.0), finger]
	trigger = INDEX_ON_TRIGGER
	_apply()
	fingertips_in_controller = _fingertips(model)
	trigger = 0.0
	_apply()
	return ""

## Between the index and middle fingertips as posed now, for a hand resting on the controller.
func _fingertips(model: Node3D) -> Vector3:
	var suffix := "_R" if hand_side == "right" else "_L"
	var index := skeleton.find_bone("Index_Tip" + suffix)
	var middle := skeleton.find_bone("Middle_Tip" + suffix)
	if index < 0 or middle < 0: return palm_in_controller
	return empty_rest * (model.transform * ((skeleton.get_bone_global_pose(index).origin + skeleton.get_bone_global_pose(middle).origin) / 2.0))

## Snap the hand onto an object's hand pose (global transform of nxr's HandPose node) with a
## finger pose animation (nxr poses library). Call every frame while held.
func hold_pose(pose: Transform3D, animation: Animation) -> void:
	global_transform = pose
	claimed = true
	if holding and animation == posed and posed_fingers.is_empty(): return
	holding = true
	posed = animation
	posed_fingers = {}
	skeleton.reset_bone_poses()
	# nxr's poses are authored for the right glove; the left glove just closes its fingers.
	if animation == null or hand_side != "right":
		trigger = 1.0
		grip = 1.0
		thumb = 1.0
		_apply()
		return
	for track in animation.get_track_count():
		var bone := skeleton.find_bone(String(animation.track_get_path(track).get_subname(0)))
		if bone < 0: continue
		match animation.track_get_type(track):
			Animation.TYPE_POSITION_3D: skeleton.set_bone_pose_position(bone, animation.position_track_interpolate(track, 0.0))
			Animation.TYPE_ROTATION_3D: skeleton.set_bone_pose_rotation(bone, animation.rotation_track_interpolate(track, 0.0))

## Snap the hand onto a pose with finger rotations from vr_grips.gd (bone name -> Quaternion).
## Call every frame while held.
func hold_fingers(pose: Transform3D, fingers: Dictionary) -> void:
	global_transform = pose
	claimed = true
	if holding and is_same(fingers, posed_fingers): return
	holding = true
	posed = null
	posed_fingers = fingers
	skeleton.reset_bone_poses()
	for bone_name in fingers:
		var bone := skeleton.find_bone(bone_name)
		if bone >= 0: skeleton.set_bone_pose_rotation(bone, fingers[bone_name])

## The hand stays where the controller holds it (an item sits in it); only the fingers pose.
func hold_fingers_at_rest(fingers: Dictionary) -> void:
	hold_fingers(rest_global(), fingers)

## The hand node's rest pose in global space (on the controller, world scale applied).
func rest_global() -> Transform3D:
	var parent := get_parent_node_3d()
	return parent.global_transform * rest_local() if parent != null else rest_local()

## Where the visible hand points (global): the node's frame turned by the wrist bone. The poses at a
## rifle's handguard, bolt or magazine turn that bone by up to 90 degrees, and the forearm must follow.
func visible_frame() -> Transform3D:
	var wrist := skeleton.find_bone("Wrist_R" if hand_side == "right" else "Wrist_L") if skeleton != null else -1
	if wrist < 0: return global_transform
	var model := skeleton.transform
	var node: Node = skeleton.get_parent()
	while node != self and node is Node3D:
		model = (node as Node3D).transform * model
		node = node.get_parent()
	return global_transform * (model * skeleton.get_bone_global_pose(wrist) * skeleton.get_bone_global_rest(wrist).affine_inverse() * model.affine_inverse())

func begin_frame() -> void:
	claimed = false

## Nothing held this hand this frame: back to the controller curl.
func end_frame() -> void:
	if holding and not claimed: release_pose()

## Back on the controller with the trigger/grip finger curl.
## Fades the gloves into (on) or out of (off) the stealth camouflage.
func set_cloak(on: bool, delta: float) -> void:
	var target := 1.0 if on else 0.0
	if cloak == target: return
	cloak = move_toward(cloak, target, maxf(delta, 0.0) / CLOAK_FADE)
	if cloak_material == null:
		cloak_material = ShaderMaterial.new()
		cloak_material.shader = preload("res://camouflage.gdshader")
		cloak_material.set_shader_parameter("base_color", glove_material.albedo_color if glove_material != null else GLOVE_TINT)
		cloak_material.set_shader_parameter("distortion", 0.04)
		cloak_material.set_shader_parameter("tint_color", Color(0.75, 0.9, 1.0))
		cloak_material.set_shader_parameter("tint_strength", 0.35)
		cloak_material.set_shader_parameter("rim_energy", 0.5)
		cloak_material.set_shader_parameter("rim_power", 2.5)
	cloak_material.set_shader_parameter("camouflage_amount", cloak)
	var material: Material = cloak_material if cloak > 0.0 else null
	for mesh in glove_meshes:
		if (mesh as MeshInstance3D).material_override != material: (mesh as MeshInstance3D).material_override = material

func set_world_scale(value: float) -> void:
	if is_equal_approx(value, world_scale): return
	world_scale = value
	if not holding: transform = empty_rest_local()

func release_pose() -> void:
	transform = empty_rest_local()
	if not holding: return
	holding = false
	posed = null
	posed_fingers = {}
	skeleton.reset_bone_poses()
	_apply()

## Finger targets from the controller sensors: trigger / grip values (0..1), index finger on
## the trigger (capacitive touch) and thumb on the face buttons, stick or thumb rest.
static func finger_targets(trigger_value: float, grip_value: float, index_touch: bool, thumb_touch: bool) -> Vector3:
	trigger_value = clampf(trigger_value, 0.0, 1.0)
	grip_value = clampf(grip_value, 0.0, 1.0)
	# A pulled trigger always means the finger is on it (some runtimes report no touch).
	var index := lerpf(INDEX_ON_TRIGGER, 1.0, trigger_value) if index_touch or trigger_value > 0.02 else 0.0
	var thumb_target := lerpf(THUMB_DOWN_OPEN, 1.0, grip_value) if thumb_touch else 0.0
	return Vector3(index, grip_value, thumb_target)

## Free hand: the fingers move towards what the controller sensors say (see finger_targets).
## A held object keeps its grip pose; the fingers pick up from there when it is let go.
func set_tracking(trigger_value: float, grip_value: float, index_touch: bool, thumb_touch: bool, delta: float) -> void:
	var target := finger_targets(trigger_value, grip_value, index_touch, thumb_touch)
	if holding: return
	var step := CURL_SPEED * maxf(delta, 0.0)
	var next := Vector3(move_toward(trigger, target.x, step), move_toward(grip, target.y, step), move_toward(thumb, target.z, step))
	if next.is_equal_approx(Vector3(trigger, grip, thumb)): return
	trigger = next.x
	grip = next.y
	thumb = next.z
	_apply()

## Old two-axis curl (trigger -> index, grip -> the rest), snapped at once.
func set_curl(next_trigger: float, next_grip: float) -> void:
	if holding: return
	trigger = clampf(next_trigger, 0.0, 1.0)
	grip = clampf(next_grip, 0.0, 1.0)
	thumb = grip
	_apply()

func _apply() -> void:
	for bone in bones:
		var entry: Array = bones[bone]
		var open_rotation: Quaternion = entry[0]
		var closed_rotation: Quaternion = entry[1]
		var weight: float = trigger if entry[2] == FINGER_INDEX else thumb if entry[2] == FINGER_THUMB else grip
		skeleton.set_bone_pose_rotation(bone, open_rotation.slerp(closed_rotation, weight))
