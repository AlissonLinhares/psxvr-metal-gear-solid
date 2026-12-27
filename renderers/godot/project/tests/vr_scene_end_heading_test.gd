extends SceneTree
## Coming back from a scene to Snake's eyes (vr_rig.gd, Alisson 2026-12-15: "when a cutscene ends
## my view returns to where I was looking before, not to where Snake is looking"). The whole loop
## runs here: the rig's VR state and reply, a stand-in game whose Snake walks along the reply's
## stick and direction, and the rendered frames in between.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrRig = preload("res://vr_rig.gd")
const VrWeapon = preload("res://vr_firearm.gd")
const VrHand = preload("res://vr_hand.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrInventory = preload("res://vr_inventory.gd")

class FakeView extends Node3D:
	var instances := {}
	var camera := Camera3D.new()
	var metadata_camera := Camera3D.new()

const LAYER := 1 << 16
const STANDING := 1450
var failures := 0
var rig
var sticks := {}
# The stand-in game: Snake's heading (degrees, 0 = native +z) and position, and what its camera
# actor published last tick (it runs before Snake's, so its heading is one tick old).
var heading := 0.0
var camera_heading := 0.0
var snake := Vector3.ZERO
var stance := 0
var extra_flags := 0
var stick_replies := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func _build() -> void:
	for side in ["left_hand", "right_hand"]:
		var tracker := XRControllerTracker.new()
		tracker.name = side
		tracker.type = XRServer.TRACKER_CONTROLLER
		XRServer.add_tracker(tracker)
		sticks[side] = tracker
	rig = VrRig.new()
	root.add_child(rig)
	rig.scene_view = FakeView.new()
	root.add_child(rig.scene_view)
	rig.scene_view.add_child(rig.scene_view.camera)
	# A level native camera: Godot's up is down there (native y points down).
	rig.scene_view.camera.basis = Basis(Vector3.RIGHT, PI)
	rig.add_child(rig.viewport)
	rig.viewport.add_child(rig.origin)
	rig.origin.add_child(rig.head)
	rig.left.tracker = &"left_hand"
	rig.right.tracker = &"right_hand"
	rig.origin.add_child(rig.left)
	rig.origin.add_child(rig.right)
	rig.left_hand = VrHand.new()
	rig.right_hand = VrHand.new()
	for pair in [[rig.left, rig.left_hand, "left"], [rig.right, rig.right_hand, "right"]]:
		var error: String = pair[1].load_hand(pair[2], LAYER)
		check(error.is_empty(), error)
		pair[0].add_child(pair[1])
	rig.head.add_child(rig.vision)
	rig.vision.setup(rig.head, LAYER, null, null, func(message): check(false, str(message)))
	rig.weapon_handler = VrWeapon.new()
	rig.origin.add_child(rig.weapon_handler)
	rig.weapon_handler.setup(LAYER, rig.head, rig.left, rig.right, rig.left_hand, rig.right_hand)
	rig.weapon_second = VrWeapon.new()
	rig.origin.add_child(rig.weapon_second)
	rig.weapon_second.setup(LAYER, rig.head, rig.left, rig.right, rig.left_hand, rig.right_hand, false)
	rig.viewport.add_child(rig.effects)
	rig.effects.setup(LAYER)
	rig.viewport.add_child(rig.overlays)
	rig.overlays.setup(LAYER, rig.head)
	rig.wall_blackout.setup(LAYER, rig.head)
	rig.viewport.add_child(rig.torture)
	rig.torture.setup(LAYER, rig.head)
	rig.ordnance = VrOrdnance.new()
	rig.origin.add_child(rig.ordnance)
	rig.ordnance.setup(LAYER, rig.left, rig.right, rig.left_hand, rig.right_hand)
	rig.inventory = VrInventory.new()
	rig.origin.add_child(rig.inventory)
	rig.inventory.setup(LAYER, rig.scene_view, null, null, rig.head, rig.left, rig.right)
	rig.origin.add_child(rig.screen)

func stick(side: String, value: Vector2) -> void:
	sticks[side].set_input(&"primary", value)

## The player's head in the play space: turned `degrees` to the left, standing at `at`.
func look(degrees: float, at := Vector3(0, 1.7, 0)) -> void:
	rig.head.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)), at)

func direction(degrees: float) -> Vector2:
	return Vector2(sin(deg_to_rad(degrees)), cos(deg_to_rad(degrees)))

## The game heading the player looks along, in degrees.
func view_heading() -> float:
	var forward: Vector3 = VrRig._to_native(-rig.head.global_transform.basis.z)
	return rad_to_deg(atan2(forward.x, forward.z))

func off(a: float, b: float) -> float:
	return absf(wrapf(a - b, -180.0, 180.0))

