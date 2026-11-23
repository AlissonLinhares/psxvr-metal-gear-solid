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
##  - shows the flat game window on a virtual screen for menus, Codec and cutscenes;
##  - puts the weapon or item Snake holds into the right hand.

const VR_LAYER := 1 << 16
const VIEW_GAMEPLAY := 1
const VIEW_CUTSCENE := 2
const POSE_VALID := 1
const STICK_ACTIVE := 2
const WALL_HOLD := 4
const AIM_VALID := 8
const REPLY_BYTES := 68
# Muzzle: bullets leave this far in front of the right controller.
const MUZZLE_DISTANCE := 0.15
# Punch: a closed fist (trigger + grip) moving faster than this pulses Circle (punch/kick combo,
# wall tap, Ocelot's torture).
const PUNCH_SPEED := 2.0
const PUNCH_SPEED_LOW := 1.6
# Each punch queues one Circle press (2 native frames, then a gap), so three quick punches
# give the original punch-punch-kick combo.
const PUNCH_PULSE := 0.07
const PUNCH_GAP := 0.05
const PUNCH_COOLDOWN := 0.14
const VrHand = preload("res://vr_hand.gd")
const DEAD_ZONE := 0.15
const MAX_HEAD_OFFSET := 0.45
# Room-scale: when the player physically steps away from Snake's eye, Snake is moved
# (not walked) under their head; native collision decides how far he can go.
# Below FOLLOW_START the player just leans.
const FOLLOW_START := 0.15
const FOLLOW_STOP := 0.03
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
var follow_until := 0.0
var follow_active := false
var body_shift := Vector3.ZERO
var inventory_open := false
var title_active := false
var last_anchor := Vector3.ZERO
var have_anchor := false
var room_scale := OS.get_environment("MGS_VR_ROOM_SCALE") != "0"
var left_hand: VrHand
var right_hand: VrHand
var wall_hold := false
var hand_previous := {}
var punch_queue := 0
var punch_press_until := 0.0
var punch_next_at := 0.0
var punch_ready_at := {}
# Snake's standing eye height above the floor (native units), learned while playing.
var standing_height := 1500.0
# Launcher "height adjustment": positive values lower the game floor (raise the player).
var height_offset := _number("MGS_VR_HEIGHT_CM", 0.0) * 10.0
var held_id := 0
var held_node: Node3D
var held_axes := {}
var firing_since := -1.0
var seated_height := 1.2
var reload_started := -1.0
var gameplay_input := false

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
	left_hand = VrHand.new()
	right_hand = VrHand.new()
	for pair in [[left, left_hand, "left"], [right, right_hand, "right"]]:
		var hand_error: String = pair[1].load_hand(pair[2], VR_LAYER)
		if not hand_error.is_empty(): return hand_error
		pair[0].add_child(pair[1])
	_build_screen(screen, flat_texture, 2.4)
	origin.add_child(screen)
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
	# Drawn last and without depth test, so walls and objects never cut through the screen.
	var shader := Shader.new()
	shader.code = "shader_type spatial; render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled; " + \
		"uniform sampler2D screen_texture : source_color, filter_linear; " + \
		"void fragment() { ALBEDO = texture(screen_texture, UV).rgb; ALPHA = 1.0; }"
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("screen_texture", flat_texture)
	material.render_priority = 100
	quad.material = material
	target.mesh = quad
	target.layers = VR_LAYER
	target.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Native frame: receive the eye/facing state, reply with the headset pose.
