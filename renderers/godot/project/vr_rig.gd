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
const VIEW_VERY_EASY := 4
const POSE_VALID := 1
const STICK_ACTIVE := 2
const WALL_HOLD := 4
const AIM_VALID := 8
const PUNCHED := 64
const FACE_VALID := 128
const THROW := 256
const LOB_VALID := 512
const LENS := 1024
const SCOPED := 2048
const LENS_RAY := 4096
const SHUTTER := 8192
const USE := 16384
# Launcher "Record gameplay" is on: the native side writes the game audio of the video part
# in flags >> 16 (vr_recorder.gd).
const RECORD := 32768
# The card key sits in a hip holster: doors open as if it were equipped (top bit; the video
# part above stays below it).
const CARD_HOLSTERED := 1 << 31
# The handkerchief sits in a hip holster: the dogs take it as equipped (MGS_VR_HANDKERCHIEF_HOLSTERED).
const HANDKERCHIEF_HOLSTERED := 1 << 30
const VIEW_PHOTO := 64
const VIEW_CALM := 8
const VIEW_BOTH_RIFLES := 16
const VIEW_FAMAS := 32
const VIEW_SUPPRESSED := 128
# Snake's head is under water: no weapon can be held (vr_inventory.gd).
const VIEW_UNDERWATER := 256
# Ocelot's torture: fixed eye in Snake's head, floating life/time panel (vr_torture.gd).
const VIEW_TORTURE := 512
# The whole torture scene, its cinema shots included (sent by native; the gloves follow VIEW_TORTURE).
const VIEW_TORTURE_SCENE := 1024
# The PAL key's shape, GM_ShapeKeyState (0 normal, 1 hot, 2 cold): (flags >> 11) & 3
# (MGS_VR_VIEW_PAL_HOT / _COLD). The VR card shows the same shape (vr_inventory.gd set_pal_shape).
const VIEW_PAL_SHIFT := 11
# A boss that Snake can grab (Ninja, Liquid) is here: a grab throws him, never chokes (MGS_VR_VIEW_BOSS).
const VIEW_BOSS := 8192
# C4 is set and has not gone off yet: its remote stays (vr_ordnance.gd).
const VIEW_C4_SET := 16384
# The M60 may be held now: Snake mans the escape jeep (include/mgs_vr_m60.h).
const VIEW_M60 := 1 << 20
## The jeep's tunnel (s19b) is built at half size (mgs_vr_m60.h MGS_VR_VIEW_M60_HALF).
const VIEW_M60_HALF := 1 << 21
## Snake mans the escape jeep (mgs_vr_m60.h MGS_VR_VIEW_M60_GUNNER): the view rides with him.
const VIEW_M60_GUNNER := 1 << 22
## The M60 stays held this long past the jeep's last frame (a cut in the scene, not a new area).
const M60_GRACE := 2.0
const REPLY_BYTES := 180
# Reply bytes 144..179 (two weapons, several items, vr_dual.c): worn items (bit per item id), the
# second-hand firearm (native weapon id + 1, 0 none), rounds it fired, its barrel (3) and muzzle (3).
# Reply bytes 128..143: the headset position (native units) is valid; the native side checks it
# against the map (mgs_godot_vr.c CheckHeadWall, vr_wall_blackout.gd).
const HEAD_VALID := 1
# Same word: the left / right hand is a closed fist (empty hand, trigger + grip) in play. The
# native side hits whatever enemy that fist touches (camera.c FirstPersonFistHits).
const FIST_LEFT := 2
const FIST_RIGHT := 4
# Muzzle: bullets leave this far in front of the right controller.
const MUZZLE_DISTANCE := 0.15
# Punch swing: a closed fist (trigger + grip) moving faster than this. In play it only knocks on
# a wall (the fist's touch does the hitting, see FIST_LEFT); on the cinema screen and in Ocelot's
# torture it pulses Circle.
const PUNCH_SPEED := 2.0
const PUNCH_SPEED_LOW := 1.6
# Each Circle punch queues one press (2 native frames, then a gap).
const PUNCH_PULSE := 0.07
const PUNCH_GAP := 0.05
const PUNCH_COOLDOWN := 0.14
# A fist: trigger and grip both past this.
const FIST_CLOSED := 0.6
const VrHand = preload("res://vr_hand.gd")
const VrWeapon = preload("res://vr_firearm.gd")
const VrEffects = preload("res://vr_effects.gd")
const VrOverlays = preload("res://vr_overlays.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrInventory = preload("res://vr_inventory.gd")
const VrVision = preload("res://vr_vision.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrWatch = preload("res://vr_watch.gd")
const VrRecorder = preload("res://vr_recorder.gd")
const VrPerf = preload("res://vr_perf.gd")
const VrTorture = preload("res://vr_torture.gd")
const VrMenuNav = preload("res://vr_menu_nav.gd")
const VrWallBlackout = preload("res://vr_wall_blackout.gd")
const VrHeadBoxes = preload("res://vr_head_boxes.gd")
const VrBody = preload("res://vr_body.gd")
const VrTrackingWatch = preload("res://vr_tracking_watch.gd")
const VrRide = preload("res://vr_ride.gd")
const DEAD_ZONE := 0.15
# Cinema screen only: how far the head may lean from its centre before the centre follows.
const MAX_HEAD_OFFSET := 0.45
# Room-scale: when the player physically steps away from Snake's eye and stops, Snake jumps
# (asked once; the game takes it a run step per frame) under their head; native collision
# decides how far he can go. Below FOLLOW_START the player just leans. While still walking he
# jumps whenever the head is FOLLOW_MOVING away. The jump never moves the view, nor do the
# walls pushing him back while it settles; every other move of Snake (stick, shoves,
# knockbacks, the game's own moves) carries it as before.
# The view is never pulled towards Snake for being far from the head.
const FOLLOW_START := 0.15
const FOLLOW_MOVING := 0.32
# The head counts as stopped once it stays within FOLLOW_STILL_RADIUS for FOLLOW_STILL_TIME.
const FOLLOW_STILL_RADIUS := 0.03
const FOLLOW_STILL_TIME := 0.15
# A jump is asked for once and given this long to show up in Snake's position (replies reach
# the game a frame or two late); asking again before that made him overshoot back and forth.
const FOLLOW_LAND_TIMEOUT := 0.4
# Once he moves, the jump is over when he has stood still this long (the steps and any push
# back from a wall all belong to it), or at the latest FOLLOW_JUMP_MAX after it was sent.
const FOLLOW_SETTLE_TIME := 0.12
const FOLLOW_JUMP_MAX := 1.0
# After the stick is let go Snake still walks for a few frames (poses and replies are in flight).
# No jump is asked for until that is over: his last steps were taken for its landing and held
# out of the view, which left him up to a metre away from the head.
const FOLLOW_STICK_TIME := 0.25
# A jump only ever brings Snake closer: a step that takes him further from the head than he was
# when it was asked for (plus this much) carries the view like any other move.
const FOLLOW_SLACK := 0.02
# A jump that walls cut to less than this part of the way counts as blocked: no new jump
# into the same spot (they pushed Snake into corners and dragged the view along).
const FOLLOW_BLOCKED_PART := 0.5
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
const PAD_UP := 1 << 12
const PAD_RIGHT := 1 << 13
const PAD_DOWN := 1 << 14
const PAD_LEFT := 1 << 15
# A menu step reaches the native game as a D-pad press this long: at least one native frame.
const MENU_PULSE := 0.06

var interface: XRInterface
var viewport := SubViewport.new()
var origin := XROrigin3D.new()
var head := XRCamera3D.new()
var left := XRController3D.new()
var right := XRController3D.new()
var screen := MeshInstance3D.new()
var theater_environment := Environment.new()
var scene_view: Node3D
var effects := VrEffects.new()
## Logs the controllers' tracking dropouts and tries a lost hand back (vr_tracking_watch.gd).
var tracking_watch := VrTrackingWatch.new()
## Stun flash and item texts the game draws only on the flat window (vr_overlays.gd).
var overlays := VrOverlays.new()
## Black view while the real head is behind or inside a wall or an object (vr_wall_blackout.gd).
var wall_blackout := VrWallBlackout.new()
## The guards' head shot colliders in red, to check them by eye (vr_head_boxes.gd SHOW).
var head_boxes := VrHeadBoxes.new()
## Snake's body under the head and behind the gloves; null when the launcher turns it off (vr_body.gd).
var body: VrBody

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
# A Godot menu (title, options, save, Codec) takes the input: it moves its own cursor, so the
# native game must not get the same step as a D-pad press (runtime.gd sets it).
var menu_capture := false
# Left stick in menus: a virtual D-pad (vr_menu_nav.gd), one step per tilt.
var menu_nav := VrMenuNav.new()
var menu_pulse_bits := 0
var menu_pulse_until := 0.0
var menu_input_before := false
# The native photo is being taken or saved: its flat picture and dialog, like a menu.
var photo_active := false
var flat_screen: Texture2D
var pad_bits := 0
var ui_state := {}
var previous_gameplay := false
var torture := VrTorture.new()
var torture_active := false
var body_shift := Vector3.ZERO
# Room-scale jump in flight: Snake's eye when it was asked for, and until when to wait for it.
var jump_eye := Vector3.ZERO
var jump_wait_until := 0.0
var jump_landed := false
# The jump has gone out in a reply: only from then on can a move of Snake be its landing.
var jump_sent := false
var jump_sent_at := 0.0
# Last time the jump moved Snake, and how far it was asked to take him.
var jump_last_move := 0.0
var jump_length := 0.0
# Where the jump takes Snake: under the head, as it was when the jump was asked for.
var jump_target := Vector3.ZERO
# Last time the stick was in use, and last time Snake moved (up axis aside).
var stick_last := -1.0
var eye_moved_at := -1.0
# A jump that walls stopped: not asked again until the head moves on from this point.
var jump_blocked := false
var jump_blocked_at := Vector3.ZERO
# Stopped head: where it has stayed (within FOLLOW_STILL_RADIUS) since when.
var still_point := Vector3.ZERO
var still_since := 0.0
var inventory_open := false
var title_active := false
var last_anchor := Vector3.ZERO
var have_anchor := false
var room_scale := OS.get_environment("MGS_VR_ROOM_SCALE") != "0"
var left_hand: VrHand
var right_hand: VrHand
# Tactical watch on the left wrist (vr_watch.gd): life, O2, boss bars, FPS and time.
var watch: VrWatch
# Launcher "Record gameplay": 5-minute videos of the left eye with the game audio.
var recorder: VrRecorder
var wall_hold := false
# The right grip is Triangle only off gameplay, and only once it was let go there: a grip
# still closed on a gun (the Stinger by a railing) must not open the native Triangle view.
var grip_triangle_armed := false
# Last stage fog sent by the game (start | width << 8 | on << 16), see exchange().
var native_fog := 0
## Light snowfield fog (Godot units = 1000 native units): starts at 4, fullest at 30 (the
## original fog was full by about 26), and then darkens by 70% at most, so the far field
## stays visible with the eyes and the PSG1 scope.
const SNOW_FOG_START := 4.0
const SNOW_FOG_END := 30.0
const SNOW_FOG_STRENGTH := 0.70
# Scrolling wall textures last sent by the game (8 x id | offset << 16 | rows << 24), see exchange().
var native_tex_scroll := PackedInt64Array()
var hand_previous := {}
var punch_queue := 0
var punch_press_until := 0.0
var punch_next_at := 0.0
var punch_ready_at := {}
# FIST_LEFT | FIST_RIGHT for the reply: which hands are closed fists in play this frame.
var fist_bits := 0
# Snake's standing eye height above the floor (native units), learned while playing.
var standing_height := 1480.0
const SNAKE_EYE_METRES := 1.70
# The world is always at Snake's real size (the launcher no longer has a world size option).
const world_size := 1.0
var scale_pending := false
# Height is measured again every time gameplay starts (new game, load, stage change, end of a
# scene): the first HEIGHT_SAMPLES standing samples are taken fresh and their median becomes
# Snake's eye height before the world is scaled and the view recentred (at most HEIGHT_WAIT s:
# starting prone or in a duct keeps the last height).
const HEIGHT_SAMPLES := 9
const HEIGHT_WAIT := 2.0
var height_samples: Array = []
var height_measured := true
var height_wait_until := 0.0
# Back in Snake's eyes after a scene, the view faces where he faces at once, without waiting for
# his height (user's choice, 2026-12-15). The game's camera runs before Snake, so its first frames
# can still carry his old heading: the view follows it for ALIGN_TICKS game frames, and the stick
# is withheld until then (it walked Snake along the old view, which turned him back to it).
const ALIGN_TICKS := 3
var align_ticks := 0
# The heading the view was turned to in this return (zero: not yet, or the player's view is kept).
var aligned_facing := Vector3.ZERO
# The view already has its heading: the recentre that follows the height leaves it alone.
var heading_set := false
# Snake's heading and eye before the scene, and whether a cutscene or the title was shown in it.
var facing_before := Vector3.ZERO
var eye_before := Vector3.ZERO
var scene_shown := true
# A camera cut that left Snake within these (and no cutscene) keeps the player's own view.
const KEEP_VIEW_ANGLE := deg_to_rad(10.0)
const KEEP_VIEW_DISTANCE := 0.3
# Launcher "height adjustment": positive values lower the game floor (raise the player).
var height_offset := _number("MGS_VR_HEIGHT_CM", 0.0) * 10.0
var held_id := 0
var held_node: Node3D
var seated_height := 1.2
var weapon_handler: VrWeapon
## Dual wield: the firearm in the other hand (vr_inventory.gd second_hand), fired by VR.
var weapon_second: VrWeapon
## The second gun named in the last reply (its rounds come back in the next VR state).
var sent_second := -1
var second_ammo := 0
var second_max := 0
## The second gun those two belong to (the one named in the reply the state answers).
var second_ammo_for := -1
var ordnance: VrOrdnance
var inventory: VrInventory
var guns := VrGuns.new()
var gun_view: Node3D
var gun_weapon := -1
# Set by runtime.gd: the native inventory action provider and the flat radar rectangle.
var inventory_actions: Node
var radar_rect := Callable()
var radar_texture: Texture2D
# Returns the game inventory artwork (icons) once the inventory UI is loaded.
var inventory_art := Callable()
var punched := false
# An empty hand (or the PAL key's) pulled the trigger this frame: calls elevators, puts the
# PAL key in its terminal (native libhzd/trap.c).
var use_pressed := false
var punch_position := Vector3.ZERO
var throw_pending := false
var gameplay_input := false
# Goggles / gas mask in the headset; runtime.gd sets the flat effects and the native state.
var vision := VrVision.new()
var flat_night: CompositorEffect
var flat_thermal: CompositorEffect
var vision_failed := Callable()
var vision_mode := 0
var vision_tick := 0

static func requested() -> bool:
	return OS.get_environment("MGS_GODOT_VR") == "1"

## Whether OpenXR started. Godot tries once, before the first scene.
static func headset_ready() -> bool:
	var openxr := XRServer.find_interface("OpenXR")
	return openxr != null and openxr.is_initialized()

const RENDER_SCALE := 1.0

static func _number(name: String, fallback: float) -> float:
	var value := OS.get_environment(name)
	return value.to_float() if value.is_valid_float() else fallback

func initialize(world_viewport: SubViewport, view: Node3D, flat_texture: Texture2D) -> String:
	interface = XRServer.find_interface("OpenXR")
	if interface == null or not interface.is_initialized():
		return "VR mode requires an OpenXR runtime and headset (start SteamVR, Oculus/Meta Link or another OpenXR runtime first)"
	scene_view = view
	flat_screen = flat_texture
	if move_reference != "controller": move_reference = "head"
	name = "VR"
	viewport.name = "XRViewport"
	VrGuns.warm_up()
	viewport.use_xr = true
	viewport.world_3d = world_viewport.find_world_3d()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.positional_shadow_atlas_size = world_viewport.positional_shadow_atlas_size
	# Headset 3D resolution: full by default (the player wants no reduction); MGS_VR_RENDER_SCALE
	# below 1 renders fewer pixels, upscaled bilinearly to the eye size. Set only here, before the viewport enters the tree: changing
	# it later resizes the XR buffers, which corrupts draw lists in Godot 4.8 beta.
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = clampf(_number("MGS_VR_RENDER_SCALE", RENDER_SCALE), 0.5, 1.0)
	add_child(viewport)
	viewport.add_child(origin)
	head.near = 0.02
	head.far = 250.0
	head.current = true
	origin.add_child(head)
	head.add_child(vision)
	vision.setup(head, VR_LAYER, flat_night, flat_thermal, vision_failed)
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
	build_body()
	if VrWatch.enabled():
		watch = VrWatch.new()
		var watch_error := watch.setup(VR_LAYER, left_hand, head)
		if not watch_error.is_empty(): return watch_error
		if interface.has_method("get_display_refresh_rate"): watch.set_refresh_rate(interface.call("get_display_refresh_rate"))
	weapon_handler = VrWeapon.new()
	weapon_handler.name = "Weapon"
	origin.add_child(weapon_handler)
	weapon_handler.setup(VR_LAYER, head, left, right, left_hand, right_hand)
	weapon_second = VrWeapon.new()
	weapon_second.name = "WeaponSecond"
	origin.add_child(weapon_second)
	weapon_second.setup(VR_LAYER, head, left, right, left_hand, right_hand, false)
	weapon_second.self_fed = true
	effects.name = "Effects"
	viewport.add_child(effects)
	overlays.name = "Overlays"
	viewport.add_child(overlays)
	overlays.setup(VR_LAYER, head)
	wall_blackout.setup(VR_LAYER, head)
	head_boxes.name = "HeadBoxes"
	viewport.add_child(head_boxes)
	head_boxes.setup(VR_LAYER)
	scene_view.mod_api.camera_update_requested.connect(head_boxes.scene_posed)
	effects.setup(VR_LAYER)
	viewport.add_child(torture)
	torture.setup(VR_LAYER, head)
	weapon_handler.effects = effects
	weapon_second.effects = effects
	ordnance = VrOrdnance.new()
	ordnance.name = "Ordnance"
	origin.add_child(ordnance)
	ordnance.setup(VR_LAYER, left, right, left_hand, right_hand)
	inventory = VrInventory.new()
	inventory.name = "Inventory"
	origin.add_child(inventory)
	inventory.setup(VR_LAYER, scene_view, inventory_actions, flat_texture, head, left, right)
	inventory.radar_rect = radar_rect
	inventory.inventory_art = inventory_art
	# A readied grenade keeps the weapon drawn until it has left the hand.
	inventory.keep_weapon = ordnance.keeps_weapon
	# The C4 remote kept after the last charge: put into the backpack or a hip slot, and taken again.
	inventory.remote_side = ordnance.remote_side
	inventory.remote_put_away = ordnance.put_remote_away
	inventory.remote_waits = ordnance.remote_waits
	inventory.remote_take = ordnance.take_remote
	# Hand to hand: the gun passes to the hand at its grip (or support) when the other lets go.
	inventory.weapon_taker = func(side: String) -> bool: return weapon_handler.takes_over(side) or weapon_second.takes_over(side)
	# Let go of the grip with the other hand on the support: the gun stays in that hand, which
	# fires nothing until the other hand takes the grip again.
	inventory.weapon_front = func(side: String) -> bool: return weapon_handler.front_hand() == side or weapon_second.front_hand() == side
	weapon_handler.zone_point = inventory.zone_point
	weapon_handler.zone_reach = inventory._reach
	weapon_second.zone_point = inventory.zone_point
	weapon_second.zone_reach = inventory._reach
	# The suppressor is fitted on the gun in the other hand (yellow guide in front of the barrel).
	inventory.suppressor_fit = weapon_handler.suppressor_fit
	inventory.suppressor_hint = weapon_handler.show_suppressor_fit
	inventory.set_palms(left_hand.palm_in_controller, right_hand.palm_in_controller)
	inventory.set_gloves(left_hand, right_hand)
	inventory.set_radar_texture(radar_texture if radar_texture != null else flat_texture)
	build_screen(screen, flat_texture, 2.4)
	origin.add_child(screen)
	recorder = VrRecorder.new()
	add_child(recorder)
	recorder.setup(viewport.world_3d)
	build_theater()
	scene_view.camera.cull_mask &= ~VR_LAYER
	scene_view.metadata_camera.cull_mask &= ~VR_LAYER
	if interface.has_signal("pose_recentered"): interface.pose_recentered.connect(recenter)
	tracking_watch.setup(left, right, interface)
	for pair in [["left", left], ["right", right]]:
		var controller: XRController3D = pair[1]
		tracking_watch.set_shots(pair[0], func(now: float) -> Array:
			var report := weapon_handler.shot_report(controller, now)
			return report if float(report[0]) >= 0.0 else weapon_second.shot_report(controller, now))
	print("MGS_VR OpenXR session ready; movement reference=%s turn=%s lenses=%s" % [move_reference, "snap" if snap_turn else "smooth", "on" if inventory.lens != null else "off"])
	return ""

## Status bars snapshot (bars_state.gd) for the wrist watch; hud is false under menus.
func set_status_bars(state: Dictionary, hud: bool) -> void:
	if watch != null: watch.set_status(state, hud)

static func build_screen(target: MeshInstance3D, flat_texture: Texture2D, width: float) -> void:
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
		# One VR state per native game frame: grab taps last a few of them (vr_inventory.gd TAP_TICKS).
		inventory.native_ticks += 1
		native_flags = payload.decode_u32(4)
		ordnance.charges_set = (native_flags & VIEW_C4_SET) != 0
		# VERY EASY swaps the FA-MAS for the MP5 SD (vr_guns.gd VERY_EASY_MODELS).
		VrGuns.very_easy = (native_flags & VIEW_VERY_EASY) != 0
		VrGuns.both_rifles = (native_flags & VIEW_BOTH_RIFLES) != 0
		photo_active = (native_flags & VIEW_PHOTO) != 0
		weapon_handler.calm = (native_flags & VIEW_CALM) != 0
		VrGuns.suppressed = (native_flags & VIEW_SUPPRESSED) != 0
		weapon_handler.set_suppressed(VrGuns.suppressed)
		inventory.underwater = (native_flags & VIEW_UNDERWATER) != 0
		inventory.boss = (native_flags & VIEW_BOSS) != 0
		m60_seen_at = m60_seen(native_flags, m60_seen_at, Time.get_ticks_usec() / 1000000.0)
		VrGuns.m60_available = m60_available(m60_seen_at, Time.get_ticks_usec() / 1000000.0)
		var scale_of_scene := scene_scale(native_flags)
		if scale_of_scene != scene_scale_now:
			# The world is rescaled (and recentred) at once for the new scene.
			scene_scale_now = scale_of_scene
			recenter()
		inventory.set_pal_shape((native_flags >> VIEW_PAL_SHIFT) & 3)
		torture_active = (native_flags & VIEW_GAMEPLAY) != 0 and (native_flags & VIEW_TORTURE) != 0
		# Whole-screen flash and texts beside objects, read in any view (shown in gameplay only).
		overlays.read_state(payload, 404)
		wall_blackout.read_state(payload)
		head_boxes.read_state(payload)
		# Snowfield (s12a-s12c): the game's fog is off, reference.gdshader draws a light one.
		var fog := payload.decode_u32(588) if payload.size() >= 592 else 0
		if fog != native_fog:
			native_fog = fog
			RenderingServer.global_shader_parameter_set(&"mgs_native_fog",
				Vector4(SNOW_FOG_START, SNOW_FOG_END, 1.0 if fog & 0x10000 else 0.0, SNOW_FOG_STRENGTH))
		# Elevator shafts (cargo elevator fight s14e, tower elevator s11e, ...): the platform
		# stands still and the game rotates the wall textures in VRAM, so the walls rise. The
		# prepared textures do not see VRAM; reference_packet.gdshaderinc rotates them instead.
		var scroll := PackedInt64Array()
		scroll.resize(8)
		if payload.size() >= 624:
			for slot in 8: scroll[slot] = payload.decode_u32(592 + slot * 4)
		if scroll != native_tex_scroll:
			native_tex_scroll = scroll
			# Texture ids, then offset | rows << 8, four slots per global.
			var ids := PackedInt32Array()
			var rows := PackedInt32Array()
			for slot in 8:
				ids.append(scroll[slot] & 0xffff)
				rows.append((scroll[slot] >> 16) & 0xffff)
			RenderingServer.global_shader_parameter_set(&"mgs_tex_scroll_ids0", Vector4i(ids[0], ids[1], ids[2], ids[3]))
			RenderingServer.global_shader_parameter_set(&"mgs_tex_scroll_ids1", Vector4i(ids[4], ids[5], ids[6], ids[7]))
			RenderingServer.global_shader_parameter_set(&"mgs_tex_scroll_rows0", Vector4i(rows[0], rows[1], rows[2], rows[3]))
			RenderingServer.global_shader_parameter_set(&"mgs_tex_scroll_rows1", Vector4i(rows[4], rows[5], rows[6], rows[7]))
		if torture_active and payload.size() >= 404:
			torture.set_values(payload.decode_s32(388), payload.decode_s32(392), payload.decode_s32(396), payload.decode_s32(400))
		if align_ticks > 0:
			align_ticks -= 1
			if align_ticks == 0: scene_shown = false
		if native_flags & VIEW_GAMEPLAY and payload.size() >= 40:
			var returning := not have_eye
			if returning:
				facing_before = facing
				eye_before = eye_current
			var native_eye := Vector3(payload.decode_s32(8), payload.decode_s32(12), payload.decode_s32(16))
			var native_facing := Vector3(payload.decode_s32(20), 0, payload.decode_s32(24))
			if native_facing.length_squared() > 0: facing = (native_facing * NATIVE_TO_GODOT).normalized()
			var floor := payload.decode_s32(28)
			var stance := payload.decode_u32(112) if payload.size() >= 116 else 0
			# Prone / in a duct: the Nikita and the Stinger cannot be held (vr_inventory.gd).
			inventory.stance = stance
			_measure_height(float(native_eye.y), floor, stance)
			# The headset floor is Snake's floor (the world is scaled so the player's standing
			# head matches his eye); crouching or crawling lowers it by the drop of his eye.
			# On a known floor the stance decides the drop (robust when Snake stands up again);
			# otherwise fall back to his eye height.
			var ground := eye_ground(float(native_eye.y), standing_height, scene_scale_now)
			# A floor that disagrees with a standing Snake's eye by far (stale just after a load
			# or a stage change) is not trusted: the eye decides then.
			var floor_ok := floor > -32000 and not (stance == 0 and absf(float(native_eye.y - floor) - standing_height) > 400.0)
			# On the jeep the floor under him is the road: his eye on the jeep decides.
			if native_flags & VIEW_M60_GUNNER: floor_ok = false
			if floor_ok:
				ground = float(floor) - standing_height * (0.8 if stance == 2 else 0.42 if stance == 1 else 0.0)
			var anchor := Vector3(payload.decode_s32(32), ground + height_offset, payload.decode_s32(36))
			_push_eye(anchor * NATIVE_TO_GODOT)
			# On the escape jeep: the seat and the scene that follows are played out together.
			if payload.size() >= 672 and payload.decode_s32(656) != 0 and native_flags & VIEW_M60_GUNNER:
				scene_view.ride = ride
				ride.seat_received(anchor * NATIVE_TO_GODOT, _local_yaw(flip.inverse() * facing),
					Vector3(payload.decode_s32(660), payload.decode_s32(664), payload.decode_s32(668)) * NATIVE_TO_GODOT,
					(native_flags & VIEW_M60_HALF) != 0)
			else: ride.stop()
			if returning: _start_align()
			if align_ticks > 0: _align_view()
			held_id = payload.decode_u32(40) if payload.size() >= 44 else 0
			if payload.size() >= 60:
				var native_weapon := VrGuns.from_native(payload.decode_s32(44), (native_flags & VIEW_FAMAS) != 0)
				# A gun the other handler held (dual wield) is drawn as that hand left it.
				# A gun drawn again (from a slot, the backpack or the other hand) comes as its hand
				# left it (vr_inventory.gd gun_memory).
				# A gun it does not remember (never held, or forgotten by a load / a new game) comes
				# as the game loads it.
				if native_weapon != weapon_handler.weapon and native_weapon >= 0:
					weapon_handler.kept = (inventory.gun_memory.get(native_weapon, {}) as Dictionary).duplicate()
				weapon_handler.set_native(native_weapon, payload.decode_s32(48), payload.decode_s32(52), payload.decode_s32(56))
				inventory.native_weapon = native_weapon
			if payload.size() >= 120:
				inventory.native_item = payload.decode_s32(116)
			if payload.size() >= 136:
				# Where the aimed grenade arc first hits the map (native prediction).
				ordnance.set_landing(payload.decode_s32(132), Vector3(payload.decode_s32(120), payload.decode_s32(124), payload.decode_s32(128)))
			if payload.size() >= 164:
				# The flying Nikita missile, for the launcher's monitor.
				weapon_handler.set_missile(payload.decode_s32(136) != 0,
					Vector3(payload.decode_s32(140), payload.decode_s32(144), payload.decode_s32(148)) * NATIVE_TO_GODOT,
					Vector3(payload.decode_s32(152), -payload.decode_s32(156), -payload.decode_s32(160)))
			if payload.size() >= 688:
				# The target the Stinger holds, for the display on its sight.
				weapon_handler.set_lock(payload.decode_s32(672) * absf(NATIVE_TO_GODOT.x),
					Vector3(payload.decode_s32(676), payload.decode_s32(680), payload.decode_s32(684)) * NATIVE_TO_GODOT)
			if payload.size() >= 336:
				# Explosions and bullet hits: the game's own sprites never reach the headset.
				for index in mini(payload.decode_s32(164), 6):
					var at := 168 + index * 28
					var where := Vector3(payload.decode_s32(at + 4), payload.decode_s32(at + 8), payload.decode_s32(at + 12)) * NATIVE_TO_GODOT
					var back := Vector3(payload.decode_s32(at + 16), payload.decode_s32(at + 20), payload.decode_s32(at + 24)) * NATIVE_TO_GODOT
					effects.start(payload.decode_s32(at), where, back, up)
			if payload.size() >= 656:
				# The second gun's rounds and magazine size (for the gun named in the last reply).
				second_ammo = payload.decode_s32(648)
				second_max = payload.decode_s32(652)
				second_ammo_for = sent_second
			if payload.size() >= 388:
				# Mines near Snake (global): the hand-held mine detector beeps over them.
				var mines: Array = []
				for index in mini(payload.decode_s32(336), 4):
					var at := 340 + index * 12
					mines.append(Vector3(payload.decode_s32(at), payload.decode_s32(at + 4), payload.decode_s32(at + 8)) * NATIVE_TO_GODOT)
				inventory.mines = mines
			if payload.size() >= 112:
				# Grabbable guards, converted to the origin's local space for hand contact.
				var centres: Array = []
				var to_local := origin.global_transform.affine_inverse()
				for index in mini(payload.decode_s32(60), 4):
					var at := 64 + index * 12
					var centre := Vector3(payload.decode_s32(at), payload.decode_s32(at + 4), payload.decode_s32(at + 8)) * NATIVE_TO_GODOT
					centres.append(to_local * centre)
				inventory.targets = centres
		else:
			ride.stop()
			have_eye = false
			held_id = 0
			align_ticks = 0
			if native_flags & VIEW_CUTSCENE or title_active: scene_shown = true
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
	# In menus the stick is the virtual D-pad only: the raw stick to the game moved its cursor too.
	# Nor before the view faces Snake after a scene (ALIGN_TICKS).
	var stick := Vector2.ZERO if _menu_input() or align_ticks > 0 else _left_stick()
	# Walking: a grab now is the original judo throw (vr_inventory.gd).
	inventory.moving = stick != Vector2.ZERO
	var native_shift := Vector3.ZERO
	if stick == Vector2.ZERO and native_flags & VIEW_GAMEPLAY and body_shift != Vector3.ZERO:
		# One-shot: the jump is sent once; _update_follow waits for Snake to land.
		native_shift = _to_native(body_shift) * 1000.0
		var sent := Time.get_ticks_usec() / 1000000.0
		jump_wait_until = sent + FOLLOW_LAND_TIMEOUT
		jump_sent = true
		jump_sent_at = sent
		print("MGS_VR jump sent shift=%s eye=%s" % [body_shift, eye_current])
	elif body_shift != Vector3.ZERO:
		# Not sent (the stick took over): nothing to wait for.
		jump_wait_until = 0.0
	body_shift = Vector3.ZERO
	if throw_pending:
		flags |= THROW
		throw_pending = false
	if ordnance.lob_active(): flags |= LOB_VALID
	if inventory.lens != null: flags |= LENS
	var lob_from: Vector3 = ordnance.lob_from
	var lob_step: Vector3 = ordnance.lob_step
	var photo = inventory.photo_lens()
	if photo is Transform3D and not ordnance.lob_active():
		# Photo camera: lens position and direction * zoom in the grenade arc's place.
		flags |= LENS_RAY
		lob_from = _to_native((photo as Transform3D).origin) * 1000.0
		lob_step = _to_native(-(photo as Transform3D).basis.z).normalized() * inventory.lens.zoom()
	elif not ordnance.lob_active():
		# Neither arc nor lens: the hands' touch points, so a hand picks up the item it touches
		# (game/item.c, MgsVrHandPoints). Untracked hands go far off the map.
		lob_from = _native_touch("left")
		lob_step = _native_touch("right")
	if inventory.shutter:
		flags |= SHUTTER
		inventory.shutter = false
	if stick != Vector2.ZERO: flags |= STICK_ACTIVE
	if wall_hold: flags |= WALL_HOLD
	if punched:
		flags |= PUNCHED
		punched = false
	if use_pressed:
		flags |= USE
		use_pressed = false
	if recorder != null and recorder.audio_part() > 0: flags |= RECORD | (recorder.audio_part() << 16)
	if inventory.card_holstered(): flags |= CARD_HOLSTERED
	if inventory.holstered(inventory.VrItems.HANDKERCHIEF): flags |= HANDKERCHIEF_HOLSTERED
	var face := Vector3.ZERO
	var face_local: Vector3 = inventory.face_direction
	if face_local != Vector3.ZERO:
		face = _to_native(origin.global_transform.basis * face_local)
		face.y = 0
		if face.length_squared() > 1e-6:
			face = face.normalized()
			flags |= FACE_VALID
	var aim := Vector3.ZERO
	var muzzle := Vector3.ZERO
	if weapon_handler.right.get_has_tracking_data():
		# Bullets leave the gun's muzzle along its barrel (two-handed aim included).
		# At the scope the shot leaves along its line of sight, so it hits the reticle.
		var barrel := weapon_handler.sight_line()
		if weapon_handler.scoped: flags |= SCOPED
		aim = _to_native(-barrel.basis.z.normalized())
		muzzle = _to_native(barrel.origin) * 1000.0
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
	reply.encode_float(68, face.x)
	reply.encode_float(72, face.z)
	var fist := _to_native(punch_position) * 1000.0
	reply.encode_float(76, fist.x)
	reply.encode_float(80, fist.y)
	reply.encode_float(84, fist.z)
	var wanted := inventory.take_requests()
	reply.encode_s32(88, VrGuns.to_native(int(wanted.weapon)))
	reply.encode_s32(92, int(wanted.item))
	reply.encode_s32(96, int(wanted.use))
	reply.encode_s32(100, weapon_handler.take_request())
	# Grenade arc: release point (native units) and velocity per game frame (vr_ordnance.gd).
	for axis in 3:
		reply.encode_float(104 + axis * 4, lob_from[axis])
		reply.encode_float(116 + axis * 4, lob_step[axis])
	# The headset position, checked against the map on the native side (vr_wall_blackout.gd).
	# The fists ride in the same word (their points are lob_from / lob_step, _native_touch).
	var head_flags := fist_bits
	if flags & POSE_VALID:
		var head_native := _to_native(head.global_transform.origin) * 1000.0
		head_flags |= HEAD_VALID
		for axis in 3: reply.encode_float(132 + axis * 4, head_native[axis])
	reply.encode_u32(128, head_flags)
	_encode_second(reply)
	return reply

## Reply bytes 144..179: worn items, the second gun, its shots since the last reply, its barrel
## and muzzle (vr_dual.c fires them along it).
func _encode_second(reply: PackedByteArray) -> void:
	reply.encode_u32(144, inventory.worn_mask() if native_flags & VIEW_GAMEPLAY else 0)
	var second := inventory.second_weapon() if native_flags & VIEW_GAMEPLAY else -1
	var shots := 0
	var aim := Vector3.ZERO
	var muzzle := Vector3.ZERO
	if second >= 0 and weapon_second.weapon == second and weapon_second.right.get_has_tracking_data():
		var barrel := weapon_second.sight_line()
		aim = _to_native(-barrel.basis.z.normalized())
		muzzle = _to_native(barrel.origin) * 1000.0
		shots = weapon_second.take_shots(8)
	elif second >= 0:
		# Not drawn yet: the game needs a barrel to name the gun and report its rounds, and the
		# gun is drawn only once it has them. The hand's own pointing stands in for it.
		var hand: XRController3D = left if inventory.second_hand() == "left" else right
		var frame := hand.global_transform
		aim = _to_native(-frame.basis.z.normalized())
		muzzle = _to_native(frame.origin) * 1000.0
		if aim.length_squared() < 0.25: aim = _to_native(-head.global_transform.basis.z.normalized())
	elif second < 0:
		weapon_second.take_shots(1 << 20)
	reply.encode_s32(148, VrGuns.to_native(second) + 1 if second >= 0 else 0)
	reply.encode_u32(152, shots)
	for axis in 3:
		reply.encode_float(156 + axis * 4, aim[axis])
		reply.encode_float(168 + axis * 4, muzzle[axis])
	sent_second = second

## The gun and the charges follow the hand that holds the weapon (the last one while empty).
func _set_weapon_hand() -> void:
	var side: String = inventory.native_hand()
	var second: String = inventory.second_hand()
	if not second.is_empty(): weapon_second.set_main(second)
	if side.is_empty(): return
	weapon_handler.set_main(side)
	ordnance.set_main(side)

## Dual wield: the second gun follows its hand, fed from the VR state once the game reports it
## (sent_second); it shows only while the main handler is not drawing that same gun.
func _update_second(hands: bool, now: float, delta: float, b_right: bool) -> void:
	var second: int = inventory.second_weapon() if hands else -1
	var other := "left" if weapon_handler.main_side == "right" else "right"
	weapon_handler.off_busy = hands and not inventory.second_hand().is_empty() and inventory.second_hand() == other
	ordnance.one_hand = hands and inventory._holds_weapon(ordnance.off_side())
	# The other hand holds the main gun (or anything): it does nothing with the second gun. The
	# M60 held alone is the one second gun with the other hand free: it takes the handguard.
	var second_free: bool = hands and inventory.second_weapon() == VrGuns.M60 and inventory.weapon_hand().is_empty() \
		and String(inventory.hands[weapon_second.off_side()].state) == "empty"
	weapon_second.off_busy = not second_free
	var later: String = inventory.later_weapon_hand() if hands else ""
	weapon_handler.pouch_shown = later.is_empty() or later == weapon_handler.main_side
	weapon_second.pouch_shown = later.is_empty() or later == weapon_second.main_side
	if second >= 0 and second == weapon_handler.weapon: second = -1
	# A new second gun waits for the game to report its rounds (one native frame); the M60
	# is fed here alone (endless, one round always ready).
	if second == VrGuns.M60:
		second_ammo = M60_ROUNDS
		second_max = 1
		second_ammo_for = second
	var known := second >= 0 and second_ammo_for == second
	if second != weapon_second.weapon and (known or second < 0):
		weapon_second.set_second(second, second_ammo, second_max, inventory.gun_memory.get(second, {}))
	elif known:
		weapon_second.set_second(second, second_ammo, second_max)
	if second >= 0 and second != weapon_second.weapon: second = -1
	weapon_second.world_scale = weapon_handler.world_scale
	weapon_second.world_parent = weapon_handler.world_parent
	weapon_second.world_camera = weapon_handler.world_camera
	weapon_second.world_up = weapon_handler.world_up
	weapon_second.update(second >= 0, now, delta, b_right and weapon_second.main_side == "right")
	# Remember each gun in a hand as its handler leaves it (kept when it is put away).
	for handler in [weapon_handler, weapon_second]:
		if (handler as VrWeapon).held and (handler as VrWeapon).gun != null:
			var state: Dictionary = (handler as VrWeapon).snapshot()
			if not state.is_empty(): inventory.gun_memory[int(state.weapon)] = state

## The guns in the hands for the watch (vr_firearm.gd ammo_status), each with its hand, left first.
func _guns_in_hands() -> Array:
	var shown: Array = []
	for handler in [weapon_handler, weapon_second]:
		var status: Dictionary = handler.ammo_status()
		if status.is_empty(): continue
		status["side"] = handler.main_side
		if handler.main_side == "left": shown.push_front(status)
		else: shown.append(status)
	return shown

## The M60's endless belt as the second gun's "total rounds" (never counted down).
const M60_ROUNDS := 999

## The size the scene is built at against the rest of the game: half in the jeep's tunnel
## (Alisson 2026-12-14: "in the next area the world is small, I feel like a giant").
var scene_scale_now := 1.0

## The floor under the player's head: Snake's eye less his standing eye height, at the size
## the scene is built at. In the half-size tunnel his eye is half as high above the jeep; the
## full height put the player's head under the jeep (Alisson 2026-12-14).
static func eye_ground(eye_y: float, standing: float, scale_of_scene: float) -> float:
	return eye_y - standing * scale_of_scene

static func scene_scale(flags: int) -> float:
	return 0.5 if flags & VIEW_M60_GUNNER and flags & VIEW_M60_HALF else 1.0

## The M60 exists only on the escape jeep (Alisson 2026-12-14: held earlier it shot the drums
## and skipped the scene): the game's flag, kept M60_GRACE seconds over a cut.
var m60_seen_at := -INF

static func m60_seen(flags: int, seen_at: float, now: float) -> float:
	return now if flags & VIEW_M60 else seen_at

static func m60_available(seen_at: float, now: float) -> bool:
	return now - seen_at <= M60_GRACE

## A hand's touch point in native world units; far outside the map while it is not tracked.
func _native_touch(side: String) -> Vector3:
	var point = inventory.touch_point(side)
	if point == null: return Vector3(1e6, 1e6, 1e6)
	return _to_native(origin.global_transform * (point as Vector3)) * 1000.0

static func _to_native(direction: Vector3) -> Vector3:
	return Vector3(direction.x, -direction.y, -direction.z)

func _push_eye(eye: Vector3) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	# Every native frame that moves Snake while a room-scale jump is under way (its steps, and
	# walls pushing him back) goes into the tracking centre at once (no smoothing), so the
	# player's head stays exactly where it is. Any other move carries the view with Snake, also
	# one that takes him away from the head meanwhile.
	var step := eye - eye_current
	step -= up * step.dot(up)
	if have_eye and step.length() >= 0.0005: eye_moved_at = now
	if have_eye and jump_sent and jump_wait_until > 0.0 and step.length() >= 0.0005 and step.length() < 1.5:
		var left_to_go := jump_target - eye
		left_to_go -= up * left_to_go.dot(up)
		if left_to_go.length() > jump_length + FOLLOW_SLACK:
			# Not the jump: the view goes along, and so does the spot under the head.
			jump_target += step
			jump_eye += step
			jump_last_move = now
		else:
			if not jump_landed:
				print("MGS_VR jump landed step=%s (%.3f m) centre=%s" % [step, step.length(), center])
			jump_landed = true
			jump_last_move = now
			var local_step := (flip * Basis(Vector3.UP, turn_yaw)).inverse() * step
			center += Vector3(local_step.x, 0, local_step.z)
			eye_previous = eye
			eye_current = eye
			eye_time = now
			last_anchor += step
			return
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

func _flat_menu() -> bool:
	return menu_active or photo_active

## The stick navigates a menu instead of walking Snake.
func _menu_input() -> bool:
	return _flat_menu() or title_active or menu_capture

## A photo is taken and saved on the display of the camera in the hand, not on the cinema screen.
func _photo_on_camera() -> bool:
	return photo_active and not inventory.camera_hand().is_empty()

func recenter() -> void:
	needs_recenter = true
	heading_set = false

## Snake's eyes are back. Ocelot's torture keeps its own recentre (_process_rig, _apply_recenter).
func _start_align() -> void:
	aligned_facing = Vector3.ZERO
	heading_set = not torture_active
	align_ticks = 0 if torture_active else ALIGN_TICKS
	if torture_active: return
	var local_head := head.transform
	center = Vector3(local_head.origin.x, 0, local_head.origin.z)
	seated_height = local_head.origin.y

## One game frame of the return: turn the view to Snake, then follow his heading. A camera cut
## that neither turned nor moved him leaves the view as the player had it: the headset never turns
## Snake's body, so it may well point away from where the player was looking.
func _align_view() -> void:
	if facing.length_squared() == 0.0: return
	var yaw := _local_yaw(flip.inverse() * facing)
	if aligned_facing != Vector3.ZERO:
		# On the jeep _ride_turn follows the heading once it runs.
		if is_nan(ride_yaw): turn_yaw += ride_step(_local_yaw(flip.inverse() * aligned_facing), yaw)
		aligned_facing = facing
		return
	var moved := eye_current - eye_before
	moved -= up * moved.dot(up)
	if not scene_shown and facing_before.length_squared() > 0.0 and moved.length() < KEEP_VIEW_DISTANCE \
			and absf(ride_step(_local_yaw(flip.inverse() * facing_before), yaw)) < KEEP_VIEW_ANGLE:
		return
	aligned_facing = facing
	turn_yaw = yaw - _local_yaw(-head.transform.basis.z)

## Manning the jeep: its turns turn the view with it (Snake's facing there is the jeep's
## heading plus the fixed gun angle, the stick no longer swings it).
var ride_yaw := NAN
## The seat on the jeep between two game frames (vr_ride.gd).
var ride := VrRide.new()

func _ride_turn(gameplay: bool) -> void:
	if not gameplay or not (native_flags & VIEW_M60_GUNNER) or facing.length_squared() == 0.0 or needs_recenter:
		ride_yaw = NAN
		return
	var yaw := ride.yaw if ride.active else _local_yaw(flip.inverse() * facing)
	turn_yaw += ride_step(ride_yaw, yaw)
	ride_yaw = yaw

## The turn from the last heading to this one (none the first time), the short way round.
## Snake's standing eye height (it sets the world scale), measured only while he stands on a
## known floor. Not on the escape jeep: his eye there is the jeep bed's plus his own above the
## road, which made the world smaller (Alisson 2026-12-14: "I feel like a giant in the jeep").
func _measure_height(eye_y: float, floor: int, stance: int) -> void:
	if floor <= -32000 or stance != 0 or native_flags & VIEW_M60_GUNNER: return
	var height := eye_y - float(floor)
	if height <= 1300.0 or height >= 1900.0: return
	if height_measured: standing_height = lerpf(standing_height, height, 0.2)
	else:
		height_samples.append(height)
		if height_samples.size() >= HEIGHT_SAMPLES:
			height_samples.sort()
			standing_height = height_samples[height_samples.size() / 2]
			height_measured = true

static func ride_step(previous: float, yaw: float) -> float:
	if is_nan(previous) or is_nan(yaw): return 0.0
	return wrapf(yaw - previous, -PI, PI)

func _local_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)

func _apply_recenter(gameplay: bool) -> void:
	var local_head := head.transform
	if gameplay and not scale_pending:
		# World scale: the game world at Solid Snake's real size. His standing eye height in
		# game units maps to a real 1.70 m eye, whatever the player's own height, so a shorter
		# player sees a bigger world (and a taller one a smaller world), as in real life.
		var wanted := clampf((standing_height / 1000.0) / SNAKE_EYE_METRES / world_size * scene_scale_now, 0.2, 2.0)
		if absf(wanted - origin.world_scale) > 0.001:
			origin.world_scale = wanted
			print("MGS_VR world scale=%.3f (Snake eye %.2f units = %.2f m, world size %d%%)" % [wanted, standing_height / 1000.0, SNAKE_EYE_METRES, int(world_size * 100.0)])
			# Recentre again next frame with the scaled tracking.
			scale_pending = true
			return
	scale_pending = false
	# Gameplay keeps the real head height (floor-level tracking); only x/z are recentred.
	center = Vector3(local_head.origin.x, 0, local_head.origin.z)
	seated_height = local_head.origin.y
	screen_yaw = _local_yaw(-local_head.basis.z)
	if gameplay and facing.length_squared() > 0 and not heading_set:
		var head_forward := -local_head.basis.z
		# Ocelot's torture starts mid-shock, maybe with the head looking straight down (or up): the
		# top of the head then tells where the face is turned (no effect when looking level).
		if torture_active: head_forward -= local_head.basis.y * head_forward.y
		var local_facing := flip.inverse() * facing
		turn_yaw = _local_yaw(local_facing) - _local_yaw(head_forward)
	needs_recenter = false

func _process(delta: float) -> void:
	if interface == null: return
	var rig_started := Time.get_ticks_usec()
	_process_rig(delta)
	VrPerf.add("rig", rig_started)

func _process_rig(delta: float) -> void:
	tracking_watch.update(Time.get_ticks_usec() / 1000000.0)
	var gameplay := (native_flags & VIEW_GAMEPLAY) != 0 and have_eye
	_update_up()
	# The torture's eye is fixed: Snake is strapped in and cannot be turned.
	if not torture_active: _update_turn(delta)
	ride.advance(delta, Time.get_ticks_usec() / 1000000.0)
	_ride_turn(gameplay)
	# Hands, guns and magazines keep their real size under the XROrigin world scale.
	var scale_now := origin.world_scale
	left_hand.set_world_scale(scale_now)
	right_hand.set_world_scale(scale_now)
	weapon_handler.world_scale = scale_now
	ordnance.world_scale = scale_now
	weapon_handler.world_parent = scene_view
	weapon_handler.world_camera = scene_view.camera
	inventory.set_palms(left_hand.palm_in_controller * scale_now, right_hand.palm_in_controller * scale_now)
	inventory.world_scale = scale_now
	weapon_handler.world_up = up
	var t := Time.get_ticks_usec()
	effects.update(delta)
	VrPerf.add("effects", t)
	inventory.photo_screen = flat_screen if photo_active and gameplay else null
	_update_buttons(gameplay and not _flat_menu(), delta)
	t = Time.get_ticks_usec()
	if gameplay and not previous_gameplay:
		needs_recenter = true
		height_samples.clear()
		height_measured = false
		# Ocelot's torture switches to the eye in Snake's head mid-shock: recentre at once (the
		# height from earlier gameplay stands), or the view sits turned away for HEIGHT_WAIT.
		# On the jeep his height is never measured (_measure_height): nothing to wait for.
		height_wait_until = Time.get_ticks_usec() / 1000000.0 + (0.0 if torture_active or native_flags & VIEW_M60_GUNNER else HEIGHT_WAIT)
	if gameplay and not height_measured and Time.get_ticks_usec() / 1000000.0 >= height_wait_until: height_measured = true
	# The view is recentred (and the world rescaled) once the fresh height is known.
	if needs_recenter and (height_measured or not gameplay): _apply_recenter(gameplay)
	previous_gameplay = gameplay
	var basis := flip * Basis(Vector3.UP, turn_yaw)
	var now := Time.get_ticks_usec() / 1000000.0
	var anchor: Vector3
	if gameplay:
		anchor = ride.position if ride.active else _smoothed_eye(now)
		# The view rides on Snake; a room-scale jump is taken out of it in _push_eye.
		last_anchor = anchor
		have_anchor = true
	else:
		# Cinema screen: the head sits on the native camera, whatever the player's height.
		anchor = scene_view.camera.global_transform.origin - basis * Vector3(0, seated_height, 0)
		have_anchor = false
	var offset := head.transform.origin - center
	var horizontal := Vector2(offset.x, offset.z)
	# Cinema screen only: in gameplay the head is never pulled back towards Snake.
	if not gameplay and horizontal.length() > MAX_HEAD_OFFSET:
		horizontal = horizontal.normalized() * MAX_HEAD_OFFSET
		center = head.transform.origin - Vector3(horizontal.x, offset.y, horizontal.y)
	_update_follow(gameplay, basis, anchor, Vector3(horizontal.x, 0, horizontal.y))
	VrPerf.add("follow", t)
	if gameplay: anchor += up * _floor_lift(now)
	origin.global_transform = Transform3D(basis, anchor - basis * center)
	# Ocelot's torture: the view keeps inside Snake's field of view (soft limit, vr_torture.gd).
	if gameplay and torture_active:
		origin.global_transform = torture.limit_view(head.global_transform, up) * origin.global_transform
	# Codec, title, options and saves open on the cinema screen with the world hidden.
	var theater := not gameplay or (_flat_menu() and not _photo_on_camera())
	head.environment = theater_environment if theater else null
	var world_mask: int = scene_view.camera.cull_mask
	t = Time.get_ticks_usec()
	vision.update(not theater, vision_mode, inventory.native_item, vision_tick, origin.world_scale, inventory.worn_mask())
	VrPerf.add("vision", t)
	t = Time.get_ticks_usec()
	head.cull_mask = VR_LAYER if theater else (world_mask | VR_LAYER | vision.extra_layers())
	torture.update(gameplay and torture_active and not theater, head.global_transform, facing, up, origin.world_scale)
	overlays.update(gameplay and not theater, up)
	head_boxes.update(gameplay and not theater)
	wall_blackout.update(gameplay and not theater and not torture_active,
		_to_native(head.global_transform.origin) * 1000.0, delta)
	VrPerf.add("torture", t)
	var show_screen := theater
	if show_screen and not screen.visible:
		# Bring the virtual screen in front of wherever the player is looking now.
		screen_yaw = _local_yaw(-head.transform.basis.z)
	screen.visible = show_screen
	_place_held(gameplay and not theater)
	t = Time.get_ticks_usec()
	_update_body(not torture_active, delta, theater)
	VrPerf.add("body", t)
	if screen.visible:
		var facing_basis := Basis(Vector3.UP, screen_yaw)
		screen.transform = Transform3D(facing_basis, center + Vector3(0, seated_height, 0) + facing_basis * Vector3(0, 0, -2.2))
	if recorder != null:
		t = Time.get_ticks_usec()
		recorder.update(delta, head, interface, up)
		VrPerf.add("recorder", t)

## The cinema's dark room. It has no lamps: a soft light like the screen's keeps the gloves and the
## body from being black shapes (the screen itself is unshaded).
func build_theater() -> void:
	theater_environment.background_mode = Environment.BG_COLOR
	theater_environment.background_color = Color(0.02, 0.02, 0.025)
	theater_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	theater_environment.ambient_light_color = Color(0.80, 0.88, 1.0)
	theater_environment.ambient_light_energy = 1.0

## Snake's floor in the tracking space (origin's frame): the view is lowered under a standing player
## by Snake's stance (as in exchange) and by the launcher's height adjustment.
static func body_floor(stance: int, standing: float, offset: float) -> float:
	return (standing * (0.8 if stance == 2 else 0.42 if stance == 1 else 0.0) - offset) / 1000.0

## The view is lowered for a standing player. One who sits or lies down as well would have the eyes under
## Snake's floor (a black view): it is raised by what is missing. Then the head moves freely again, between
## just above the floor and a little over the eye height of Snake's stance.
const EYE_OVER_FLOOR := 0.16
## At the change of stance itself: where a standing player's eyes are when Snake lies.
const EYE_LYING := 0.29
const EYE_OVER_STANCE := 0.25
## What the view is raised by now, and how far Snake's floor still is from its place (_update_body).
var floor_lift := 0.0
var floor_lag := 0.0
var lift := 0.0
var lift_stance := 0
## A change of stance: from these two, along with the view's own way down or up (_smoothed_eye).
var change_from := Vector2.ZERO
var change_time := -INF
var change_interval := 0.0

func _floor_lift(now: float) -> float:
	var stance: int = 0 if native_flags & VIEW_M60_GUNNER or torture_active else inventory.stance
	if stance != lift_stance:
		lift = maxf(EYE_LYING - head.transform.origin.y + body_floor(stance, standing_height, height_offset), 0.0)
		change_from = Vector2(floor_lift, body_floor(lift_stance, standing_height, height_offset) + floor_lag)
		change_time = eye_time if eye_previous != eye_current else -INF
		change_interval = eye_interval
	lift_stance = stance
	var ground := body_floor(stance, standing_height, height_offset)
	var eye := head.transform.origin.y - ground
	var missing := maxf(EYE_OVER_FLOOR - eye, 0.0)
	lift = clampf(lift, missing, maxf(missing, standing_height / 1000.0 - body_floor(stance, standing_height, 0.0) + EYE_OVER_STANCE - eye)) if stance != 0 else 0.0
	var part := clampf((now - change_time) / maxf(change_interval, 0.001), 0.0, 1.0)
	floor_lift = lerpf(change_from.x, lift, part)
	floor_lag = (change_from.y - ground) * (1.0 - part)
	return floor_lift

## Snake's body, unless the launcher turned it off. The game plays without it: a model that does not
## load leaves the gloves alone, as with the option off.
func build_body() -> void:
	if not VrBody.enabled(): return
	body = VrBody.new()
	var error := body.setup(VR_LAYER)
	if error.is_empty():
		origin.add_child(body)
		return
	push_warning("MGS_VR " + error)
	body.free()
	body = null

## The gun that the watch's hand supports (vr_grips.json key), "" when none.
func _watch_gun() -> String:
	if weapon_handler == null or not weapon_handler.support or weapon_handler.off_side() != "left" or not left_hand.claimed: return ""
	return weapon_handler.settings.get("grips", "")

## The hand on the grip of a long gun that the other hand supports, else null.
func _long_gun_hand() -> VrHand:
	if weapon_handler == null or not weapon_handler.support or not weapon_handler.settings.get("two_handed", false): return null
	if not left_hand.visible or not right_hand.visible: return null
	return left_hand if weapon_handler.main_side == "left" else right_hand

## Snake's body, after the head and both gloves have their place for this frame. `cinema`: menus,
## Codec and cutscenes on the virtual screen. The player stands there on their own floor, whatever
## Snake does in the scene.
func _update_body(shown: bool, delta: float, cinema := false) -> void:
	if body == null: return
	# A cut, not a movement: the feet and the stance start over.
	if cinema != body.cinema: body.restart()
	body.cinema = cinema
	var gloves := {}
	var to_origin := origin.global_transform.affine_inverse()
	for pair in [["left", left_hand], ["right", right_hand]]:
		var hand: VrHand = pair[1]
		if hand.visible: gloves[pair[0]] = to_origin * hand.visible_frame()
		body.empty["L" if pair[0] == "left" else "R"] = hand.visible and not hand.holding
	var aboard := not cinema and (native_flags & VIEW_M60_GUNNER) != 0
	var stance: int = 0 if aboard or cinema else inventory.stance
	var floor_y := 0.0 if cinema else body_floor(stance, standing_height, height_offset) + floor_lag - floor_lift
	# Both hands at a long gun: the chest turns for it.
	var gun_hand := _long_gun_hand()
	if gun_hand != null: body.gun_side = -1.0 if gun_hand == left_hand else 1.0
	body.long_gun = Vector3.ZERO
	body.shoulder_tube = weapon_handler != null and weapon_handler.settings.get("shoulder_tube", false)
	if gun_hand != null: body.long_gun = to_origin * (left_hand if gun_hand == right_hand else right_hand).visible_frame().origin - to_origin * gun_hand.visible_frame().origin
	body.update(shown, head.transform, -inventory._yaw_frame().basis.z, floor_y,
		stance, gloves, origin.world_scale, delta)
	if watch != null:
		if shown and left_hand.visible: watch.wear_on_sleeve(origin.global_transform * body.watch_frame(), _watch_gun(), delta)
		else: watch.wear_on_glove()
	if not shown: return
	body.set_cloak(inventory.cloaked(), delta)
	# The jeep's bed and a cardboard box have no room for the legs.
	body.show_legs(cinema or (not aboard and not VrInventory.BOXES.any(inventory.item_on)))
	# The inventory hides the vest with everything else it shows on the cinema screen.
	body.wear_vest(inventory.armor_worn and not cinema)
	if inventory.armor_worn and inventory.armor_view != null:
		inventory.armor_view.global_transform = origin.global_transform * body.vest_frame()

## Target: put Snake's latest eye under the player's head, in one jump once the player
## stops (or has walked well away). One jump at a time: the next is measured only after Snake
## has landed, so late replies never add up into an overshoot that swings him around.
func _update_follow(gameplay: bool, basis: Basis, anchor: Vector3, local_offset: Vector3) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	if _left_stick() != Vector2.ZERO: stick_last = now
	# Holding a guard: don't pull Snake back under the head, or the guard (held at most 800
	# from Snake) breaks free and raises the alarm. Snake catches up after letting go.
	# The stick walks him itself: no jump then.
	# Manning the jeep: Snake rides on it, he is never moved under the head (the jump would
	# hold the view back while the jeep drives on, leaving the player behind).
	if not gameplay or not room_scale or _flat_menu() or inventory.grabbing() or torture_active or _left_stick() != Vector2.ZERO \
			or native_flags & VIEW_M60_GUNNER:
		body_shift = Vector3.ZERO
		jump_wait_until = 0.0
		jump_blocked = false
		return
	var target := anchor + basis * local_offset
	var drift := target - still_point
	drift -= up * drift.dot(up)
	if drift.length() > FOLLOW_STILL_RADIUS:
		still_point = target
		still_since = now
	if body_shift != Vector3.ZERO: return
	if jump_wait_until > 0.0:
		if not jump_sent: return
		if jump_landed:
			# Still moving: the jump (and the walls' push back) has not settled yet.
			if now - jump_last_move < FOLLOW_SETTLE_TIME and now - jump_sent_at < FOLLOW_JUMP_MAX: return
		elif now < jump_wait_until: return
		var landed := eye_current - jump_eye
		landed -= up * landed.dot(up)
		# Nothing moved in time, or walls cut the jump short: a wall is in the way of this spot.
		if landed.length() < jump_length * FOLLOW_BLOCKED_PART:
			print("MGS_VR jump blocked at %s (%.3f of %.3f m)" % [target, landed.length(), jump_length])
			jump_blocked = true
			jump_blocked_at = target
		jump_wait_until = 0.0
	var shift := target - eye_current
	shift -= up * shift.dot(up)
	var distance := shift.length()
	if jump_blocked:
		var moved_on := target - jump_blocked_at
		moved_on -= up * moved_on.dot(up)
		if moved_on.length() < FOLLOW_START: return
		jump_blocked = false
	# Snake is still walking (the stick was just let go) or being moved by the game: wait.
	if now - stick_last < FOLLOW_STICK_TIME or now - eye_moved_at < FOLLOW_SETTLE_TIME: return
	var still := now - still_since >= FOLLOW_STILL_TIME
	if (still and distance > FOLLOW_START) or distance > FOLLOW_MOVING:
		body_shift = shift
		jump_eye = eye_current
		jump_length = distance
		jump_target = eye_current + shift
		jump_landed = false
		jump_sent = false
		jump_wait_until = now + FOLLOW_LAND_TIMEOUT

## The game's model of the weapon/item Snake holds is hidden during gameplay: the hands show
## our VR models instead. Outside gameplay it gets its own transform back.
func _place_held(active: bool) -> void:
	var entry = scene_view.instances.get(held_id) if active and held_id != 0 else null
	var node: Node3D = entry.node if entry != null else null
	if held_node != null and held_node != node and is_instance_valid(held_node):
		held_node.transform = Transform3D.IDENTITY
	held_node = node
	# Every weapon and item has its own VR model now (vr_firearm.gd, vr_ordnance.gd, the
	# inventory's hand views): the game's held model is always shrunk out of sight, so a
	# claymore or an item never shows twice (old + new) in the hand.
	if node != null: node.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), right.global_transform.origin)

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

