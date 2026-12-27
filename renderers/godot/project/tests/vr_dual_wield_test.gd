extends SceneTree
## Dual wield and items worn together (VR only, beyond the original game's one weapon and one
## item): every pair of weapons in the two hands with both release orders, the grenade thrown
## beside a gun, the second gun's own fire and its hand-over between the roles, the one-hand
## grenade pin, every combination of worn items with medicine taken on top, and two held items.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrHolsterSaves = preload("res://vr_holster_saves.gd")
const WEAPON := 1
const ITEM := 0
const FIREARMS := [0, 1, 9, 10]
const WEAPONS := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
const CIGS := 0
const BOX_A := 2
const BOX_B := 3
const NVG := 5
const THERMAL := 6
const GAS_MASK := 7
const ARMOR := 8
const STEALTH := 10
const BANDANA := 11
const RATION := 13
const MEDICINE := 14
const DIAZEPAM := 15
const FAR := Vector3(INF, INF, INF)

var failures := 0
var checks := 0
var trackers := {}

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
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_dual_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_dual_test"
	right.tracker = &"right_dual_test"
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	_weapon_pairs(inventory)
	_grenade_beside_gun(inventory)
	_worn_combinations(inventory, left, right)
	_two_held_items(inventory)
	_second_gun(origin, head, left, right)
	_front_hand_over(inventory)
	_one_hand_grenade(origin, left, right)
	_rig_wiring()
	_rig_handshake(origin, head, left, right, inventory)
	for side in trackers: XRServer.remove_tracker(trackers[side])
	print("MGS_VR_DUAL_WIELD_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

func _reset(inventory) -> void:
	for side in ["left", "right"]:
		var hand: Dictionary = inventory.hands[side]
		for key in hand.keys():
			if not (key in ["grip", "trigger", "position", "velocity", "zone"]): hand.erase(key)
		hand.state = "empty"
		hand.grip = false
		hand.trigger = false
	inventory.main_side = ""
	inventory.native_weapon = -1
	inventory.native_item = -1
	inventory.pending_unequip = -1
	inventory.keep_weapon = Callable()
	inventory.worn.clear()
	inventory.armor_worn = false
	inventory.stealth_on = false
	inventory.holster = [{}, {}]
	inventory.stance = 0
	inventory.underwater = false
	inventory.take_requests()

func _name(id: int) -> String:
	return ["SOCOM", "FA-MAS", "GRENADE", "NIKITA", "STINGER", "CLAYMORE", "C4", "STUN", "CHAFF", "PSG1", "FA-MAS(10)"][id]

## Whether the two weapons may be held together: a firearm among them, never the same gun (the
## MP5 SD and the FA-MAS are the game's one rifle).
func _pairs(a: int, b: int) -> bool:
	if a == b: return false
	if [a, b].has(1) and [a, b].has(10): return false
	return FIREARMS.has(a) or FIREARMS.has(b)

## Every ordered pair: the first in the right hand, the second taken with the left; then the
## main hand let go first, and again with the second hand let go first.
func _weapon_pairs(inventory) -> void:
	var paired := 0
	for a in WEAPONS:
		for b in WEAPONS:
			for release_main in [true, false]:
				_reset(inventory)
				inventory._hold("right", WEAPON, a, "hip")
				check(inventory.take_requests().weapon == a, "%s alone was not drawn" % _name(a))
				inventory.native_weapon = a
				var can := _pairs(a, b)
				check(inventory._can_hold("left", WEAPON, b) == can, "%s + %s: pairing should be %s" % [_name(a), _name(b), can])
				if not can: continue
				paired += 1
				inventory._hold("left", WEAPON, b, "hip")
				var asked: int = inventory.take_requests().weapon
				# A non-firearm becomes the game's weapon; between two firearms the first stays.
				var main_side := "left" if not FIREARMS.has(b) else "right"
				var main_id: int = b if main_side == "left" else a
				var second_side := "right" if main_side == "left" else "left"
				var second_id: int = a if main_side == "left" else b
				check(asked == (b if main_side == "left" else inventory.KEEP), "%s + %s: drew %d" % [_name(a), _name(b), asked])
				check(inventory.weapon_hand() == main_side, "%s + %s: main hand %s" % [_name(a), _name(b), inventory.weapon_hand()])
				# Until the game has drawn the new main weapon, the gun it still has is not second.
				if main_id != a:
					check(inventory.second_hand() == "", "%s + %s: the gun the game still has was fired as second" % [_name(a), _name(b)])
					check(inventory.native_hand() == "right", "%s + %s: the drawn gun left its hand" % [_name(a), _name(b)])
				inventory.native_weapon = main_id
				check(inventory.second_hand() == second_side and inventory.second_weapon() == second_id, "%s + %s: second %s/%d" % [_name(a), _name(b), inventory.second_hand(), inventory.second_weapon()])
				check(inventory.native_hand() == main_side, "%s + %s: native hand %s" % [_name(a), _name(b), inventory.native_hand()])
				check(not inventory._weapon_waiting(second_side), "%s + %s: the second gun shows as undrawn" % [_name(a), _name(b)])
				check(inventory.holding_weapon(), "%s + %s: no weapon held" % [_name(a), _name(b)])
				# Neither hand's trigger is the use button, neither is a fist.
				check(not inventory.hand_uses("left") and not inventory.hand_uses("right"), "%s + %s: a gun hand is the use button" % [_name(a), _name(b)])
				if release_main:
					inventory._release(main_side, FAR)
					check(inventory.take_requests().weapon == second_id, "%s + %s: letting go of the main one did not draw the other" % [_name(a), _name(b)])
					check(inventory.weapon_hand() == second_side and inventory.main_side == second_side, "%s + %s: main did not pass to the other hand" % [_name(a), _name(b)])
					inventory.native_weapon = second_id
					check(inventory.second_hand() == "", "%s + %s: a second gun is left with one hand empty" % [_name(a), _name(b)])
					inventory._release(second_side, FAR)
					check(inventory.take_requests().weapon == -1 and not inventory.holding_weapon(), "%s + %s: the last one was not put away" % [_name(a), _name(b)])
				else:
					inventory._release(second_side, FAR)
					check(inventory.take_requests().weapon == inventory.KEEP, "%s + %s: letting go of the second gun changed the game's weapon" % [_name(a), _name(b)])
					check(inventory.weapon_hand() == main_side and inventory.second_hand() == "", "%s + %s: main lost after the second was let go" % [_name(a), _name(b)])
					inventory._release(main_side, FAR)
					check(inventory.take_requests().weapon == -1, "%s + %s: the main one was not put away" % [_name(a), _name(b)])
	# Ordered pairs, both release orders: 4 firearms with each other (12, minus the MP5 SD / FA-MAS
	# both ways) and each with the 7 others, either one first.
	check(paired == 2 * (10 + 2 * 4 * 7), "Pair count %d" % paired)
	# Under water no weapon at all; lying down no launcher beside the gun either.
	_reset(inventory)
	inventory._hold("right", WEAPON, 0, "hip")
	inventory.stance = inventory.PRONE
	check(not inventory._can_hold("left", WEAPON, 3) and not inventory._can_hold("left", WEAPON, 4), "A launcher paired lying down")
	check(inventory._can_hold("left", WEAPON, 1), "A rifle did not pair lying down")
	inventory.stance = 0
	inventory.underwater = true
	check(not inventory._can_hold("left", WEAPON, 1), "A second gun under water")
	_reset(inventory)

## Grenade in one hand, SOCOM in the other: the grenade is the game's; once thrown, the gun is
## drawn only after the grenade has left (the game would cancel the throw), and fires as the
## second gun meanwhile.
func _grenade_beside_gun(inventory) -> void:
	for grenade in [2, 7, 8]:
		_reset(inventory)
		inventory._hold("right", WEAPON, 0, "hip")
		inventory.native_weapon = 0
		inventory._hold("left", WEAPON, grenade, "hip")
		check(inventory.take_requests().weapon == grenade, "Grenade %d beside the SOCOM was not drawn" % grenade)
		inventory.native_weapon = grenade
		var flying := [true]
		inventory.keep_weapon = func() -> bool: return flying[0]
		inventory.empty_weapon_hand()
		check(inventory.hands.left.state == "empty" and inventory.pending_unequip == grenade, "Thrown grenade %d: hand not emptied" % grenade)
		check(inventory.take_requests().weapon == inventory.KEEP, "Grenade %d: the gun was drawn while the grenade was still leaving" % grenade)
		check(inventory.second_hand() == "right" and inventory.second_weapon() == 0, "Grenade %d in the air: the SOCOM is not fired as second" % grenade)
		inventory.shot_clock = 100.0
		inventory._keep_asking_weapon("right", inventory.hands.right, 100.0)
		check(inventory.take_requests().weapon == inventory.KEEP, "Grenade %d in the air: the SOCOM was asked for" % grenade)
		flying[0] = false
		inventory.update(true, 101.0, 1.0 / 90.0, func(_side): return false)
		check(inventory.take_requests().weapon == 0, "Grenade %d gone: the SOCOM was not drawn" % grenade)
	_reset(inventory)

## Moves the controller so the hand's touch point is at `target` (origin-local).
func _put(inventory, controller: XRController3D, side: String, target: Vector3) -> void:
	controller.position = Vector3.ZERO
	controller.position = target - inventory._hand_position(side)

func _press(side: String, grip: float, trigger: float) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", grip)
	(trackers[side] as XRControllerTracker).set_input("trigger", trigger)

func _frame(inventory, side: String, now: float) -> void:
	inventory._update_hand(side, now, 1.0 / 90.0, "", func(_s): return false)

## Puts the item on the way a hand does: held, then brought to the face / mouth.
func _put_on(inventory, controller: XRController3D, id: int, now: float) -> void:
	# A new grab starts fresh (vr_inventory.gd _grab).
	inventory.hands.right.erase("used")
	inventory._hold("right", ITEM, id, "backpack")
	if id in [BOX_A, BOX_B]:
		# Boxes go on by their centre over the head: the same rule, without the box model.
		inventory._wear(id)
		inventory._queue("equip", ITEM, inventory._back_on())
		inventory.hands.right.state = "empty"
		return
	var at: Vector3 = inventory._mouth() if id == CIGS else inventory._face()
	_put(inventory, controller, "right", at)
	_frame(inventory, "right", now)
	controller.position = Vector3(0.4, 1.0, -0.3)

## Every combination of the worn items (one bit each; goggles and boxes exclude each other):
## put on together, all stay on; medicine and Diazepam are taken on top without anything
## coming off; then each comes off at the head, last on first off.
func _worn_combinations(inventory, left: XRController3D, right: XRController3D) -> void:
	var stub := GDScript.new()
	stub.source_code = "extends Node\nvar snap := {}\nfunc get_snapshot() -> Dictionary:\n\treturn snap\n"
	stub.reload()
	var fake: Node = stub.new()
	var entries: Array = []
	for id in [CIGS, BOX_A, BOX_B, NVG, THERMAL, GAS_MASK, ARMOR, STEALTH, BANDANA, RATION, MEDICINE, DIAZEPAM]:
		entries.append({"side": ITEM, "id": id, "quantity": 3, "flags": 0})
	fake.snap = {"entries": entries}
	var real_actions = inventory.actions
	inventory.actions = fake
	var order := [CIGS, NVG, THERMAL, GAS_MASK, BANDANA, BOX_A, BOX_B, ARMOR, STEALTH, RATION]
	var now := 200.0
	var combos := 0
	for combo in 1 << order.size():
		_reset(inventory)
		inventory.gameplay = true
		_press("right", 0.0, 0.0)
		_press("left", 0.0, 0.0)
		inventory.hands.right.grip = false
		inventory.hands.right.trigger = false
		var expected := {}
		var face_order: Array = []
		for bit in order.size():
			if not combo & (1 << bit): continue
			var id: int = order[bit]
			now += 0.1
			match id:
				ARMOR:
					inventory.armor_worn = true
				STEALTH:
					# Switched on with the trigger in the hand, then let go: it stays on.
					inventory.hands.right.erase("used")
					inventory._hold("right", ITEM, STEALTH, "backpack")
					right.position = Vector3(0.4, 1.0, -0.3)
					_press("right", 1.0, 1.0)
					_frame(inventory, "right", now)
					var on: int = inventory.take_requests().item
					if on != inventory.KEEP: inventory.native_item = on
					_press("right", 0.0, 0.0)
					_frame(inventory, "right", now + 0.01)
					check(inventory.stealth_on and inventory.hands.right.state == "empty", "Combination %s: the camouflage did not stay on" % _ids(expected))
				RATION:
					inventory.holster[0] = {"side": ITEM, "id": RATION}
				_:
					_put_on(inventory, right, id, now)
					for group in [[NVG, THERMAL], [BOX_A, BOX_B]]:
						if group.has(id):
							for other in group:
								expected.erase(other)
								face_order.erase(other)
					face_order.append(id)
			expected[id] = true
			var asked: int = inventory.take_requests().item
			if asked != inventory.KEEP: inventory.native_item = asked
		var mask := 0
		for id in expected: mask |= 1 << int(id)
		check(inventory.worn_mask() == mask, "Combination %s: worn mask %x, not %x" % [_ids(expected), inventory.worn_mask(), mask])
		for id in expected: check(inventory.item_on(int(id)), "Combination %s: %d is not on" % [_ids(expected), id])
		# The game's one item: a worn box, else the last face item (the stealth when switched on last).
		var box := -1
		for id in face_order: if id in [BOX_A, BOX_B]: box = id
		if box >= 0: check(inventory.native_item == box, "Combination %s: the box is not the game's item" % _ids(expected))
		# Medicine and Diazepam at the mouth: used, nothing comes off, no item switched.
		for pill in [MEDICINE, DIAZEPAM]:
			now += 0.1
			inventory.hands.left.erase("used")
			inventory._hold("left", ITEM, pill, "backpack")
			_put(inventory, left, "left", inventory._mouth())
			_frame(inventory, "left", now)
			var asked: Dictionary = inventory.take_requests()
			check(int(asked.use) == pill and int(asked.item) == inventory.KEEP, "Combination %s: %d at the mouth gave %s" % [_ids(expected), pill, asked])
			check(inventory.worn_mask() == mask and inventory.armor_worn == expected.has(ARMOR) and inventory.stealth_on == expected.has(STEALTH), "Combination %s: taking %d took something off" % [_ids(expected), pill])
			inventory._release("left", FAR)
			inventory.take_requests()
			left.position = Vector3(-0.4, 1.0, -0.3)
		# Off at the head, last on first off (every eighth combination, and all of them at once).
		if combo % 8 == 0 or combo == (1 << order.size()) - 1:
			while not face_order.is_empty():
				var last: int = face_order.pop_back()
				now += 0.1
				_put(inventory, right, "right", inventory._face())
				_press("right", 1.0, 0.0)
				_frame(inventory, "right", now)
				check(inventory.hands.right.state == "object" and int(inventory.hands.right.get("id", -1)) == last, "Combination %s: the head gave %s, not %d" % [_ids(expected), inventory.hands.right.get("id", "nothing"), last])
				check(not inventory.worn.has(last) and inventory.worn.size() == face_order.size(), "Combination %s: %d still worn" % [_ids(expected), last])
				var asked: int = inventory.take_requests().item
				if asked != inventory.KEEP: inventory.native_item = asked
				for id in face_order: check(inventory.item_on(id), "Combination %s: taking %d off took %d off too" % [_ids(expected), last, id])
				if expected.has(ARMOR): check(inventory.item_on(ARMOR), "Combination %s: taking %d off took the armour off" % [_ids(expected), last])
				inventory._release("right", FAR)
				inventory.take_requests()
				_press("right", 0.0, 0.0)
				inventory.hands.right.grip = false
				right.position = Vector3(0.4, 1.0, -0.3)
		combos += 1
	check(combos == 1024, "Combinations tried: %d" % combos)
	inventory.actions = real_actions
	fake.free()
	_reset(inventory)

func _ids(set: Dictionary) -> String:
	return str(set.keys())

## Two items in the hands at once; the mine detector stays on beside the rope / PAL key.
func _two_held_items(inventory) -> void:
	_reset(inventory)
	inventory._hold("right", ITEM, inventory.MINE_DETECTOR, "backpack")
	check(inventory.take_requests().item == inventory.MINE_DETECTOR, "Mine detector not switched on")
	inventory.native_item = inventory.MINE_DETECTOR
	check(inventory._can_hold("left", ITEM, inventory.ROPE) and not inventory._can_hold("left", ITEM, inventory.MINE_DETECTOR), "Second item pairing wrong")
	inventory._hold("left", ITEM, inventory.ROPE, "backpack")
	check(inventory.take_requests().item == inventory.KEEP, "The rope took the game's item from the detector")
	check(inventory.item_on(inventory.MINE_DETECTOR) and inventory.worn_mask() & (1 << inventory.ROPE) != 0, "Both held items are not on")
	inventory._release("right", FAR)
	check(inventory.take_requests().item == -1, "Letting go of the detector did not switch it off")
	inventory.native_item = -1
	check(inventory.thrower_hand() == "", "A thrower hand without the time bomb")
	inventory._hold("right", ITEM, inventory.TIME_BOMB, "backpack")
	check(inventory.thrower_hand() == "right", "The time bomb in the second item hand is not thrown")
	# A gun in one hand, an item in the other (as before), and a gun plus an item plus a worn set.
	_reset(inventory)
	inventory._hold("right", WEAPON, 1, "hip")
	inventory.native_weapon = 1
	inventory._hold("left", ITEM, MEDICINE, "backpack")
	check(inventory.second_hand() == "" and inventory.weapon_hand() == "right", "An item made a second gun")
	_reset(inventory)

## The second gun: fed by VR, one shot per pull (SOCOM, PSG1), the FA-MAS / MP5 cadence held,
## the slide locks on the last round, and its state passes to the main handler intact.
func _second_gun(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	var VrWeapon = load("res://vr_firearm.gd")
	var gun = VrWeapon.new()
	origin.add_child(gun)
	gun.setup(1, head, left, right, null, null, false)
	check(gun.lens == null, "The second gun built a lens")
	for entry in [[0, 13, false], [9, 6, false], [1, 26, true], [10, 26, true]]:
		var id: int = entry[0]
		var size: int = entry[1]
		var auto: bool = entry[2]
		gun.set_second(-1, 0, 0)
		gun.set_second(id, 100, size)
		check(gun.chambered and gun.seated_rounds == size - 1 and gun.take_request() == gun.KEEP, "%s second: not loaded as drawn, or asked the game" % _name(id))
		gun.off_busy = true
		_press("right", 0.0, 0.0)
		var now := 10.0
		gun.update(true, now, 1.0 / 90.0, false)
		check(gun.held and gun.gun != null, "%s second: not shown" % _name(id))
		check(not gun.claims("left") and not gun.takes_over("left"), "%s second: the busy hand works its gun" % _name(id))
		# Held for half a second.
		_press("right", 0.0, 1.0)
		for frame in 45:
			now += 1.0 / 90.0
			gun.update(true, now, 1.0 / 90.0, false)
		var shots: int = gun.take_shots(64)
		if auto: check(shots >= 7 and shots <= 9, "%s second: %d shots in half a second held" % [_name(id), shots])
		else: check(shots == 1, "%s second: %d shots for one pull" % [_name(id), shots])
		check(gun.ammo == 100 - shots, "%s second: ammo %d after %d shots" % [_name(id), gun.ammo, shots])
		# The game's count for the fired rounds is lower: taken at once; a stale higher one waits.
		gun.set_second(id, 100, size)
		check(gun.ammo == 100 - shots, "%s second: a stale count gave rounds back" % _name(id))
		gun.set_second(id, 100 - shots, size)
		# Empty it: pulls until nothing fires; a locking slide stays back.
		var fired := shots
		for pull in 40:
			_press("right", 0.0, 0.0)
			now += 0.05
			gun.update(true, now, 1.0 / 90.0, false)
			_press("right", 0.0, 1.0)
			for frame in 9:
				now += 1.0 / 90.0
				gun.update(true, now, 1.0 / 90.0, false)
			fired += gun.take_shots(64)
		check(fired == size, "%s second: %d rounds left the gun, the magazine had %d" % [_name(id), fired, size])
		check(not gun.chambered, "%s second: still chambered after the last round" % _name(id))
		_press("right", 0.0, 0.0)
		gun.update(false, now, 1.0 / 90.0, false)
	# Hand-over: the second gun's magazine and chamber go to the main handler (and back).
	var main = VrWeapon.new()
	origin.add_child(main)
	main.setup(1, head, left, right, null, null, false)
	gun.set_second(-1, 0, 0)
	gun.set_second(0, 60, 13)
	_press("right", 0.0, 0.0)
	gun.update(true, 20.0, 1.0 / 90.0, false)
	for pull in 3:
		_press("right", 0.0, 1.0)
		gun.update(true, 20.1 + pull * 0.2, 1.0 / 90.0, false)
		_press("right", 0.0, 0.0)
		gun.update(true, 20.2 + pull * 0.2, 1.0 / 90.0, false)
	check(gun.take_shots(64) == 3 and gun.seated_rounds == 9 and gun.chambered, "Three second-gun shots left %d in the magazine" % gun.seated_rounds)
	var state: Dictionary = gun.snapshot()
	main.kept = state.duplicate()
	main.set_native(0, 13, 13, 57)
	check(main.seated_rounds == 9 and main.chambered, "The main handler did not take the second gun's magazine (%d)" % main.seated_rounds)
	var back = VrWeapon.new()
	origin.add_child(back)
	back.setup(1, head, left, right, null, null, false)
	back.set_second(0, 57, 13, main.snapshot())
	check(back.seated_rounds == 9 and back.chambered, "The second handler did not take the main gun's magazine (%d)" % back.seated_rounds)
	back._build_gun()
	check(back._desired() == 10 and back.take_request() == back.KEEP, "The second gun asked the game for a magazine (or lost its own: %d)" % back._desired())
	for node in [gun, main, back]: node.queue_free()

## Grenade beside a gun: the grenade hand's trigger pulls the pin and, still pressed, holds the
## spoon; letting go of it frees the spoon (fuse), a new pull throws nothing, opening the hand
## throws. The free-hand pin pull is off (that hand holds the gun).
func _one_hand_grenade(origin: XROrigin3D, left: XRController3D, right: XRController3D) -> void:
	var ord = VrOrdnance.new()
	origin.add_child(ord)
	ord.setup(1, left, right)
	ord.update(false, 2, false, 0.0, 0.016)
	ord._build()
	ord.held = true
	ord.one_hand = true
	_press("right", 0.0, 0.0)
	ord.right_trigger_was = false
	ord._update_grenade(1.0)
	check(ord.state == "safe", "One-hand grenade armed without a pull")
	check(not ord.claims("left"), "One-hand grenade claimed the gun hand for the pin")
	_press("right", 0.0, 1.0)
	ord._update_grenade(1.1)
	check(ord.state == "spoon" and not ord.parts.has("Pin") and ord.parts.has("Spoon"), "The grenade hand's trigger did not pull the pin (spoon held)")
	ord._update_grenade(1.2)
	check(ord.state == "spoon" and ord.filter(0, 1.2) & (1 << 7) == 0, "The fuse ran while the trigger held the spoon")
	_press("right", 0.0, 0.0)
	ord._update_grenade(1.3)
	check(ord.state == "armed" and not ord.parts.has("Spoon"), "Letting go of the trigger did not free the spoon")
	_press("right", 0.0, 1.0)
	ord._update_grenade(1.4)
	check(ord.state == "armed", "A trigger pull threw the one-hand grenade")
	_press("right", 0.0, 0.0)
	ord.update(false, 2, false, 1.5, 0.016)
	check(ord.state == "thrown", "Opening the hand did not throw the one-hand grenade")
	ord.queue_free()

## The rig sends the worn mask, the second gun and its shots in reply bytes 144..179, gives the
## right-hand gun the B button, and passes the worn items to the goggles / mask / box view.
## A long gun held at its support after the gun hand let go of the grip (vr_firearm.gd front):
## the support hand is the gun hand, its trigger fires nothing, and the other hand taking the grip
## gets the gun at once (pass_weapon) while nothing is put away or drawn again.
func _front_hand_over(inventory) -> void:
	_reset(inventory)
	inventory._hold("right", WEAPON, 1, "hip")
	inventory.native_weapon = 1
	inventory.take_requests()
	var front_side := [""]
	inventory.weapon_taker = func(side: String) -> bool: return side == "left"
	inventory.weapon_front = func(side: String) -> bool: return side == front_side[0]
	check(inventory._hand_over("right", 0.0) and inventory._holds_weapon("left") and inventory.weapon_hand() == "left", "Front: the support hand did not keep the gun")
	front_side[0] = "left"
	check(inventory._front_only("left") and not inventory._front_only("right"), "Front: the support hand's trigger still fires")
	check(not inventory.pass_weapon("right"), "Front: an empty hand passed a gun")
	check(inventory.pass_weapon("left") and inventory._holds_weapon("right") and inventory.weapon_hand() == "right" and inventory.hands.left.state == "empty", "Front: taking the grip back did not give the gun to that hand")
	var asked: int = inventory.take_requests().weapon
	check(asked == inventory.KEEP, "Front: passing the gun between hands asked the game for a weapon (%d)" % asked)
	inventory.weapon_taker = Callable()
	inventory.weapon_front = Callable()
	_reset(inventory)

func _rig_wiring() -> void:
	var rig := FileAccess.get_file_as_string("res://vr_rig.gd")
	check(rig.contains("const REPLY_BYTES := 180"), "Reply is not 180 bytes")
	for needle in ["reply.encode_u32(144, inventory.worn_mask()", "reply.encode_s32(148, VrGuns.to_native(second) + 1", "reply.encode_u32(152, shots)",
			"reply.encode_float(156 + axis * 4", "reply.encode_float(168 + axis * 4", "payload.decode_s32(648)", "payload.decode_s32(652)",
			"inventory.worn_mask())", "weapon_second.claims(side)", "inventory.pass_weapon(handler.main_side)", "inventory.weapon_front = func",
			"weapon_second.takes_over(side)"]:
		check(rig.contains(needle), "vr_rig.gd lacks %s" % needle)
	var transport := FileAccess.get_file_as_string("res://../native/transport.h")
	if not transport.is_empty(): check(transport.contains("MGS_GODOT_REPLY_WORDS 45"), "transport.h reply words are not 45")

## Regression (Alisson 2026-12-12: "the second gun comes without ammo and does not fire"): the
## rig and an emulated game run frame by frame. The reply must name the second gun with a barrel
## from the first frame (the game drops a second gun without one, so it never reported its
## rounds and the gun was never drawn). Every ordered pair of firearms, the first one in either
## hand: the second gun is drawn loaded, both guns fire at once (the main through Square and the
## game's magazine, the second through its own rounds), only the gun taken last offers its
## magazines at the pouch, and three cycles of letting go and taking the guns again keep every
## gun's rounds (the later gun becomes the main one with its own magazine).
const MAGAZINES := {0: 13, 1: 26, 9: 6, 10: 26}

func _rig_handshake(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D, inventory) -> void:
	var VrWeapon = load("res://vr_firearm.gd")
	var rig = load("res://vr_rig.gd").new()
	Cleanup.put(rig, "inventory", inventory)
	Cleanup.put(rig, "left", left)
	Cleanup.put(rig, "right", right)
	Cleanup.put(rig, "head", head)
	Cleanup.put(rig, "weapon_handler", VrWeapon.new())
	Cleanup.put(rig, "weapon_second", VrWeapon.new())
	Cleanup.put(rig, "ordnance", VrOrdnance.new())
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: origin.add_child(node)
	rig.weapon_handler.setup(1, head, left, right, null, null, false)
	rig.weapon_second.setup(1, head, left, right, null, null, false)
	rig.weapon_second.self_fed = true
	rig.ordnance.setup(1, left, right)
	rig.native_flags = rig.VIEW_GAMEPLAY
	left.position = Vector3(-0.3, 1.2, -0.4)
	right.position = Vector3(0.3, 1.2, -0.4)
	var cases := 0
	for first in FIREARMS:
		for later in FIREARMS:
			if not _pairs(first, later): continue
			for first_side in ["right", "left"]:
				_handshake_case(rig, inventory, left, right, first, later, first_side)
				cases += 1
	check(cases == 20, "Handshake cases: %d" % cases)
	_gun_memory(rig, inventory)
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: node.queue_free()
	Cleanup.free_unready(rig)
	_reset(inventory)

## The emulated game: its weapon, magazine and totals, answering each reply as mgs_vr.c and
## vr_dual.c do.
var game := {}

func _game_frame(rig, inventory, now: float, label: String) -> Dictionary:
	var reply := PackedByteArray()
	reply.resize(rig.REPLY_BYTES)
	rig._encode_second(reply)
	var native_id := reply.decode_s32(148) - 1
	# The FA-MAS beside the MP5 SD goes as the rifle with MGS_FAMAS_REQUEST (vr_guns.gd to_native).
	var id := VrGuns.FAMAS if native_id == (VrGuns.FAMAS_SLOT | VrGuns.FAMAS_REQUEST) else native_id
	var aim := Vector3(reply.decode_float(156), reply.decode_float(160), reply.decode_float(164))
	var named := id >= 0 and aim.length_squared() >= 0.25
	var shots := int(reply.decode_u32(152)) if named else 0
	if named:
		var raw := 1 if id == 10 else id
		game.totals[raw] = int(game.totals[raw]) - shots
	# Main gun: magazine requests, then Square fires one round per press (semi) from it.
	var asked: int = rig.weapon_handler.take_request()
	if asked != rig.weapon_handler.KEEP: game.magazine = asked
	var square := 0
	for side in ["left", "right"]: square |= inventory._update_hand(side, now, 1.0 / 90.0, "", func(_s): return false)
	var wanted: Dictionary = inventory.take_requests()
	if int(wanted.weapon) != inventory.KEEP:
		game.weapon = int(wanted.weapon)
		inventory.native_weapon = game.weapon
		# A freshly drawn gun: the game loads its magazine from the total.
		if game.weapon >= 0: game.magazine = mini(MAGAZINES[game.weapon], int(game.totals[1 if game.weapon == 10 else game.weapon]))
	var pressed: bool = square & (1 << 7) != 0
	if pressed and not bool(game.square) and game.weapon >= 0 and int(game.magazine) > 0:
		game.magazine = int(game.magazine) - 1
		var raw := 1 if game.weapon == 10 else int(game.weapon)
		game.totals[raw] = int(game.totals[raw]) - 1
		game.main_shots = int(game.main_shots) + 1
	game.square = pressed
	if game.weapon >= 0:
		if game.weapon != rig.weapon_handler.weapon:
			rig.weapon_handler.kept = (rig.inventory.gun_memory.get(game.weapon, {}) as Dictionary).duplicate()
		rig.weapon_handler.set_native(game.weapon, game.magazine, MAGAZINES[game.weapon], game.totals[1 if game.weapon == 10 else game.weapon])
	else:
		rig.weapon_handler.set_native(-1, 0, 0, 0)
	var second_raw := 1 if id == 10 else id
	rig.second_ammo = int(game.totals[second_raw]) if named else 0
	rig.second_max = int(MAGAZINES[id]) if named else 0
	rig.second_ammo_for = rig.sent_second
	rig._set_weapon_hand()
	rig.weapon_handler.update(inventory.holding_weapon(), now, 1.0 / 90.0, false)
	rig._update_second(true, now, 1.0 / 90.0, false)
	# A gun in each hand: the watch has both, the left hand's first.
	if rig.weapon_handler.held and rig.weapon_second.held:
		var shown: Array = rig._guns_in_hands()
		check(shown.size() == 2 and shown[0].side == "left" and shown[1].side == "right", label + ": two guns on the watch as %s" % [shown])
	return {"named": named, "id": id, "shots": shots}

func _handshake_case(rig, inventory, left: XRController3D, right: XRController3D, first: int, later: int, first_side: String) -> void:
	var later_side := "left" if first_side == "right" else "right"
	var label := "%s (%s) + %s (%s)" % [_name(first), first_side, _name(later), later_side]
	_reset(inventory)
	inventory.gameplay = true
	rig.weapon_handler.set_native(-1, 0, 0, 0)
	rig.weapon_second.set_second(-1, 0, 0)
	rig.sent_second = -1
	rig.second_ammo_for = -1
	rig.inventory.gun_memory.clear()
	game = {"weapon": -1, "magazine": 0, "totals": {0: 60, 1: 120, 9: 30}, "square": false, "main_shots": 0}
	for side in ["left", "right"]: _press(side, 1.0, 0.0)
	var now := 400.0
	inventory._hold(first_side, WEAPON, first, "hip")
	for frame in 5:
		now += 1.0 / 90.0
		_game_frame(rig, inventory, now, label)
	check(game.weapon == first and rig.weapon_handler.held and rig.weapon_handler.chambered, "%s: the first gun was not drawn loaded" % label)
	# The later gun comes full the first time; then as it was put away (vr_inventory.gd gun_memory).
	var expected_later: int = MAGAZINES[later] - 1
	for cycle in 3:
		inventory.hands[later_side].erase("used")
		inventory._hold(later_side, WEAPON, later, "hip")
		var second_fired := 0
		var main_before: int = game.main_shots
		for frame in 30:
			now += 1.0 / 90.0
			# Frame 12: both triggers at once; frame 20: both let go.
			if frame == 12:
				_press("left", 1.0, 1.0)
				_press("right", 1.0, 1.0)
			if frame == 20:
				_press("left", 1.0, 0.0)
				_press("right", 1.0, 0.0)
			var result := _game_frame(rig, inventory, now, label)
			second_fired += int(result.shots)
			if frame == 0: check(result.named, "%s cycle %d: the first reply names no second gun with a barrel" % [label, cycle])
			if frame == 10:
				var gun = rig.weapon_second
				check(gun.weapon == later and gun.held and gun.gun != null and gun.main_side == later_side, "%s cycle %d: the second gun was not drawn in its hand (%d)" % [label, cycle, gun.weapon])
				check(gun.chambered and gun.seated_rounds == expected_later, "%s cycle %d: the second gun came with %d rounds, not %d" % [label, cycle, gun.seated_rounds, expected_later])
				check(gun.pouch_shown and not rig.weapon_handler.pouch_shown, "%s cycle %d: the pouch is not the later gun's" % [label, cycle])
				check(rig.weapon_handler.main_side == first_side and rig.weapon_handler.chambered, "%s cycle %d: the first gun left its hand or its chamber" % [label, cycle])
		check(second_fired >= 1, "%s cycle %d: the second gun's trigger fired nothing" % [label, cycle])
		check(int(game.main_shots) - main_before == 1, "%s cycle %d: the main gun fired %d rounds for one pull" % [label, cycle, int(game.main_shots) - main_before])
		var later_rounds: int = rig.weapon_second.seated_rounds
		var later_chambered: bool = rig.weapon_second.chambered
		if cycle < 2:
			# Let go of the later gun (to its slot), then take it again: as it was put away. The
			# first gun, alone in a hand again, has the pouch back.
			expected_later = later_rounds
			inventory._release(later_side, inventory._hip(0 if later_side == "left" else 1))
			for frame in 3:
				now += 1.0 / 90.0
				_game_frame(rig, inventory, now, label)
			check(rig.weapon_second.weapon == -1 and not rig.weapon_second.held, "%s cycle %d: the second gun stayed after it was let go" % [label, cycle])
			check(rig.weapon_handler.pouch_shown and not rig.weapon_second.pouch_shown or rig.weapon_second.pouch_shown, "%s cycle %d: pouch state" % [label, cycle])
			check(rig.weapon_handler.pouch_shown, "%s cycle %d: the later gun put away, the gun still held has no pouch" % [label, cycle])
		else:
			# Let go of the first gun: the later one becomes the game's, keeping its own rounds.
			inventory._release(first_side, inventory._hip(0 if first_side == "left" else 1))
			for frame in 6:
				now += 1.0 / 90.0
				_game_frame(rig, inventory, now, label)
			check(game.weapon == later and rig.weapon_handler.weapon == later and rig.weapon_handler.main_side == later_side, "%s: the later gun did not become the main one" % label)
			check(rig.weapon_handler.seated_rounds == later_rounds and rig.weapon_handler.chambered == later_chambered, "%s: the later gun lost its rounds becoming main (%d, not %d)" % [label, rig.weapon_handler.seated_rounds, later_rounds])
			check(rig.weapon_handler.pouch_shown and rig.weapon_second.weapon == -1, "%s: one gun left, its pouch is hidden or a second gun remains" % label)
	for side in ["left", "right"]: _press(side, 0.0, 0.0)

## Regression (Alisson 2026-12-12: "a gun put away empty must come back empty, one put away
## loaded must come back loaded"): every firearm, in either hand, as the main gun and as the
## second one; emptied, partly fired or with its magazine dropped; put away in a hip slot or the
## backpack; then (nothing, the menu, a room change, a save and its load) and taken again: it
## comes exactly as it was put away, and the game is told its magazine (an empty gun does not
## fire). A load with no guns stored, and a new game without the gun, give it as the game
## loads it.
const SAVES_PATH := "user://vr_holsters_dual_test.cfg"

class Snapshot extends Node:
	var current: Dictionary = {}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

func _settle(rig, inventory, now: float, frames: int) -> float:
	for frame in frames:
		now += 1.0 / 90.0
		_game_frame(rig, inventory, now, "")
	return now

func _pull(rig, inventory, side: String, now: float) -> float:
	_press(side, 1.0, 1.0)
	now = _settle(rig, inventory, now, 6)
	_press(side, 1.0, 0.0)
	return _settle(rig, inventory, now, 6)

func _gun_memory(rig, inventory) -> void:
	var snapshot := Snapshot.new()
	var real_actions = inventory.actions
	inventory.actions = snapshot
	inventory.holster_saves.path = SAVES_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES_PATH))
	var cases := 0
	for gun in FIREARMS:
		for side in ["right", "left"]:
			for role in ["main", "second"]:
				for state in ["empty", "partial", "dropped"]:
					for place in ["hip", "backpack"]:
						for between in ["nothing", "menu", "room", "save_load"]:
							_gun_memory_case(rig, inventory, snapshot, gun, side, role, state, place, between)
							cases += 1
	check(cases == 4 * 2 * 2 * 3 * 2 * 4, "Gun memory cases: %d" % cases)
	# A load whose save stored no guns: they come as the game loads them.
	inventory.gun_memory = {0: {"weapon": 0, "chambered": false, "seated": false, "rounds": 0, "slide_locked": true, "cocked": false}}
	_load(inventory, snapshot, {"id": 3, "hours": 1, "minutes": 2, "disc": 1, "difficulty": 1, "completion": 0, "area": 9, "metadata_valid": 1}, false)
	check(inventory.gun_memory.is_empty(), "A save without guns kept the old game's guns: %s" % inventory.gun_memory)
	# A new game (the gun not owned any more): forgotten.
	inventory.gun_memory = {0: {"weapon": 0, "chambered": false, "seated": false, "rounds": 0, "slide_locked": true, "cocked": false}}
	snapshot.current = {"epoch": 50, "entries": [{"side": ITEM, "id": RATION, "quantity": 1}]}
	inventory._forget_unowned_guns()
	check(inventory.gun_memory.is_empty(), "A gun no longer owned was remembered")
	# A scripted scene lists nothing: nothing is forgotten.
	inventory.gun_memory = {0: {"weapon": 0}}
	snapshot.current = {"epoch": 51, "entries": []}
	inventory._forget_unowned_guns()
	check(inventory.gun_memory.has(0), "A scene without an inventory list forgot the guns")
	inventory.gun_memory = {}
	inventory.actions = real_actions
	snapshot.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES_PATH))

