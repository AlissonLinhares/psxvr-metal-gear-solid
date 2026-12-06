extends SceneTree
## Menu navigation with the VR thumbstick (vr_menu_nav.gd): one step per tilt, no extra steps
## from jitter near the threshold, only the dominant axis, repeat after a delay when held.

const Nav = preload("res://vr_menu_nav.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## Steps given while the stick follows `sticks`, one sample every `frame` seconds.
func steps(nav: RefCounted, sticks: Array, start: float = 0.0, frame: float = 1.0 / 72.0) -> Array:
	var result: Array = []
	var now := start
	for stick in sticks:
		var step: int = nav.update(stick, now)
		if step != Nav.NONE: result.append(step)
		now += frame
	return result

func run() -> void:
	# One tilt down and back: one step.
	var nav = Nav.new()
	check(steps(nav, [Vector2.ZERO, Vector2(0, -0.8), Vector2(0, -0.9), Vector2(0, -0.2), Vector2.ZERO]) == [Nav.DOWN], "One tilt is not one step")
	# Jitter around the press threshold (0.55..0.65) gives no extra steps.
	nav = Nav.new()
	var jitter: Array = []
	for index in 24: jitter.append(Vector2(0, 0.55 + 0.1 * (index % 2)))
	check(steps(nav, jitter) == [Nav.UP], "Jitter near the threshold gives extra steps")
	# Below the press threshold: nothing.
	nav = Nav.new()
	check(steps(nav, [Vector2(0, 0.5), Vector2(0.45, 0.45)]).is_empty(), "A light touch steps")
	# Diagonal: only the dominant axis.
	check(Nav.direction(Vector2(0.65, -0.75), Nav.NONE) == Nav.DOWN, "Diagonal is not the dominant axis")
	check(Nav.direction(Vector2(-0.8, 0.62), Nav.NONE) == Nav.LEFT, "Diagonal is not the dominant axis")
	# A held direction drifting diagonally stays the same direction.
	check(Nav.direction(Vector2(0.5, 0.55), Nav.UP) == Nav.UP, "A held direction is lost to drift")
	# Another axis clearly taking over switches.
	check(Nav.direction(Vector2(0.9, 0.35), Nav.UP) == Nav.RIGHT, "The other axis does not take over")
	# Held: first step, nothing before the delay, then repeats at the interval.
	nav = Nav.new()
	check(nav.update(Vector2(1, 0), 0.0) == Nav.RIGHT, "Held stick does not step at once")
	check(nav.update(Vector2(1, 0), Nav.REPEAT_DELAY - 0.01) == Nav.NONE, "Repeats before the delay")
	check(nav.update(Vector2(1, 0), Nav.REPEAT_DELAY) == Nav.RIGHT, "No repeat after the delay")
	check(nav.update(Vector2(1, 0), Nav.REPEAT_DELAY + Nav.REPEAT_INTERVAL - 0.01) == Nav.NONE, "Repeats too fast")
	check(nav.update(Vector2(1, 0), Nav.REPEAT_DELAY + Nav.REPEAT_INTERVAL) == Nav.RIGHT, "No second repeat")
	# A slow frame gives one step, not a burst.
	check(nav.update(Vector2(1, 0), 5.0) == Nav.RIGHT and nav.update(Vector2(1, 0), 5.01) == Nav.NONE, "A slow frame gives a burst")
	# One second held: 1 + 1 + floor((1 - 0.4) / 0.14) = 5 steps, at 72 Hz.
	nav = Nav.new()
	var held: Array = []
	for index in 72: held.append(Vector2(0, -1))
	var count := steps(nav, held).size()
	check(count >= 5 and count <= 6, "Held for a second gives %d steps" % count)
	# A stick held when a menu opens moves nothing until it is let go.
	nav = Nav.new()
	nav.update(Vector2(0, 1), 0.0)
	nav.wait_for_release()
	check(steps(nav, [Vector2(0, 1), Vector2(0, 1)], 1.0).is_empty(), "A stick held from walking steps in the menu")
	check(steps(nav, [Vector2.ZERO, Vector2(0, 1)], 2.0) == [Nav.UP], "No step after letting go")
	print("MGS_VR_MENU_NAV_TEST failures=%d" % failures)
	quit(1 if failures else 0)
