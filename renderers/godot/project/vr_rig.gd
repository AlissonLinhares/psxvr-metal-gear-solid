extends Node
## OpenXR presentation for VR mode (launcher "VR mode", native --vr 1).
##
## The native runtime stays authoritative for Snake, collision and timing. This rig only:
##  - renders the shared game world in stereo from Snake's eye with full 6DoF head tracking,
##    updated at the headset's own rate and smoothed between native frames;
##  - returns the head direction, movement reference and left thumbstick to the native
##    side once per native frame (command 32), in native world axes;
##  - turns the player with the right thumbstick (smooth or snap) and maps controller
##    buttons to PlayStation buttons;
##  - shows the flat game window on a virtual screen for menus, Codec and cutscenes, and
##    on a small wrist panel (life bar, radar) during gameplay.

const VR_LAYER := 1 << 16
const VIEW_GAMEPLAY := 1
const POSE_VALID := 1
const STICK_ACTIVE := 2
const DEAD_ZONE := 0.15
const MAX_HEAD_OFFSET := 0.45
# Room-scale: when the player physically steps away from Snake's eye, Snake walks after them
# (native collision decides whether he can). Below FOLLOW_STOP the player just leans.
const FOLLOW_START := 0.18
const FOLLOW_STOP := 0.06
const FOLLOW_RUN := 0.32
# Native world (x, y, z) / 1000 maps to Godot renderer space (x, -y, -z).
const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)

# PlayStation pad bits, in the order of runtime.gd KEYS.
const PAD_L2 := 1 << 0
const PAD_R2 := 1 << 1
const PAD_L1 := 1 << 2
const PAD_R1 := 1 << 3
const PAD_TRIANGLE := 1 << 4
const PAD_CIRCLE := 1 << 5
const PAD_CROSS := 1 << 6
const PAD_SQUARE := 1 << 7
const PAD_SELECT := 1 << 8
const PAD_START := 1 << 11

var interface: XRInterface
var viewport := SubViewport.new()
var origin := XROrigin3D.new()
var head := XRCamera3D.new()
var left := XRController3D.new()
var right := XRController3D.new()
var screen := MeshInstance3D.new()
var wrist := MeshInstance3D.new()
var theater_environment := Environment.new()
var scene_view: Node3D

var move_reference := OS.get_environment("MGS_VR_MOVE").to_lower()
var snap_turn := OS.get_environment("MGS_VR_TURN").to_lower() == "snap"
var turn_speed := deg_to_rad(_number("MGS_VR_TURN_SPEED", 120.0))
var snap_angle := deg_to_rad(_number("MGS_VR_SNAP_DEGREES", 30.0))

var native_flags := 0
var eye_previous := Vector3.ZERO
var eye_current := Vector3.ZERO
var eye_time := 0.0
var eye_interval := 1.0 / 30.0
var have_eye := false
var facing := Vector3.ZERO
var up := Vector3.DOWN
var flip := Basis(Vector3.RIGHT, PI)
var turn_yaw := 0.0
var screen_yaw := 0.0
var center := Vector3.ZERO
var needs_recenter := true
var snap_ready := true
var menu_active := false
var pad_bits := 0
var ui_state := {}
var previous_gameplay := false
var following := false
var follow_until := 0.0
var follow_direction := Vector3.ZERO
var follow_strength := 0.0
var last_anchor := Vector3.ZERO
var have_anchor := false
var room_scale := OS.get_environment("MGS_VR_ROOM_SCALE") != "0"

static func requested() -> bool:
	return OS.get_environment("MGS_GODOT_VR") == "1"

static func _number(name: String, fallback: float) -> float:
	var value := OS.get_environment(name)
	return value.to_float() if value.is_valid_float() else fallback

