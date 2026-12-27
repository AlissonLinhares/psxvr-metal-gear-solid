extends SceneTree
## VR field manual (vr_manual.gd, vr_inventory.gd, vr_backpack_panel.gd, vr_holster_saves.gd):
## page images per spread and per turn, the page-turn gesture (open, turn forward and back, close,
## fall back below halfway, nothing past the last spread), the turning hand never held by the
## page, the backpack listing it first without touching the game's items (CIGS is item 0 too),
## let go in the air it goes back to the backpack (into a slot only when dropped there), the
## pickup at the docks, and the manual kept with the saves.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrManual = preload("res://vr_manual.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrHolsterSaves = preload("res://vr_holster_saves.gd")
const VrBackpackPanel = preload("res://vr_backpack_panel.gd")
const ITEM := 0
const WEAPON := 1
const CIGS := 0
const SOCOM := 0
const PATH := "user://vr_manual_test.cfg"

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## The inventory snapshot the native game presents (inventory_actions.gd get_snapshot).
class Snapshot extends Node:
	var current: Dictionary = {}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

## Turns a page: grip at `start` (magazine frame), the hand moves to `to`, then lets go.
func gesture(manual: Node, start: Vector3, to: Vector3) -> bool:
	if not manual.begin_turn(start, 0.03): return false
	for step in 30: manual.follow(start.lerp(to, (step + 1) / 30.0), 1.0 / 30.0)
	for step in 10: manual.follow(to, 1.0 / 30.0)
	manual.release_turn()
	for step in 120: manual.update(1.0 / 60.0)
	return true