## One native tick (state out, reply in, Snake moves) and the rendered frames after it.
func tick(flags: int, frames := 2) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(656)
	payload.encode_u32(0, 1)
	payload.encode_u32(4, flags | (extra_flags if flags & VrRig.VIEW_GAMEPLAY else 0))
	if flags & VrRig.VIEW_GAMEPLAY:
		var floor_y := int(snake.y)
		payload.encode_s32(8, int(snake.x))
		payload.encode_s32(12, floor_y + (STANDING if stance == 0 else 800))
		payload.encode_s32(16, int(snake.z))
		var facing := direction(camera_heading) * 4096.0
		payload.encode_s32(20, int(facing.x))
		payload.encode_s32(24, int(facing.y))
		payload.encode_s32(28, floor_y)
		payload.encode_s32(32, int(snake.x))
		payload.encode_s32(36, int(snake.z))
		payload.encode_u32(112, stance)
	payload.encode_s32(44, -1)
	payload.encode_s32(116, -1)
	var reply: PackedByteArray = rig.exchange(payload)
	camera_heading = heading
	if flags & VrRig.VIEW_GAMEPLAY and reply.decode_u32(4) & VrRig.STICK_ACTIVE:
		# Native: the stick turns Snake along the direction the headset gave, and walks him.
		stick_replies += 1
		var ahead := Vector2(reply.decode_float(20), reply.decode_float(24))
		var tilt := Vector2(reply.decode_float(28), reply.decode_float(32))
		heading = rad_to_deg(atan2(ahead.x, ahead.y)) + rad_to_deg(atan2(tilt.x, tilt.y))
		var step := direction(heading) * 60.0
		snake += Vector3(step.x, 0, step.y)
	for frame in frames: rig._process_rig(1.0 / 72.0)
	return reply

func ticks(count: int, flags: int) -> void:
	for index in count: tick(flags)

const PLAY := VrRig.VIEW_GAMEPLAY
const DEMO := VrRig.VIEW_CUTSCENE

## Settled play with Snake and the player both looking along `degrees`.
func play(degrees: float) -> void:
	stick("left_hand", Vector2.ZERO)
	stick("right_hand", Vector2.ZERO)
	stance = 0
	extra_flags = 0
	heading = degrees
	camera_heading = degrees
	look(0.0)
	ticks(14, PLAY)
	rig.recenter()
	ticks(3, PLAY)
	check(off(view_heading(), degrees) < 1.0, "Setup: the view is at %.0f, not %.0f" % [view_heading(), degrees])

func run() -> void:
	_build()
	_demo_turns_the_view()
	_stick_held()
	_height_unknown()
	_late_height_keeps_the_player()
	_short_cut()
	_short_cut_with_a_turn()
	_broken_return()
	_torture()
	_jeep()
	_manual()
	for side in sticks: XRServer.remove_tracker(sticks[side])
	rig.scene_view.metadata_camera.free()
	rig.scene_view.free()
	Cleanup.free_unready(rig)
	# Parsed gun models kept for the whole game (vr_guns.gd).
	for model in VrGuns._parsed_files.values(): model.free()
	VrGuns._parsed_files.clear()
	if failures == 0: print("PASS: vr_scene_end_heading_test")
	quit(1 if failures > 0 else 0)

## A cutscene leaves Snake somewhere else, turned any way; the player's head is turned too.
func _demo_turns_the_view() -> void:
	for after in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		for head_turn in [0.0, 70.0, -120.0]:
			play(20.0)
			ticks(4, DEMO)
			look(head_turn, Vector3(0.2, 1.7, -0.1))
			heading = after
			snake += Vector3(1800, 0, -900)
			ticks(3, PLAY)
			check(off(view_heading(), after) < 1.0, "Scene end at %.0f, head turned %.0f: the view is at %.0f after 3 game frames" % [after, head_turn, view_heading()])
			ticks(14, PLAY)
			check(off(view_heading(), after) < 1.0, "Scene end at %.0f, head turned %.0f: the view ended at %.0f" % [after, head_turn, view_heading()])
	# A cutscene always turns the view to Snake, even when he stands as before.
	play(20.0)
	look(90.0)
	ticks(4, DEMO)
	ticks(3, PLAY)
	check(off(view_heading(), 20.0) < 1.0, "A cutscene with Snake unmoved left the view at %.0f" % view_heading())

## The reported case: walking forward as the scene ends must not bring the old view back.
func _stick_held() -> void:
	play(0.0)
	ticks(4, DEMO)
	heading = 150.0
	snake += Vector3(0, 0, 3000)
	stick("left_hand", Vector2(0, 1))
	stick_replies = 0
	ticks(16, PLAY)
	check(off(heading, 150.0) < 2.0, "Holding the stick as the scene ended turned Snake to %.0f, not 150" % heading)
	check(off(view_heading(), 150.0) < 2.0, "Holding the stick as the scene ended left the view at %.0f, not 150" % view_heading())
	check(stick_replies >= 12, "The stick stayed off too long: %d of 16 game frames" % stick_replies)
	stick("left_hand", Vector2.ZERO)