func initialize(world_viewport: SubViewport, view: Node3D, flat_texture: Texture2D) -> String:
	interface = XRServer.find_interface("OpenXR")
	if interface == null or not interface.is_initialized():
		return "VR mode requires an OpenXR runtime and headset (start SteamVR, Oculus/Meta Link or another OpenXR runtime first)"
	scene_view = view
	if move_reference != "controller": move_reference = "head"
	name = "VR"
	viewport.name = "XRViewport"
	viewport.use_xr = true
	viewport.world_3d = world_viewport.find_world_3d()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.positional_shadow_atlas_size = world_viewport.positional_shadow_atlas_size
	add_child(viewport)
	viewport.add_child(origin)
	head.near = 0.02
	head.far = 250.0
	head.current = true
	origin.add_child(head)
	left.tracker = &"left_hand"
	right.tracker = &"right_hand"
	origin.add_child(left)
	origin.add_child(right)
	for hand in [left, right]:
		var model := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.04, 0.03, 0.12)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.25, 0.3, 0.28)
		box.material = material
		model.mesh = box
		model.position = Vector3(0, 0, 0.03)
		model.layers = VR_LAYER
		hand.add_child(model)
	_build_screen(screen, flat_texture, 2.4)
	origin.add_child(screen)
	_build_screen(wrist, flat_texture, 0.2)
	wrist.position = Vector3(0, 0.07, 0.02)
	wrist.rotation = Vector3(deg_to_rad(-50), 0, 0)
	left.add_child(wrist)
	theater_environment.background_mode = Environment.BG_COLOR
	theater_environment.background_color = Color(0.02, 0.02, 0.025)
	scene_view.camera.cull_mask &= ~VR_LAYER
	scene_view.metadata_camera.cull_mask &= ~VR_LAYER
	if interface.has_signal("pose_recentered"): interface.pose_recentered.connect(recenter)
	print("MGS_VR OpenXR session ready; movement reference=%s turn=%s" % [move_reference, "snap" if snap_turn else "smooth"])
	return ""

func _build_screen(target: MeshInstance3D, flat_texture: Texture2D, width: float) -> void:
	var size := Vector2(flat_texture.get_size())
	var quad := QuadMesh.new()
	quad.size = Vector2(width, width * size.y / maxf(size.x, 1.0))
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = flat_texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.disable_receive_shadows = true
	quad.material = material
	target.mesh = quad
	target.layers = VR_LAYER
	target.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Native frame: receive the eye/facing state, reply with the headset pose.
func exchange(payload: PackedByteArray) -> PackedByteArray:
	if payload.size() >= 32 and payload.decode_u32(0) == 1:
		native_flags = payload.decode_u32(4)
		if native_flags & VIEW_GAMEPLAY:
			var eye := Vector3(payload.decode_s32(8), payload.decode_s32(12), payload.decode_s32(16)) * NATIVE_TO_GODOT
			var native_facing := Vector3(payload.decode_s32(20), 0, payload.decode_s32(24))
			if native_facing.length_squared() > 0: facing = (native_facing * NATIVE_TO_GODOT).normalized()
			_push_eye(eye)
		else:
			have_eye = false
	var reply := PackedByteArray()
	reply.resize(36)
	reply.encode_u32(0, 1)
	var flags := 0
	var forward := -head.global_transform.basis.z
	var move := forward
	if move_reference == "controller" and left.get_has_tracking_data():
		move = -left.global_transform.basis.z
	if interface != null and interface.is_initialized() and forward.length_squared() > 0.5:
		flags |= POSE_VALID
	var stick := _left_stick()
	following = false
	if stick == Vector2.ZERO and room_scale and native_flags & VIEW_GAMEPLAY and follow_strength > 0.0:
		# Walk Snake towards where the player physically stands.
		following = true
		follow_until = Time.get_ticks_usec() / 1000000.0 + 0.25
		move = follow_direction
		stick = Vector2(0, follow_strength)
	if stick != Vector2.ZERO: flags |= STICK_ACTIVE
	var native_forward := _to_native(forward).normalized()
	var native_move := _to_native(move)
	native_move.y = 0
	native_move = native_move.normalized() if native_move.length_squared() > 1e-6 else Vector3.ZERO
	reply.encode_u32(4, flags)
	reply.encode_float(8, native_forward.x)
	reply.encode_float(12, native_forward.y)
	reply.encode_float(16, native_forward.z)
	reply.encode_float(20, native_move.x)
	reply.encode_float(24, native_move.z)
	reply.encode_float(28, stick.x)
	reply.encode_float(32, stick.y)
	return reply