func run() -> void:
	VrGrips.refresh()
	var manual = VrManual.new()
	root.add_child(manual)
	manual.setup(1)
	# ---- one holding pose per hand: the same closed, open and turning a page (hand and fingers)
	var saved_grips: Dictionary = VrGrips._grips
	VrGrips._grips = {VrManual.KEY: {"kind": "item", "poses": {
		"closed": {"hand": "left", "p": [0.01, 0.02, 0.03], "q": [0, 0, 0, 1], "fingers": {"Index_Proximal": [0, 0, 0.5, 0.866]}},
		"open": {"hand": "left", "p": [0.5, 0.5, 0.5], "q": [0, 1, 0, 0], "fingers": {}}}}}
	VrGrips.version += 1
	for side in ["left", "right"]:
		var resting: Dictionary = manual.grip(side)
		check(not resting.is_empty(), "%s hand has its holding pose" % side)
		for state in ["open", "turning"]:
			manual.spread = 1
			if state == "turning": manual.turn = {"part": "Leaf", "direction": 1, "from": 0.0, "angle": 30.0, "held": true, "target": 0.0}
			var held: Dictionary = manual.grip(side)
			check(VrGrips.hand(held).is_equal_approx(VrGrips.hand(resting)) and VrGrips.fingers(held, side) == VrGrips.fingers(resting, side),
				"%s hand changed its pose with the magazine %s" % [side, state])
			manual.turn = {}
		manual.spread = 0
	VrGrips._grips = saved_grips
	VrGrips.version += 1
	# ---- page images
	var closed: Dictionary = VrManual.faces_for(0, {})
	check(closed.CoverArt == 0 and closed.BackArt == 22 and closed.PageRight == 3, "Closed shows cover 00, back 22: %s" % closed)
	var open3: Dictionary = VrManual.faces_for(3, {})
	check(open3.PageLeft == 6 and open3.PageRight == 7, "Spread 3 shows pages 06 | 07: %s" % open3)
	var forward: Dictionary = VrManual.faces_for(3, {"part": "Leaf", "direction": 1})
	check(forward.LeafFront == 7 and forward.LeafBack == 8 and forward.PageRight == 9 and forward.PageLeft == 6,
		"Turning forward from 06|07 carries 07 over (back 08) and uncovers 09: %s" % forward)
	var back: Dictionary = VrManual.faces_for(3, {"part": "Leaf", "direction": -1})
	check(back.LeafBack == 6 and back.LeafFront == 5 and back.PageLeft == 4 and back.PageRight == 7,
		"Turning back from 06|07 carries 06 over (front 05) and uncovers 04: %s" % back)
	var last: Dictionary = VrManual.faces_for(VrManual.LAST_SPREAD, {})
	check(last.PageLeft == 20 and last.PageRight == 21, "The last spread is 20 | 21: %s" % last)
	# Every page shown in any state is a file that exists.
	for spread in range(0, VrManual.LAST_SPREAD + 1):
		for turning in [{}, {"part": "Leaf", "direction": 1}, {"part": "Leaf", "direction": -1}]:
			if not turning.is_empty() and ((turning.direction > 0 and spread >= VrManual.LAST_SPREAD) or (turning.direction < 0 and spread <= 1) or spread == 0): continue
			for page in VrManual.faces_for(spread, turning).values():
				check(FileAccess.file_exists(VrManual.PAGES % int(page)), "Page %d (spread %d, turn %s) has no image" % [page, spread, turning])
	# ---- the hand angle round the spine
	check(is_equal_approx(VrManual.hand_angle(Vector3(0.2, 0.0025, 0)), 0.0), "Flat on the right is 0 deg")
	check(absf(VrManual.hand_angle(Vector3(0.0, 0.2, 0)) - 90.0) < 0.5, "Straight up is 90 deg")
	check(is_equal_approx(VrManual.hand_angle(Vector3(-0.2, 0.0025, 0)), 180.0), "Flat on the left is 180 deg")
	check(VrManual.hand_angle(Vector3(0.2, -0.1, 0)) == 0.0 and VrManual.hand_angle(Vector3(-0.2, -0.1, 0)) == 180.0, "Below the pages stays on its side")
	# ---- page turns
	var edge := Vector3(0.2, 0.01, 0.0)
	var cover := Vector3(0.2, 0.012, 0.0)
	var left_edge := Vector3(-0.2, 0.01, 0.0)
	var over := Vector3(-0.15, 0.06, 0.0)
	var under := Vector3(0.15, 0.08, 0.0)
	check(manual.spread == 0, "It starts closed")
	check(not manual.begin_turn(Vector3(0.3, 0.01, 0.0), 0.02), "Grip beside the magazine turns nothing")
	check(not manual.begin_turn(Vector3(0.1, 0.2, 0.0), 0.02), "Grip high above the magazine turns nothing")
	check(not manual.begin_turn(Vector3(-0.1, 0.01, 0.0), 0.02), "Closed, grip left of the spine turns nothing")
	# The whole cover takes the sheet (the region is the size of the magazine), not only its edge.
	check(manual.begin_turn(Vector3(0.05, 0.01, 0.0), 0.02), "Grip in the middle of the cover opens it")
	manual.release_turn()
	manual.settle_now()
	check(manual.spread == 0, "Let go at once, the cover stays shut")
	check(gesture(manual, cover, under) and manual.spread == 0, "Let go below halfway, the cover falls back shut (spread %d)" % manual.spread)
	check(manual.begin_turn(cover, 0.03), "Grip at the cover's edge starts opening it")
	manual.follow(Vector3(0.0, 0.2, 0.0), 0.5)
	check(absf(manual.front_angle() - 90.0) < 1.0, "The cover follows the hand round the spine (%.1f deg)" % manual.front_angle())
	manual.release_turn()
	manual.settle_now()
	check(manual.spread == 0, "Released exactly at halfway it falls back (spread %d)" % manual.spread)
	check(gesture(manual, cover, over) and manual.spread == 1, "Opening the cover shows 02 | 03 (spread %d)" % manual.spread)
	check(gesture(manual, edge, over) and manual.spread == 2, "Turning the right page goes to 04 | 05 (spread %d)" % manual.spread)
	check(gesture(manual, Vector3(0.06, 0.01, 0.05), over) and manual.spread == 3, "A grip in the middle of the right page turns it too (spread %d)" % manual.spread)
	check(gesture(manual, Vector3(-0.06, 0.01, -0.05), Vector3(0.15, 0.06, 0.0)) and manual.spread == 2, "A grip in the middle of the left page turns it back (spread %d)" % manual.spread)
	check(gesture(manual, edge, under) and manual.spread == 2, "A page let go below halfway falls back (spread %d)" % manual.spread)
	check(gesture(manual, left_edge, Vector3(0.15, 0.06, 0.0)) and manual.spread == 1, "Turning the left page back goes to 02 | 03 (spread %d)" % manual.spread)
	check(gesture(manual, left_edge, Vector3(0.15, 0.06, 0.0)) and manual.spread == 0, "Turning back past 02 closes it (spread %d)" % manual.spread)
	manual.spread = VrManual.LAST_SPREAD
	check(not manual.begin_turn(edge, 0.03), "Past the last spread the right page does not turn")
	check(gesture(manual, left_edge, Vector3(0.15, 0.06, 0.0)) and manual.spread == VrManual.LAST_SPREAD - 1, "The last spread turns back")
	# Repeated cycles: open, all the way forward, all the way back, closed again.
	manual.spread = 0
	gesture(manual, cover, over)
	for page in VrManual.LAST_SPREAD - 1: gesture(manual, edge, over)
	check(manual.spread == VrManual.LAST_SPREAD, "Forward through every page ends on the last spread (%d)" % manual.spread)
	for page in VrManual.LAST_SPREAD: gesture(manual, left_edge, Vector3(0.15, 0.06, 0.0))
	check(manual.spread == 0, "Back through every page ends closed (%d)" % manual.spread)
	# The model follows the state: hinge angles, the leaf only while it turns.
	var model: Node3D = manual.make_model()
	check(model != null, "The magazine model loads")
	if model != null:
		root.add_child(model)
		for name in ["Front", "Leaf", "Back", "CoverArt", "BackArt", "PageLeft", "PageRight", "LeafFront", "LeafBack", "PageCorner"]:
			check(model.find_child(name, true, false) != null, "The model has %s" % name)
		var leaf := model.find_child("Leaf", true, false) as Node3D
		var front := model.find_child("Front", true, false) as Node3D
		check(not leaf.visible, "The loose page is hidden at rest")
		manual.spread = 1
		manual.begin_turn(edge, 0.03)
		manual.follow(Vector3(0.0, 0.2, 0.0), 1.0)
		manual.apply(model)
		check(leaf.visible, "The loose page shows while it turns")
		var tip := leaf.transform * Vector3(0.2, 0.0, 0.0)
		check(tip.y > 0.15, "The turning page stands up at 90 deg (tip at %s)" % tip)
		var cover_tip := front.transform * Vector3(0.2, 0.0, 0.0)
		check(cover_tip.x < -0.15, "The open cover lies on the left (tip at %s)" % cover_tip)
		manual.settle_now()
		manual.apply(model, true)
		check(not leaf.visible and (front.transform * Vector3(0.2, 0.0, 0.0)).x > 0.15, "Shown closed, nothing is turned")
		model.free()
	manual.free()
	run_inventory()
	run_saves()
	run_spot()
	run_two_hands()
	print("MGS_VR_MANUAL_TEST failures=%d" % failures)
	if failures == 0: print("PASS: vr_manual_test")
	Cleanup.release(self)
	quit(1 if failures else 0)

