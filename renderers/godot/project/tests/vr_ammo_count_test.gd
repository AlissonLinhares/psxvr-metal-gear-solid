extends SceneTree
## The rounds on the watch are the rounds the gun really fires (Alisson 2026-12-24: the PSG1 said
## 4/5 and fired 6). Every firearm, in each hand, as the game's weapon and as the second gun,
## against the game's side frame by frame: its weapon actors load the gun themselves when they
## are built (weapon/socom.c, famas.c, rifle.c: one more round if the last gun was not empty) and
## are built again under the hand. After each case the gun is fired until it is empty: every shot
## takes one off the watch, and as many leave as the watch said.
## MGS_OLD_REPORT=1: the raw GM_Magazine / GM_MagazineMax, as mgs_godot_vr.c sent them before.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrWeapon = preload("res://vr_firearm.gd")
const SOCOM := 0
const RIFLE := 1
const PSG1 := 9
const STEP := 1.0 / 90.0
const MP5_TOTAL := 999
const SIZES := {0: 12, 1: 25, 9: 5, 10: 25}

var failures := 0
var checks := 0
var results := {}
var current := ""
var trackers := {}
var rig
var now := 100.0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not results.has(current): results[current] = [0, 0]
	results[current][0] += 1
	if condition: return
	push_error(message)
	failures += 1
	results[current][1] += 1

## The game: the drawn weapon, its actor and its counts.
class Game:
	var weapon := -1
	var drawn := -1          # the weapon Snake has drawn (sna_init.c field_91C_weapon_idx)
	var wait := 0            # frames before he draws it
	var magazine := 0        # GM_Magazine
	var maximum := 0         # GM_MagazineMax
	var total := 0
	var mp5 := false
	var pulled := false
	var fired := 0
	var old_report := OS.get_environment("MGS_OLD_REPORT") == "1"

	func build() -> void:
		drawn = weapon
		if weapon < 0: return
		var size: int = SIZES[weapon] + (1 if magazine else 0)
		maximum = size
		magazine = size if mp5 else mini(size, total)

	func step(request: int, trigger: bool) -> void:
		if weapon != drawn:
			if wait > 0: wait -= 1
			else: build()
		if request != -2 and weapon >= 0 and maximum > 0:
			if old_report: magazine = clampi(mini(request, total), 0, maximum)
			else:
				if request > maximum: maximum = SIZES[weapon] + 1
				magazine = clampi(mini(request, 999 if mp5 else total), 0, maximum)
		if trigger and not pulled and weapon >= 0 and weapon == drawn and magazine > 0:
			magazine -= 1
			maximum = maximum if weapon == PSG1 else int(SIZES[weapon])
			if not mp5: total -= 1
			fired += 1
		pulled = trigger

	func report(gun) -> void:
		if weapon < 0:
			gun.set_native(-1, magazine, maximum, 0)
			return
		var loaded := magazine
		var full: int = SIZES[weapon] + 1
		var count := MP5_TOTAL if mp5 and not old_report else total
		if old_report: full = maximum
		elif weapon != drawn: loaded = mini(full if magazine else full - 1, count)
		gun.set_native(weapon, loaded, full, count)

