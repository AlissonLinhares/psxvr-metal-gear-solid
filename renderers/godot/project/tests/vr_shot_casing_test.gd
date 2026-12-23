extends SceneTree
## One spent case per shot (Alisson 2026-12-22: the pistol threw two, one to each side). The
## guns' half: every gun, in either hand, throws exactly one case per shot, out of its ejection
## port, to its right; launchers and thrown weapons throw none. The game's half (its own casing
## sprite stays off for these shots) is tests/mgs_vr_shot_casing_test.c.

const VrGuns = preload("res://vr_guns.gd")
const VrRounds = preload("res://vr_rounds.gd")
const VrGrips = preload("res://vr_grips.gd")
const Firearm = preload("res://vr_firearm.gd")

## Cases per shot by VR weapon id. Every gun of vr_guns.gd needs its line here.
const CASES := {0: 1, 1: 1, 3: 0, 4: 0, 9: 1, VrGuns.FAMAS: 1, VrGuns.M60: 1}
## The same on VERY EASY (the FA-MAS slot is the MP5 SD).
const VERY_EASY_CASES := {1: 1}
## The game's weapons without a VR gun model: nothing here to throw a case.
const NO_GUN := [2, 5, 6, 7, 8]
const NAMES := {0: "SOCOM", 1: "FA-MAS", 3: "Nikita", 4: "Stinger", 9: "PSG1", VrGuns.FAMAS: "FA-MAS (picked)", VrGuns.M60: "M60"}
const STEP := 1.0 / 90.0