func run_inventory() -> void:
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	left.position = Vector3(-0.2, 1.2, -0.3)
	right.position = Vector3(0.2, 1.2, -0.3)
	for node in [head, left, right]: origin.add_child(node)
	var snapshot := Snapshot.new()
	root.add_child(snapshot)
	snapshot.current = {"epoch": 1, "entries": [{"side": ITEM, "id": CIGS, "quantity": 1}, {"side": WEAPON, "id": SOCOM, "quantity": 12}]}
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, snapshot, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	var manual: Node = inventory.manual
	# Not picked up: nothing in the backpack.
	var owned: Array = inventory._owned()
	check(owned.size() == 2, "Before the pickup the backpack lists only the game's items: %s" % [owned])
	# The docks: it lies in front of Snake and GRIP there takes it; elsewhere it is not there.
	var spot := func() -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(0, 1.0, -0.45))
	manual.update_pickup(true, "s01a", spot, Vector3(0, 1.7, 0), 1.0, 0.0)
	check(not manual.pickup.visible, "Outside the docks the manual does not lie anywhere")
	manual.update_pickup(true, VrManual.SPAWN_STAGE, spot, Vector3(0, 1.7, 0), 1.0, 0.0)
	check(manual.pickup.visible, "At the docks the manual lies there while it is not picked up")
	check(not manual.can_pick_up(Vector3(0.8, 1.0, -0.45), 1.0), "A hand far from it picks nothing up")
	check(manual.can_pick_up(Vector3(0.1, 1.0, -0.45), 1.0), "A hand at it picks it up")
	# Picked up into the left hand, as the GRIP branch does.
	manual.pick_up()
	inventory._hold("left", inventory.MANUAL, VrManual.ID, "world")
	manual.update_pickup(true, VrManual.SPAWN_STAGE, spot, Vector3(0, 1.7, 0), 1.0, 1.0)
	check(not manual.pickup.visible, "Once picked up it no longer lies at the docks")
	owned = inventory._owned()
	check(owned.size() == 3 and int(owned[2].side) == inventory.MANUAL, "The manual is listed after the game's items: %s" % [owned])
	var sorted: Array = inventory._sorted(owned)
	check(int(sorted[2].side) == inventory.MANUAL and int(sorted[0].side) == WEAPON and int(sorted[1].side) == ITEM, "The manual is the backpack's last card: %s" % [sorted])
	check(inventory._name(inventory.MANUAL, VrManual.ID) == "FIELD MANUAL", "Its card reads FIELD MANUAL")
	check(VrBackpackPanel.icon_index(inventory.MANUAL, VrManual.ID, false) == -1, "The manual borrows no game sprite (CIGS is item 0)")
	# CIGS equipped (item 0, like the manual's id): the manual is not marked and the panel draws.
	inventory.native_item = CIGS
	var panel = VrBackpackPanel.new()
	root.add_child(panel)
	panel.setup(1)
	panel.show_page(sorted, 0, 1, [CIGS, -1], -1, 0.0, 0.016, inventory._make_view, func(s: int, i: int) -> String: return inventory._name(s, i))
	check(not (panel.slots[2].equip as Node3D).visible, "The manual's card never shows EQUIPPED")
	check((panel.slots[1].equip as Node3D).visible, "The CIGS card still shows EQUIPPED")
	check(inventory.worn_mask() == 0, "Holding the manual turns no game item on")
	# The other hand: grip at the page edge turns pages; it is never held by the page.
	inventory._place_hand_view("left")
	var view: Node3D = inventory.hand_views.left
	check(view != null and view.find_child("Front", true, false) != null, "The left hand shows the magazine")
	# Without gloves the view is shrunk into the palm; in the game it hangs on its grip pose at
	# real size: test at real size.
	view.transform = Transform3D(Basis.IDENTITY, view.position)
	var move_hand := func(local: Vector3) -> void:
		var target: Vector3 = view.global_transform * local
		right.global_position += target - inventory._global_point(inventory._hand_position("right"))
	move_hand.call(Vector3(0.45, 0.01, 0.0))
	check(not inventory._start_page_turn("right"), "Grip beside the magazine turns nothing")
	move_hand.call(Vector3(0.2, 0.012, 0.0))
	check(inventory._start_page_turn("right"), "Grip at the cover's edge starts opening it")
	inventory.hands.right.state = "page"
	inventory.hands.right.state = "empty"
	manual.release_turn()
	manual.settle_now()
	# GRIP on it holds it with both hands; TRIGGER turns its pages.
	check(inventory._can_take("right", inventory._hand_position("right")), "GRIP on the magazine with the free hand takes hold of it")
	check(not inventory._can_take("right", inventory._hand_position("right") + Vector3(0.5, 0, 0)), "GRIP away from the magazine takes nothing")
	run_inventory_two_hands(inventory, left, right, move_hand)
	# Hand swap: the right hand grips it too (both hold it), the left lets go: it passes over, then back.
	inventory.hands.right.state = "support"
	inventory.hands.right.grip = true
	check(inventory._manual_support("right"), "Both hands hold the manual")
	check(inventory._hand_over("left", 0.0) and inventory._manual_hand() == "right", "Letting go while the other hand grips it passes the manual over")
	inventory.hands.left.state = "support"
	inventory.hands.left.grip = true
	check(inventory._hand_over("right", 0.0) and inventory._manual_hand() == "left", "And back to the left hand")
	inventory.hands.left.grip = false
	inventory._place_hand_view("left")
	inventory._place_hand_view("right")
	view = inventory.hand_views.left
	view.transform = Transform3D(Basis.IDENTITY, view.position)
	move_hand.call(Vector3(0.2, 0.012, 0.0))
	check(inventory._start_page_turn("right"), "TRIGGER at the cover's edge starts opening it")
	inventory.hands.right.state = "page"
	var before: Transform3D = right.transform
	for step in 30:
		move_hand.call(Vector3(0.2, 0.012, 0.0).lerp(Vector3(-0.15, 0.06, 0.0), (step + 1) / 30.0))
		manual.follow(inventory._manual_point("right"), 1.0 / 30.0)
	check(manual.front_angle() > 150.0, "The cover followed the right hand over (%.1f deg)" % manual.front_angle())
	check(inventory.hand_views.right == null, "The turning hand holds nothing (no view in it)")
	check(right.transform.origin != before.origin, "The turning hand moved freely")
	# The holding hand lets go mid-turn: the page lands, the turning hand is free again.
	inventory._release("left", Vector3(0, 1.2, -0.3))
	check(inventory.hands.right.state == "empty", "Letting go of the manual frees the turning hand")
	check(manual.turn.is_empty() and manual.spread == 1, "The page landed where it was heading (spread %d)" % manual.spread)
	check(inventory._slot_of(inventory.MANUAL, VrManual.ID) < 0, "Let go in the air it went back to the backpack, not a hip slot")
	check(inventory.loose.has(inventory.MANUAL, VrManual.ID), "Let go in the air a copy of it falls like the other items")
	var fallen: Dictionary = inventory.loose.copies[inventory.loose._find(inventory.MANUAL, VrManual.ID)]
	var drop_height: float = (fallen.node as Node3D).global_position.y
	for frame in 120: inventory.loose.update(1.0 / 60.0, 1.0)
	check(bool(fallen.resting) and (fallen.node as Node3D).global_position.y < drop_height, "The copy fell and lies still on the floor")
	check((fallen.node as Node3D).find_child("Front", true, false) != null, "The copy on the floor is the magazine")
	# Picked up again from the floor with GRIP: back in the hand, the copy goes.
	var at_floor: Vector3 = inventory.global_transform.affine_inverse() * (fallen.node as Node3D).global_position
	check(inventory._take_loose("right", at_floor), "GRIP at the copy on the floor takes the manual again")
	check(inventory._manual_hand() == "right" and not inventory.loose.has(inventory.MANUAL, VrManual.ID), "It is in the right hand and the copy is gone")
	inventory._release("right", inventory._body_point(Vector3(0, 0.0, 0.3), 1.0))
	inventory.loose.clear()
	# Taken from the backpack card and dropped into a hip slot: it stays there.
	if inventory._manual_hand().is_empty(): inventory._hold("right", inventory.MANUAL, VrManual.ID, "backpack")
	check(not inventory._can_hold("left", inventory.MANUAL, VrManual.ID), "Only one hand holds the manual")
	inventory._release("right", inventory._hip(1))
	check(inventory._slot_of(inventory.MANUAL, VrManual.ID) == 1, "Dropped in the right hip slot it stays there: %s" % [inventory.holster])
	inventory._drop_used_up()
	check(inventory._slot_of(inventory.MANUAL, VrManual.ID) == 1, "The game not listing it never empties its slot")
	# The game's own CIGS never come out as the manual and vice versa.
	inventory._hold("left", ITEM, CIGS, "backpack")
	check(inventory._can_hold("right", inventory.MANUAL, VrManual.ID), "The manual and the cigarettes are held together")
	panel.free()
	origin.free()
	snapshot.free()