static func _to_native(direction: Vector3) -> Vector3:
	return Vector3(direction.x, -direction.y, -direction.z)

func _push_eye(eye: Vector3) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	if not have_eye or eye.distance_to(eye_current) > 1.5:
		eye_previous = eye
	else:
		eye_previous = _smoothed_eye(now)
		eye_interval = clampf(now - eye_time, 1.0 / 120.0, 1.0 / 15.0)
	eye_current = eye
	eye_time = now
	have_eye = true

func _smoothed_eye(now: float) -> Vector3:
	return eye_previous.lerp(eye_current, clampf((now - eye_time) / eye_interval, 0.0, 1.0))

func _left_stick() -> Vector2:
	var value := left.get_vector2(&"primary")
	var length := value.length()
	if length < DEAD_ZONE: return Vector2.ZERO
	return value / length * minf((length - DEAD_ZONE) / (1.0 - DEAD_ZONE), 1.0)

func recenter() -> void:
	needs_recenter = true

func _local_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)

func _apply_recenter(gameplay: bool) -> void:
	var local_head := head.transform
	center = local_head.origin
	screen_yaw = _local_yaw(-local_head.basis.z)
	if gameplay and facing.length_squared() > 0:
		var head_forward := -local_head.basis.z
		var local_facing := flip.inverse() * facing
		turn_yaw = _local_yaw(local_facing) - _local_yaw(head_forward)
	needs_recenter = false

func _process(delta: float) -> void:
	if interface == null: return
	var gameplay := (native_flags & VIEW_GAMEPLAY) != 0 and have_eye
	_update_up()
	_update_turn(delta)
	_update_buttons()
	if gameplay and not previous_gameplay: needs_recenter = true
	if needs_recenter: _apply_recenter(gameplay)
	previous_gameplay = gameplay
	var basis := flip * Basis(Vector3.UP, turn_yaw)
	var now := Time.get_ticks_usec() / 1000000.0
	var anchor: Vector3
	if gameplay:
		anchor = _smoothed_eye(now)
		# While Snake walks after the player, his movement must not move the view as well:
		# shift the tracking centre with him instead, so the player's head stays put.
		if have_anchor and now < follow_until:
			var moved := anchor - last_anchor
			moved -= up * moved.dot(up)
			if moved.length() < 0.5:
				var local_moved := basis.inverse() * moved
				center += Vector3(local_moved.x, 0, local_moved.z)
		last_anchor = anchor
		have_anchor = true
	else:
		anchor = scene_view.camera.global_transform.origin
		have_anchor = false
	var offset := head.transform.origin - center
	var horizontal := Vector2(offset.x, offset.z)
	if horizontal.length() > MAX_HEAD_OFFSET:
		horizontal = horizontal.normalized() * MAX_HEAD_OFFSET
		center = head.transform.origin - Vector3(horizontal.x, offset.y, horizontal.y)
	_update_follow(gameplay, basis, horizontal)
	origin.global_transform = Transform3D(basis, anchor - basis * center)
	var theater := not gameplay
	head.environment = theater_environment if theater else null
	var world_mask: int = scene_view.camera.cull_mask
	head.cull_mask = VR_LAYER if theater else (world_mask | VR_LAYER)
	var show_screen := theater or menu_active
	if show_screen and not screen.visible:
		# Bring the virtual screen in front of wherever the player is looking now.
		screen_yaw = _local_yaw(-head.transform.basis.z)
	screen.visible = show_screen
	wrist.visible = gameplay and not menu_active
	if screen.visible:
		var facing_basis := Basis(Vector3.UP, screen_yaw)
		screen.transform = Transform3D(facing_basis, center + facing_basis * Vector3(0, 0, -2.2))

