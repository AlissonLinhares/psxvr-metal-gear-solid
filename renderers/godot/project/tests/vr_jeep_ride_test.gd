extends SceneTree
## Riding the escape jeep (vr_ride.gd). Regression (Alisson 2026-12-22: "the camera on the jeep
## keeps jumping, as if following the jeep, strange jolts"): the game moves 30 times a second, the
## headset draws 72 to 120 frames, and only the seat was smoothed between game frames.
##
## Part one plays recorded-like game frames into the ride alone, on a simulated clock (game frames
## picked up only at rendered frames, as in the headset). Part two runs the whole rig in real time,
## once as it was (no seat from the game) and once with the seat, and measures the same things.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrRig = preload("res://vr_rig.gd")
const VrRide = preload("res://vr_ride.gd")
const VrWeapon = preload("res://vr_firearm.gd")
const VrHand = preload("res://vr_hand.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrInventory = preload("res://vr_inventory.gd")
const WorldEffects = preload("res://world_effects.gd")

class FakeView extends Node3D:
	var instances := {}
	var camera := Camera3D.new()
	var metadata_camera := Camera3D.new()
	var ride: RefCounted

const LAYER := 1 << 16
const JEEP := 1
const LIQUID := 2
const ROAD := 100
var failures := 0
var rig
var sticks := {}
# The stand-in game: a jeep that drives through a standing world (garage) or stands while the
# road comes past (tunnel, 16 pieces of 4 units, recycled as new models).
var tunnel := false
var tick_count := 0
var jeep := Transform3D.IDENTITY
var liquid := Vector3.ZERO
var road: Array[Vector3] = []
var road_ids: Array[int] = []
var next_id := 0
var scroll := Vector3.ZERO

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

func run() -> void:
	for rate in [72.0, 90.0, 120.0]:
		for in_tunnel in [false, true]: _steady(rate, in_tunnel)
	_recycled_road()
	_cuts()
	_turning()
	_paused_and_hitch()
	_left()
	_sprites()
	_build()
	_whole_rig()
	for side in sticks: XRServer.remove_tracker(sticks[side])
	rig.scene_view.metadata_camera.free()
	rig.scene_view.free()
	Cleanup.free_unready(rig)
	for model in VrGuns._parsed_files.values(): model.free()
	VrGuns._parsed_files.clear()
	if failures == 0: print("PASS: vr_jeep_ride_test")
	quit(1 if failures > 0 else 0)

func _game_start(in_tunnel: bool, instances: Dictionary) -> void:
	tunnel = in_tunnel
	tick_count = 0
	jeep = Transform3D(Basis.IDENTITY, Vector3(1, -0.2, 3))
	liquid = Vector3(2, -0.2, 9)
	scroll = Vector3.ZERO
	road.clear()
	road_ids.clear()
	next_id = ROAD
	for entry in instances.values(): entry.node.free()
	instances.clear()
	instances[JEEP] = _model()
	instances[LIQUID] = _model()
	for piece in 16:
		road.append(Vector3(0, 0, -32.0 + piece * 4.0))
		road_ids.append(next_id)
		instances[next_id] = _model()
		next_id += 1

func _model() -> Dictionary:
	return {"node": Node3D.new(), "root": Transform3D.IDENTITY}

## One game frame, as scene_view.gd leaves it: every model's newest world pose.
func _game_tick(instances: Dictionary) -> void:
	tick_count += 1
	if tunnel:
		# The road comes at the jeep at full speed; the jeep weaves and Liquid closes in.
		scroll = Vector3(0, 0.01 * sin(tick_count * 0.1), 0.4)
		jeep.origin = Vector3(1.0 + 0.3 * sin(tick_count * 0.05), -0.2, 3)
		jeep.basis = Basis(Vector3.UP, 0.15 * sin(tick_count * 0.04))
		liquid.x += 0.02
		for piece in 16:
			road[piece] += scroll
			if road[piece].z < 32.0: continue
			# The oldest piece is freed; a new model stands at the far end.
			instances[road_ids[piece]].node.free()
			instances.erase(road_ids[piece])
			road[piece].z -= 64.0
			road_ids[piece] = next_id
			instances[next_id] = _model()
			next_id += 1
	else:
		# The garage's jeep at its top speed; the walls stand still.
		scroll = Vector3.ZERO
		jeep.origin.z -= 0.7
		liquid.z -= 0.5
	instances[JEEP].root = jeep
	instances[LIQUID].root = Transform3D(Basis.IDENTITY, liquid)
	for piece in 16: instances[road_ids[piece]].root = Transform3D(Basis.IDENTITY, road[piece])

func _seat() -> Vector3:
	return jeep * Vector3(0.09, 1.0, 0.63)

static func _shown(entry: Dictionary) -> Transform3D:
	return entry.node.transform * (entry.root as Transform3D)

## What the player sees from the seat, frame by frame.
class Watch:
	var before := {}
	var jeep_jump := 0.0       # the jeep against the player, worst change in one rendered frame
	var steps: Array[float] = [] # the world past the player, forward, per rendered frame

	func frame(view: Vector3, jeep_pose: Transform3D, world: Dictionary) -> void:
		var seat := jeep_pose.affine_inverse() * view
		if before.has("seat"): jeep_jump = maxf(jeep_jump, seat.distance_to(before.seat))
		var past := NAN
		for id in world:
			if before.has(id):
				past = (world[id] as Vector3).z - view.z - (before[id] as float)
				break
		if not is_nan(past): steps.append(past)
		before = {"seat": seat}
		for id in world: before[id] = (world[id] as Vector3).z - view.z

	func mean() -> float:
		return steps.reduce(func(sum, step): return sum + step, 0.0) / steps.size()

	## The worst rendered frame's step against the mean one (0 = perfectly smooth).
	func unevenness() -> float:
		var average := mean()
		return steps.reduce(func(worst, step): return maxf(worst, absf(step - average)), 0.0) / absf(average)

func _world(instances: Dictionary) -> Dictionary:
	var places := {}
	for piece in 16: places[road_ids[piece]] = _shown(instances[road_ids[piece]]).origin
	return places

## `seconds` of play on a simulated clock: game frames every 1/30 s, seen at rendered frames.
func _play(ride: VrRide, instances: Dictionary, rate: float, seconds: float, watch: Watch, clock: Array, each := Callable()) -> void:
	var until: float = clock[0] + seconds
	while clock[0] < until:
		clock[0] += 1.0 / rate
		while clock[1] <= clock[0]:
			clock[1] += 1.0 / 30.0
			_game_tick(instances)
			ride.seat_received(_seat(), jeep.basis.get_euler().y, scroll, tunnel)
			ride.scene_received(instances, clock[0])
		ride.advance(1.0 / rate, clock[0])
		if watch != null: watch.frame(ride.position, _shown(instances[JEEP]), _world(instances))
		if each.is_valid(): each.call()

## The jeep never moves against the player and the world flows evenly past, at any headset rate.
func _steady(rate: float, in_tunnel: bool) -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(in_tunnel, instances)
	var clock := [0.0, 0.004]
	_play(ride, instances, rate, 2.0, null, clock)
	var watch := Watch.new()
	_play(ride, instances, rate, 8.0, watch, clock)
	var label := "%s at %d Hz" % ["Tunnel" if in_tunnel else "Garage", rate]
	print("%s: jeep against the player %.4f, world step %.4f +- %.0f%%" % [label, watch.jeep_jump, watch.mean(), watch.unevenness() * 100.0])
	check(watch.jeep_jump < 0.002, "%s: the jeep jumps %.4f against the player" % [label, watch.jeep_jump])
	check(absf(watch.mean() - (0.4 if in_tunnel else 0.7) * 30.0 / rate) < 0.002, "%s: the world does not go at the game's speed (%.4f)" % [label, watch.mean()])
	check(watch.unevenness() < 0.2, "%s: the world jerks past, %.0f%% off the even step" % [label, watch.unevenness() * 100.0])
	_free(instances)

func _free(instances: Dictionary) -> void:
	for entry in instances.values(): entry.node.free()
	instances.clear()

## The road's ring: a piece placed anew at the far end keeps its distance to its neighbours from
## its first rendered frame, and never flies through the tunnel.
func _recycled_road() -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(true, instances)
	var clock := [0.0, 0.004]
	_play(ride, instances, 72.0, 1.0, null, clock)
	var made := next_id
	var worst := [0.0]
	_play(ride, instances, 72.0, 6.0, null, clock, func() -> void:
		var depths: Array[float] = []
		for piece in 16: depths.append(_shown(instances[road_ids[piece]]).origin.z)
		depths.sort()
		for index in 15: worst[0] = maxf(worst[0], absf(depths[index + 1] - depths[index] - 4.0)))
	check(next_id > made + 10, "Setup: the road was not recycled (%d pieces)" % (next_id - made))
	check(worst[0] < 0.001, "A recycled road piece stood %.3f off its place" % worst[0])
	# The same model given a new place (no new instance) does not fly there either.
	road[3].z -= 64.0
	_play(ride, instances, 72.0, 0.034, null, clock)
	var off := absf(_shown(instances[road_ids[3]]).origin.z - road[3].z)
	check(off < 0.9, "A moved road piece is shown %.1f away from its new place" % off)
	_free(instances)

## A scripted move, or the turn to face Liquid, is there at once: nothing glides.
func _cuts() -> void:
	for turned in [false, true]:
		var instances := {}
		var ride := VrRide.new()
		_game_start(true, instances)
		var clock := [0.0, 0.004]
		_play(ride, instances, 72.0, 1.0, null, clock)
		_game_tick(instances)
		if not turned:
			jeep.origin.x += 8.0
			instances[JEEP].root = jeep
		var heading := jeep.basis.get_euler().y + (PI if turned else 0.0)
		ride.seat_received(_seat(), heading, scroll, true)
		ride.scene_received(instances, clock[0])
		ride.advance(1.0 / 72.0, clock[0])
		check(ride.position.distance_to(_seat()) < 0.0001 and absf(angle_difference(ride.yaw, heading)) < 0.0001,
			"A cut is not shown at once (%s)" % ["turned" if turned else "moved"])
		check(_shown(instances[JEEP]).is_equal_approx(jeep), "The jeep is not there at once after a cut")
		_free(instances)

## The brake's quarter turn: the view turns evenly with the jeep, not in 30 Hz steps.
func _turning() -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(false, instances)
	var now := 0.0
	var due := 0.004
	var last := NAN
	var worst := 0.0
	for frame in 144:
		now += 1.0 / 72.0
		while due <= now:
			due += 1.0 / 30.0
			_game_tick(instances)
			jeep.basis = Basis(Vector3.UP, deg_to_rad(tick_count * 3.0))
			instances[JEEP].root = jeep
			ride.seat_received(_seat(), jeep.basis.get_euler().y, scroll, false)
			ride.scene_received(instances, now)
		ride.advance(1.0 / 72.0, now)
		if frame > 60:
			if not is_nan(last): worst = maxf(worst, absf(rad_to_deg(angle_difference(last, ride.yaw))))
			var shown := _shown(instances[JEEP])
			check(absf(angle_difference(shown.basis.get_euler().y, ride.yaw)) < 0.001, "The jeep and the view turn apart")
			check((shown.affine_inverse() * ride.position).distance_to(Vector3(0.09, 1.0, 0.63)) < 0.003, "The seat slides on the turning jeep")
		last = ride.yaw
	check(worst > 1.0 and worst < 1.6, "Turning 1.25 degrees a frame the view steps %.2f" % worst)
	_free(instances)

## No new game frames (pause, a loading hitch): the ride comes to rest on the newest one.
func _paused_and_hitch() -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(false, instances)
	var clock := [0.0, 0.004]
	_play(ride, instances, 72.0, 1.0, null, clock)
	var before := ride.position
	for frame in 30:
		clock[0] += 1.0 / 72.0
		ride.advance(1.0 / 72.0, clock[0])
		check(ride.position.z <= before.z + 0.0001, "The ride went back in a pause")
		before = ride.position
	check(ride.position.distance_to(_seat()) < 0.0001 and _shown(instances[JEEP]).is_equal_approx(jeep), "A pause does not end on the newest game frame")
	clock[1] = clock[0]
	_play(ride, instances, 72.0, 1.0, null, clock)
	var watch := Watch.new()
	_play(ride, instances, 72.0, 2.0, watch, clock)
	check(watch.jeep_jump < 0.002 and watch.unevenness() < 0.2, "The ride is uneven after a pause")
	# A scene whose seat was dropped does not lose the ride.
	_game_tick(instances)
	ride.scene_received(instances, clock[0])
	ride.advance(1.0 / 72.0, clock[0])
	check(ride.active and is_finite(ride.position.length()), "A scene without its seat broke the ride")
	_free(instances)

## Off the jeep every model is back where the game has it (sheared ones on their shear).
func _left() -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(true, instances)
	var shear := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0.35, 1)), Vector3.ZERO)
	var clock := [0.0, 0.004]
	_play(ride, instances, 72.0, 0.5, null, clock)
	var sheared: Dictionary = instances[road_ids[8]]
	for step in 3:
		_game_tick(instances)
		sheared.node.transform = shear
		sheared.node_placed = true
		ride.seat_received(_seat(), 0.0, scroll, true)
		ride.scene_received(instances, clock[0])
		clock[0] += 1.0 / 60.0
		ride.advance(1.0 / 60.0, clock[0])
		check(sheared.node.transform.basis.is_equal_approx(shear.basis), "The ride took the shear off a road piece")
	check(not (instances[JEEP].node as Node3D).transform.is_equal_approx(Transform3D.IDENTITY), "Setup: the jeep is not played out")
	ride.stop()
	for entry in instances.values():
		var wanted := shear if entry == sheared else Transform3D.IDENTITY
		check(entry.node.transform == wanted, "Off the jeep a model stays moved: %s" % entry.node.transform)
	# Nothing is touched while not riding.
	instances[JEEP].node.transform = shear
	ride.scene_received(instances, clock[0])
	ride.advance(1.0 / 72.0, clock[0])
	check(instances[JEEP].node.transform == shear and not ride.active, "The ride moves models off the jeep")
	_free(instances)