## Buttons that skip a cutscene (native demo): A and B on the right controller, X and Y on the
## left. Only the face buttons (user's choice, 2026-12-12): the trigger and the grip hold the
## guns, and squeezing one as a scene started skipped it by accident.
const CUTSCENE_SKIP_BUTTONS: Array[StringName] = [&"ax_button", &"by_button"]

## The controller asks to skip the cutscene. Untyped, so a test can pass a stand-in controller.
static func skips_cutscene(controller) -> bool:
	for action in CUTSCENE_SKIP_BUTTONS:
		if controller.is_button_pressed(action): return true
	return false

## The thumb rests on the controller: on a face button, the stick or the thumb rest (touch
## sensors, see openxr_action_map.tres), or presses one of them.
func _thumb_down(controller: XRController3D) -> bool:
	for action in [&"ax_touch", &"by_touch", &"primary_touch", &"thumbrest_touch", &"ax_button", &"by_button", &"primary_click", &"menu_button"]:
		if controller.is_button_pressed(action): return true
	return false

## Controls:
##  gameplay: X crouch (Cross), Y Codec (Select), left menu button Start (pause) (any button on the title), A hold = press against the wall,
##            B = drop the magazine (see vr_weapon.gd for reloading by hand), a closed fist hits what it touches;
##  menus and cinema screen: A = Circle (confirm), B = Cross (cancel), right grip = Triangle.
##  hands: see vr_inventory.gd (radar, backpack, holsters, grip holds / trigger uses,
##         empty-hand grab, fling throw, shake neck snap) and vr_weapon.gd (magazines).
func _update_buttons(gameplay: bool, delta: float) -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	var bits := 0
	gameplay_input = gameplay
	var t := Time.get_ticks_usec()
	# Free gloves follow the controllers' finger sensors (vr_hand.gd set_tracking).
	for pair in [[left_hand, left], [right_hand, right]]:
		var controller: XRController3D = pair[1]
		(pair[0] as VrHand).set_tracking(controller.get_float(&"trigger"), controller.get_float(&"grip"),
			_pressed(controller, &"trigger_touch"), _thumb_down(controller), delta)
	# Gun, items and ordnance hold the gloves on their grip poses (vr_grips.json, reloaded
	# when it changes); a glove nobody holds this frame goes back to the controller curl.
	VrPerf.add("fingers", t)
	t = Time.get_ticks_usec()
	VrGrips.refresh(now)
	VrPerf.add("grips_json", t)
	t = Time.get_ticks_usec()
	left_hand.begin_frame()
	right_hand.begin_frame()
	if _pressed(left, &"ax_button"): bits |= PAD_CROSS
	# Y is Select (Codec). In Ocelot's torture Select gives up: there it takes both stick clicks
	# (L3 + R3), as the torture panel says, so a stray Y never ends the game.
	if torture_active:
		if _pressed(left, &"primary_click") and _pressed(right, &"primary_click"): bits |= PAD_SELECT
	elif _pressed(left, &"by_button"): bits |= PAD_SELECT
	# Start (pause) is the left controller's menu button (user's choice, 2026-11-28). The
	# left stick click is no longer Start: a click while walking paused the game.
	if _pressed(left, &"menu_button"): bits |= PAD_START
	# Title screen: any button starts.
	if title_active:
		for controller in [left, right]:
			for action in [&"ax_button", &"by_button"]:
				if _pressed(controller, action): bits |= PAD_START
			if controller.get_float(&"trigger") > 0.6 or controller.get_float(&"grip") > 0.6: bits |= PAD_START
	var a := _pressed(right, &"ax_button")
	var b := _pressed(right, &"by_button")
	# A held in gameplay keeps the wall press until A is let go, also through a camera switch
	# that shows the cinema screen for a moment (the blast furnace ledge corner, s13a): losing
	# the press there grew Snake's collision back and the walls pushed him into the lava.
	# While it stays held, A is not Circle.
	wall_hold = a and (gameplay or wall_hold)
	if not gameplay:
		if a and not wall_hold: bits |= PAD_CIRCLE
		if b: bits |= PAD_CROSS
		# Cutscenes (native demos): A, B, X or Y skips (skips_cutscene).
		if native_flags & VIEW_CUTSCENE and not _flat_menu():
			for controller in [left, right]:
				if skips_cutscene(controller): bits |= PAD_START
		var grip_closed := right.get_float(&"grip") > 0.6
		if not grip_closed: grip_triangle_armed = true
		elif grip_triangle_armed: bits |= PAD_TRIANGLE
	else:
		grip_triangle_armed = false
	for pair in [[left, "left"], [right, "right"]]:
		# Punches only with an empty hand.
		# On the cinema screen of an in-game scene (not a demo, not a menu), a punch is still a
		# Circle press: Ocelot's torture and other scripted button mashing.
		var cinema_punch := not gameplay and not _flat_menu() and not title_active and (native_flags & VIEW_CUTSCENE) == 0
		if _detect_punch(pair[0], pair[1], delta, now) and (cinema_punch or (gameplay and inventory.hand_empty(pair[1]) and not inventory.grabbing())):
			# In play the fist's touch hits (FIST_LEFT / FIST_RIGHT) and Snake keeps walking: the
			# swing only knocks on a wall in front of the fist. Circle on the cinema screen and to
			# resist in Ocelot's torture.
			if cinema_punch or torture_active:
				punch_queue = mini(punch_queue + 1, 3)
			punched = true
			punch_position = (pair[0] as XRController3D).global_transform.origin
		# The trigger of an empty hand is the "use" button: an elevator call button answers it.
		# So does the trigger of the hand holding the PAL key: the terminal takes the key.
		var use_key: String = str(pair[1]) + "_use"
		var trigger_down := (pair[0] as XRController3D).get_float(&"trigger") > 0.6
		if trigger_down and not ui_state.get(use_key, false) and gameplay and not torture_active and inventory.hand_uses(pair[1]) and not inventory.grabbing() and not weapon_handler.zoom_hand(str(pair[1])):
			use_pressed = true
		ui_state[use_key] = trigger_down
	fist_bits = 0
	if gameplay and not torture_active and not inventory.grabbing():
		for pair in [[left, "left", FIST_LEFT], [right, "right", FIST_RIGHT]]:
			var controller: XRController3D = pair[0]
			if controller.get_has_tracking_data() and inventory.hand_empty(pair[1]) and \
					controller.get_float(&"trigger") > FIST_CLOSED and controller.get_float(&"grip") > FIST_CLOSED:
				fist_bits |= int(pair[2])
	if now >= punch_press_until and punch_queue > 0 and now >= punch_next_at:
		punch_queue -= 1
		punch_press_until = now + PUNCH_PULSE
		punch_next_at = punch_press_until + PUNCH_GAP
	if now < punch_press_until: bits |= PAD_CIRCLE
	VrPerf.add("buttons", t)
	_set_weapon_hand()
	# Ocelot's torture, first-person part: Snake's hands are strapped down. The gloves are hidden
	# and the hands hold, grab and use nothing (radar, backpack, holsters, guns); fist punches still
	# resist (Circle). The torture's cinema shots keep the gloves.
	var hands := gameplay and not torture_active
	_show_hands(not torture_active)
	t = Time.get_ticks_usec()
	# B ejects the magazine of the gun in the right hand (dual wield: one gun per hand).
	var dual := hands and not inventory.second_hand().is_empty()
	weapon_handler.update(hands and inventory.holding_weapon(), now, delta, b and hands and (not dual or weapon_handler.main_side == "right"))
	_update_second(hands, now, delta, b and hands)
	if watch != null: watch.set_guns(_guns_in_hands())
	# The free hand took the grip of a gun held only at its support: it is the gun hand again.
	for handler in [weapon_handler, weapon_second]:
		if handler.take_regrip(): inventory.pass_weapon(handler.main_side)
	VrPerf.add("weapon", t)
	# The gun (magazines, slide, support grip) and ordnance (grenade pin, C4 remote) can claim the left hand.
	var claims := func(side: String) -> bool: return weapon_handler.claims(side) or weapon_second.claims(side) or ordnance.claims(side)
	t = Time.get_ticks_usec()
	var hand_bits := inventory.update(hands, now, delta, claims)
	VrPerf.add("inventory", t)
	t = Time.get_ticks_usec()
	_set_weapon_hand()
	ordnance.set_epoch(int(inventory._snapshot().get("epoch", -1)))
	ordnance.c4_owned = inventory.c4_owned()
	ordnance.update(hands and inventory.holding_weapon(), weapon_handler.weapon, inventory.hand_empty(ordnance.off_side()), now, delta, hands)
	hand_bits = ordnance.filter(hand_bits, now)
	# A thrown grenade leaves the hand empty: the next one must be taken again.
	if ordnance.take_thrown(): inventory.empty_weapon_hand()
	# The time bomb in a hand is aimed like a grenade; the trigger has thrown it when
	# take_item_thrown says so (vr_inventory.gd), and its arc then stays frozen for the game.
	var bomb_side := inventory.thrower_hand() if hands else ""
	var bomb_controller: XRController3D = null
	if not bomb_side.is_empty(): bomb_controller = left if bomb_side == "left" else right
	if inventory.take_item_thrown(): ordnance.throw_item(now)
	ordnance.aim_item(bomb_controller, inventory.held_point(bomb_side) if bomb_controller != null else Vector3.ZERO, now)
	VrPerf.add("ordnance", t)
	t = Time.get_ticks_usec()
	left_hand.end_frame()
	right_hand.end_frame()
	# Stealth camouflage on: the gloves are see-through too.
	left_hand.set_cloak(inventory.cloaked(), delta)
	right_hand.set_cloak(inventory.cloaked(), delta)
	VrPerf.add("gloves", t)
	if hand_bits & VrInventory.PadBits.THROW: throw_pending = true
	bits |= hand_bits & 0xffff
	var recenter_button := _pressed(right, &"primary_click")
	if recenter_button and not ui_state.get("recenter", false): recenter()
	ui_state["recenter"] = recenter_button
	# A stick still held from walking when a menu opens moves nothing until it is let go.
	if _menu_input() and not menu_input_before: menu_nav.wait_for_release()
	menu_input_before = _menu_input()
	var step := menu_nav.update(left.get_vector2(&"primary"), now)
	# Menus the native game draws itself read the step as a short D-pad press.
	if step != VrMenuNav.NONE and _menu_input() and not menu_capture:
		menu_pulse_bits = MENU_PAD[step]
		menu_pulse_until = now + MENU_PULSE
	if now < menu_pulse_until and _menu_input() and not menu_capture: bits |= menu_pulse_bits
	pad_bits = bits
	_emit_ui_actions(bits, step)

