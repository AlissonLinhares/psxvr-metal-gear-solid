extends RefCounted
## Recoil of the VR guns: every shot pushes the muzzle up and the gun back, and a critically
## damped spring brings it home. Only the gun (and the gloves on it) moves, never the view.
## The game fires along the barrel it sees, so the recoil moves the aim too: one hand climbs,
## two hands barely move.
##
## One row per gun (its vr_grips.json key), for ONE hand:
##   rise  degrees the muzzle climbs on one shot
##   back  metres the gun goes back on one shot
##   most  limit while shots pile up (automatic fire), in shots: 2.0 = twice rise and back
##   wander  automatic guns: degrees each shot throws the muzzle at random (up / down, and
##           WANDER_SIDE of it left / right) once the climb has reached its limit; it grows
##           with the climb, so the first shots are as before. Fire held down never settles.
const GUNS := {
	"weapon/socom": {"rise": 6.0, "back": 0.025, "most": 1.6},
	"weapon/famas": {"rise": 4.0, "back": 0.020, "most": 2.0, "wander": 1.5},
	"weapon/mp5sd": {"rise": 2.5, "back": 0.012, "most": 2.0, "wander": 1.0},
	"weapon/psg1": {"rise": 6.0, "back": 0.030, "most": 1.5},
	"weapon/m60": {"rise": 4.0, "back": 0.025, "most": 2.0, "wander": 2.0},
	"weapon/stinger": {"rise": 5.0, "back": 0.030, "most": 1.0},
	# The missile is flown after the launch: hardly a nudge.
	"weapon/nikita": {"rise": 1.0, "back": 0.005, "most": 1.0},
}
## Share of the row above that is left with both hands on the gun.
const TWO_HANDS := 0.22
## Spring rates (1/s): a shot peaks after 1/rate seconds and is nearly gone after 4/rate
## (0.18 s with one hand, 0.13 s with two).
const ONE_HAND_RATE := 22.0
const TWO_HANDS_RATE := 30.0
## Sideways share of the wander.
const WANDER_SIDE := 0.7
## The wander never goes past this many shots' worth of it either way.
const WANDER_MOST := 1.5
## Share of the limit at which the wander is full.
const WANDER_FROM := 0.5

var row: Dictionary = {}
## Where the gun is now, in one-handed shots (1 = rise and back of the row).
var amount := 0.0
var speed := 0.0
## Shots not yet felt, and the limit they set.
var due := 0.0
var limit := 0.0
## The wander (degrees up and to the left), springs like the climb; random but seedable.
var wander_up := 0.0
var wander_up_speed := 0.0
var wander_side := 0.0
var wander_side_speed := 0.0
var wander_due := Vector2.ZERO
var wander_limit := 0.0
var random := RandomNumberGenerator.new()

func setup(key: String) -> void:
	row = GUNS.get(key, {})
	amount = 0.0
	speed = 0.0
	due = 0.0
	limit = 0.0
	wander_up = 0.0
	wander_up_speed = 0.0
	wander_side = 0.0
	wander_side_speed = 0.0
	wander_due = Vector2.ZERO
	wander_limit = 0.0

func shot(two_hands: bool) -> void:
	if row.is_empty(): return
	var share := TWO_HANDS if two_hands else 1.0
	var most := float(row.most) * share
	# The nearer the limit, the less a shot adds: automatic fire levels off instead of climbing on.
	due += share * clampf(1.0 - amount / most, 0.0, 1.0)
	limit = maxf(amount, most)
	# Near the limit the climb stops, the shots still throw the muzzle about.
	# Held fire levels off at about half the limit: the wander is full from there.
	var wander := float(row.get("wander", 0.0)) * share * clampf(amount / (most * WANDER_FROM), 0.0, 1.0)
	if wander > 0.0:
		wander_due += Vector2(random.randf_range(-1.0, 1.0), random.randf_range(-1.0, 1.0) * WANDER_SIDE) * wander
		wander_limit = maxf(float(row.wander) * share * WANDER_MOST, maxf(absf(wander_up), absf(wander_side)))

## The kick for this frame, in the gun's frame. A shot is felt from the next frame on: the
## frame it is fired in still shows (and aims along) the barrel as it was.
func step(delta: float, two_hands: bool, world_scale: float) -> Transform3D:
	var rate := TWO_HANDS_RATE if two_hands else ONE_HAND_RATE
	var moved := _spring(amount, speed, rate, delta, limit)
	amount = moved.x
	speed = moved.y
	moved = _spring(wander_up, wander_up_speed, rate, delta, wander_limit)
	wander_up = moved.x
	wander_up_speed = moved.y
	moved = _spring(wander_side, wander_side_speed, rate, delta, wander_limit)
	wander_side = moved.x
	wander_side_speed = moved.y
	# Each push alone peaks at exactly what is due.
	speed += due * rate * exp(1.0)
	wander_up_speed += wander_due.x * rate * exp(1.0)
	wander_side_speed += wander_due.y * rate * exp(1.0)
	due = 0.0
	wander_due = Vector2.ZERO
	if amount == 0.0 and wander_up == 0.0 and wander_side == 0.0: return Transform3D.IDENTITY
	var turn := Basis(Vector3.UP, deg_to_rad(wander_side)) * Basis(Vector3.RIGHT, deg_to_rad(amount * float(row.get("rise", 0.0)) + wander_up))
	return Transform3D(turn, Vector3(0, 0, amount * float(row.get("back", 0.0)) * world_scale))

## One step of a critically damped spring (exact, the same at any frame rate), kept within
## +-`most`: (position, speed).
static func _spring(at: float, speed: float, rate: float, delta: float, most: float) -> Vector2:
	if at == 0.0 and speed == 0.0: return Vector2.ZERO
	var pull := speed + rate * at
	var fade := exp(-rate * delta)
	at = (at + pull * delta) * fade
	speed = (speed - rate * pull * delta) * fade
	if at > most:
		at = most
		speed = minf(speed, 0.0)
	elif at < -most:
		at = -most
		speed = maxf(speed, 0.0)
	if absf(at) < 1e-4 and absf(speed) < 1e-3: return Vector2.ZERO
	return Vector2(at, speed)