var failures := 0
var checks := 0
var origin: XROrigin3D

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	origin = XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	left.position = Vector3(-0.3, 1.2, -0.4)
	right.position = Vector3(0.3, 1.2, -0.4)
	# Not square to the world: the side is the gun's own.
	right.basis = Basis.from_euler(Vector3(0.3, 1.1, 0.2))
	left.basis = Basis.from_euler(Vector3(-0.2, -0.8, 0.1))
	var guns: Array = []
	for index in 2:
		var gun = Firearm.new()
		origin.add_child(gun)
		gun.setup(1, head, left, right)
		guns.append(gun)
	_covered()
	for very_easy in [false, true]:
		VrGuns.very_easy = very_easy
		var table: Dictionary = VERY_EASY_CASES if very_easy else CASES
		for id in table:
			for side in ["right", "left"]:
				guns[0].set_main(side)
				var name: String = "%s, %s hand" % ["MP5 SD" if very_easy else NAMES[id], side]
				if id != VrGuns.M60: _native_shots(guns[0], id, table[id], name)
				if id in [3, 4]: continue
				_own_shots(guns[0], id, table[id], name)
				if id != VrGuns.M60: _racked(guns[0], id, name)
	VrGuns.very_easy = false
	guns[0].set_main("right")
	_suppressed(guns[0])
	_both_hands(guns)
	_no_late_case(guns[0])
	origin.queue_free()
	for frame in 3: await process_frame
	# The parsed models, shared by every gun until the program ends.
	for file in VrGuns._parsed_files: VrGuns._parsed_files[file].free()
	VrGuns._parsed_files.clear()
	print("MGS_VR_SHOT_CASING_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## A gun added to vr_guns.gd without a line above fails here.
func _covered() -> void:
	for id in VrGuns.MODELS: check(CASES.has(id), "Weapon %d has a VR gun but no line in CASES" % id)
	for id in VrGuns.VERY_EASY_MODELS: check(VERY_EASY_CASES.has(id), "VERY EASY weapon %d has no line in VERY_EASY_CASES" % id)
	for id in range(0, 32):
		check(VrGuns.has_model(id) == CASES.has(id), "Weapon %d: VR gun %s, line in CASES %s" % [id, VrGuns.has_model(id), CASES.has(id)])
		if id <= 9: check(CASES.has(id) or id in NO_GUN, "The game's weapon %d is not covered" % id)
	for id in CASES:
		var settings := VrGuns.config(id)
		check((settings.has("calibre") or settings.has("case_calibre")) == (CASES[id] == 1), "%s cartridge settings differ from CASES" % NAMES[id])

func _draw(gun, id: int, magazine: int) -> void:
	gun.self_fed = false
	gun.set_native(-1, 0, 0, 0)
	gun.request = gun.KEEP
	gun.awaiting = gun.KEEP
	gun.kept = {}
	gun.set_native(id, magazine, magazine, 120)
	gun._build_gun()
	gun.take_request()
	gun._place_gun(STEP)
	gun.rounds.clear()

func _put_away(gun) -> void:
	gun.rounds.clear()
	gun._drop_gun()

## The action runs on (no more shots) until everything it throws is out.
func _run(gun, seconds: float, now: float) -> void:
	for step in int(ceilf(seconds / STEP)):
		gun._update_cycle(STEP)
		gun._place_gun(STEP)
		gun._place_action(now)
		gun._throw_due_cases(now + step * STEP)

## [spent cases, live rounds] in the air; belt links are neither.
func _thrown(gun) -> Array:
	var calibre: String = gun.settings.get("calibre", gun.settings.get("case_calibre", ""))
	var count := [0, 0]
	if calibre.is_empty():
		count[0] = gun.rounds.flying.size()
		return count
	for item in gun.rounds.flying:
		if item.node.mesh == VrRounds.mesh(calibre, true): count[0] += 1
		elif item.node.mesh == VrRounds.mesh(calibre, false): count[1] += 1
	return count

## Every case leaves on the gun's right: thrown that way, from a port on that side.
func _to_the_right(gun, name: String) -> void:
	var across: Vector3 = gun.gun.global_transform.basis.x.normalized()
	for item in gun.rounds.flying:
		check((item.velocity as Vector3).normalized().dot(across) > 0.5, "%s: thrown to the wrong side" % name)
		var from: Vector3 = gun.gun.global_transform.affine_inverse() * item.node.global_position
		check(from.x > 0.0, "%s: left the gun on its left side (%s)" % [name, from])

## Shots of the game's own weapon (its magazine count drops): one at a time, then a fast burst.
func _native_shots(gun, id: int, per_shot: int, name: String) -> void:
	var launcher: bool = id in [3, 4]
	_draw(gun, id, 0 if launcher else 26)
	if launcher:
		gun.chambered = true
		gun.set_native(id, 0, 0, 119)
		_run(gun, 0.5, 0.0)
		check(gun.rounds.flying.is_empty(), "%s threw %d cases" % [name, gun.rounds.flying.size()])
		_put_away(gun)
		return
	for shot in 5:
		gun.set_native(id, 25 - shot, 26, 119 - shot)
		_run(gun, 0.3, 0.0)
		check(_thrown(gun) == [(shot + 1) * per_shot, 0], "%s: %s cases / rounds after %d shots" % [name, _thrown(gun), shot + 1])
	_to_the_right(gun, name)
	gun.rounds.clear()
	for shot in 15:
		gun.set_native(id, 20 - shot, 26, 114 - shot)
		_run(gun, 1.0 / 15.0, 0.0)
	_run(gun, 0.3, 0.0)
	check(_thrown(gun) == [15 * per_shot, 0], "%s burst: %s cases / rounds for 15 shots" % [name, _thrown(gun)])
	_to_the_right(gun, name + " burst")
	_put_away(gun)

## Shots of the second gun (dual wield) and the M60, fired by the hand itself.
func _own_shots(gun, id: int, per_shot: int, name: String) -> void:
	_put_away(gun)
	gun.set_native(-1, 0, 0, 0)
	gun.set_second(id, 120, 26)
	gun._build_gun()
	gun._place_gun(STEP)
	gun.rounds.clear()
	gun.shots_out = 0
	for shot in 6:
		gun.trigger_pull = 1.0
		gun.fire_at = 0.0
		gun._fire_self(0.0, 1.0 + shot)
		_run(gun, 0.3, Time.get_ticks_usec() / 1000000.0)
	check(gun.shots_out == 6, "%s as the second gun fired %d of 6" % [name, gun.shots_out])
	check(_thrown(gun) == [6 * per_shot, 0], "%s as the second gun: %s cases / rounds for 6 shots" % [name, _thrown(gun)])
	_to_the_right(gun, name + " as the second gun")
	gun.shots_out = 0
	_put_away(gun)
	gun.set_second(-1, 0, 0)

## Racked by hand with a round chambered: that live round and nothing else.
func _racked(gun, id: int, name: String) -> void:
	_draw(gun, id, 26)
	gun.racking = true
	gun.rack_start = 0.0
	gun._update_rack(gun.gun.global_transform * Vector3(0, 0, gun.settings.slide_travel), 0.0)
	_run(gun, 0.1, 0.0)
	gun._update_rack(gun.gun.global_transform * Vector3.ZERO, 0.0)
	_run(gun, 0.3, 0.0)
	check(_thrown(gun) == [0, 1], "%s racked by hand: %s cases / rounds" % [name, _thrown(gun)])
	_to_the_right(gun, name + " racked")
	_put_away(gun)

func _suppressed(gun) -> void:
	_draw(gun, 0, 13)
	gun.set_suppressed(true)
	gun.take_request()
	gun.native_magazine = 13
	gun.awaiting = gun.KEEP
	for shot in 5:
		gun.set_native(0, 12 - shot, 13, 119 - shot)
		_run(gun, 0.3, 0.0)
	check(_thrown(gun) == [5, 0], "SOCOM suppressed: %s cases / rounds for 5 shots" % [_thrown(gun)])
	gun.set_suppressed(false)
	_put_away(gun)

## A gun in each hand firing together: each throws its own.
func _both_hands(guns: Array) -> void:
	guns[0].set_main("right")
	guns[1].set_main("left")
	_draw(guns[0], 0, 13)
	guns[1].set_second(VrGuns.FAMAS, 120, 26)
	guns[1]._build_gun()
	guns[1]._place_gun(STEP)
	guns[1].rounds.clear()
	for shot in 5:
		guns[0].set_native(0, 12 - shot, 13, 119 - shot)
		guns[1].trigger_pull = 1.0
		guns[1].fire_at = 0.0
		guns[1]._fire_self(0.0, 1.0 + shot)
		for gun in guns: _run(gun, 0.3, 0.0)
	for gun in guns:
		check(_thrown(gun) == [5, 0], "Both hands: %s cases / rounds for 5 shots" % [_thrown(gun)])
		_to_the_right(gun, "Both hands")
		_put_away(gun)

## A shot while the gun is not in the hand (the cinema screen: the game shows its own casing)
## owes no case to the gun drawn afterwards.
func _no_late_case(gun) -> void:
	_draw(gun, 0, 13)
	gun._drop_gun()
	gun.set_native(0, 12, 13, 119)
	gun._build_gun()
	_run(gun, 0.3, 0.0)
	check(_thrown(gun)[0] == 0, "A shot fired without the gun in the hand threw a case later")
	_put_away(gun)