func exchange(payload: PackedByteArray) -> PackedByteArray:
	if payload.size() >= 32 and payload.decode_u32(0) == 1:
		native_flags = payload.decode_u32(4)
		if native_flags & VIEW_GAMEPLAY and payload.size() >= 40:
			var native_eye := Vector3(payload.decode_s32(8), payload.decode_s32(12), payload.decode_s32(16))
			var native_facing := Vector3(payload.decode_s32(20), 0, payload.decode_s32(24))
			if native_facing.length_squared() > 0: facing = (native_facing * NATIVE_TO_GODOT).normalized()
			var floor := payload.decode_s32(28)
			if floor > -32000:
				var height := float(native_eye.y - floor)
				if height > standing_height and height < 2200.0: standing_height = height
			# The headset floor is Snake's floor; crouching or crawling lowers it by the
			# difference from his standing eye height, so the player's real height stays 1:1.
			var anchor := Vector3(payload.decode_s32(32), native_eye.y - standing_height - height_offset, payload.decode_s32(36))
			_push_eye(anchor * NATIVE_TO_GODOT)
			held_id = payload.decode_u32(40) if payload.size() >= 44 else 0
		else:
			have_eye = false
			held_id = 0
	var reply := PackedByteArray()
	reply.resize(REPLY_BYTES)
	reply.encode_u32(0, 1)
	var flags := 0
	var forward := -head.global_transform.basis.z
	var move := forward
	if move_reference == "controller" and left.get_has_tracking_data():
		move = -left.global_transform.basis.z
	if interface != null and interface.is_initialized() and forward.length_squared() > 0.5:
		flags |= POSE_VALID
	var stick := _left_stick()
	var native_shift := Vector3.ZERO
	if stick == Vector2.ZERO and native_flags & VIEW_GAMEPLAY and body_shift != Vector3.ZERO:
		native_shift = _to_native(body_shift) * 1000.0
		follow_until = Time.get_ticks_usec() / 1000000.0 + 0.25
	if stick != Vector2.ZERO: flags |= STICK_ACTIVE
	if wall_hold: flags |= WALL_HOLD
	var aim := Vector3.ZERO
	var muzzle := Vector3.ZERO
	if right.get_has_tracking_data():
		var hand := right.global_transform
		var pointing := -hand.basis.z.normalized()
		aim = _to_native(pointing)
		muzzle = _to_native(hand.origin + pointing * MUZZLE_DISTANCE) * 1000.0
		if Vector2(aim.x, aim.z).length_squared() > 1e-4: flags |= AIM_VALID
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
	reply.encode_float(36, native_shift.x)
	reply.encode_float(40, native_shift.z)
	reply.encode_float(44, aim.x)
	reply.encode_float(48, aim.y)
	reply.encode_float(52, aim.z)
	reply.encode_float(56, muzzle.x)
	reply.encode_float(60, muzzle.y)
	reply.encode_float(64, muzzle.z)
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
	# Gameplay keeps the real head height (floor-level tracking); only x/z are recentred.
	center = Vector3(local_head.origin.x, 0, local_head.origin.z)
	seated_height = local_head.origin.y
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
	_update_buttons(gameplay and not menu_active, delta)
	if gameplay and not previous_gameplay: needs_recenter = true
	if needs_recenter: _apply_recenter(gameplay)
	previous_gameplay = gameplay
	var basis := flip * Basis(Vector3.UP, turn_yaw)
	var now := Time.get_ticks_usec() / 1000000.0
	var anchor: Vector3
	if gameplay:
		anchor = _smoothed_eye(now)
		# While Snake is moved under the player, his movement must not move the view as well:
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
		# Cinema screen: the head sits on the native camera, whatever the player's height.
		anchor = scene_view.camera.global_transform.origin - basis * Vector3(0, seated_height, 0)
		have_anchor = false
	var offset := head.transform.origin - center
	var horizontal := Vector2(offset.x, offset.z)
	if horizontal.length() > MAX_HEAD_OFFSET:
		horizontal = horizontal.normalized() * MAX_HEAD_OFFSET
		center = head.transform.origin - Vector3(horizontal.x, offset.y, horizontal.y)
	_update_follow(gameplay, basis, anchor, Vector3(horizontal.x, 0, horizontal.y))
	origin.global_transform = Transform3D(basis, anchor - basis * center)
	# Codec, title, options and saves open on the cinema screen with the world hidden.
	var theater := not gameplay or menu_active
	head.environment = theater_environment if theater else null
	var world_mask: int = scene_view.camera.cull_mask
	head.cull_mask = VR_LAYER if theater else (world_mask | VR_LAYER)
	var show_screen := theater
	if show_screen and not screen.visible:
		# Bring the virtual screen in front of wherever the player is looking now.
		screen_yaw = _local_yaw(-head.transform.basis.z)
	screen.visible = show_screen
	_place_held(gameplay and not theater)
	if screen.visible:
		var facing_basis := Basis(Vector3.UP, screen_yaw)
		screen.transform = Transform3D(facing_basis, center + Vector3(0, seated_height, 0) + facing_basis * Vector3(0, 0, -2.2))

## Target: put Snake's latest eye under the player's head. The target is absolute, so
## repeated requests converge instead of adding up while Snake is still moving.
func _update_follow(gameplay: bool, basis: Basis, anchor: Vector3, local_offset: Vector3) -> void:
	body_shift = Vector3.ZERO
	if not gameplay or not room_scale or menu_active:
		follow_active = false
		return
	var target := anchor + basis * local_offset
	var shift := target - eye_current
	shift -= up * shift.dot(up)
	var distance := shift.length()
	follow_active = distance > (FOLLOW_STOP if follow_active else FOLLOW_START)
	if follow_active: body_shift = shift