## Sprites: lamps on the jeeps ride with them, the tunnel's lights with the road.
func _sprites() -> void:
	var instances := {}
	var ride := VrRide.new()
	_game_start(true, instances)
	var clock := [0.0, 0.004]
	_play(ride, instances, 72.0, 1.0, null, clock)
	check(ride.near_rider(_seat() + Vector3(0.3, -0.5, -0.8)) == 1, "The jeep's lamp does not ride with it")
	check(ride.near_rider(liquid + Vector3(0.3, 0.2, 0)) == 2, "Liquid's lamp does not ride with his jeep")
	check(ride.near_rider(Vector3(-3, 3, -10)) == 0, "A tunnel light rides with a jeep")
	for index in 4:
		var id: int = [road_ids[5], JEEP, LIQUID, road_ids[5]][index]
		var shift: Vector4 = ride._shifts[index]
		var entry: Dictionary = instances[id]
		var moved := _shown(entry).origin - (entry.root as Transform3D).origin
		# The seat, not the jeep's middle, carries the first share.
		if index == 1: moved = ride.position - _seat()
		check(Vector3(shift.x, shift.y, shift.z).distance_to(moved) < 0.001, "Sprites of mover %d go %s, it goes %s" % [index, shift, moved])
	ride.stop()
	check(ride._shifts == Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO), "The sprites stay moved off the jeep")
	check(ride.near_rider(_seat()) == 0, "A sprite rides with a jeep that is gone")
	check(WorldEffects.VR_SPRITE < 1 << WorldEffects.RIDER_SHIFT, "The rider bits overlap the sprite flags")
	check(ProjectSettings.has_setting("shader_globals/mgs_ride_shift"), "project.godot does not declare mgs_ride_shift")
	# Compiled here too (the headless renderer parses shaders).
	var shader: Shader = load("res://world_effect.gdshader")
	check(shader.get_shader_uniform_list().size() > 3, "The sprite shader does not compile")
	_free(instances)