func run_spot() -> void:
	# The spot Alisson chose by the duct is fixed in the code: nothing is captured or saved any more.
	check(VrManual.SPOT_NATIVE == {"x": -7849.0, "y": 0.0, "z": -1139.0, "yaw": 0.717331}, "The spot by the duct is fixed in the code: %s" % [VrManual.SPOT_NATIVE])
	var manual = VrManual.new()
	check(manual.spot == VrManual.SPOT_NATIVE, "It appears at the fixed spot")
	check(not manual.has_method("remember_spot") and not manual.has_method("read_spot"), "No spot is captured or read from a file")
	manual.free()
	# Cover up and hint above, in the player's world. The game's scene_view sits at the identity and
	# the rig turns the VR world over (XROrigin +Y = Godot -Y) when the native camera's up is -Y
	# (vr_rig.gd _update_up): Alisson saw it back cover up with its hint inside the floor there.
	var model_up := Vector3(0, 1, 0)   # manual.py: +Z (Blender) = cover = glTF / Godot +Y
	for case in [[Transform3D.IDENTITY, Vector3.DOWN], [Transform3D.IDENTITY, Vector3.UP],
			[Transform3D(Basis(Vector3.RIGHT, PI), Vector3(1, 2, 3)), Vector3.DOWN],
			[Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3.ONE * 2.0), Vector3(0, -1, 0)), Vector3.UP]]:
		var scene: Transform3D = case[0]
		var up: Vector3 = case[1]
		var at := VrManual.spot_transform(VrManual.SPOT_NATIVE, scene, up)
		var floor_point: Vector3 = scene * (Vector3(-7849.0, 0.0, -1139.0) * VrManual.NATIVE_TO_GODOT)
		check(at.origin.is_equal_approx(floor_point), "Same spot (%s): %s" % [up, at.origin])
		check((at.basis * model_up).normalized().dot(up) > 0.999, "Cover normal up in the player's world (up %s, scene %s): %s" % [up, scene.basis, at.basis * model_up])
		check(absf(at.basis.determinant() - 1.0) < 1e-4, "A rotation, not a mirror (%s)" % at.basis.determinant())
		# The same yaw: the top edge (model -Z) points where SPOT_NATIVE's yaw puts it, also when it
		# is turned over (about its own Z, so the cover text faces the player: Alisson 2026-12-20).
		var yawed := Basis(scene.basis.y.normalized(), float(VrManual.SPOT_NATIVE.yaw)) * scene.basis.orthonormalized()
		check((at.basis.z).is_equal_approx(yawed.z), "Same yaw, top edge the same way (%s): %s vs %s" % [up, at.basis.z, yawed.z])
	# The hint floats above the magazine in the player's world, the game's turned-over world too.
	var holder := Node3D.new()
	root.add_child(holder)
	var lying = VrManual.new()
	holder.add_child(lying)
	lying.setup(1)
	for up in [Vector3.DOWN, Vector3.UP]:
		lying.spawned_stage = ""
		lying.owned = false
		var at := VrManual.spot_transform(VrManual.SPOT_NATIVE, Transform3D.IDENTITY, up)
		var eye: Vector3 = at.origin + up * 1.6 + Vector3(0.5, 0, 0.5)
		lying.update_pickup(true, VrManual.SPAWN_STAGE, func() -> Transform3D: return at, eye, 1.0, 0.0, up)
		var arrow: Vector3 = lying._arrow.global_transform.origin
		check((arrow - at.origin).dot(up) > 0.1, "Hint arrow above the floor point (up %s): %.3f m" % [up, (arrow - at.origin).dot(up)])
		check(lying._hint.global_transform.basis.y.normalized().dot(up) > 0.999, "Hint upright in the player's world (up %s)" % up)
	holder.free()