func _update_follow(gameplay: bool, basis: Basis, horizontal: Vector2) -> void:
	var distance := horizontal.length()
	var threshold := FOLLOW_STOP if follow_strength > 0.0 else FOLLOW_START
	if not gameplay or not room_scale or distance < threshold:
		follow_strength = 0.0
		return
	follow_direction = basis * Vector3(horizontal.x, 0, horizontal.y)
	# Light tilt sneaks (quiet, slow); a large step makes Snake walk faster to catch up.
	follow_strength = 0.8 if distance > FOLLOW_RUN else 0.45

func _update_up() -> void:
	# A level native gameplay view tells us which Godot axis is up; keep the last answer otherwise.
	if native_flags & VIEW_GAMEPLAY == 0: return
	var camera_up: Vector3 = scene_view.camera.global_transform.basis.y
	var next := Vector3.DOWN if camera_up.dot(Vector3.DOWN) > 0 else Vector3.UP
	if next != up:
		up = next
		flip = Basis.IDENTITY if up == Vector3.UP else Basis(Vector3.RIGHT, PI)
		print("MGS_VR world up=%s" % up)

func _update_turn(delta: float) -> void:
	var value := right.get_vector2(&"primary").x
	if snap_turn:
		if absf(value) > 0.7 and snap_ready:
			turn_yaw -= signf(value) * snap_angle
			snap_ready = false
		elif absf(value) < 0.3:
			snap_ready = true
	elif absf(value) > DEAD_ZONE:
		turn_yaw -= signf(value) * (absf(value) - DEAD_ZONE) / (1.0 - DEAD_ZONE) * turn_speed * delta

func _pressed(controller: XRController3D, action: StringName) -> bool:
	return controller.is_button_pressed(action)

func _update_buttons() -> void:
	var bits := 0
	if right.get_float(&"trigger") > 0.6: bits |= PAD_SQUARE
	if right.get_float(&"grip") > 0.6: bits |= PAD_TRIANGLE
	if _pressed(right, &"ax_button"): bits |= PAD_CIRCLE
	if _pressed(right, &"by_button"): bits |= PAD_CROSS
	if left.get_float(&"trigger") > 0.6: bits |= PAD_R2
	if left.get_float(&"grip") > 0.6: bits |= PAD_L2
	if _pressed(left, &"ax_button"): bits |= PAD_L1
	if _pressed(left, &"by_button"): bits |= PAD_R1
	if _pressed(left, &"menu_button"): bits |= PAD_START
	if _pressed(left, &"primary_click"): bits |= PAD_SELECT
	var recenter_button := _pressed(right, &"primary_click")
	if recenter_button and not ui_state.get("recenter", false): recenter()
	ui_state["recenter"] = recenter_button
	pad_bits = bits
	_emit_ui_actions(bits)

## Godot-owned menus (title, options, save, Codec, inventory actions) read Godot input actions.
func _emit_ui_actions(bits: int) -> void:
	var stick := left.get_vector2(&"primary")
	var states := {
		"ui_accept": bits & PAD_CIRCLE != 0,
		"ui_cancel": bits & PAD_CROSS != 0,
		"mgs_start": bits & PAD_START != 0,
		"ui_up": _axis_held("ui_up", stick.y),
		"ui_down": _axis_held("ui_down", -stick.y),
		"ui_left": _axis_held("ui_left", -stick.x),
		"ui_right": _axis_held("ui_right", stick.x),
	}
	for action in states:
		var held: bool = states[action]
		if held == ui_state.get(action, false): continue
		ui_state[action] = held
		var event := InputEventAction.new()
		event.action = action
		event.pressed = held
		event.strength = 1.0 if held else 0.0
		Input.parse_input_event(event)

func _axis_held(action: String, value: float) -> bool:
	return value > (0.4 if ui_state.get(action, false) else 0.7)

func buttons() -> int:
	return pad_bits