## Saves (writing the guns beside the save) and loads it in a later inventory epoch.
func _save_and_load(inventory, snapshot: Snapshot, owned: Array) -> void:
	var save := {"id": 2, "hours": 4, "minutes": 45, "disc": 1, "difficulty": 2, "completion": 0, "area": 21, "metadata_valid": 1}
	check(inventory.holster_saves.write(VrHolsterSaves.key(save), inventory.holster, inventory.gun_memory), "Save not written")
	# Another game in between: other rounds in the memory.
	var saved: Dictionary = inventory.gun_memory.duplicate(true)
	for id in inventory.gun_memory: inventory.gun_memory[id] = {"weapon": int(id), "chambered": true, "seated": true, "rounds": 1, "slide_locked": false, "cocked": true}
	var entries: Array = [{"side": ITEM, "id": RATION, "quantity": 1}]
	for id in owned: entries.append({"side": WEAPON, "id": id, "quantity": 30})
	snapshot.current["entries"] = entries
	_load(inventory, snapshot, save, true)
	check(inventory.gun_memory == saved, "The load did not bring back the saved guns: %s, not %s" % [inventory.gun_memory, saved])

func _load(inventory, snapshot: Snapshot, save: Dictionary, keep_entries: bool) -> void:
	var epoch := int(snapshot.current.get("epoch", 0))
	if not keep_entries: snapshot.current["entries"] = [{"side": WEAPON, "id": 0, "quantity": 30}]
	var frame := {"active": true, "generation": epoch + 1000, "loading": true, "entries": [save], "selected_id": int(save.id)}
	for state in [VrHolsterSaves.CHECKING, VrHolsterSaves.BROWSE, VrHolsterSaves.BUSY]:
		frame["state"] = state
		inventory.observe_saves(frame.duplicate())
	inventory.observe_saves({})
	snapshot.current["epoch"] = epoch + 1
	inventory._apply_restored_holster()