## Both hands on the magazine (Alisson 2026-12-19): GRIP always takes it, also with both hands,
## the left glove at the left side and the right at the right side; letting go of either leaves it
## in the other hand on that hand's own pose; TRIGGER still turns pages from either hand.
func run_two_hands() -> void:
	var saved_grips: Dictionary = VrGrips._grips
	var closed_left := {"hand": "left", "p": [-0.03, -0.05, 0.07], "q": [-0.1, -0.02, -0.016, 0.99], "fingers": {"Index_Proximal": [0.08, -0.02, -0.2, 0.97]}}
	var closed_right := {"hand": "right", "p": [0.25, -0.05, 0.06], "q": [-0.1, 0.02, 0.016, 0.99], "fingers": {"Index_Proximal": [0.08, 0.02, 0.2, 0.97]}}
	VrGrips._grips = {VrManual.KEY: {"kind": "item", "poses": {"closed": closed_left, "closed_right": closed_right}}}
	VrGrips.version += 1
	var manual = VrManual.new()
	check(not manual.has_method("two_hand_grip") and not manual.has_method("default_open_left") and not "OPEN_LEFT" in (VrManual as Script).get_script_constant_map(),
		"No pose of its own for two hands (open_left is gone)")
	# Each hand on its own pose, closed, open or mid-turn: the hands never move on the magazine.
	var states := [[0, {}], [3, {}], [0, {"part": "Front", "direction": 1, "from": 0.0, "angle": 120.0, "held": true, "target": 0.0}],
		[1, {"part": "Front", "direction": -1, "from": 180.0, "angle": 60.0, "held": true, "target": 180.0}],
		[2, {"part": "Leaf", "direction": 1, "from": 0.0, "angle": 90.0, "held": true, "target": 0.0}]]
	for state in states:
		manual.spread = state[0]
		manual.turn = state[1]
		check(VrGrips.hand(manual.grip("left")).is_equal_approx(VrGrips.hand(closed_left)), "Spread %d %s: the left hand on closed" % state)
		check(VrGrips.hand(manual.grip("right")).is_equal_approx(VrGrips.hand(closed_right)), "Spread %d %s: the right hand on closed_right" % state)
	manual.turn = {}
	# Even an old open_left left in vr_grips.json is never used.
	VrGrips._grips[VrManual.KEY].poses["open_left"] = {"hand": "left", "p": [-0.2, 0.0, 0.0], "q": [0, 0, 0, 1], "fingers": {}}
	VrGrips.version += 1
	manual.spread = 3
	check(VrGrips.hand(manual.grip("left")).is_equal_approx(VrGrips.hand(closed_left)), "An old open_left pose is ignored")
	manual.free()
	VrGrips._grips = saved_grips
	VrGrips.version += 1