## Gloves on or off. Everything the controllers carry goes with them (gloves, a glove snapped
## onto a held object, held items), and the watch on the left glove.
func _show_hands(on: bool) -> void:
	for node in [left, right, left_hand, right_hand]:
		if (node as Node3D).visible != on: (node as Node3D).visible = on
	if watch != null and (watch as Node3D).visible != on: (watch as Node3D).visible = on

const MENU_PAD := {VrMenuNav.UP: PAD_UP, VrMenuNav.DOWN: PAD_DOWN, VrMenuNav.LEFT: PAD_LEFT, VrMenuNav.RIGHT: PAD_RIGHT}
const MENU_ACTIONS := {VrMenuNav.UP: "ui_up", VrMenuNav.DOWN: "ui_down", VrMenuNav.LEFT: "ui_left", VrMenuNav.RIGHT: "ui_right"}

## Godot-owned menus (title, options, save, Codec, inventory actions) read Godot input actions.
## Each menu step is one press (released the next frame), so a held stick repeats at the
## virtual D-pad's pace and never faster.
func _emit_ui_actions(bits: int, step: int) -> void:
	var states := {
		"ui_accept": bits & PAD_CIRCLE != 0,
		"ui_cancel": bits & PAD_CROSS != 0,
		"mgs_start": bits & PAD_START != 0,
	}
	for direction in MENU_ACTIONS:
		var action: String = MENU_ACTIONS[direction]
		# A repeat lands while the last press is still down: release it first.
		if direction == step and ui_state.get(action, false): _send_action(action, false)
		states[action] = direction == step
	for action in states:
		var held: bool = states[action]
		if held == ui_state.get(action, false): continue
		_send_action(action, held)