func _gun_memory_case(rig, inventory, snapshot: Snapshot, gun: int, side: String, role: String, state: String, place: String, between: String) -> void:
	var other := "left" if side == "right" else "right"
	var label := "%s %s hand as %s, %s, in the %s, then %s" % [_name(gun), side, role, state, place, between]
	_reset(inventory)
	inventory.gameplay = true
	rig.weapon_handler.set_native(-1, 0, 0, 0)
	rig.weapon_second.set_second(-1, 0, 0)
	rig.sent_second = -1
	rig.second_ammo_for = -1
	inventory.gun_memory.clear()
	snapshot.current = {"epoch": 10, "entries": [{"side": WEAPON, "id": 0, "quantity": 60}, {"side": WEAPON, "id": 1, "quantity": 120}, {"side": WEAPON, "id": 9, "quantity": 30}, {"side": WEAPON, "id": 10, "quantity": 120}]}
	game = {"weapon": -1, "magazine": 0, "totals": {0: 60, 1: 120, 9: 30}, "square": false, "main_shots": 0}
	for hand in ["left", "right"]: _press(hand, 1.0, 0.0)
	var now := 600.0
	# The second role: another firearm taken first in the other hand.
	var partner: int = 9 if gun != 9 else 0
	if role == "second":
		inventory._hold(other, WEAPON, partner, "hip")
		now = _settle(rig, inventory, now, 5)
	inventory._hold(side, WEAPON, gun, "hip")
	now = _settle(rig, inventory, now, 12)
	var handler = rig.weapon_second if role == "second" else rig.weapon_handler
	check(handler.weapon == gun and handler.held and handler.chambered and handler.seated_rounds == MAGAZINES[gun] - 1, "%s: not drawn loaded the first time" % label)
	match state:
		"empty":
			for pull in MAGAZINES[gun] + 2: now = _pull(rig, inventory, side, now)
			check(not handler.chambered and handler.seated_rounds == 0, "%s: could not be emptied (%d left)" % [label, handler.seated_rounds])
		"partial":
			for pull in 2: now = _pull(rig, inventory, side, now)
			check(handler.chambered and handler.seated_rounds == MAGAZINES[gun] - 3, "%s: two shots left %d" % [label, handler.seated_rounds])
		"dropped":
			now = _pull(rig, inventory, side, now)
			handler._eject(now)
			now = _settle(rig, inventory, now, 3)
			check(handler.seated == null and handler.chambered, "%s: the magazine did not drop" % label)
	var kept: Dictionary = handler.snapshot()
	# Put away.
	if place == "hip": inventory._release(side, inventory._hip(0 if side == "left" else 1))
	else:
		inventory.holster = [{"side": ITEM, "id": RATION}, {"side": ITEM, "id": MEDICINE}]
		inventory._release(side, FAR)
	now = _settle(rig, inventory, now, 4)
	check(handler.weapon == -1 or handler.weapon != gun or not handler.held, "%s: still drawn after it was put away" % label)
	match between:
		"menu":
			# Pause / Codec: the hands pause, the game puts the weapon away and back.
			for frame in 30: inventory.update(false, now + frame / 90.0, 1.0 / 90.0, func(_s): return false)
			now += 0.4
			now = _settle(rig, inventory, now, 3)
		"room":
			# A stage change: no inventory list while it loads, then a new epoch.
			var listed: Array = snapshot.current.entries
			snapshot.current = {"epoch": 11, "entries": []}
			game.weapon = -1
			now = _settle(rig, inventory, now, 10)
			snapshot.current = {"epoch": 12, "entries": listed}
			now = _settle(rig, inventory, now, 3)
		"save_load":
			_save_and_load(inventory, snapshot, [0, 1, 9, 10])
	# Taken again.
	inventory.hands[side].erase("used")
	if place == "backpack": inventory.holster = [{}, {}]
	inventory._hold(side, WEAPON, gun, place)
	now = _settle(rig, inventory, now, 14)
	handler = rig.weapon_second if role == "second" else rig.weapon_handler
	var back: Dictionary = handler.snapshot()
	for key in ["chambered", "seated", "rounds", "slide_locked"]:
		check(back.get(key) == kept.get(key), "%s: %s came back %s, put away %s" % [label, key, back.get(key), kept.get(key)])
	if role == "main":
		check(int(game.magazine) == handler._desired(), "%s: the game has %d rounds in the gun, the hand %d" % [label, int(game.magazine), handler._desired()])
	# An empty gun does not fire; a loaded one does.
	var shots_before: int = int(game.main_shots)
	var second_before := 0
	_press(side, 1.0, 1.0)
	for frame in 6:
		now += 1.0 / 90.0
		second_before += int(_game_frame(rig, inventory, now, label).shots)
	_press(side, 1.0, 0.0)
	now = _settle(rig, inventory, now, 3)
	var fired: int = (int(game.main_shots) - shots_before) if role == "main" else second_before
	check((fired > 0) == bool(kept.get("chambered", false)), "%s: fired %d with chambered=%s" % [label, fired, kept.get("chambered")])
	for hand in ["left", "right"]: _press(hand, 0.0, 0.0)