## Through the hands' own update (controller GRIP / TRIGGER values): both hands hold it, either
## one turns a page and comes back, letting go of either leaves it in the other.
func run_inventory_two_hands(inventory: Node, left: XRController3D, right: XRController3D, move_hand: Callable) -> void:
	var manual: Node = inventory.manual
	var busy := func(_side: String) -> bool: return false
	# Controller inputs through test trackers (as vr_dual_wield_test.gd does).
	var trackers := {}
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_manual_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_manual_test"
	right.tracker = &"right_manual_test"
	var frame := func(left_grip: bool, left_trigger: bool, right_grip: bool, right_trigger: bool) -> void:
		var inputs := {"left": [left_grip, left_trigger], "right": [right_grip, right_trigger]}
		for side in inputs:
			(trackers[side] as XRControllerTracker).set_input("grip", 1.0 if inputs[side][0] else 0.0)
			(trackers[side] as XRControllerTracker).set_input("trigger", 1.0 if inputs[side][1] else 0.0)
		for side in ["left", "right"]: inventory._update_hand(side, 1.0, 1.0 / 60.0, "", busy)
		inventory._update_manual(1.0, 1.0 / 60.0)
	# Puts the hand of `side` at `local` on the magazine (the frame of the hand holding it now).
	var put := func(side: String, local: Vector3) -> void:
		var view: Node3D = inventory.hand_views[inventory._manual_hand()]
		var controller: XRController3D = left if side == "left" else right
		controller.global_position += view.global_transform * local - inventory._global_point(inventory._hand_position(side))
	check(inventory._manual_hand() == "left", "The left hand holds the manual")
	inventory.hands.left.grip = true
	frame.call(true, false, false, false)
	var seated: Transform3D = (inventory.hand_views.left as Node3D).transform
	put.call("right", Vector3(0.2, 0.012, 0.0))
	frame.call(true, false, true, false)
	check((inventory.hand_views.left as Node3D).transform.is_equal_approx(seated), "The other hand joining does not move the magazine in the holding hand")
	check(inventory.hands.right.state == "support" and inventory._manual_hand() == "left", "GRIP with the other hand on it: both hands hold it (%s)" % inventory.hands.right.state)
	check(inventory._manual_grip("left") == manual.grip("left"), "The holding hand stays on its own pose with both hands")
	frame.call(true, false, true, false)
	check(inventory.hands.right.state == "support", "Both keep holding it while both grips stay closed")
	# The right hand (helping) turns the cover with the trigger, then comes back to its side.
	frame.call(true, false, true, true)
	check(inventory.hands.right.state == "page" and bool(inventory.hands.right.support), "TRIGGER on the cover from the helping hand turns it")
	frame.call(true, false, true, false)
	check(inventory.hands.right.state == "support", "Trigger open, grip still closed: back to its side of the magazine (%s)" % inventory.hands.right.state)
	for step in 60: manual.update(1.0 / 60.0)
	manual.settle_now()
	# The holding (left) hand turns a page: the magazine stays in the right hand meanwhile.
	put.call("left", Vector3(0.2, 0.012, 0.0))
	frame.call(true, true, true, false)
	check(inventory._manual_hand() == "right" and inventory.hands.left.state == "page" and bool(inventory.hands.left.support),
		"TRIGGER from the holding hand turns a page; the magazine stays in the other hand (%s / %s)" % [inventory._manual_hand(), inventory.hands.left.state])
	frame.call(true, false, true, false)
	check(inventory.hands.left.state == "support" and inventory._manual_hand() == "right", "Then that hand is back at its side, both holding it (%s)" % inventory.hands.left.state)
	manual.settle_now()
	# Letting go of either GRIP leaves it in the other hand, on that hand's own pose.
	frame.call(false, false, true, false)
	check(inventory.hands.left.state == "empty" and inventory._manual_hand() == "right", "Left GRIP opened: it stays in the right hand")
	check(inventory._manual_grip("right") == manual.grip("right"), "Alone, the right hand is back on its single pose")
	put.call("left", Vector3(0.1, 0.012, 0.0))
	frame.call(true, false, true, false)
	check(inventory.hands.left.state == "support", "GRIP again with the left hand: both hold it")
	frame.call(true, false, false, false)
	check(inventory._manual_hand() == "left" and inventory.hands.right.state == "empty", "Right GRIP opened: it passes to the left hand (%s)" % inventory._manual_hand())
	for side in trackers: XRServer.remove_tracker(trackers[side])
	left.tracker = &"left_hand"
	right.tracker = &"right_hand"
	inventory.hands.left.grip = false
	inventory.hands.right.grip = false

