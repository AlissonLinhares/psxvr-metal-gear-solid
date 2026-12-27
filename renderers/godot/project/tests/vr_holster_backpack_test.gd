extends SceneTree
## Hip holsters and the backpack through whole VR frames (vr_inventory.gd update, controllers
## driven by trackers): each hand takes what sits in either hip slot (items and weapons); let
## go behind the body (the backpack's zone on the back, or over the shoulders) or at the open
## backpack screen, the object goes back into the backpack, also when it came from a slot (that
## slot is left free; his report 2026-12-19: a holstered object could never leave its slot).
## A hip slot still wins where its zone reaches into the back's; let go in front, an object
## from a slot goes back to it and one from the backpack to a free slot (unchanged). Nothing is
## used up, duplicated or lost; the slots saved beside a save follow.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrHolsterSaves = preload("res://vr_holster_saves.gd")
const ITEM := 0
const WEAPON := 1
const SOCOM := 0
const FAMAS := 1
const GRENADE := 2
const RATION := 13
const MEDICINE := 14
const SAVES_PATH := "user://vr_holster_backpack_test.cfg"
const DT := 1.0 / 90.0

var failures := 0
var checks := 0
var trackers := {}
var controllers := {}
var now := 1.0
var head: XRCamera3D

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## The inventory the native game lists (inventory_actions.gd get_snapshot): every test object owned.
class Snapshot extends Node:
	var current: Dictionary = {"epoch": 1, "entries": [
		{"side": 1, "id": 0, "quantity": 12, "flags": 0},
		{"side": 1, "id": 1, "quantity": 40, "flags": 0},
		{"side": 1, "id": 2, "quantity": 3, "flags": 0},
		{"side": 0, "id": 13, "quantity": 2, "flags": 0},
		{"side": 0, "id": 14, "quantity": 1, "flags": 0},
	]}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