var game: Game
## The gun under test, and whether it is the second one.
var gun
var second := false
var weapon := -1
var second_total := 0
var second_fired := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_ammo_test"
		tracker.set_pose(&"default", Transform3D(Basis.IDENTITY, Vector3(-0.6 if side == "left" else 0.6, 1.2, -0.4)), Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_ammo_test"
	right.tracker = &"right_ammo_test"
	rig = load("res://vr_rig.gd").new()
	rig.weapon_handler = VrWeapon.new()
	rig.weapon_second = VrWeapon.new()
	for handler in [rig.weapon_handler, rig.weapon_second]:
		origin.add_child(handler)
		handler.setup(1, head, left, right, null, null, false)
	for kind in [["SOCOM", SOCOM, false], ["FAMAS", RIFLE, false], ["MP5 SD", RIFLE, true], ["FAMAS beside MP5", VrGuns.FAMAS, false], ["PSG1", PSG1, false]]:
		VrGuns.very_easy = kind[2] or kind[1] == VrGuns.FAMAS
		weapon = kind[1]
		for side in ["right", "left"]:
			for role in ["main", "second"]:
				current = kind[0]
				_firearm(kind[2], side, role == "second", "%s, %s hand, %s gun" % [kind[0], side, role])
	VrGuns.very_easy = false
	for id in [3, 4]:
		current = "Nikita" if id == 3 else "Stinger"
		for side in ["right", "left"]: _launcher(id, side, "%s, %s hand" % [current, side])
	current = "M60"
	for side in ["right", "left"]: _m60(side)
	for name in results: print("%s: checks=%d failures=%d" % [name, results[name][0], results[name][1]])
	for handler in [rig.weapon_handler, rig.weapon_second]: handler.free()
	Cleanup.free_unready(rig)
	origin.free()
	for side in trackers: XRServer.remove_tracker(trackers[side])
	print("MGS_VR_AMMO_COUNT_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

func _press(value: float) -> void:
	for side in ["left", "right"]: trackers[side].set_input("trigger", value if side == gun.main_side else 0.0)

func _frames(count: int, trigger := false) -> void:
	_press(1.0 if trigger else 0.0)
	for frame in count:
		now += STEP
		if second:
			gun.set_second(weapon, second_total, SIZES[weapon] + 1)
			gun.update(true, now, STEP, false)
			var shots: int = gun.take_shots()
			second_fired += shots
			if second_total < MP5_TOTAL: second_total -= shots
		else:
			game.step(gun.take_request(), trigger)
			game.report(gun)
			gun.update(game.weapon >= 0, now, STEP, false)

func _shown() -> int:
	var guns: Array = rig._guns_in_hands()
	return int(guns[0].rounds) if guns.size() == 1 else -1

func _fired() -> int:
	return second_fired if second else game.fired

func _total() -> int:
	return second_total if second else (MP5_TOTAL if game.mp5 else game.total)

## Fires until nothing leaves: each pull takes one off the watch, down to 0.
func _empty(label: String, expected: int) -> void:
	_frames(30)
	var start := _shown()
	check(start == expected, "%s: the watch says %d, not %d" % [label, start, expected])
	var before := _fired()
	for pull in start + 4:
		_frames(1, true)
		_frames(12)
		var left_in := maxi(start - pull - 1, 0)
		check(_shown() == left_in, "%s: after %d pulls the watch says %d, not %d" % [label, pull + 1, _shown(), left_in])
	check(_fired() - before == start, "%s: the watch said %d, the gun fired %d" % [label, start, _fired() - before])

func _shoot(count: int) -> void:
	for shot in count:
		_frames(1, true)
		_frames(12)

## Drawn new. `last`: the rounds left in the gun the game had before (-1: none this stage).
func _draw(mp5: bool, side: String, total: int, last: int = 3, wait: int = 0) -> void:
	rig.weapon_handler.set_native(-1, 0, 0, 0)
	rig.weapon_handler.update(false, now, STEP, false)
	rig.weapon_second.set_second(-1, 0, 0)
	rig.weapon_second.update(false, now, STEP, false)
	gun = rig.weapon_second if second else rig.weapon_handler
	gun.set_main(side)
	gun.kept = {}
	if second:
		second_total = MP5_TOTAL if mp5 else total
		second_fired = 0
	else:
		game = Game.new()
		game.mp5 = mp5
		game.total = total
		game.magazine = maxi(last, 0)
		game.maximum = 0 if last < 0 else 12
		game.weapon = weapon
		game.wait = wait
	_frames(3)

func _insert() -> void:
	gun.hand_rounds = mini(gun._capacity(), gun._reserve())
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = gun.hand_rounds
	gun.hand_rounds = 0
	gun._sync()

func _rack() -> void:
	gun.racking = true
	gun.rack_armed = true
	gun._finish_rack()

func _firearm(mp5: bool, side: String, as_second: bool, label: String) -> void:
	second = as_second
	var full: int = SIZES[weapon] + 1
	_draw(mp5, side, 100)
	var guns: Array = rig._guns_in_hands()
	check(guns.size() == 1 and guns[0].side == side and guns[0].capacity == full and not guns[0].endless, "%s: on the watch as %s" % [label, guns])
	_empty(label + ", drawn", full)
	check(rig._guns_in_hands()[0].capacity == full, label + ": the full load changed with the shots")
	# Fired dry, a new magazine, then the slide: the watch counts the rounds before it is racked.
	_insert()
	_frames(30)
	check(_shown() == full - 1 and _shot_blocked(), "%s: a magazine under an empty chamber shows %d" % [label, _shown()])
	_rack()
	_empty(label + ", reloaded from empty", full - 1)
	# A round in the chamber and a full magazine under it.
	_draw(mp5, side, 100)
	_shoot(2)
	gun._eject(now)
	_frames(30)
	check(_shown() == 1, "%s: magazine out, one chambered, shows %d" % [label, _shown()])
	_insert()
	_empty(label + ", reloaded over a chambered round", full)
	# The same, firing at once: the shot leaves while the new count is still on its way.
	_draw(mp5, side, 100)
	_shoot(1)
	gun._eject(now)
	_insert()
	_frames(1, true)
	_empty(label + ", fired while reloading", full - 1)
	_draw(mp5, side, 100)
	gun._eject(now)
	_empty(label + ", magazine dropped", 1)
	# Fewer rounds in all than a full gun holds.
	if not mp5:
		_draw(mp5, side, 3)
		_empty(label + ", 3 rounds left", 3)
	# Passed to the other hand.
	_draw(mp5, side, 100)
	_shoot(2)
	var other := "left" if side == "right" else "right"
	gun.set_main(other)
	_frames(3)
	check(rig._guns_in_hands()[0].side == other, label + ": the watch kept the old hand")
	_empty(label + ", passed to the other hand", full - 2)
	# Put away and drawn again.
	_draw(mp5, side, 100)
	_shoot(3)
	var left_it: Dictionary = gun.snapshot()
	if second:
		gun.set_second(-1, 0, 0)
		gun.update(false, now, STEP, false)
		gun.set_second(weapon, second_total, full, left_it)
		_empty(label + ", drawn again", full - 3)
		return
	game.weapon = -1
	_frames(4)
	check(rig._guns_in_hands().is_empty(), label + ": put away, still on the watch")
	gun.kept = left_it
	game.weapon = weapon
	game.wait = 2
	_empty(label + ", drawn again", full - 3)
	# Knocked down with it, and up again: the game loads it full.
	_draw(mp5, side, 100)
	_shoot(3)
	game.weapon = -1
	_frames(10)
	game.weapon = weapon
	_empty(label + ", after a fall", full - 3)
	# How the game had left its counts, and Snake slow to draw.
	for last in [-1, 0, 1, 8]:
		for wait in [0, 1, 5, 40]:
			_draw(mp5, side, 100, last, wait)
			_frames(wait + 3)
			_empty("%s, after a gun with %d, drawn in %d frames" % [label, last, wait], full if last > 0 else full - 1)
	# The game builds its gun again under the hand (the PSG1 5, then 6): in a gun just drawn the
	# rounds are the game's, in one already fired the hand's.
	for wait in [1, 4, 30]:
		_draw(mp5, side, 100, 0)
		_frames(wait)
		game.build()
		_empty("%s, built again after %d frames" % [label, wait], full)
		_draw(mp5, side, 100, 0)
		_frames(wait)
		_shoot(2)
		game.build()
		_empty("%s, fired, then built again" % label, full - 3)
	# Built again right behind a request of the hand.
	_draw(mp5, side, 100)
	gun._eject(now)
	_frames(2)
	game.build()
	_empty(label + ", magazine dropped, then built again", 1)

func _shot_blocked() -> bool:
	var before := _fired()
	_frames(1, true)
	_frames(3)
	return _fired() == before

func _launcher(id: int, side: String, label: String) -> void:
	second = false
	gun = rig.weapon_handler
	rig.weapon_second.set_second(-1, 0, 0)
	rig.weapon_second.update(false, now, STEP, false)
	gun.kept = {}
	gun.set_native(-1, 0, 0, 0)
	gun.set_main(side)
	var total := 5
	var loaded := false
	for cycle in 3:
		total = _launcher_frames(id, total, 5)
		check(_shown() == 0 and rig._guns_in_hands()[0].capacity == 1, "%s: an empty tube shows %d" % [label, _shown()])
		_insert()
		check(_shown() == 1, label + ": a missile going in is not counted")
		gun.missile_home()
		loaded = gun.take_request() == 1
		check(loaded and _shown() == 1, "%s: loaded, shows %d" % [label, _shown()])
		if cycle == 1:
			# Knocked down: it comes back loaded.
			gun.set_native(-1, 0, 0, 0)
			gun.update(false, now, STEP, false)
			total = _launcher_frames(id, total, 5)
			check(_shown() == 1, label + ": the fall emptied the tube")
		total = _launcher_frames(id, total - 1, 5)
		check(_shown() == 0, "%s: fired, shows %d" % [label, _shown()])

func _launcher_frames(id: int, total: int, count: int) -> int:
	for frame in count:
		now += STEP
		gun.set_native(id, 0, 0, total)
		gun.update(true, now, STEP, false)
	gun.take_request()
	return total

func _m60(side: String) -> void:
	second = true
	rig.weapon_handler.set_native(-1, 0, 0, 0)
	rig.weapon_handler.update(false, now, STEP, false)
	gun = rig.weapon_second
	gun.set_second(-1, 0, 0)
	gun.set_main(side)
	for frame in 60:
		now += STEP
		_press(1.0 if frame > 5 else 0.0)
		gun.set_second(VrGuns.M60, 999, 1)
		gun.update(true, now, STEP, false)
		var guns: Array = rig._guns_in_hands()
		check(guns.size() == 1 and guns[0].endless and guns[0].side == side, "M60, %s hand: on the watch as %s" % [side, guns])
	check(gun.take_shots(100) > 3, "M60: nothing fired")
	_press(0.0)