func run_saves() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	var saves := VrHolsterSaves.new()
	saves.path = PATH
	check(saves.write("d1_l2_c0_0110_a3", [{}, {}], {}, true), "A save stores the manual")
	check(saves.read_manual("d1_l2_c0_0110_a3") == true, "The save had the manual")
	check(saves.write("d1_l2_c0_0005_a0", [{"side": 2, "id": 0}, {}], {}, false), "A save without it")
	check(saves.read_manual("d1_l2_c0_0005_a0") == false, "A save before the pickup has no manual")
	check(saves.read_manual("d1_l2_c0_0999_a9") == null, "An older save stored nothing about it")
	var slots: Variant = saves.read("d1_l2_c0_0005_a0")
	check(slots is Array and int(slots[0].side) == 2, "A hip slot with the manual comes back: %s" % [slots])
	# Through the Save/Load screen: a load hands the manual back with the guns.
	var entry := {"id": 7, "hours": 1, "minutes": 10, "disc": 1, "difficulty": 2, "completion": 0, "area": 3, "metadata_valid": 1}
	var view := func(state: int) -> Dictionary:
		return {"active": true, "generation": 5, "loading": true, "state": state, "entries": [entry], "selected_id": 7}
	saves.observe(view.call(VrHolsterSaves.CHECKING), [{}, {}])
	saves.observe(view.call(VrHolsterSaves.BROWSE), [{}, {}])
	saves.observe(view.call(VrHolsterSaves.BUSY), [{}, {}])
	saves.observe({}, [{}, {}])
	check(saves.restored_manual == true, "Loading that save gives the manual back (%s)" % [saves.restored_manual])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
