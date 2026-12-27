extends "res://tests/vr_ordnance_test.gd"
## Every way through the C4 and its remote (Alisson 2026-12-26: "two C4 on the wall, the remote sets
## off the first and disappears, I cannot fire the last one; you have to test every possibility":
## some set and one fired, the rest put into the backpack and taken out again, only the remote left
## and put into the backpack). The rule, in every state and with either hand: while a charge is set
## the remote can be had in a hand and each press sets off one of them; with none set and no C4
## left it is nowhere. The emulated game and the hands are those of vr_ordnance_test.gd.

const REMOTE := 3

var checks := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	super.check(condition, message)

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var left := XRController3D.new()
	var right := XRController3D.new()
	origin.add_child(left)
	origin.add_child(right)
	_set_up(origin, left, right)
	for hand in _hands():
		_two_set_two_fired(hand)
		_remote_into(hand)
		_gun_beside(hand)
		_lost_remote(hand)
		_all_ways(hand)
	await _clean_up(origin)
	print("PASS: vr_c4_remote_test (%s hand) checks=%d" % [_hands()[0], checks] if failures == 0 else "TEST failures=%d checks=%d" % [failures, checks])
	quit(1 if failures > 0 else 0)

## The left hand's run is vr_c4_remote_left_test.gd: the two go side by side.
func _hands() -> Array:
	return ["right"]

## A trigger pull, its press seen by the game and the answer back.
func _pull(side: String) -> void:
	_press(side, 1.0)
	_frames(4)
	_press(side, 0.0)
	_frames(24)

func _other(side: String) -> String:
	return "left" if side == "right" else "right"

## ---------------------------------------------------------------- the hands' own moves

