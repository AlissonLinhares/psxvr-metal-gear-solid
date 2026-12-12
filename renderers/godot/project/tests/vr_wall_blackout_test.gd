extends SceneTree
## The headset goes black when the real head is behind or inside a wall or an object
## (vr_wall_blackout.gd): blocked -> black, released -> clear again, leaning towards a wall
## darkens between native frames, never outside gameplay, and an older native payload
## without the result changes nothing.

const Blackout = preload("res://vr_wall_blackout.gd")
const FRAME := 1.0 / 90.0
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## A VrState payload with the wall result at byte 624 (mgs_godot_vr.c VrState.wall).
func payload(flags: int, tested: Vector3i = Vector3i.ZERO, step: Vector2i = Vector2i.ZERO) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(648)
	bytes.encode_u32(0, 1)
	bytes.encode_u32(624, flags)
	bytes.encode_s32(628, tested.x)
	bytes.encode_s32(632, tested.y)
	bytes.encode_s32(636, tested.z)
	bytes.encode_s32(640, step.x)
	bytes.encode_s32(644, step.y)
	return bytes

## Runs `seconds` of headset frames; returns the last blackout.
func run_for(blackout: RefCounted, seconds: float, active: bool, head: Vector3) -> float:
	var alpha := 0.0
	for index in int(ceil(seconds / FRAME)):
		alpha = blackout.update(active, head, FRAME)
	return alpha

func run() -> void:
	var eye := Node3D.new()
	root.add_child(eye)
	var blackout = Blackout.new()
	blackout.setup(1 << 16, eye)
	var head := Vector3(1000, 1600, 2000)

	# Clear map: no blackout, the quad stays hidden.
	blackout.read_state(payload(0))
	check(run_for(blackout, 0.5, true, head) == 0.0, "Clear view darkens")
	check(not blackout.quad.visible, "Blackout quad shown on a clear view")

	# Head through the wall (native line check): fully black within the fade-in time.
	blackout.read_state(payload(Blackout.BLOCKED))
	var first: float = blackout.update(true, head, FRAME)
	check(first > 0.0 and first < 1.0, "Blocked head is not fading in (%f)" % first)
	check(run_for(blackout, Blackout.FADE_IN_TIME, true, head) == 1.0, "Blocked head is not black after the fade")
	check(blackout.quad.visible and blackout.material.albedo_color.a == 1.0, "Blackout quad not fully black")

	# The head comes back: clear again after the fade-out time.
	blackout.read_state(payload(0))
	var leaving: float = blackout.update(true, head, FRAME)
	check(leaving < 1.0 and leaving > 0.0, "Released head does not fade out (%f)" % leaving)
	check(run_for(blackout, Blackout.FADE_OUT_TIME, true, head) == 0.0, "Released head stays dark")
	check(not blackout.quad.visible, "Blackout quad still shown after release")

	# Outside gameplay (cinema screen, menus, torture): never black, and at once.
	blackout.read_state(payload(Blackout.BLOCKED))
	check(run_for(blackout, 0.5, false, head) == 0.0, "Blocked head darkens outside gameplay")
	run_for(blackout, 0.5, true, head)
	check(blackout.update(false, head, FRAME) == 0.0, "A menu opens behind the blackout")

	# Nearest wall 250 units (+x) from the tested head: clear there.
	var tested := Vector3i(1000, 1600, 2000)
	blackout.read_state(payload(Blackout.NEAR, tested, Vector2i(250, 0)))
	check(run_for(blackout, 0.3, true, Vector3(tested)) == 0.0, "A wall 25 cm away darkens")
	# Leaning 220 units towards it before the next native frame: 3 cm left, black.
	check(is_equal_approx(Blackout.wall_distance(Vector3(1220, 1600, 2000), Vector3(tested), Vector2(250, 0)), 30.0), "Wall distance is wrong")
	check(run_for(blackout, Blackout.FADE_IN_TIME, true, Vector3(1220, 1600, 2000)) == 1.0, "Leaning into a wall does not darken")
	# Past the wall (crossed between native frames): black.
	check(Blackout.wall_distance(Vector3(1300, 1600, 2000), Vector3(tested), Vector2(250, 0)) < 0.0, "Crossed wall is not behind the head")
	check(run_for(blackout, 0.1, true, Vector3(1300, 1600, 2000)) == 1.0, "Head past the wall is not black")
	# Moving along the wall (sideways) keeps the distance; halfway in the fade band: half dark.
	var halfway := 1250.0 - (Blackout.BLACK_DISTANCE + Blackout.FADE_DISTANCE) * 500.0
	check(is_equal_approx(Blackout.target_alpha(true, false, Blackout.wall_distance(Vector3(halfway, 1600, 2600), Vector3(tested), Vector2(250, 0)) * 0.001), 0.5), "Sideways move changes the wall distance")
	# Back away: clear again.
	check(run_for(blackout, Blackout.FADE_OUT_TIME + 0.05, true, Vector3(tested)) == 0.0, "Backing away from the wall stays dark")

	# An older native payload (no wall result, 624 bytes) changes nothing.
	var old := PackedByteArray()
	old.resize(624)
	blackout.read_state(old)
	check(not blackout.blocked and not blackout.near_valid, "Older payload reads as a wall")
	check(run_for(blackout, 0.3, true, head) == 0.0, "Older payload darkens")

	eye.queue_free()
	if failures == 0: print("PASS: vr_wall_blackout_test")
	else: print("TEST failures=%d" % failures)
	quit(failures)
