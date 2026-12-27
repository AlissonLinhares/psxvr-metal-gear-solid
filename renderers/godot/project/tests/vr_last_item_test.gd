extends SceneTree
## Regression (Alisson 2026-12-24: the last C4 stayed in his hand; "does it also happen with
## rations, or medicine? I never want to see this again"): whatever the game no longer lists is in
## no hand, no hip slot and no copy on the floor, for every item and weapon. The real inventory
## (and ordnance, for the grenades) runs frame by frame against an emulated game. His log of that
## day has it: the last ration eaten in s02a, then "RATION put back in the backpack" by the hand
## it had stayed in.

const VrGrips = preload("res://vr_grips.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrGuns = preload("res://vr_guns.gd")
const ITEM := 0
const WEAPON := 1
const CIGS := 0
const RATION := 13
const TIME_BOMB := 18
const CARD := 17
const SOCOM := 0
const CONSUMABLES := [13, 14, 15]
const GRENADES := [2, 7, 8]
const DT := 1.0 / 72.0
const SQUARE := 1 << 7

class Snapshot extends Node:
	var current: Dictionary = {}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

var failures := 0
var checks := 0
var clock := 100.0
var trackers := {}
var inventory: Node3D
var ordnance: Node3D
var actions: Snapshot
var head: XRCamera3D
## The emulated game: owned {[side, id]: quantity}, what it has drawn / equipped, scripted ban.
var game := {}

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	var origin := XROrigin3D.new()
	root.add_child(origin)
	head = XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_last_item_test"
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_last_item_test"
	right.tracker = &"right_last_item_test"
	actions = Snapshot.new()
	root.add_child(actions)
	inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, actions, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	ordnance = VrOrdnance.new()
	origin.add_child(ordnance)
	ordnance.setup(1, left, right)
	# keeps_weapon() on the test's clock.
	inventory.keep_weapon = func() -> bool:
		return ordnance._is_grenade() and (ordnance.state in ["spoon", "armed"] or (ordnance.state == "thrown" and clock < ordnance.throw_until))

	for side in ["left", "right"]:
		for id in CONSUMABLES:
			for source in ["backpack", "hip"]: _consumed(side, id, source)
		for id in 24: _taken_away(side, ITEM, id)
		for id in 10: _taken_away(side, WEAPON, id)
		for id in GRENADES: _last_grenade(side, id)
		_last_time_bomb(side)
	_refused()
	_eaten_by_the_game()
	_both_hands()
	_on_the_floor()
	_worn()
	_out_of_rounds()
	_scripted_ban()

	for side in trackers: XRServer.remove_tracker(trackers[side])
	origin.free()
	actions.free()
	# Parsed gun models kept for the whole game (vr_guns.gd).
	for model in VrGuns._parsed_files.values(): model.free()
	VrGuns._parsed_files.clear()
	print("MGS_VR_LAST_ITEM_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## ---------------------------------------------------------------- the game and the hands

func _place(side: String, position: Vector3) -> void:
	(trackers[side] as XRControllerTracker).set_pose(&"default", Transform3D(Basis.IDENTITY, position), Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)

func _press(side: String, grip: float, trigger := 0.0) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", grip)
	(trackers[side] as XRControllerTracker).set_input("trigger", trigger)

func _rest(side: String) -> void:
	_place(side, Vector3(-0.35 if side == "left" else 0.35, 1.25, -0.5))

func _frames(count: int = 3) -> void:
	for frame in count:
		clock += DT
		# menu/inventory_actions.h: an empty entry of each side, then what is owned; a script
		# that switches equipment off (STATE_EQUIP_OFF) leaves only the empty ones.
		var entries: Array = [{"side": ITEM, "id": -1, "quantity": 1, "flags": 1}, {"side": WEAPON, "id": -1, "quantity": 1, "flags": 1}]
		if not game.ban:
			for key in game.owned:
				if game.owned[key] >= (0 if key[0] == WEAPON else 1): entries.append({"side": key[0], "id": key[1], "quantity": game.owned[key], "flags": 1})
		actions.current = {"epoch": game.epoch, "entries": entries}
		inventory.native_weapon = game.weapon
		inventory.native_item = game.item
		var main: String = inventory.native_hand()
		if not main.is_empty(): ordnance.set_main(main)
		var bits: int = inventory.update(true, clock, DT, ordnance.claims)
		main = inventory.native_hand()
		if not main.is_empty(): ordnance.set_main(main)
		ordnance.one_hand = true
		ordnance.update(inventory.holding_weapon(), game.weapon, inventory.hand_empty(ordnance.off_side()), clock, DT, true)
		if ordnance.take_thrown(): inventory.empty_weapon_hand()
		inventory.take_item_thrown()
		bits = ordnance.filter(bits, clock)
		var asked: Dictionary = inventory.take_requests()
		if not game.ban:
			if int(asked.weapon) != inventory.KEEP and (int(asked.weapon) < 0 or game.owned.get([WEAPON, int(asked.weapon)], -1) >= 0): game.weapon = int(asked.weapon)
			if int(asked.item) != inventory.KEEP and (int(asked.item) < 0 or game.owned.get([ITEM, int(asked.item)], 0) > 0): game.item = int(asked.item)
		if int(asked.use) != inventory.KEEP:
			game.uses += 1
			if not game.refuses and game.owned.get([ITEM, int(asked.use)], 0) > 0: game.owned[[ITEM, int(asked.use)]] -= 1
		# grenade.c: thrown as Square is let go; sna_init.c: the last one is no longer owned.
		if game.square and not bits & SQUARE and game.weapon in GRENADES:
			game.owned[[WEAPON, game.weapon]] -= 1
			game.thrown += 1
			if game.owned[[WEAPON, game.weapon]] == 0:
				game.owned[[WEAPON, game.weapon]] = -1
				game.weapon = -1
		game.square = (bits & SQUARE) != 0

## A new stage with these owned beside a few things that always stay.
func _new_game(owned: Dictionary) -> void:
	game = {"owned": {}, "weapon": -1, "item": -1, "ban": false, "refuses": false, "uses": 0, "thrown": 0, "square": false, "epoch": int(game.get("epoch", 0)) + 1}
	for side in trackers:
		_rest(side)
		_press(side, 0.0)
	_frames(60)
	for side in trackers: inventory.hands[side].state = "empty"
	inventory.holster = [{}, {}]
	inventory.worn.clear()
	inventory.armor_worn = false
	inventory.stealth_on = false
	inventory.loose.clear()
	game.owned = {[ITEM, 22]: 1, [WEAPON, 3]: 5}
	for key in owned: game.owned[key] = owned[key]
	_frames(3)

func _hold(side: String, object_side: int, id: int, source := "backpack") -> void:
	_press(side, 1.0)
	_frames(1)
	inventory.hands[side].erase("used")
	if source == "hip": inventory.holster[0 if side == "left" else 1] = {"side": object_side, "id": id}
	inventory._hold(side, object_side, id, source)
	_frames(3)

func _to_mouth(side: String) -> void:
	_place(side, inventory._mouth())
	_frames(6)
	_rest(side)
	_frames(3)

func _held(side: String, object_side: int, id: int) -> bool:
	var hand: Dictionary = inventory.hands[side]
	return hand.state == "object" and int(hand.side) == object_side and int(hand.id) == id

## The object is nowhere on the player: hands and what they draw, slots, copies.
func _check_gone(side: String, object_side: int, id: int, label: String) -> void:
	check(inventory.hands[side].state == "empty", "%s: stayed in the hand" % label)
	check(inventory.hand_views[side] == null, "%s: its model is still drawn in the hand" % label)
	_press(side, 0.0)
	_frames(3)
	check(inventory._slot_of(object_side, id) < 0, "%s: a hip slot still has it" % label)
	check(not inventory.loose.has(object_side, id), "%s: opening the hand dropped a copy of it" % label)
	check(inventory._equipped(object_side) != id, "%s: still equipped" % label)

func _name(side: String, object_side: int, id: int) -> String:
	return "%s hand, %s" % [side, inventory._name(object_side, id)]

## ---------------------------------------------------------------- cases

## Rations, medicine, Diazepam at the mouth: with one left it stays in the hand, the last leaves.
func _consumed(side: String, id: int, source: String) -> void:
	var label := "%s from the %s" % [_name(side, ITEM, id), source]
	_new_game({[ITEM, id]: 2})
	_hold(side, ITEM, id, source)
	check(_held(side, ITEM, id) and inventory.hand_views[side] != null, "%s: not in the hand" % label)
	_to_mouth(side)
	check(game.uses == 1 and game.owned[[ITEM, id]] == 1, "%s: the first was not used once" % label)
	check(_held(side, ITEM, id), "%s: left the hand with one still owned" % label)
	_press(side, 0.0)
	_frames(3)
	_hold(side, ITEM, id, source)
	_to_mouth(side)
	check(game.uses == 2 and game.owned[[ITEM, id]] == 0, "%s: the last was not used" % label)
	_check_gone(side, ITEM, id, "%s, the last one used" % label)
	# Found again: it can be taken and used as before.
	game.owned[[ITEM, id]] = 1
	_frames(3)
	_hold(side, ITEM, id)
	check(_held(side, ITEM, id), "%s: found again, not taken" % label)
	_to_mouth(side)
	check(game.uses == 3, "%s: found again, not used" % label)
	_check_gone(side, ITEM, id, "%s, found again and used" % label)

## Anything the game takes away (used by a scene, stolen, a door that keeps it) leaves the hand,
## equipped or not; the other hand keeps its own.
func _taken_away(side: String, object_side: int, id: int) -> void:
	var other := "left" if side == "right" else "right"
	var kept := CARD if id != CARD or object_side != ITEM else RATION
	for equipped in ([false, true] if object_side == ITEM else [true]):
		var label := "%s (equipped: %s)" % [_name(side, object_side, id), equipped]
		_new_game({[object_side, id]: 1, [ITEM, kept]: 1})
		_hold(other, ITEM, kept)
		_hold(side, object_side, id)
		if equipped and object_side == ITEM: game.item = id
		_frames(3)
		check(_held(side, object_side, id), "%s: not in the hand" % label)
		game.owned[[object_side, id]] = 0 if object_side == ITEM else -1
		if object_side == WEAPON: game.weapon = -1
		_frames(3)
		_check_gone(side, object_side, id, "%s taken away" % label)
		check(_held(other, ITEM, kept), "%s taken away: the other hand lost its %s" % [label, inventory._name(ITEM, kept)])

func _last_grenade(side: String, id: int) -> void:
	var label := "%s, the last one thrown" % _name(side, WEAPON, id)
	_new_game({[WEAPON, id]: 1})
	_hold(side, WEAPON, id)
	check(_held(side, WEAPON, id) and game.weapon == id and ordnance.model != null, "%s: not in the hand" % label)
	_press(side, 1.0, 1.0)
	_frames(5)
	_press(side, 1.0, 0.0)
	_frames(20)
	check(game.thrown == 0 and _held(side, WEAPON, id), "%s: left before the hand opened" % label)
	_press(side, 0.0)
	_frames(120)
	check(game.thrown == 1 and game.owned[[WEAPON, id]] == -1, "%s: not thrown" % label)
	_check_gone(side, WEAPON, id, label)
	check(ordnance.model == null or not ordnance.model.visible, "%s: a grenade is still drawn" % label)

func _last_time_bomb(side: String) -> void:
	var label := "%s, thrown" % _name(side, ITEM, TIME_BOMB)
	_new_game({[ITEM, TIME_BOMB]: 1})
	_hold(side, ITEM, TIME_BOMB)
	_press(side, 1.0, 1.0)
	_frames(3)
	check(game.uses == 1, "%s: not used" % label)
	_check_gone(side, ITEM, TIME_BOMB, label)

## At full health the game refuses the ration: the last one is still there, in the hand.
func _refused() -> void:
	_new_game({[ITEM, RATION]: 1})
	game.refuses = true
	_hold("right", ITEM, RATION)
	_to_mouth("right")
	check(game.uses == 1 and _held("right", ITEM, RATION) and inventory.hand_views.right != null, "A refused ration left the hand")

## Snake's life runs out: the game eats the last ration by itself (sna_init.c), held or on the hip.
func _eaten_by_the_game() -> void:
	_new_game({[ITEM, RATION]: 1})
	_hold("right", ITEM, RATION)
	game.owned[[ITEM, RATION]] = 0
	_frames(3)
	_check_gone("right", ITEM, RATION, "The held ration the game ate")
	_new_game({[ITEM, RATION]: 1})
	inventory.holster[0] = {"side": ITEM, "id": RATION}
	_frames(3)
	check(inventory.worn_mask() & (1 << RATION) != 0, "The ration on the hip is not ready")
	game.owned[[ITEM, RATION]] = 0
	_frames(3)
	check(inventory.holster[0].is_empty() and inventory.worn_mask() & (1 << RATION) == 0, "The ration the game ate stayed on the hip")

## Two last ones, one in each hand: only what was used leaves.
func _both_hands() -> void:
	_new_game({[ITEM, RATION]: 1, [ITEM, 14]: 1})
	_hold("left", ITEM, RATION)
	_hold("right", ITEM, 14)
	_to_mouth("left")
	_check_gone("left", ITEM, RATION, "The last ration beside medicine")
	check(_held("right", ITEM, 14), "Eating the last ration took the medicine too")
	_to_mouth("right")
	_check_gone("right", ITEM, 14, "The last medicine after the last ration")

## A copy lying on the floor goes with the last one, and cannot be picked up again.
func _on_the_floor() -> void:
	_new_game({[ITEM, RATION]: 1})
	_hold("right", ITEM, RATION)
	_press("right", 0.0)
	_frames(3)
	check(inventory.loose.has(ITEM, RATION), "Let go in the air, no copy fell")
	game.owned[[ITEM, RATION]] = 0
	_frames(3)
	check(not inventory.loose.has(ITEM, RATION) and inventory._slot_of(ITEM, RATION) < 0, "The copy of a used-up ration stayed on the floor")

## Worn items the game takes away come off.
func _worn() -> void:
	for id in inventory.WEARABLES + inventory.MOUTH_WEAR:
		_new_game({[ITEM, id]: 1})
		inventory._wear(id)
		_frames(2)
		check(inventory.worn.has(id), "%s: not worn" % inventory._name(ITEM, id))
		game.owned[[ITEM, id]] = 0
		_frames(3)
		check(not inventory.worn.has(id), "%s: taken away, still worn" % inventory._name(ITEM, id))

## A gun or launcher without rounds is still owned (quantity 0): it stays in the hand.
func _out_of_rounds() -> void:
	for id in [0, 1, 3, 4, 9]:
		_new_game({[WEAPON, id]: 1})
		_hold("right", WEAPON, id)
		game.owned[[WEAPON, id]] = 0
		_frames(5)
		check(_held("right", WEAPON, id), "%s without rounds left the hand" % inventory._name(WEAPON, id))

## A script that switches equipment off lists nothing: the hands keep what they hold until it is
## over; what was used up just before still goes. A new stage without anything (Snake is
## captured) leaves the hands empty.
func _scripted_ban() -> void:
	_new_game({[ITEM, RATION]: 1, [WEAPON, SOCOM]: 12})
	_hold("left", ITEM, RATION)
	_hold("right", WEAPON, SOCOM)
	game.ban = true
	_frames(20)
	check(_held("left", ITEM, RATION) and _held("right", WEAPON, SOCOM), "Equipment switched off emptied the hands")
	game.ban = false
	_frames(5)
	check(_held("left", ITEM, RATION) and _held("right", WEAPON, SOCOM), "The hands lost what they held after equipment was switched off")
	_to_mouth("left")
	_check_gone("left", ITEM, RATION, "The last ration after equipment was switched off")
	_new_game({[ITEM, RATION]: 1})
	game.owned.erase([ITEM, 22])
	game.owned.erase([WEAPON, 3])
	_hold("right", ITEM, RATION)
	_to_mouth("right")
	_check_gone("right", ITEM, RATION, "The last ration with nothing else owned")
	_new_game({[ITEM, CIGS]: 1, [WEAPON, SOCOM]: 12})
	_hold("left", ITEM, CIGS)
	_hold("right", WEAPON, SOCOM)
	game.owned.clear()
	game.weapon = -1
	game.epoch += 1
	_frames(5)
	check(inventory.hands.left.state == "empty" and inventory.hands.right.state == "empty", "Captured: the hands kept what was taken")