func _send_action(action: String, held: bool) -> void:
	ui_state[action] = held
	var event := InputEventAction.new()
	event.action = action
	event.pressed = held
	event.strength = 1.0 if held else 0.0
	Input.parse_input_event(event)

func _detect_punch(controller: XRController3D, side: String, delta: float, now: float) -> bool:
	var position := controller.transform.origin
	var previous: Vector3 = hand_previous.get(side, position)
	hand_previous[side] = position
	if delta <= 0.0 or not controller.get_has_tracking_data(): return false
	var fist := controller.get_float(&"trigger") > FIST_CLOSED and controller.get_float(&"grip") > FIST_CLOSED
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

func buttons() -> int:
	return pad_bits

## The radar tablet's horizontal offset from Snake, in native units (x, z): the tablet's radar
## draws its white dot where the tablet is, not where Snake's body is (room scale moves him
## under the head with a delay, so the dot would drift while the player stands still).
## Zero outside gameplay. Snake is the smoothed anchor the origin is placed on, so the
## offset is steady while the stick walks him (the tablet moves with that same anchor).
func radar_offset() -> Vector2:
	if not have_anchor or inventory == null: return Vector2.ZERO
	return horizontal_native_offset(inventory.radar.global_transform.origin, last_anchor, up)

## World point minus Snake's anchor, without the up component, in native units (x, z).
static func horizontal_native_offset(point: Vector3, anchor: Vector3, up_axis: Vector3) -> Vector2:
	var shift := point - anchor
	shift -= up_axis * shift.dot(up_axis)
	return Vector2(shift.x / NATIVE_TO_GODOT.x, shift.z / NATIVE_TO_GODOT.z)