const HEAD := Vector3(0, 1.7, 0)

## Three seconds of the whole rig in real time at about 72 Hz. `seated` = the game sends the seat.
func _drive(seated: bool, in_tunnel: bool) -> Watch:
	var instances: Dictionary = rig.scene_view.instances
	_game_start(in_tunnel, instances)
	rig.head.transform = Transform3D(Basis.IDENTITY, HEAD)
	var watch := Watch.new()
	var start := Time.get_ticks_usec()
	var due := 0.0
	var frame := 0
	var last := 0.0
	var published := Transform3D(jeep)
	while true:
		frame += 1
		var wait := start + frame * 13889 - Time.get_ticks_usec()
		if wait > 0: OS.delay_usec(wait)
		var now := (Time.get_ticks_usec() - start) / 1000000.0
		if now > 4.0: break
		if due <= now:
			due += 1.0 / 30.0
			var older := _seat()
			_game_tick(instances)
			# Without the seat: Snake's body as the camera actor saw it, a game frame ago.
			rig.exchange(_state(_seat() if seated else older, seated))
			if rig.scene_view.ride != null: rig.scene_view.ride.scene_received(instances, Time.get_ticks_usec() / 1000000.0)
		rig._process_rig(now - last)
		last = now
		if now > 1.0: watch.frame(rig.origin.global_transform * HEAD, _shown(instances[JEEP]), _world(instances))
	return watch