## The weapon/item Snake holds follows the right controller instead of his hidden hand.
## Its barrel is the model axis that points along Snake's facing while he fires
## (first guess: the longest mesh axis, towards the larger extent).
func _place_held(active: bool) -> void:
	var entry = scene_view.instances.get(held_id) if active and held_id != 0 else null
	var node: Node3D = entry.node if entry != null else null
	if held_node != null and held_node != node and is_instance_valid(held_node):
		held_node.transform = Transform3D.IDENTITY
	held_node = node
	if entry == null or not right.get_has_tracking_data(): return
	var bone = entry.bones.get("part_000")
	if bone == null: return
	var skeleton: Skeleton3D = bone[0]
	var part_pose := skeleton.get_bone_global_pose(bone[1])
	if part_pose.basis.determinant() == 0.0: return
	var barrel: Vector3 = held_axes.get(held_id, Vector3.ZERO)
	if barrel == Vector3.ZERO:
		barrel = _longest_axis(entry.meshes)
		held_axes[held_id] = barrel
	var now := Time.get_ticks_usec() / 1000000.0
	if pad_bits & PAD_SQUARE:
		if firing_since < 0.0: firing_since = now
		if now - firing_since > 0.3 and facing != Vector3.ZERO:
			barrel = _snap_axis(part_pose.basis.inverse() * facing)
			held_axes[held_id] = barrel
	else:
		firing_since = -1.0
	var model_up := part_pose.basis.inverse() * up
	model_up = (model_up - barrel * model_up.dot(barrel)).normalized()
	if model_up == Vector3.ZERO: return
	var model_frame := Basis(model_up.cross(-barrel), model_up, -barrel)
	var hand := right.global_transform
	var gun := Transform3D(hand.basis * model_frame.inverse(), hand.origin)
	var skeleton_in_node := node.global_transform.affine_inverse() * skeleton.global_transform
	node.global_transform = gun * part_pose.affine_inverse() * skeleton_in_node.affine_inverse()

static func _longest_axis(meshes: Array) -> Vector3:
	var box := AABB()
	var first := true
	for mesh in meshes:
		if str(mesh.name).trim_prefix("mesh_").to_int() != 0: continue
		var aabb: AABB = mesh.get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	if first: return Vector3(0, 0, -1)
	var axis := box.get_longest_axis_index()
	var low := -box.position[axis]
	var high := box.end[axis]
	var result := Vector3.ZERO
	result[axis] = 1.0 if high >= low else -1.0
	return result

static func _snap_axis(direction: Vector3) -> Vector3:
	var axis := direction.abs().max_axis_index()
	var result := Vector3.ZERO
	result[axis] = signf(direction[axis])
	return result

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

## Controls (see docs/VR_MODE.md):
##  gameplay: X crouch (Cross), Y Codec (Select), left stick click Start (any button on the title), A hold = press against the wall,
##            B = reload (quick weapon swap), fist punches = Circle;
##  menus and cinema screen: A = Circle (confirm), B = Cross (cancel), right grip = Triangle.
##  grab: grip alone (not a fist) holds Square: choke from behind, drag; shaking the hand
##        while holding taps Square (choke harder / snap the neck);
##  right trigger alone = Square (use weapon);
##  hand behind the head or hips + grip opens the weapon (right) / item (left) window
##  while held; left stick picks, release equips (until the backpack replaces it).
func _update_buttons(gameplay: bool, delta: float) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	var bits := 0
	gameplay_input = gameplay
	left_hand.set_curl(left.get_float(&"trigger"), left.get_float(&"grip"))
	right_hand.set_curl(right.get_float(&"trigger"), right.get_float(&"grip"))
	if _pressed(left, &"ax_button"): bits |= PAD_CROSS
	if _pressed(left, &"by_button"): bits |= PAD_SELECT
	# The menu button belongs to SteamVR / the runtime dashboard: Start is the left stick click.
	if _pressed(left, &"primary_click"): bits |= PAD_START
	# Title screen: any button starts.
	if title_active:
		for controller in [left, right]:
			for action in [&"ax_button", &"by_button"]:
				if _pressed(controller, action): bits |= PAD_START
			if controller.get_float(&"trigger") > 0.6 or controller.get_float(&"grip") > 0.6: bits |= PAD_START
	var a := _pressed(right, &"ax_button")
	var b := _pressed(right, &"by_button")
	wall_hold = gameplay and a
	if gameplay:
		if b and not ui_state.get("reload", false): reload_started = now
		ui_state["reload"] = b
		bits |= _reload_bits(now)
	else:
		if a: bits |= PAD_CIRCLE
		if b: bits |= PAD_CROSS
		# Cutscenes (native demos): any button skips.
		if native_flags & VIEW_CUTSCENE and not menu_active:
			for controller in [left, right]:
				for action in [&"ax_button", &"by_button"]:
					if _pressed(controller, action): bits |= PAD_START
				if controller.get_float(&"trigger") > 0.6 or controller.get_float(&"grip") > 0.6: bits |= PAD_START
		if right.get_float(&"grip") > 0.6: bits |= PAD_TRIANGLE
	for pair in [[left, "left"], [right, "right"]]:
		if _detect_punch(pair[0], pair[1], delta, now): punch_queue = mini(punch_queue + 1, 3)
	if now >= punch_press_until and punch_queue > 0 and now >= punch_next_at:
		punch_queue -= 1
		punch_press_until = now + PUNCH_PULSE
		punch_next_at = punch_press_until + PUNCH_GAP
	if now < punch_press_until: bits |= PAD_CIRCLE
	bits |= _hand_bits(left, "left", PAD_L2, false, now)
	bits |= _hand_bits(right, "right", PAD_R2, true, now)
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