func _go(side: String, target: Vector3) -> void:
	var controller: XRController3D = inventory.controllers[side]
	var at: Vector3 = target - (inventory._hand_position(side) - controller.position)
	(trackers[side] as XRControllerTracker).set_pose(&"default", Transform3D(Basis.IDENTITY, at), Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	_frames(3)

func _rest(side: String) -> void:
	_go(side, Vector3(-0.3 if side == "left" else 0.3, 1.3, -0.5))

func _behind() -> Vector3:
	return Vector3(0.0, 1.35, 0.3)

## The hand closes, goes behind the body and opens there.
func _to_backpack(side: String) -> void:
	_press(side, 0.0)
	_frames(2)
	_go(side, _behind())
	_press(side, 0.0, 0.0)
	_frames(8)
	_rest(side)

func _to_hip(side: String, index: int) -> void:
	_press(side, 0.0)
	_frames(2)
	_go(side, inventory._hip(index))
	_press(side, 0.0, 0.0)
	_frames(16)
	_rest(side)

## GRIP at a hip slot, away with it, and the hand opens.
func _from_hip(side: String, index: int) -> void:
	_press(side, 0.0, 0.0)
	_go(side, inventory._hip(index))
	_press(side, 0.0)
	_frames(3)
	_rest(side)

func _in_backpack(object_side: int, id: int) -> bool:
	for entry in inventory.entries:
		if int(entry.side) == object_side and int(entry.id) == id: return true
	return false

## Taken from its card on the open backpack (_grab does the same with the card's entry).
func _take_card(side: String, object_side: int, id: int) -> void:
	_press(side, 0.0, 0.0)
	_frames(2)
	check(_in_backpack(object_side, id), "No card for %s in the backpack" % inventory._name(object_side, id))
	check(inventory._can_hold(side, object_side, id), "%s cannot be taken" % inventory._name(object_side, id))
	_press(side, 0.0)
	_frames(1)
	inventory._hold(side, object_side, id, "backpack")
	_frames(16)

func _remote_hand() -> String:
	return ordnance.off_side() if ordnance.remote != null and ordnance.remote.visible else ""

func _nowhere(label: String) -> void:
	_frames(60)
	check(ordnance.remote == null and ordnance.stashed_remote.is_empty() and not ordnance.remote_only, "%s: the remote is still there" % label)
	check(not _in_backpack(REMOTE, 0) and inventory._slot_of(REMOTE, 0) < 0, "%s: the remote is still in the backpack or a slot" % label)
	check(not ordnance.claims("left") and not ordnance.claims("right"), "%s: a hand is still busy with the remote" % label)

## Gets the remote as a player would, whatever happened before, and sets off all that is set.
func _fire_the_rest(hand: String, label: String) -> void:
	while _placed() > 0:
		if _remote_hand().is_empty():
			if game.owned[C4_ID] > 0:
				if not (inventory.hands[hand].state == "object" and int(inventory.hands[hand].id) == C4_ID): _take_card(hand, WEAPON, C4_ID)
			else: _take_card(_other(hand), REMOTE, 0)
		check(not _remote_hand().is_empty(), "%s: no way to have the remote with %d set" % [label, _placed()])
		if _remote_hand().is_empty(): return
		var before := _placed()
		_pull(_remote_hand())
		check(_placed() == before - 1, "%s: a press set off %d charges, not one" % [label, before - _placed()])
		if _placed() == before: return

## ---------------------------------------------------------------- what he did

## Two on the wall, none left: the remote fires the first, stays, and fires the second.
func _two_set_two_fired(hand: String) -> void:
	for count in [2, 3, 5]:
		var label := "%s hand, %d set" % [hand, count]
		_new_game(count)
		_hold(hand, C4_ID)
		for charge in count: _pull(hand)
		check(_placed() == count and game.owned[C4_ID] == -1, "%s: not all were set" % label)
		_let_go(hand)
		for fired in count:
			check(_remote_hand() == _other(hand), "%s, %d fired: the remote is not in the hand" % [label, fired])
			_pull(_other(hand))
			check(_placed() == count - fired - 1, "%s: press %d did not set off one" % [label, fired + 1])
		_nowhere("%s, all fired" % label)

## Only the remote left: into the backpack or a slot, out again with either hand, before and
## between the shots; let go in front it stays in the hand.
func _remote_into(hand: String) -> void:
	for taker in ["right", "left"]:
		for place in ["backpack", "hip 0", "hip 1"]:
			for fired in [0, 1]:
				var label := "%s hand, the remote into the %s after %d fired, taken by the %s hand" % [hand, place, fired, taker]
				_new_game(2)
				_hold(hand, C4_ID)
				for charge in 2: _pull(hand)
				_let_go(hand)
				var side := _remote_hand()
				_press(side, 0.0)
				_frames(3)
				_let_go(side)
				check(_remote_hand() == side, "%s: let go in front, the remote left the hand" % label)
				for shot in fired: _pull(side)
				if place == "backpack": _to_backpack(side)
				else: _to_hip(side, int(place.right(1)))
				_frames(200)
				check(_remote_hand().is_empty() and inventory.hand_empty(side) and not ordnance.claims(side), "%s: the hand is not free" % label)
				check((inventory._slot_of(REMOTE, 0) >= 0) == (place != "backpack") and _in_backpack(REMOTE, 0), "%s: it is not there" % label)
				_pull(side)
				check(_placed() == 2 - fired, "%s: it fired while put away" % label)
				_let_go(side)
				if place == "backpack": _take_card(taker, REMOTE, 0)
				else:
					var index := int(place.right(1))
					check(inventory.holster_views[index] != null and inventory._bounds(inventory.holster_views[index]).size.length() > 0.02, "%s: nothing is drawn in the slot" % label)
					_from_hip(taker, index)
				check(_remote_hand() == taker, "%s: not in that hand" % label)
				check(inventory._slot_of(REMOTE, 0) < 0 and not _in_backpack(REMOTE, 0), "%s: taken, it is still put away too" % label)
				for shot in 2 - fired: _pull(taker)
				check(_placed() == 0, "%s: %d not set off" % [label, _placed()])
				_nowhere(label)
	# The charges go while it is put away.
	_new_game(1)
	_hold(hand, C4_ID)
	_pull(hand)
	_let_go(hand)
	_to_hip(_remote_hand(), 0)
	game.charges.clear()
	_nowhere("%s hand, charges gone with the remote in a slot" % hand)
	# More C4 found meanwhile: taking it brings its remote, for the old charge and the new.
	_new_game(1)
	_hold(hand, C4_ID)
	_pull(hand)
	_let_go(hand)
	_to_backpack(_remote_hand())
	game.owned[C4_ID] = 1
	_frames(80)
	check(_in_backpack(REMOTE, 0) and _in_backpack(WEAPON, C4_ID), "%s hand: C4 found, the remote or the C4 is not in the backpack" % hand)
	_take_card(hand, WEAPON, C4_ID)
	check(_remote_hand() == _other(hand) and not _in_backpack(REMOTE, 0), "%s hand: C4 found and taken, not one remote in the hand" % hand)
	_pull(hand)
	check(_placed() == 2, "%s hand: the found C4 was not set" % hand)
	_let_go(hand)
	_fire_the_rest(hand, "%s hand, C4 found" % hand)
	_nowhere("%s hand, C4 found, all fired" % hand)

## A gun drawn while charges wait: the remote is put aside and back with the gun away, unless it had
## been put into the backpack; from there it is taken once the gun is away.
func _gun_beside(hand: String) -> void:
	for put_away in [false, true]:
		var label := "%s hand, a gun drawn (remote in the backpack: %s)" % [hand, put_away]
		_new_game(2)
		_hold(hand, C4_ID)
		for charge in 2: _pull(hand)
		_let_go(hand)
		if put_away: _to_backpack(_remote_hand())
		_hold(hand, SOCOM)
		check(_remote_hand().is_empty() and not inventory._can_hold(_other(hand), REMOTE, 0), "%s: the remote is out beside it" % label)
		_put_away(hand)
		_frames(20)
		check(_remote_hand().is_empty() == put_away, "%s: wrong after the gun was put away" % label)
		_fire_the_rest(hand, label)
		_nowhere(label)

## Charges set, no C4 and no remote, however that came about: there is one again.
func _lost_remote(hand: String) -> void:
	_new_game(1)
	_hold(hand, C4_ID)
	_pull(hand)
	_let_go(hand)
	ordnance._forget_remote()
	_frames(60)
	check(not _remote_hand().is_empty(), "%s hand: a lost remote did not come back" % hand)
	_fire_the_rest(hand, "%s hand, lost remote" % hand)
	_nowhere("%s hand, lost remote" % hand)

## ---------------------------------------------------------------- all combinations

## C4 owned 1..3, set 0..all; the C4 kept in the hand, put into the backpack, a slot, or put away
## and taken again; then 0..all fired, one by one; put away again (the C4, or the remote alone, in
## the backpack or a slot) or not; then what is set can still be fired and the remote goes.
func _all_ways(hand: String) -> void:
	for owned in [1, 2, 3]:
		for set_count in range(owned + 1):
			for first in ["keep", "backpack", "hip", "back"]:
				for fired in range(set_count + 1):
					for second in ["keep", "backpack", "hip", "back"]: _one_way(hand, owned, set_count, first, fired, second)

func _stow_it(hand: String, how: String, label: String) -> void:
	if how == "keep": return
	var c4: bool = inventory.hands[hand].state == "object"
	var side := hand if c4 else _remote_hand()
	# With nothing set any more the remote is on its way out.
	if side.is_empty() or (not c4 and _placed() == 0): return
	if how == "hip": _to_hip(side, 1)
	else: _to_backpack(side)
	_frames(50)
	check(_remote_hand().is_empty(), "%s: a remote in the hand after putting it away" % label)
	if c4: check(game.owned[C4_ID] > 0 and _in_backpack(WEAPON, C4_ID), "%s: the C4 left is not in the backpack" % label)
	if how == "back":
		if c4: _take_card(hand, WEAPON, C4_ID)
		else: _take_card(side, REMOTE, 0)

func _one_way(hand: String, owned: int, set_count: int, first: String, fired: int, second: String) -> void:
	var label := "%s hand, %d of %d set, %s, %d fired, %s" % [hand, set_count, owned, first, fired, second]
	_new_game(owned)
	_hold(hand, C4_ID)
	for charge in set_count: _pull(hand)
	check(_placed() == set_count, "%s: %d set" % [label, _placed()])
	_stow_it(hand, first, label)
	for shot in fired:
		if _remote_hand().is_empty():
			if game.owned[C4_ID] > 0: _take_card(hand, WEAPON, C4_ID)
			else: _take_card(_other(hand), REMOTE, 0)
		_pull(_remote_hand())
	check(_placed() == set_count - fired, "%s: %d still set" % [label, _placed()])
	_stow_it(hand, second, label)
	check(_placed() == set_count - fired, "%s: putting away changed what is set" % label)
	_fire_the_rest(hand, label)
	if inventory.hands[hand].state == "object": _put_away(hand)
	_nowhere(label)
	check((game.owned[C4_ID] if game.owned[C4_ID] > 0 else 0) == owned - set_count, "%s: C4 lost or gained" % label)
