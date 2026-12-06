extends RefCounted
## Menu navigation with the left thumbstick in VR: a virtual D-pad.
##
## Only the dominant axis counts (a diagonal never moves a row and a value at once). A tilt
## past PRESS gives one step; the stick must come back under RELEASE before it counts again,
## so the stick's own jitter near the threshold gives no extra steps. Held, it repeats after
## REPEAT_DELAY every REPEAT_INTERVAL, like a D-pad held in the original menus.

const PRESS := 0.6
const RELEASE := 0.3
const REPEAT_DELAY := 0.4
const REPEAT_INTERVAL := 0.14

const NONE := 0
const UP := 1
const DOWN := 2
const LEFT := 3
const RIGHT := 4

var held := NONE
var next_step := 0.0

## The direction the stick points at, or NONE. A held direction keeps counting down to
## RELEASE; a new one needs PRESS on the dominant axis.
static func direction(stick: Vector2, current: int, press: float = PRESS, release: float = RELEASE) -> int:
	var x := stick.x
	var y := stick.y
	if current != NONE:
		var along := y if current == UP else -y if current == DOWN else -x if current == LEFT else x
		# Still held unless the stick came back, or another axis clearly took over.
		var across := absf(x) if current in [UP, DOWN] else absf(y)
		if along >= release and not (across >= press and across > along): return current
	if maxf(absf(x), absf(y)) < press: return NONE
	if absf(y) >= absf(x): return UP if y > 0.0 else DOWN
	return RIGHT if x > 0.0 else LEFT

## Feeds this frame's stick (OpenXR: +y up, +x right); returns the step to take now, or NONE.
func update(stick: Vector2, now: float) -> int:
	var wanted := direction(stick, held)
	if wanted == NONE:
		held = NONE
		return NONE
	if wanted != held:
		held = wanted
		next_step = now + REPEAT_DELAY
		return wanted
	if now >= next_step:
		# From now, not from the missed time: a slow frame never gives a burst of steps.
		next_step = now + REPEAT_INTERVAL
		return wanted
	return NONE

## A direction held now gives no step (nor repeat) until the stick comes back to the centre.
func wait_for_release() -> void:
	if held != NONE: next_step = INF