const HAND_DELAY := 0.12
const SHAKE_SPEED := 1.2
const SHAKE_GAP := 0.07

## Per hand: behind-the-back window, grab (grip) and, for the right hand, trigger = Square.
## A short delay keeps the first half of a closing fist from grabbing or firing.
func _hand_bits(controller: XRController3D, side: String, window_bit: int, trigger_fires: bool, now: float) -> int:
	var grip := controller.get_float(&"grip") > 0.6
	var trigger := controller.get_float(&"trigger") > 0.6
	var state: Dictionary = ui_state.get(side + "_hand", {})
	ui_state[side + "_hand"] = state
	if not grip:
		state.erase("window")
	elif not state.has("window") and not state.get("grab", false) and _behind_body(controller):
		state["window"] = true
	if state.has("window"):
		state.erase("since")
		return window_bit
	var single := (grip and controller.get_float(&"trigger") < 0.3) or (trigger_fires and trigger and controller.get_float(&"grip") < 0.3)
	if not single:
		state.erase("since")
		state["grab"] = false
		return 0
	if not state.has("since"): state["since"] = now
	if now - float(state["since"]) < HAND_DELAY: return 0
	state["grab"] = grip
	if grip and _shaken(controller, state, now): return 0
	return PAD_SQUARE

## Behind the head plane, either above the shoulders or low at the hips.
func _behind_body(controller: XRController3D) -> bool:
	if not controller.get_has_tracking_data(): return false
	var head_local := head.transform
	var forward := -head_local.basis.z
	forward.y = 0
	if forward.length_squared() < 1e-4: return false
	var relative := controller.transform.origin - head_local.origin
	return relative.dot(forward.normalized()) < -0.05

## A quick change of direction while holding someone releases Square for a moment,
## which the game reads as another press.
func _shaken(controller: XRController3D, state: Dictionary, now: float) -> bool:
	if now < float(state.get("gap_until", 0.0)): return true
	var velocity: Vector3 = state.get("velocity", Vector3.ZERO)
	var position := controller.transform.origin
	var previous: Vector3 = state.get("position", position)
	var elapsed := now - float(state.get("time", now))
	var next := (position - previous) / elapsed if elapsed > 0.0 else Vector3.ZERO
	state["position"] = position
	state["time"] = now
	state["velocity"] = next
	if next.length() > SHAKE_SPEED and velocity.length() > SHAKE_SPEED and next.dot(velocity) < 0.0:
		state["gap_until"] = now + SHAKE_GAP
		return true
	return false

## MGS1 refills the magazine when the weapon is put away and drawn again: tap R2 twice.
func _reload_bits(now: float) -> int:
	if reload_started < 0.0: return 0
	var elapsed := now - reload_started
	if elapsed > 0.45:
		reload_started = -1.0
		return 0
	return PAD_R2 if elapsed < 0.12 or (elapsed > 0.27 and elapsed < 0.39) else 0

func _detect_punch(controller: XRController3D, side: String, delta: float, now: float) -> bool:
	var position := controller.transform.origin
	var previous: Vector3 = hand_previous.get(side, position)
	hand_previous[side] = position
	if delta <= 0.0 or not controller.get_has_tracking_data(): return false
	var fist := controller.get_float(&"trigger") > 0.6 and controller.get_float(&"grip") > 0.6
	var key := side + "_armed"
	if not fist or now < float(punch_ready_at.get(side, 0.0)): return false
	var velocity := (position - previous) / delta
	# Punch outwards from the body: away from the head. The hand must slow down (or pull
	# back) between punches, so one long swing counts once.
	var outward := (position - head.transform.origin).normalized()
	var speed := velocity.length()
	if speed < PUNCH_SPEED_LOW or velocity.normalized().dot(outward) < 0.2:
		ui_state[key] = true
		return false
	if speed < PUNCH_SPEED or not ui_state.get(key, true): return false
	ui_state[key] = false
	punch_ready_at[side] = now + PUNCH_COOLDOWN
	controller.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.08, 0.0)
	return true

func _axis_held(action: String, value: float) -> bool:
	return value > (0.4 if ui_state.get(action, false) else 0.7)

func buttons() -> int:
	return pad_bits