func run() -> void:
	VrGrips.refresh()
	# The built-in zones and palm: the player's own grip editor tuning is not tested here.
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	var origin := XROrigin3D.new()
	root.add_child(origin)
	head = XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	controllers = {"left": left, "right": right}
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_holster_backpack_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_holster_backpack_test"
	right.tracker = &"right_holster_backpack_test"
	var snapshot := Snapshot.new()
	origin.add_child(snapshot)
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, snapshot, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	_settle(inventory)
	_take_from_each_slot(inventory)
	_back_release(inventory)
	_backpack_source(inventory)
	_front_release(inventory)
	_open_screen(inventory)
	_slot_over_back(inventory)
	_two_hands(inventory)
	_thrown_from_slot(inventory)
	_saves(inventory)
	_wiring()
	for side in trackers: XRServer.remove_tracker(trackers[side])
	origin.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES_PATH))
	print("MGS_VR_HOLSTER_BACKPACK_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

## ---------------------------------------------------------------- helpers

func _name(object_side: int, id: int) -> String:
	return ("weapon %d" if object_side == WEAPON else "item %d") % id

## The game answers the hands' requests the way the VR exchange does: drawn / equipped.
func _game(inventory) -> Dictionary:
	var asked: Dictionary = inventory.take_requests()
	if int(asked.weapon) != inventory.KEEP: inventory.native_weapon = int(asked.weapon)
	if int(asked.item) != inventory.KEEP: inventory.native_item = int(asked.item)
	return asked

## Frames of the whole inventory; returns every request the game saw meanwhile.
func _frames(inventory, count: int = 3) -> Array:
	var seen: Array = []
	for frame in count:
		now += DT
		inventory.update(true, now, DT, func(_side): return false)
		seen.append(_game(inventory))
	return seen

func _settle(inventory) -> void:
	_frames(inventory, 2)

func _reset(inventory) -> void:
	for side in ["left", "right"]:
		(trackers[side] as XRControllerTracker).set_input("grip", 0.0)
		(trackers[side] as XRControllerTracker).set_input("trigger", 0.0)
		_put(inventory, side, head.position + Vector3(0.5 if side == "right" else -0.5, -0.6, -0.4))
	_frames(inventory, 2)
	for side in ["left", "right"]:
		var hand: Dictionary = inventory.hands[side]
		for key in hand.keys():
			if not (key in inventory.HAND_OWN): hand.erase(key)
		hand.state = "empty"
	inventory.main_side = ""
	inventory.native_weapon = -1
	inventory.native_item = -1
	inventory.holster = [{}, {}]
	inventory.take_requests()

## Moves the controller so the hand's touch point is at `target` (origin-local).
func _put(inventory, side: String, target: Vector3) -> void:
	var controller: XRController3D = controllers[side]
	controller.position = Vector3.ZERO
	controller.position = target - inventory._hand_position(side)

func _grip(side: String, on: bool) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", 1.0 if on else 0.0)

## The hand goes to `at`, closes there and keeps the grip.
func _take(inventory, side: String, at: Vector3) -> Array:
	_put(inventory, side, at)
	_frames(inventory, 2)
	_grip(side, true)
	return _frames(inventory, 3)

## The holding hand moves to `at` (grip still held) and opens there.
func _let_go(inventory, side: String, at: Vector3) -> Array:
	_put(inventory, side, at)
	var seen := _frames(inventory, 2)
	_grip(side, false)
	seen.append_array(_frames(inventory, 3))
	return seen

func _behind_back() -> Vector3:
	return head.position + Vector3(0, -0.5, 0.3)

func _over_shoulder() -> Vector3:
	return head.position + Vector3(0.05, -0.1, 0.22)

func _front(side: String) -> Vector3:
	return head.position + Vector3(0.35 if side == "right" else -0.35, -0.3, -0.55)

func _asked(seen: Array, kind: String, value: int) -> bool:
	for asked in seen:
		if int((asked as Dictionary)[kind]) == value: return true
	return false

## An object is in one place only: one hand, one slot, or the backpack (neither).
func _once(inventory, object_side: int, id: int, label: String) -> void:
	var places := 0
	for slot in inventory.holster:
		if not (slot as Dictionary).is_empty() and int(slot.side) == object_side and int(slot.id) == id: places += 1
	check(places <= 1, "%s: %s is in %d hip slots" % [label, _name(object_side, id), places])
	# Nothing used up: the native list still owns everything as before.
	var owned: Array = inventory._snapshot().get("entries", [])
	check(owned.size() == 5, "%s: the native inventory lost or gained entries (%d)" % [label, owned.size()])

## ---------------------------------------------------------------- cases

## Each hand takes from each hip slot, items and weapons; the slot keeps its object while it is
## held (hidden there) so an ordinary let-go returns it.
func _take_from_each_slot(inventory) -> void:
	for object in [[ITEM, RATION], [WEAPON, SOCOM]]:
		for index in 2:
			for side in ["left", "right"]:
				_reset(inventory)
				inventory.holster[index] = {"side": object[0], "id": object[1]}
				var seen := _take(inventory, side, inventory._hip(index))
				var label := "%s hand, %s slot, %s" % [side, "left" if index == 0 else "right", _name(object[0], object[1])]
				var hand: Dictionary = inventory.hands[side]
				check(hand.state == "object" and int(hand.side) == object[0] and int(hand.id) == object[1], "%s: not taken (hand %s)" % [label, hand.state])
				check(String(hand.get("source", "")) == "hip", "%s: the hand does not know it came from a slot" % label)
				check(int(inventory.holster[index].get("id", -1)) == object[1], "%s: the slot forgot its object while held" % label)
				if object[0] == WEAPON:
					check(_asked(seen, "weapon", SOCOM) and inventory.native_weapon == SOCOM, "%s: the weapon was not drawn" % label)
				# The slot's view hides while its object is in a hand.
				check(inventory.holster_views[index] == null, "%s: the slot still shows the object held" % label)
				_let_go(inventory, side, _front(side))

## Taken from a slot and let go behind the back or over the shoulder: into the backpack, the slot
## left free, the weapon put away / the item switched off, a buzz on that hand.
func _back_release(inventory) -> void:
	for spot_name in ["behind the back", "over the shoulder"]:
		for object in [[ITEM, MEDICINE], [WEAPON, SOCOM]]:
			for index in 2:
				for side in ["left", "right"]:
					_reset(inventory)
					inventory.holster[index] = {"side": object[0], "id": object[1]}
					var other := 1 - index
					inventory.holster[other] = {"side": ITEM, "id": RATION}
					_take(inventory, side, inventory._hip(index))
					if object[0] == ITEM:
						# Switched on in the hand (trigger), as a player would.
						inventory._queue("equip", ITEM, object[1])
						_game(inventory)
					var at: Vector3 = _behind_back() if spot_name == "behind the back" else _over_shoulder()
					var seen := _let_go(inventory, side, at)
					var label := "%s hand, %s slot, %s let go %s" % [side, "left" if index == 0 else "right", _name(object[0], object[1]), spot_name]
					check(inventory.hands[side].state == "empty", "%s: the hand still holds it" % label)
					check((inventory.holster[index] as Dictionary).is_empty(), "%s: its slot was not left free: %s" % [label, inventory.holster])
					check(inventory.holster[other] == {"side": ITEM, "id": RATION}, "%s: the other slot changed: %s" % [label, inventory.holster])
					if object[0] == WEAPON:
						check(_asked(seen, "weapon", -1) and inventory.native_weapon == -1, "%s: the weapon was not put away" % label)
					else:
						check(_asked(seen, "item", -1) and inventory.native_item == -1, "%s: the item was not switched off" % label)
					check(not _asked(seen, "use", object[1]), "%s: the item was used up" % label)
					_once(inventory, object[0], object[1], label)
					# Still owned: the open backpack lists it again.
					var listed := false
					for entry in inventory.entries:
						if int(entry.side) == object[0] and int(entry.id) == object[1]: listed = true
					check(listed, "%s: not in the backpack's entries" % label)
					# Taken again from the backpack screen it comes out (not stuck as 'stowed').
					check(inventory._slot_of(object[0], object[1]) == -1, "%s: still stowed" % label)

## From the backpack and let go behind the back: back into it, no slot taken.
func _backpack_source(inventory) -> void:
	for object in [[ITEM, MEDICINE], [WEAPON, FAMAS]]:
		for side in ["left", "right"]:
			_reset(inventory)
			inventory._hold(side, object[0], object[1], "backpack")
			_grip(side, true)
			_frames(inventory, 2)
			_let_go(inventory, side, _behind_back())
			var label := "%s hand, %s from the backpack, let go behind the back" % [side, _name(object[0], object[1])]
			check(inventory.hands[side].state == "empty" and inventory.holster == [{}, {}], "%s: went to a slot: %s" % [label, inventory.holster])
			_once(inventory, object[0], object[1], label)

## Let go in front (unchanged): from a slot back to it, from the backpack into a free slot.
func _front_release(inventory) -> void:
	for side in ["left", "right"]:
		_reset(inventory)
		inventory.holster[1] = {"side": WEAPON, "id": SOCOM}
		_take(inventory, side, inventory._hip(1))
		_let_go(inventory, side, _front(side))
		check(inventory.hands[side].state == "empty" and inventory.holster == [{}, {"side": WEAPON, "id": SOCOM}],
			"%s hand: the SOCOM from the right slot, let go in front, did not go back to it: %s" % [side, inventory.holster])
		_reset(inventory)
		inventory._hold(side, ITEM, RATION, "backpack")
		_grip(side, true)
		_frames(inventory, 2)
		_let_go(inventory, side, _front(side))
		var own := 0 if side == "left" else 1
		check(int(inventory.holster[own].get("id", -1)) == RATION, "%s hand: a ration from the backpack let go in front is not in the hand's own slot: %s" % [side, inventory.holster])

## Let go at the backpack screen the other hand holds open: into the backpack, also from a slot.
func _open_screen(inventory) -> void:
	_reset(inventory)
	inventory.holster[0] = {"side": ITEM, "id": MEDICINE}
	_take(inventory, "right", inventory._hip(0))
	# The left hand holds the backpack open in front (its screen).
	inventory.hands.left.state = "backpack"
	var screen: Vector3 = _front("right")
	inventory.backpack.transform = Transform3D(Basis(), screen)
	check(inventory._into_backpack("right", screen), "The open backpack screen does not take objects back")
	# Driven by hand: the backpack hand keeps its state while the right one opens on the screen.
	_put(inventory, "right", screen)
	_grip("right", false)
	now += DT
	inventory._update_hand("right", now, DT, "left", func(_side): return false)
	check(inventory.hands.right.state == "empty" and inventory.holster == [{}, {}], "Let go at the open backpack screen, the slotted medicine stayed in its slot: %s" % [inventory.holster])
	inventory.hands.left.state = "empty"
	# The hand's own open backpack is not "at the screen".
	inventory.hands.right.state = "backpack"
	check(not inventory._into_backpack("right", screen), "The hand's own backpack screen counted")
	inventory.hands.right.state = "empty"

## Where a hip slot's zone reaches into the back's, the slot wins.
func _slot_over_back(inventory) -> void:
	_reset(inventory)
	for index in 2:
		var hip: Vector3 = inventory._hip(index)
		var overlap := Vector3.INF
		for step in 40:
			var probe: Vector3 = hip + Vector3(0, 0, 0.005 * step)
			if inventory._slot_near(probe) == index and inventory._behind_body(probe):
				overlap = probe
				break
		check(overlap.is_finite(), "The %s hip slot never reaches into the back's zone (test point not found)" % ("left" if index == 0 else "right"))
		if not overlap.is_finite(): continue
		for side in ["left", "right"]:
			_reset(inventory)
			inventory._hold(side, ITEM, RATION, "backpack")
			_grip(side, true)
			_frames(inventory, 2)
			_let_go(inventory, side, overlap)
			check(int(inventory.holster[index].get("id", -1)) == RATION, "%s hand at the %s hip, inside the back's zone: not put in the slot: %s" % [side, "left" if index == 0 else "right", inventory.holster])
	# Away from the back, the tablet and the slots: neither zone.
	check(not inventory._into_backpack("right", _front("right")), "The front of the body takes objects back")
	check(not inventory._into_backpack("right", Vector3.INF), "A put-away without a hand counted as behind the back")

## Both hands: a gun in each (dual wield) and an item in each, each from its slot; one hand puts
## its object in the backpack, the other keeps its own and its slot.
func _two_hands(inventory) -> void:
	_reset(inventory)
	inventory.holster = [{"side": WEAPON, "id": FAMAS}, {"side": WEAPON, "id": SOCOM}]
	_take(inventory, "right", inventory._hip(1))
	_take(inventory, "left", inventory._hip(0))
	check(inventory.hands.left.state == "object" and inventory.hands.right.state == "object", "Dual wield: both guns were not taken from the slots")
	var seen := _let_go(inventory, "left", _behind_back())
	check(inventory.holster == [{}, {"side": WEAPON, "id": SOCOM}], "Dual wield: the FA-MAS behind the back did not free only its slot: %s" % [inventory.holster])
	check(inventory.weapon_hand() == "right" and int(inventory.hands.right.id) == SOCOM, "Dual wield: the SOCOM left the right hand")
	check(inventory.native_weapon == SOCOM and not _asked(seen, "weapon", -1), "Dual wield: the SOCOM was not kept drawn (%d)" % inventory.native_weapon)
	_let_go(inventory, "right", _behind_back())
	check(inventory.holster == [{}, {}] and inventory.native_weapon == -1, "Dual wield: the SOCOM behind the back stayed in its slot or drawn: %s" % [inventory.holster])
	_once(inventory, WEAPON, SOCOM, "dual wield")
	_reset(inventory)
	inventory.holster = [{"side": ITEM, "id": RATION}, {"side": ITEM, "id": MEDICINE}]
	_take(inventory, "left", inventory._hip(0))
	_take(inventory, "right", inventory._hip(1))
	_let_go(inventory, "right", _behind_back())
	check(inventory.holster == [{"side": ITEM, "id": RATION}, {}] and inventory.hands.left.state == "object", "Two items: medicine behind the back changed the ration: %s" % [inventory.holster])
	_let_go(inventory, "left", _front("left"))
	check(inventory.holster == [{"side": ITEM, "id": RATION}, {}], "Two items: the ration let go in front did not go back to its slot: %s" % [inventory.holster])

## A grenade thrown from a slot leaves the hand without a position: it stays in its slot.
func _thrown_from_slot(inventory) -> void:
	_reset(inventory)
	inventory.holster[1] = {"side": WEAPON, "id": GRENADE}
	_take(inventory, "right", inventory._hip(1))
	inventory.empty_weapon_hand()
	check(inventory.hands.right.state == "empty" and int(inventory.holster[1].get("id", -1)) == GRENADE, "A grenade thrown from its slot left the slot: %s" % [inventory.holster])

## Saved after putting a holstered object back: the save keeps the slot free; loaded, the slots
## come back as saved (and the gun's kept state is untouched).
func _saves(inventory) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES_PATH))
	var saves := VrHolsterSaves.new()
	saves.path = SAVES_PATH
	_reset(inventory)
	inventory.gun_memory = {SOCOM: {"weapon": SOCOM, "rounds": 7, "chambered": true}}
	var memory_before: Dictionary = inventory.gun_memory.duplicate(true)
	inventory.holster = [{"side": ITEM, "id": RATION}, {"side": WEAPON, "id": SOCOM}]
	_take(inventory, "right", inventory._hip(1))
	_let_go(inventory, "right", _behind_back())
	check(inventory.gun_memory == memory_before, "Putting the SOCOM in the backpack changed its kept rounds: %s" % [inventory.gun_memory])
	check(saves.write("save-a", inventory.holster, inventory.gun_memory), "The slots could not be saved")
	var back: Variant = saves.read("save-a")
	check(back is Array and (back as Array).size() == 2, "The saved slots did not come back")
	if back is Array:
		check(back[0] == {"side": ITEM, "id": RATION} and (back[1] as Dictionary).is_empty(), "The save kept the SOCOM's slot: %s" % [back])
	check(saves.read_guns("save-a").has(SOCOM) or saves.read_guns("save-a").has(str(SOCOM)), "The save lost the SOCOM's kept state")
	# A load puts the saved slots back on the hips once its gameplay lists the inventory.
	inventory.holster = [{}, {"side": WEAPON, "id": FAMAS}]
	inventory.restored_holster = back
	inventory.restored_epoch = 0
	_frames(inventory, 2)
	check(inventory.holster == [{"side": ITEM, "id": RATION}, {}], "The loaded slots are not the saved ones: %s" % [inventory.holster])
	inventory.gun_memory = {}

## The behind-the-back rule sits before "back to its slot" in vr_inventory.gd _release.
func _wiring() -> void:
	var source := FileAccess.get_file_as_string("res://vr_inventory.gd")
	var behind := source.find("elif _into_backpack(side, position):")
	var own := source.find("elif hand.source == \"hip\" and _slot_of(object_side, id) >= 0:")
	var slot := source.find("elif target >= 0:")
	check(behind > 0 and own > behind and slot > 0 and slot < behind, "vr_inventory.gd _release: the hip slot, behind-the-back and own-slot rules are not in that order")
