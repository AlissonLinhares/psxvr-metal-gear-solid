extends Node3D
## Animated VR hand (CC0 Godot XR Tools glove, see vr_hands_LICENSE.md).
## Trigger curls the index finger; grip curls the other fingers and the thumb,
## blending between the open ("Grip 5") and closed ("Grip") poses per bone.

# Model space: fingers along -Z, thumb up, palm towards +X (left) / -X (right).
# Move the palm onto the controller's grip pose.
const OFFSET := Vector3(0.0, 0.0, 0.07)

var skeleton: Skeleton3D
var bones: Dictionary = {}
var trigger := 0.0
var grip := 0.0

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
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return "VR hand model has no skeleton: " + path
	skeleton = skeletons[0]
	var material := StandardMaterial3D.new()
	# Snake's dark tactical gloves.
	material.albedo_color = Color(0.11, 0.12, 0.12)
	material.roughness = 0.85
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = layer
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
		bones[bone] = [open.rotation_track_interpolate(track, 0.0),
			closed.rotation_track_interpolate(closed_track, 0.0),
			skeleton.get_bone_name(bone).begins_with("Index")]
	_apply()
	return ""

func set_curl(next_trigger: float, next_grip: float) -> void:
	next_trigger = clampf(next_trigger, 0.0, 1.0)
	next_grip = clampf(next_grip, 0.0, 1.0)
	if is_equal_approx(next_trigger, trigger) and is_equal_approx(next_grip, grip): return
	trigger = next_trigger
	grip = next_grip
	_apply()

func _apply() -> void:
	for bone in bones:
		var entry: Array = bones[bone]
		var open_rotation: Quaternion = entry[0]
		var closed_rotation: Quaternion = entry[1]
		skeleton.set_bone_pose_rotation(bone, open_rotation.slerp(closed_rotation, trigger if entry[2] else grip))