func _state(seat: Vector3, seated: bool) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(672)
	payload.encode_u32(0, 1)
	payload.encode_u32(4, VrRig.VIEW_GAMEPLAY | VrRig.VIEW_M60 | VrRig.VIEW_M60_GUNNER)
	var native: Vector3 = VrRig._to_native(seat) * 1000.0
	for pair in [[8, native.x], [12, native.y], [16, native.z], [32, native.x], [36, native.z]]:
		payload.encode_s32(pair[0], roundi(pair[1]))
	var ahead: Vector3 = VrRig._to_native(-jeep.basis.z) * 4096.0
	payload.encode_s32(20, roundi(ahead.x))
	payload.encode_s32(24, roundi(ahead.z))
	payload.encode_s32(28, -32768)
	payload.encode_s32(44, -1)
	payload.encode_s32(116, -1)
	payload.encode_s32(656, 1 if seated else 0)
	var past: Vector3 = VrRig._to_native(scroll) * 1000.0
	for axis in 3: payload.encode_s32(660 + axis * 4, roundi(past[axis]))
	return payload

func _whole_rig() -> void:
	for in_tunnel in [false, true]:
		var label := "tunnel" if in_tunnel else "garage"
		var before := _drive(false, in_tunnel)
		check(not rig.ride.active, "The ride runs without a seat")
		var after := _drive(true, in_tunnel)
		check(rig.ride.active, "The seat does not start the ride")
		print("Whole rig, %s: jeep against the player %.3f -> %.4f a frame, world step uneven %.0f%% -> %.0f%%" % [label,
			before.jeep_jump, after.jeep_jump, before.unevenness() * 100.0, after.unevenness() * 100.0])
		# As it was: the test shows the fault.
		if in_tunnel: check(before.unevenness() > 0.8, "The old view no longer jerks: test does not reproduce")
		else: check(before.jeep_jump > 0.2, "The old view no longer jumps: test does not reproduce")
		check(after.jeep_jump < 0.01, "The jeep jumps %.3f against the player (%s)" % [after.jeep_jump, label])
		# Real time: the test's own frames are uneven too.
		check(after.unevenness() < 0.6, "The world jerks past, %.0f%% (%s)" % [after.unevenness() * 100.0, label])
	# The head is on top of the ride, at once and one to one.
	var origin: Transform3D = rig.origin.global_transform
	var from: Vector3 = rig.head.global_transform.origin
	rig.head.transform.origin += Vector3(0.12, -0.05, 0.2)
	rig._process_rig(0.0)
	var ridden: Vector3 = rig.origin.global_transform * HEAD - origin * HEAD
	check((rig.head.global_transform.origin - from - ridden).distance_to(origin.basis * Vector3(0.12, -0.05, 0.2)) < 0.0005, "The head is not one to one on the jeep")
	check(rig.body_shift == Vector3.ZERO, "The rig tries to move Snake on the jeep")
	# A cinema cut, then on foot: the ride is over at once.
	var state := _state(_seat(), true)
	state.encode_u32(4, 0)
	rig.exchange(state)
	check(not rig.ride.active, "The ride goes on in a cinema cut")
	for entry in rig.scene_view.instances.values(): check(entry.node.transform == Transform3D.IDENTITY, "A cinema cut leaves a model moved")
	state = _state(_seat(), true)
	state.encode_u32(4, VrRig.VIEW_GAMEPLAY)
	rig.exchange(state)
	check(not rig.ride.active, "The ride runs on foot")
	_free(rig.scene_view.instances)