## Crouched after the scene: his height is not measured for 2 s, the view does not wait for it.
func _height_unknown() -> void:
	play(0.0)
	ticks(4, DEMO)
	heading = -100.0
	stance = 1
	ticks(3, PLAY)
	check(not rig.height_measured, "Setup: the height was measured while crouched")
	check(off(view_heading(), -100.0) < 1.0, "Crouched after the scene: the view is at %.0f" % view_heading())

## Turning the view before the height is measured is not undone when it is.
func _late_height_keeps_the_player() -> void:
	play(0.0)
	ticks(4, DEMO)
	heading = 90.0
	ticks(4, PLAY)
	stick("right_hand", Vector2(1, 0))
	ticks(3, PLAY)
	stick("right_hand", Vector2.ZERO)
	var turned := view_heading()
	check(off(turned, 90.0) > 3.0, "Setup: the right stick did not turn the view")
	ticks(14, PLAY)
	check(rig.height_measured and off(view_heading(), turned) < 1.0, "Measuring the height moved the view from %.0f to %.0f" % [turned, view_heading()])

## A cut-in camera with Snake standing as he was keeps the view where the player had it.
func _short_cut() -> void:
	play(40.0)
	look(75.0)
	tick(PLAY)
	var before := view_heading()
	ticks(6, 0)
	ticks(3, PLAY)
	check(off(view_heading(), before) < 1.0, "A cut-in camera moved the view from %.0f to %.0f" % [before, view_heading()])
	ticks(14, PLAY)
	check(off(view_heading(), before) < 1.0, "A cut-in camera moved the view later, from %.0f to %.0f" % [before, view_heading()])

## A scripted shot (no demo) that turned or moved Snake turns the view to him.
func _short_cut_with_a_turn() -> void:
	for moved in [false, true]:
		play(40.0)
		look(75.0)
		tick(PLAY)
		ticks(6, 0)
		if moved: snake += Vector3(900, 0, 0)
		else: heading = 130.0
		ticks(17, PLAY)
		check(off(view_heading(), heading) < 1.0, "A shot that %s Snake left the view at %.0f, he faces %.0f" % ["moved" if moved else "turned", view_heading(), heading])

## One frame of play between two parts of a scene does not use the turn up, nor the stick.
func _broken_return() -> void:
	play(0.0)
	ticks(4, DEMO)
	heading = 170.0
	stick("left_hand", Vector2(0, 1))
	for part in 3:
		tick(PLAY)
		ticks(3, 0)
	ticks(16, PLAY)
	check(off(heading, 170.0) < 2.0 and off(view_heading(), 170.0) < 2.0, "A broken return left Snake at %.0f and the view at %.0f, not 170" % [heading, view_heading()])
	stick("left_hand", Vector2.ZERO)

## Ocelot's torture is as it was: the view turns to Snake at once and nothing withholds the stick.
func _torture() -> void:
	play(0.0)
	ticks(4, 0)
	heading = 120.0
	camera_heading = 120.0
	extra_flags = VrRig.VIEW_TORTURE
	stick("left_hand", Vector2(0, 1))
	var reply := tick(PLAY)
	check(reply.decode_u32(4) & VrRig.STICK_ACTIVE != 0, "The torture's first frame withheld the stick")
	check(not rig.needs_recenter and off(view_heading(), 120.0) < 1.0, "The torture's view is at %.0f, not 120" % view_heading())
	stick("left_hand", Vector2.ZERO)
	ticks(3, 0)

## On the escape jeep the view turns to its heading and goes on turning with it.
func _jeep() -> void:
	play(0.0)
	ticks(4, DEMO)
	heading = 100.0
	extra_flags = VrRig.VIEW_M60 | VrRig.VIEW_M60_GUNNER
	ticks(4, PLAY)
	check(off(view_heading(), 100.0) < 1.0, "On the jeep the view is at %.0f, not 100" % view_heading())
	for index in 10:
		heading += 6.0
		snake += Vector3(0, 0, 300)
		tick(PLAY)
	ticks(2, PLAY)
	check(off(view_heading(), 160.0) < 1.0, "The view did not turn with the jeep: %.0f, not 160" % view_heading())
	ticks(3, 0)

## The right stick click still faces Snake, also while the height is being measured.
func _manual() -> void:
	play(30.0)
	look(80.0)
	tick(PLAY)
	check(off(view_heading(), 30.0) > 60.0, "Setup: the head did not turn the view")
	rig.recenter()
	ticks(2, PLAY)
	check(off(view_heading(), 30.0) < 1.0, "The manual recentre left the view at %.0f, not 30" % view_heading())
