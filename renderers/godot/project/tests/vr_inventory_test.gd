extends SceneTree
## VR body inventory (vr_inventory.gd): grabbing/choking/throwing, slot priority over the
## backpack, equal hip slots, prone limits, tablet behind the shoulder, backpack entries for the hand that holds the backpack, model fitting.

const VrGrips = preload("res://vr_grips.gd")
const VrItems = preload("res://vr_items.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

## Backpack thumbnails with a front keep it to the player through the whole sway, hovered or not.
## Fronts in the model's frame: forward (-Z) but for the boxes' letter (+Z) and the manual's cover (+Y).
func _check_fronts(inventory: Node) -> void:
	var panel = load("res://vr_backpack_panel.gd").new()
	root.add_child(panel)
	panel.setup(1 << 16)
	var fronts := {[0, 2]: Vector3.BACK, [0, 3]: Vector3.BACK, [0, 4]: Vector3.BACK, [2, 0]: Vector3.UP}
	for id in [0, 5, 6, 7, 8, 9, 10, 12, 13, 14, 16, 17, 18, 20, 22]: fronts[[0, id]] = Vector3.FORWARD
	fronts[[1, 5]] = Vector3.FORWARD
	for entry in fronts:
		var entries := [{"side": entry[0], "id": entry[1], "quantity": 1}]
		var least := 1.0
		var least_up := 1.0
		for hover in [-1, 0]:
			for step in 80:
				panel.show_page(entries, 0, 1, [-1, -1], hover, step * 0.1, 0.1, inventory._make_view, func(_side: int, _id: int) -> String: return "")
				var turn: Basis = (panel.slots[0].view as Node3D).transform.basis.orthonormalized()
				least = minf(least, (turn * (fronts[entry] as Vector3)).z)
				var top := Vector3.FORWARD if entry[0] == 2 else Vector3.UP
				least_up = minf(least_up, (turn * top).y)
		check(least > cos(deg_to_rad(30.0)), "%s turns its front away in the backpack" % inventory._name(entry[0], entry[1]))
		check(least_up > cos(deg_to_rad(15.0)), "%s is not upright in the backpack" % inventory._name(entry[0], entry[1]))
	panel.free()

## Items are taken by touching them: every item lights under the fingertips, nothing does short of
## it or between two, and the palm over the next card changes nothing.
func _check_touch(inventory: Node3D, left: XRController3D, now: float) -> void:
	var glove = load("res://vr_hand.gd").new()
	left.add_child(glove)
	check(glove.load_hand("left", 1).is_empty(), "Left glove did not load")
	inventory.gloves = {"left": glove}
	inventory.palms.left = glove.palm_in_controller
	var before := left.transform
	var tips: Vector3 = glove.fingertips_in_controller
	var update := func(spot: Vector3) -> int:
		left.position = spot - left.basis * tips
		inventory._update_backpack("right", now)
		return inventory.hover_card
	inventory._update_backpack("right", now + 1.0)
	inventory._update_backpack("right", now)
	for yaw in [0.0, -50.0]:
		# Straight at the screen, then reaching across it with the palm behind and to the left.
		left.basis = Basis(Vector3.UP, deg_to_rad(yaw))
		for index in 6:
			var box: AABB = inventory.backpack.item_box(index)
			var item := box.get_center()
			check(maxf(box.size.x, box.size.y) < 0.075 and box.size[box.size.min_axis_index()] >= 0.05 - 1e-5, "Item %d has a collider of another size (%s)" % [index, box.size])
			check(update.call(item) == index, "Touching item %d at %d degrees lit %d" % [index, yaw, inventory.hover_card])
			check(update.call(item + Vector3(0, 0, -0.08)) == index, "Fingers pushed through item %d at %d degrees lost it" % [index, yaw])
			check(update.call(item + Vector3(0, 0, 0.08)) == -1, "Item %d lit before the fingers touched it" % index)
	left.basis = Basis.IDENTITY
	var first: AABB = inventory.backpack.item_box(0)
	var second: AABB = inventory.backpack.item_box(1)
	check(update.call((first.get_center() + second.get_center()) / 2.0) == -1, "An item lit between two of them")
	# A hand at the edge does not flicker: it lights at the hand's width, and holds a little past it.
	var edge := Vector3(first.end.x + inventory.backpack.TOUCH_HAND, first.get_center().y, first.get_center().z)
	check(update.call(edge + Vector3(0.008, 0, 0)) == -1, "The first item lit too early")
	check(update.call(edge - Vector3(0.005, 0, 0)) == 0, "The first item did not light at its edge")
	check(update.call(edge + Vector3(0.005, 0, 0)) == 0, "The first item flickers at its edge")
	# A trigger tap turns no page, wherever the hand is, and a held trigger lights nothing.
	var page: int = inventory.page
	for x in [-0.2, 0.0, 0.2]:
		inventory.hands.left.trigger = true
		check(update.call(Vector3(x, first.get_center().y, first.get_center().z)) == -1, "An item lit while dragging")
		inventory.hands.left.trigger = false
		update.call(Vector3(x, 0, 0.1))
	check(inventory.page == page, "A trigger tap turned the page")
	# The palm drags: turning the wrist alone swings the fingertips, not the page.
	inventory.hands.left.trigger = true
	inventory._update_backpack("right", now)
	var held: Vector3 = inventory._hand_position("left")
	left.basis = Basis(Vector3.UP, deg_to_rad(60.0))
	left.position += held - inventory._hand_position("left")
	inventory._update_backpack("right", now)
	check(inventory.page == page, "Turning the wrist turned the page")
	inventory.hands.left.trigger = false
	left.basis = Basis.IDENTITY
	# The grip takes the touched item, with the fingers closed on it; off the items it takes nothing.
	update.call(Vector3(0, 0.152, 0.036))
	inventory._grab("left", inventory._hand_position("left"), "right", now)
	check(inventory.hands.left.state == "empty", "The grip took something without touching it")
	update.call(first.get_center())
	glove.set_curl(1.0, 1.0)
	inventory._grab("left", inventory._hand_position("left"), "right", now)
	var entry: Dictionary = inventory.backpack.slots[0].entry
	check(inventory.hands.left.state == "object" and inventory.hands.left.side == entry.side and inventory.hands.left.id == entry.id, "The grip did not take the touched item")
	inventory.hands.left.state = "empty"
	left.transform = before
	inventory.gloves = {}
	inventory.palms.left = Vector3.ZERO
	inventory.hover_card = -1
	glove.free()

## The page arrows turn by the tip of the index finger alone: the right one brings the next page in
## from the right (the pages move left), the left one the page before. One touch is one page.
func _check_arrows(inventory: Node3D, controllers: Dictionary, now: float) -> void:
	var panel = inventory.backpack
	var before: Transform3D = panel.transform
	var states := [inventory.hands.left.state, inventory.hands.right.state]
	var page_before: int = inventory.page
	var clock := [now]
	for world in [1.0, 1.6]:
		for free in ["left", "right"]:
			var holder := "right" if free == "left" else "left"
			var controller: XRController3D = controllers[free]
			var rest := controller.transform
			var glove = load("res://vr_hand.gd").new()
			controller.add_child(glove)
			check(glove.load_hand(free, 1).is_empty(), "The %s glove did not load" % free)
			glove.set_world_scale(world)
			inventory.world_scale = world
			inventory.gloves = {free: glove}
			inventory.palms[free] = glove.palm_in_controller * world
			inventory.hands[free].state = "empty"
			inventory.hands[free].trigger = false
			inventory.hands[holder].state = "backpack"
			# A screen held somewhere, turned and scaled as in the game.
			panel.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.3, 1.2, -0.5)).scaled_local(Vector3.ONE * world)
			panel.visible = true
			var who := "%s hand, world x%.1f" % [free, world]
			var bone: int = glove.skeleton.find_bone("Index_Tip_L" if free == "left" else "Index_Tip_R")
			var frame := func() -> int:
				var page: int = inventory.page
				clock[0] += 1.0 / 72.0
				inventory._update_backpack(holder, clock[0])
				var pages := ceili(inventory.entries.size() / 6.0)
				return wrapi(inventory.page - page, -1, pages - 1) if inventory.page != page else 0
			# Moves the visible fingertip to a point of the screen (metres) and tells the pages turned.
			var tip := func(spot: Vector3) -> int:
				controller.basis = panel.transform.basis.orthonormalized()
				var at: Vector3 = inventory.global_transform.affine_inverse() * (glove.skeleton.global_transform * glove.skeleton.get_bone_global_pose(bone).origin)
				controller.position += panel.transform * spot - at
				return frame.call()
			# A straight move in small steps: every page turned on the way.
			var move := func(from: Vector3, to: Vector3) -> Array:
				var turns := []
				for step in 21:
					var turned: int = tip.call(from.lerp(to, step / 20.0))
					if turned != 0: turns.append(turned)
				return turns
			var wait := func(spot: Vector3) -> void:
				for step in 30: check(tip.call(spot) == 0, "A page turned with the finger still (%s)" % who)
			for direction in [1, -1]:
				var name := "%s arrow, %s" % ["right" if direction > 0 else "left", who]
				var arrow: Vector3 = panel.arrows[1 if direction > 0 else 0].position
				check(signf(arrow.x) == direction, "The arrows are swapped (%s)" % name)
				var out := Vector3(arrow.x, arrow.y, 0.1)
				inventory.page = 2
				wait.call(out)
				# Short of the screen: nothing. In: one page, sliding in from the arrow's side.
				check(move.call(out, Vector3(arrow.x, arrow.y, 0.012)).is_empty(), "A page turned before the touch (%s)" % name)
				check(tip.call(Vector3(arrow.x, arrow.y, 0.004)) == direction, "The touch turned no page (%s)" % name)
				check(signf(panel.grid.position.x) == direction, "The page came from the wrong side (%s)" % name)
				# Staying in, shaking on the surface, going through and coming back out: nothing more.
				wait.call(Vector3(arrow.x, arrow.y, -0.01))
				for step in 40: check(tip.call(Vector3(arrow.x, arrow.y, 0.012 if step % 2 == 0 else 0.004)) == 0, "A shaking finger turned another page (%s)" % name)
				check(move.call(Vector3(arrow.x, arrow.y, 0.0), Vector3(arrow.x, arrow.y, -0.15)).is_empty(), "Going through turned another page (%s)" % name)
				check(move.call(Vector3(arrow.x, arrow.y, -0.15), out).is_empty(), "Coming out turned the page back (%s)" % name)
				check(inventory.page == 2 + direction, "One touch was not one page: %d (%s)" % [inventory.page, name])
				# Again: another page. A quick poke, 5 cm a frame, does not skip the arrow.
				wait.call(out)
				check(tip.call(Vector3(arrow.x, arrow.y, 0.05)) == 0 and tip.call(Vector3(arrow.x, arrow.y, 0.0)) == direction, "A second, quick touch turned no page (%s)" % name)
				# Beside the arrow, sliding onto it behind the surface and from an item: nothing.
				for beside in [Vector3(-0.045 * direction, 0, 0), Vector3(0, 0.04, 0)]:
					wait.call(out + beside)
					check(move.call(out + beside, arrow + beside + Vector3(0, 0, -0.03)).is_empty(), "A touch beside the arrow turned the page (%s)" % name)
					check(move.call(arrow + beside + Vector3(0, 0, -0.03), arrow + Vector3(0, 0, -0.03)).is_empty(), "Sliding onto the arrow turned the page (%s)" % name)
				# The tracking jumping across the screen is no touch.
				wait.call(arrow + Vector3(0, 0, 0.4))
				check(tip.call(arrow + Vector3(0, 0, -0.05)) == 0, "A tracking jump turned the page (%s)" % name)
				# The other fingers and the palm on the arrow: nothing.
				for other in ["Middle_Tip", "Ring_Tip", "Little_Tip", "Thumb_Tip", "Palm"]:
					var part: int = glove.skeleton.find_bone(other + ("_L" if free == "left" else "_R"))
					if part < 0: continue
					var apart: Vector3 = panel.transform.affine_inverse().basis * (glove.skeleton.global_transform.basis * (glove.skeleton.get_bone_global_pose(part).origin - glove.skeleton.get_bone_global_pose(bone).origin))
					if absf(apart.x) < panel.ARROW_TOUCH.x and absf(apart.y) < panel.ARROW_TOUCH.y: continue
					wait.call(out - apart + Vector3(0, 0, 0.1))
					check(move.call(out - apart + Vector3(0, 0, 0.1), arrow - apart).is_empty(), "%s on the arrow turned the page (%s)" % [other, name])
				# Pointing with the fist closed works too.
				glove.set_curl(0.0, 1.0)
				wait.call(out)
				check(move.call(out, arrow + Vector3(0, 0, -0.02)) == [direction], "Pointing with a closed fist turned no page (%s)" % name)
				glove.set_curl(0.0, 0.0)
				# With the trigger held it is a drag; the finger straightening afterwards is no touch.
				wait.call(out)
				inventory.hands[free].trigger = true
				glove.set_curl(1.0, 0.0)
				check(move.call(out, arrow + Vector3(0, 0, -0.02)).is_empty(), "The arrow answered with the trigger held (%s)" % name)
				check(move.call(arrow + Vector3(0, 0, -0.02), arrow + Vector3(0, 0, 0.03)).is_empty(), "The arrow answered with the trigger held (%s)" % name)
				inventory.hands[free].trigger = false
				for step in 10:
					glove.set_curl(1.0 - step / 9.0, 0.0)
					check(frame.call() == 0, "Letting go of the trigger turned the page (%s)" % name)
				check(move.call(arrow + Vector3(0, 0, 0.1), out).is_empty() and inventory.hands[free].has("arrow_from"), "The finger did not get ready again after a drag (%s)" % name)
				inventory.hands[free].trigger = true
				tip.call(out)
				inventory.hands[free].trigger = false
				check(tip.call(arrow + Vector3(0, 0, 0.03)) == 0 and tip.call(arrow) == 0, "The finger touched the arrow right as the drag ended (%s)" % name)
				# A hand holding something turns nothing.
				wait.call(out)
				inventory.hands[free].state = "object"
				check(move.call(out, arrow + Vector3(0, 0, -0.02)).is_empty(), "A full hand turned the page (%s)" % name)
				inventory.hands[free].state = "empty"
			# Two pages: each arrow still brings the page in from its own side.
			var all: Array = inventory.entries
			inventory.entries = all.slice(0, 8)
			for direction in [1, -1, 1, 1]:
				var arrow: Vector3 = panel.arrows[1 if direction > 0 else 0].position
				inventory.page = inventory.page % 2
				var from: int = inventory.page
				wait.call(arrow + Vector3(0, 0, 0.1))
				tip.call(arrow + Vector3(0, 0, 0.03))
				tip.call(arrow)
				check(inventory.page == 1 - from and signf(panel.grid.position.x) == direction, "With two pages the page came from the wrong side (%s)" % who)
			# One page: no arrows, nothing to touch.
			inventory.entries = all.slice(0, 3)
			inventory.page = 0
			wait.call(panel.arrows[1].position + Vector3(0, 0, 0.1))
			check(move.call(panel.arrows[1].position + Vector3(0, 0, 0.1), panel.arrows[1].position).is_empty() and inventory.page == 0, "A hidden arrow answered (%s)" % who)
			inventory.entries = all
			controller.transform = rest
			inventory.gloves = {}
			inventory.palms[free] = Vector3.ZERO
			for key in ["arrow_from", "arrow_after"]: inventory.hands[free].erase(key)
			glove.free()
	inventory.world_scale = 1.0
	inventory.hands.left.state = states[0]
	inventory.hands.right.state = states[1]
	inventory.page = page_before
	inventory.hover_card = -1
	panel.visible = false
	panel.transform = before

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	# The built-in zones and the glove's palm: the player's own (grip editor) tuning is not tested here.
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	# Choke: each pull of the holding hand in past the middle between the grab and the head is
	# one Square press (a tap); the hand must go back out past it for the next. Holding still,
	# small arm moves or staying close press nothing beyond the grab's own hold.
	var hand: Dictionary = inventory.hands.right
	var eye := head.transform.origin
	var pump := func(reaches: Array, frames_each: int) -> int:
		hand.state = "grab"
		hand.grab_since = 0.0
		for key in ["judo", "squeeze_from", "squeeze_armed", "squeezes", "taps", "tap_until", "tap_ticks_until", "tap_up"]: hand.erase(key)
		var count := 0
		var before := 0
		var at := 0.2
		for reach in reaches:
			for frame in frames_each:
				at += 1.0 / 90.0
				hand.position = eye + Vector3(0, -0.3, -float(reach))
				var bits: int = inventory._update_grab("right", hand, at) & (1 << 7)
				if bits and not before: count += 1
				before = bits
		for frame in 120:
			at += 1.0 / 90.0
			var bits: int = inventory._update_grab("right", hand, at) & (1 << 7)
			if bits and not before: count += 1
			before = bits
		return count
	# The first press is the grab's own hold; the first four pulls in press twice, then once:
	# the fifth squeeze knocks a guard out (faint 10: grab + 9), the sixth snaps (10 after the grab).
	var presses: int = pump.call([0.5, 0.2, 0.5, 0.2, 0.5, 0.2], 20)
	check(presses == 7, "Three pulls in gave %d Square presses, not 1 + 6" % presses)
	presses = pump.call([0.5, 0.2, 0.5, 0.2, 0.5, 0.2, 0.5, 0.2, 0.5, 0.2], 20)
	check(presses == 10, "Five pulls in gave %d Square presses, not 1 + 9 (knocked out)" % presses)
	presses = pump.call([0.5, 0.2, 0.5, 0.2, 0.5, 0.2, 0.5, 0.2, 0.5, 0.2, 0.5, 0.2], 20)
	check(presses == 11, "Six pulls in gave %d Square presses, not 1 + 10 (neck snapped)" % presses)
	presses = pump.call([0.5], 360)
	check(presses == 1, "Holding a guard still pressed Square %d times (no automatic squeezes)" % presses)
	presses = pump.call([0.5, 0.2], 180)
	check(presses == 3, "Keeping the hand at the chest pressed %d times, not 1 + 2" % presses)
	presses = pump.call([0.5, 0.4, 0.5, 0.4, 0.5, 0.4], 10)
	check(presses == 1, "Small arm moves pressed Square %d times" % presses)
	# Just past the line and back a hair: no second squeeze before going back out past the margin.
	presses = pump.call([0.5, 0.24, 0.27, 0.24, 0.27, 0.24], 20)
	check(presses == 3, "Jitter at the line pressed %d times, not 1 + 2 (one squeeze)" % presses)
	# Grabbing while walking: one press (the game throws him), then the hand lets go.
	hand.state = "grab"
	hand.grab_since = 0.0
	for key in ["judo", "taps"]: hand.erase(key)
	inventory.moving = true
	var judo_presses := 0
	var judo_last := 0
	var t := 0.0
	for frame in 90:
		t += 1.0 / 90.0
		var bits: int = inventory._update_grab("right", hand, t) & (1 << 7) if hand.state == "grab" else 0
		if bits and not judo_last: judo_presses += 1
		judo_last = bits
	check(judo_presses == 1 and hand.state == "empty", "Grab while walking: %d presses, hand %s" % [judo_presses, hand.state])
	inventory.moving = false
	for key in ["judo", "squeeze_from", "squeeze_armed"]: hand.erase(key)
	# A boss (Ninja, Liquid): the grab is one press (the game throws him) and the hand lets go.
	inventory.boss = true
	inventory.native_weapon = -1
	inventory.targets = [eye + Vector3(0, -0.5, -0.5)]
	hand.state = "empty"
	inventory.hands.left.merge({"state": "empty", "grip": true, "position": eye + Vector3(-0.2, -0.4, -0.45)}, true)
	inventory._reach_grab("right", eye + Vector3(0, -0.4, -0.45), 0.0)
	check(hand.state == "grab" and bool(hand.get("judo", false)), "Grabbing a boss did not take the throw")
	judo_presses = 0
	judo_last = 0
	t = 0.0
	for frame in 90:
		t += 1.0 / 90.0
		hand.position = eye + Vector3(0, -0.3, -0.2 if frame % 20 < 10 else -0.5)
		var bits: int = inventory._update_grab("right", hand, t) & (1 << 7) if hand.state == "grab" else 0
		if bits and not judo_last: judo_presses += 1
		judo_last = bits
	check(judo_presses == 1 and hand.state == "empty", "Grabbing a boss: %d presses, hand %s" % [judo_presses, hand.state])
	check(inventory.hands.left.state == "empty", "The boss throw left the other hand holding him")
	inventory.hands.left.merge({"grip": false, "trigger": false}, true)
	inventory.boss = false
	inventory.targets = []
	for key in ["judo", "squeeze_from", "squeeze_armed"]: hand.erase(key)
	# Letting go never throws any more (the judo throw is the walking grab).
	hand.state = "grab"
	check(inventory._end_grab("right", hand, 1.0) == 0, "Letting go threw the guard")
	var last := 0
	var now := 0.2
	# Ketchup held lying down: switched on, then one Circle press after lying still.
	var ketchup := {"state": "object", "side": 0, "id": 9}
	inventory.stance = inventory.PRONE
	inventory.native_item = -1
	inventory.requests.item = inventory.KEEP
	inventory.item_asked_at = -10.0
	inventory._squeeze_ketchup(ketchup, right, false, 50.0)
	check(inventory.requests.item == 9, "Ketchup held prone was not switched on")
	inventory.requests.item = inventory.KEEP
	inventory.native_item = 9
	var circles := 0
	var circle_last := 0
	for step in 120:
		var circle: int = inventory._squeeze_ketchup(ketchup, right, false, 51.0 + step / 90.0) & (1 << 5)
		if circle and not circle_last: circles += 1
		circle_last = circle
	check(circles == 1, "Ketchup lying still gave %d Circle presses, not 1" % circles)
	check(inventory._squeeze_ketchup(ketchup, right, true, 60.0) & (1 << 5) != 0, "The trigger did not squeeze the ketchup again")
	inventory.native_item = -1
	inventory.stance = 0
	# Squeezes as the pipelined game sees them: native frames (30 Hz) answered in bursts of up
	# to three, each burst read at once, so the game only sees the buttons of every burst.
	# Five pulls in still reach it as nine presses after the grab's own.
	hand.state = "grab"
	hand.grab_since = 10.0
	for key in ["judo", "squeeze_from", "squeeze_armed", "squeezes", "taps", "tap_until", "tap_ticks_until", "tap_up"]: hand.erase(key)
	inventory.native_ticks = 0
	presses = 0
	last = 0
	now = 10.0
	var owed := 0.0
	var burst := 0
	var bursts := [3, 1, 2, 3]
	for frame in 540:
		now += 1.0 / 90.0
		owed += 30.0 / 90.0
		var sent := 0
		if owed >= float(bursts[burst % bursts.size()]):
			sent = int(bursts[burst % bursts.size()])
			burst += 1
			owed -= sent
		# Out 0.4 s, in 0.4 s: five pulls in during the first 4 s, then held out.
		var phase := int(frame / 36)
		hand.position = eye + Vector3(0, -0.3, -0.2 if phase % 2 == 1 and phase < 10 else -0.5)
		var bits: int = inventory._update_grab("right", hand, now) & (1 << 7)
		if sent > 0:
			# Answered with these buttons and read in one go: one sample for the game.
			inventory.native_ticks += sent
			if bits and not last: presses += 1
			last = bits
	check(presses == 10, "Bursty native reads saw %d Square presses of five pulls, not 1 + 9" % presses)
	inventory.native_ticks = -1
	hand.state = "empty"
	# Reaching for a guard takes both hands closed on him (his report 2026-12-17: one hand alone
	# grabbed, it looked wrong). Shoulders at arm's length: the second hand to close grabs, in
	# either order, by grip or by trigger, and the first one holds him with it.
	var guard := Vector3(0, 1.0, -1.0)
	var on_guard := {"left": Vector3(-0.15, 1.55, -0.55), "right": Vector3(0.1, 1.55, -0.5)}
	var reset_hands := func() -> void:
		for side in ["left", "right"]:
			inventory.hands[side].merge({"state": "empty", "grip": false, "trigger": false, "position": on_guard[side]}, true)
	inventory.targets = [guard, Vector3(3, 1.0, -1.0)]
	for first in ["left", "right"]:
		var second: String = "right" if first == "left" else "left"
		for button in ["grip", "trigger"]:
			reset_hands.call()
			# One hand alone, closed on him: nothing, however long, also when it closes again.
			for attempt in 3:
				inventory.hands[first][button] = true
				inventory._reach_grab(first, on_guard[first], now)
				check(not inventory.grabbing(), "One %s hand (%s) grabbed the guard alone" % [first, button])
			# The other hand closes on him too: grabbed, both hands on him.
			inventory.hands[second][button] = true
			inventory._reach_grab(second, on_guard[second], now)
			check(inventory.hands[second].state == "grab" and inventory.hands[first].state == "assist",
				"Both hands (%s first, %s) did not grab: %s / %s" % [first, button, inventory.hands[first].state, inventory.hands[second].state])
	# The other hand open, out of reach, on another guard or holding a gun or an item: no grab.
	var partners := [
		{"grip": false, "trigger": false},
		{"position": Vector3(-0.6, 1.0, 0.3)},
		{"position": Vector3(3, 1.5, -0.6)},
		{"state": "object", "side": 1, "id": 0},
		{"state": "object", "side": 0, "id": 9},
	]
	for partner in partners:
		reset_hands.call()
		inventory.hands.left.grip = true
		inventory.hands.left.merge(partner, true)
		inventory.hands.right.grip = true
		inventory._reach_grab("right", on_guard.right, now)
		check(not inventory.grabbing() and inventory.hands.left.state == partner.get("state", "empty"),
			"Grabbed with the other hand %s" % [partner])
	# Both closed, but the closing hand is 0.7 m from him or above his head: no grab.
	for spot in [Vector3(0, 1.0, -0.3), Vector3(0, 2.2, -1.0)]:
		reset_hands.call()
		inventory.hands.left.grip = true
		inventory.hands.right.grip = true
		inventory._reach_grab("right", spot, now)
		check(not inventory.grabbing(), "A hand at %s grabbed the guard" % spot)
	# Held with both hands: letting go of one keeps him held by the other (as before).
	reset_hands.call()
	inventory.hands.left.grip = true
	inventory.hands.right.grip = true
	inventory._reach_grab("right", on_guard.right, now)
	check(inventory.hands.right.state == "grab", "Two-hand grab for the hold test failed")
	reset_hands.call()
	inventory.targets = []
	hand.state = "empty"
	# A hand at the right hip takes the slotted weapon, never the backpack.
	inventory.holster[1] = {"side": 1, "id": 1}
	var hip: Vector3 = inventory._hip(1)
	inventory._grab("right", hip, "", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.id == 1, "Hip holster lost to the backpack")
	inventory.hands.right.state = "empty"
	# Backpack in the right hand: a weapon picked with the left goes to the right holster.
	inventory.holster[1] = {}
	inventory.hands.right.state = "backpack"
	var slot: Dictionary = inventory.backpack.slots[0]
	slot.entry = {"side": 1, "id": 0, "quantity": 12}
	inventory._grab("left", (slot.node as Node3D).position, "right", now)
	check(inventory.weapon_hand() == "left" and inventory.hands.left.id == 0, "Left hand could not take a weapon from the backpack")
	# Two weapons pair only with a firearm among them (dual wield): beside a grenade the C4 stays
	# in its hip slot.
	inventory.hands.left.state = "empty"
	inventory.hands.right.merge({"state": "object", "side": 1, "id": 2, "source": "backpack"}, true)
	inventory.holster[0] = {"side": 1, "id": 6}
	inventory._grab("left", inventory._hip(0), "", now)
	check(inventory.hands.left.state == "empty" and int(inventory.holster[0].get("id", -1)) == 6, "The C4 was taken beside a grenade")
	inventory.holster[0] = {}
	# Items in the right hand, weapons from the hip with the left.
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	inventory.holster = [{"side": 0, "id": 13}, {"side": 1, "id": 1}]
	inventory._grab("right", inventory._hip(0), "", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.side == 0, "Right hand could not take the holstered item")
	inventory._grab("left", inventory._hip(1), "", now)
	check(inventory.weapon_hand() == "left" and inventory.holding_weapon(), "Left hand could not take the holstered weapon")
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	inventory.holster = [{}, {}]
	# Both slots alike: medicine in the right slot, a weapon in the left one.
	inventory.holster = [{"side": 1, "id": 0}, {"side": 0, "id": 14}]
	inventory._grab("left", inventory._hip(1), "", now)
	check(inventory.hands.left.state == "object" and inventory.hands.left.side == 0 and inventory.hands.left.id == 14, "Item not taken from the right slot")
	inventory._grab("right", inventory._hip(0), "", now)
	check(inventory.weapon_hand() == "right" and inventory.hands.right.id == 0, "Weapon not taken from the left slot")
	# Dropping the weapon in the right slot (where the medicine was) keeps it there.
	inventory._release("right", inventory._hip(1))
	check(inventory._slot_of(1, 0) == 1 and inventory._slot_of(0, 14) == -1, "Weapon not kept in the right slot")
	inventory._release("left", inventory._hip(0))
	check(inventory._slot_of(0, 14) == 0 and inventory._slot_of(1, 0) == 1, "Item not kept in the left slot")
	# Dropped away from the slots: back to the backpack.
	inventory._grab("left", inventory._hip(0), "", now)
	inventory._release("left", Vector3(3, 3, 3))
	check(inventory._slot_of(0, 14) == 0, "An object taken from its slot did not go back to it")
	inventory.hands.left.state = "object"
	inventory.hands.left.side = 0
	inventory.hands.left.id = 13
	inventory.hands.left.source = "backpack"
	inventory._release("left", Vector3(3, 3, 3))
	check(inventory._slot_of(0, 13) == -1, "An object dropped in the air with both slots taken went to a slot")
	check(inventory._slot_of(0, 14) == 0 and inventory._slot_of(1, 0) == 1, "An object dropped in the air with both slots taken replaced one")
	_test_air_release(inventory, head)
	# Prone (ducts too): items and weapons come out of the slots and go back in, except the
	# Nikita and the Stinger, which a hand cannot hold (put away if held).
	inventory.stance = 2
	inventory._grab("left", inventory._hip(0), "", now)
	check(inventory.hands.left.state == "object" and inventory.hands.left.id == 14, "Prone, an item did not come out of its slot")
	inventory._release("left", inventory._hip(0))
	check(inventory.hands.left.state == "empty" and inventory._slot_of(0, 14) == 0, "Prone, an item did not go back into its slot")
	inventory.holster[1] = {"side": 1, "id": 3}
	inventory._grab("right", inventory._hip(1), "", now)
	check(inventory.hands.right.state != "object", "Prone, the Nikita came out of its slot")
	inventory.holster[1] = {"side": 1, "id": 0}
	inventory._grab("right", inventory._hip(1), "", now)
	check(inventory.weapon_hand() == "right" and inventory.hands.right.id == 0, "Prone, the SOCOM did not come out")
	inventory.hands.left.merge({"state": "object", "side": 1, "id": 4, "source": "backpack"}, true)
	check(not inventory._allowed(1, 4) and inventory._allowed(1, 9), "Prone, the Stinger allowed or the PSG1 not")
	inventory.hands.left.state = "empty"
	inventory.hands.left.merge({"state": "object", "side": 0, "id": 14, "source": "hip"}, true)
	inventory._enforce_limits()
	check(inventory.hands.left.state == "object" and inventory.hands.right.state == "object", "Prone, the item or the SOCOM was put away")
	# Under water no weapon at all: the SOCOM is put away, the item stays in the hand.
	inventory.stance = 0
	inventory.underwater = true
	inventory._enforce_limits()
	check(inventory.hands.right.state == "empty" and inventory.hands.left.state == "object", "Under water, a weapon stayed in the hand or the item was put away")
	inventory._grab("right", inventory._hip(1), "", now)
	check(inventory.hands.right.state != "object", "Under water, a weapon came out of its slot")
	inventory.underwater = false
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	inventory.take_requests()
	# A thrown grenade leaves the hand empty; one from the backpack is gone from the slots, one
	# taken from the hip stays there to be taken again. The weapon is put away after the throw.
	var throwing := [true]
	inventory.keep_weapon = func() -> bool: return throwing[0]
	inventory.native_weapon = 2
	inventory._hold("right", 1, 2, "backpack")
	inventory.hands.right.grip = true
	inventory.empty_weapon_hand()
	check(inventory.hand_empty("right") and inventory._slot_of(1, 2) == -1 and inventory.pending_unequip == 2, "Thrown grenade from the backpack stayed in the hand")
	inventory.pending_unequip = -1
	inventory.holster[1] = {"side": 1, "id": 7}
	inventory.native_weapon = 7
	inventory._grab("right", inventory._hip(1), "", now)
	check(inventory.weapon_hand() == "right" and inventory.hands.right.id == 7, "Stun grenade not taken from the hip")
	inventory.empty_weapon_hand()
	check(inventory.hand_empty("right") and inventory._slot_of(1, 7) == 1, "Thrown grenade from the hip left the hand full or its slot empty")
	inventory.empty_weapon_hand()
	check(inventory.hand_empty("right"), "Emptying an empty hand changed it")
	throwing[0] = false
	inventory.keep_weapon = Callable()
	inventory.pending_unequip = -1
	inventory.holster[1] = {}
	inventory.native_weapon = -1
	inventory.holster = [{}, {}]
	# Radar tablet behind the head and over the shoulders (above the shoulder line), either
	# hand; the back below the shoulder line down to the waist is the backpack.
	for spot in [Vector3(0, -0.05, 0.12), Vector3(0, -0.12, 0.14), Vector3(0, -0.2, 0.18), Vector3(0.08, -0.15, 0.2), Vector3(-0.08, -0.22, 0.15), Vector3(0.2, -0.05, 0.15), Vector3(-0.22, -0.18, 0.1), Vector3(0, 0.12, 0.12)]:
		for side in ["left", "right"]:
			inventory._grab(side, head.position + spot, "", now)
			check(inventory.hands[side].state == "radar", "%s hand at %s did not take the tablet" % [side, spot])
			inventory.hands[side].state = "empty"
	# At rest the tablet is out of sight (never under the chin); held, it shows.
	inventory._place_static(now)
	check(not inventory.radar.visible, "The tablet shows at rest")
	inventory.hands.left.state = "radar"
	inventory._place_static(now)
	check(inventory.radar.visible, "The held tablet is hidden")
	inventory.hands.left.state = "empty"
	inventory._place_static(now)
	for spot in [Vector3(0, -0.45, 0.15), Vector3(0.0, -0.7, 0.15), Vector3(0.2, -0.35, 0.15), Vector3(-0.2, -0.6, 0.2), Vector3(0.1, -0.95, 0.2)]:
		for side in ["left", "right"]:
			inventory._grab(side, head.position + spot, "", now)
			check(inventory.hands[side].state == "backpack", "%s hand behind the back at %s did not open the backpack" % [side, spot])
			inventory.hands[side].state = "empty"
	inventory._grab("left", head.position + Vector3(0, -0.36, -0.16), "", now)
	check(inventory.hands.left.state != "radar", "The tablet is still on the chest")
	inventory.hands.left.state = "empty"
	# One zone per point: the face, crown and sides of the head are never the tablet's or the
	# backpack's; the waist and below are nobody's.
	for spot in [Vector3(0, -0.02, -0.08), Vector3(0, 0.12, 0.0), Vector3(0.1, -0.03, 0.03), Vector3(0, -0.1, -0.2), Vector3(0, -0.36, 0.0)]:
		check(inventory._zone(head.position + spot) == "", "Head point %s is in zone '%s'" % [spot, inventory._zone(head.position + spot)])
	for spot in [Vector3(0, -0.28, 0.2), Vector3(-0.24, -0.4, 0.15), Vector3(0, -0.9, 0.2)]:
		check(inventory._zone(head.position + spot) == "backpack", "Back point %s is in zone '%s'" % [spot, inventory._zone(head.position + spot)])
	check(inventory._zone(head.position + Vector3(0, -1.15, 0.2)) == "", "The backpack reaches below the seat")
	# Bent over to the floor (eyes low and forward, looking down): hands by the feet are behind
	# and below the eyes, yet never the backpack; nor is a hand at the floor.
	var standing := head.transform
	head.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60)), Vector3(0, 1.0, -0.3))
	check(inventory._zone(Vector3(0, 0.3, 0.0)) != "backpack", "Bent over, a hand by the feet takes the backpack")
	head.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0))
	check(inventory._zone(Vector3(0, 0.3, 0.2)) != "backpack", "A hand at the floor takes the backpack")
	head.transform = standing
	# With something worn the face is its own zone and wins; only the face (not the crown).
	inventory.worn = {5: true}
	inventory.native_item = 5
	check(inventory._zone(head.position + Vector3(0, 0.08, -0.1)) == "head" and inventory._zone(head.position + Vector3(0, -0.1, -0.12)) == "head" and inventory._zone(head.position + Vector3(0, -0.12, 0.16)) == "radar", "Face / tablet zones overlap with an item worn")
	check(inventory._zone(head.position + Vector3(0, 0.16, 0.05)) != "head", "The crown takes worn items off")
	inventory.worn = {}
	inventory.native_item = -1
	# A hand felt in one zone keeps it a little past the shoulder line.
	var above := head.position + Vector3(0, inventory.SHOULDER_LINE + 0.02, 0.16)
	var below := head.position + Vector3(0, inventory.SHOULDER_LINE - 0.02, 0.16)
	check(inventory._zone(below) == "backpack" and inventory._zone(below, "radar") == "radar" and inventory._zone(above) == "radar" and inventory._zone(above, "backpack") == "backpack", "Shoulder line has no hysteresis")
	# Turning the head does not let the tablet reach the face: a hand at the face after a glance.
	head.rotation = Vector3(0, deg_to_rad(35), 0)
	check(inventory._zone(inventory._face()) == "" and inventory._zone(head.position + head.basis * Vector3(0.1, 0, -0.1)) == "", "A turned head lets the tablet zone reach the face")
	head.rotation = Vector3.ZERO
	# The zones are in real metres: a small world scale (tall player / big world) does not
	# stretch the tablet down the back.
	inventory.world_scale = 0.5
	check(inventory._zone(head.position + Vector3(0, -0.7, 0.15) * 0.5) == "backpack" and inventory._zone(head.position + Vector3(0, -0.1, 0.15) * 0.5) == "radar", "Zones ignore the world scale")
	inventory.world_scale = 1.0
	# In a slot every weapon hangs barrel down, grip back; items fit inside the slot.
	for weapon in [0, 1, 9]:
		var gun: Node3D = inventory._make_view(1, weapon)
		var pose: Transform3D = inventory._slot_pose(gun, 1, weapon)
		check((pose.basis * Vector3(0, 0, -1)).normalized().dot(Vector3.DOWN) > 0.99 and (pose.basis * Vector3(0, -1, 0)).normalized().dot(Vector3.BACK) > 0.99,
			"%s is not barrel down, grip back in its slot" % inventory._name(1, weapon))
		gun.free()
	# Weapons bigger than the slot shrink until they fit inside it, like the items.
	for weapon in inventory.WEAPON_NAMES.size():
		var view: Node3D = inventory._make_view(1, weapon)
		if view.get_child(0) is MeshInstance3D and (view.get_child(0) as MeshInstance3D).mesh is BoxMesh:
			view.free()  # no VR model: the plain case
			continue
		var real: AABB = inventory._bounds(view)
		var held: AABB = inventory._slot_pose(view, 1, weapon) * real
		var room: Vector3 = inventory.SLOT_SIZE * inventory.ITEM_FILL + Vector3.ONE * 0.002
		check(held.size.x <= room.x and held.size.y <= room.y and held.size.z <= room.z, "%s is bigger than its slot (%s)" % [inventory._name(1, weapon), held.size])
		# Shrunk ones sit centred in the slot.
		if held.get_longest_axis_size() < real.get_longest_axis_size() - 0.001:
			check(held.get_center().length() < 0.005, "%s is not centred in its slot" % inventory._name(1, weapon))
		view.free()
	for item in [8, 13, 14, 19, 23]:
		var thing: Node3D = inventory._make_view(0, item)
		thing.transform = inventory._slot_pose(thing, 0, item)
		var fitted: AABB = thing.transform * inventory._bounds(thing)
		var limit: Vector3 = inventory.SLOT_SIZE / 2.0 + Vector3.ONE * 0.002
		# The detector shows only its control box there (vr_held_views_test.gd).
		if item == inventory.MINE_DETECTOR: fitted = thing.transform * inventory.DETECTOR_BOX
		check(absf(fitted.position.x) <= limit.x and absf(fitted.end.x) <= limit.x and absf(fitted.position.y) <= limit.y and absf(fitted.end.y) <= limit.y and absf(fitted.position.z) <= limit.z and absf(fitted.end.z) <= limit.z,
			"%s sticks out of its slot (%s)" % [inventory._name(0, item), fitted])
		thing.free()
	# Taking the worn item from the backpack again takes it off, and the hand stays empty.
	inventory.hands.left.state = "backpack"
	inventory.worn = {7: true}
	inventory.native_item = 7
	slot.entry = {"side": 0, "id": 7, "quantity": 1}
	inventory.take_requests()
	inventory._grab("right", (slot.node as Node3D).position, "left", now)
	check(inventory.hands.right.state == "empty" and not inventory.worn.has(7) and inventory.take_requests().item == -1, "Taking the worn item again did not take it off")
	inventory.native_item = -1
	inventory._grab("right", (slot.node as Node3D).position, "left", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.id == 7, "An item that is off was not taken from the backpack")
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	# Head: face and top take worn items off, the space behind is the backpack's.
	check(inventory._on_head(inventory._face()) and inventory._on_head(head.position + Vector3(0, 0.08, -0.1)) and inventory._on_head(inventory._mouth()), "Face not recognised")
	check(not inventory._on_head(head.position + Vector3(0, 0, 0.2)) and not inventory._on_head(head.position + Vector3(0, 0.18, 0)) and not inventory._on_head(head.position + Vector3(0, -0.4, -0.3)), "Head zone too large")
	# Grip on the panel between cards takes nothing and grabs nobody.
	inventory.hands.left.state = "empty"
	inventory._grab("left", Vector3(0, 0.152, 0.02), "right", now)
	check(inventory.hands.left.state == "empty", "Grip on the backpack header did something")
	# Backpack pages: weapons first, six cards per page, every card a VR model with its game icon.
	var owned: Array = []
	for id in 24: owned.append({"side": 0, "id": 23 - id, "quantity": 1})
	for id in 10: owned.append({"side": 1, "id": id, "quantity": 5})
	inventory.entries = inventory._sorted(owned)
	check(inventory.entries[0].side == 1 and inventory.entries[0].id == 0 and inventory.entries[10].side == 0 and inventory.entries[10].id == 0,
		"Backpack order is not weapons then items by id")
	inventory.page = 0
	inventory.hands.left.state = "empty"
	inventory.hands.left.trigger = false
	left.position = Vector3(5, 5, 5)
	for turn in 6:
		inventory._update_backpack("right", now + turn * 0.02)
		for index in mini(6, inventory.entries.size() - inventory.page * 6):
			var card: Dictionary = inventory.backpack.slots[index]
			check(not card.entry.is_empty(), "Page %d card %d empty" % [inventory.page, index])
			check(card.view != null and (card.view as Node3D).get_parent() == card.holder, "Page %d card %d has no thumbnail" % [inventory.page, index])
			if card.view != null:
				var meshes: Array = (card.view as Node3D).find_children("*", "MeshInstance3D", true, false)
				check(meshes.size() > 0 and (meshes[0] as MeshInstance3D).material_override is StandardMaterial3D and ((meshes[0] as MeshInstance3D).material_override as StandardMaterial3D).albedo_texture != null,
					"%s is not a textured VR model" % inventory._name(card.entry.side, card.entry.id))
		# Dragging left with the trigger held: next page.
		left.position = Vector3(0.05, 0, 0.1)
		inventory.hands.left.trigger = true
		inventory._update_backpack("right", now + turn * 0.02 + 0.005)
		left.position.x = -0.02
		inventory._update_backpack("right", now + turn * 0.02 + 0.01)
		inventory.hands.left.trigger = false
		inventory._update_backpack("right", now + turn * 0.02 + 0.015)
		left.position = Vector3(5, 5, 5)
	_check_fronts(inventory)
	check(inventory.page == 0, "Six drags over six pages did not come back to page 1 (page %d)" % inventory.page)
	# Swipe left with the trigger held: next page.
	left.position = Vector3(0.05, 0, 0.03)
	inventory.hands.left.trigger = true
	inventory._update_backpack("right", now + 1.0)
	left.position = Vector3(-0.06, 0, 0.03)
	inventory._update_backpack("right", now + 1.02)
	check(inventory.page == 1, "Swiping left did not turn to the next page")
	inventory.hands.left.trigger = false
	inventory._update_backpack("right", now + 1.03)
	_check_touch(inventory, left, now + 1.1)
	_check_arrows(inventory, {"left": left, "right": right}, now + 2.0)
	# Game icons: the same sprite indices as the native menus.
	var Panel = load("res://vr_backpack_panel.gd")
	check(Panel.icon_index(1, 0, false) == 2 and Panel.icon_index(1, 0, true) == 1 and Panel.icon_index(0, 13, false) == 22 and Panel.icon_index(1, 9, false) == 4,
		"Backpack icons differ from the game's menus")
	check(Panel.count_text(0, 13, 3) == "x3" and Panel.count_text(0, 17, 4) == "LV.4" and Panel.count_text(1, 0, 12) == "12", "Card counts wrong")
	inventory.hands.right.state = "empty"
	# Fitting uses the whole node chain (scaled sub-nodes count).
	var view := Node3D.new()
	var inner := Node3D.new()
	inner.scale = Vector3.ONE * 0.01
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(10, 10, 80)
	mesh.mesh = box
	inner.add_child(mesh)
	view.add_child(inner)
	inventory._fit(view, 0.1)
	check(absf(view.scale.x - 0.125) < 0.001, "Scaled model fitted to the wrong size: %f" % view.scale.x)
	view.free()
	# Suppressor: SOCOM in the right hand, suppressor in the left. The yellow guide shows and
	# lights up inside; letting go there fits it (equipped as the item, as the menu does).
	var guide := [0]
	var fit_spot := Transform3D(Basis.IDENTITY, head.position + Vector3(0.1, -0.3, -0.5))
	inventory.suppressor_fit = func() -> Variant: return fit_spot
	inventory.suppressor_hint = func(state: int) -> void: guide[0] = state
	# Held objects are measured at the palm here (no model in the hands).
	for side in ["left", "right"]:
		if inventory.hand_views[side] != null: (inventory.hand_views[side] as Node).free()
		inventory.hand_views[side] = null
	inventory.hands.right.merge({"state": "object", "side": 1, "id": 0, "source": "backpack"}, true)
	inventory.hands.left.merge({"state": "object", "side": 0, "id": 23, "source": "backpack"}, true)
	inventory.native_weapon = 0
	inventory.native_item = -1
	inventory.take_requests()
	left.position = fit_spot.origin + Vector3(0, 0, 0.3)
	inventory._update_fit_guides()
	check(guide[0] == 1, "Suppressor guide not shown while both are held (%d)" % guide[0])
	check(not inventory._fit_held("left") and inventory.hands.left.state == "object", "Suppressor fitted away from the barrel")
	left.position = fit_spot.origin
	inventory._update_fit_guides()
	check(guide[0] == 2, "Suppressor guide not lit inside it")
	check(inventory._fit_held("left") and inventory.hands.left.state == "empty" and inventory.take_requests().item == 23, "Suppressor not fitted inside its guide")
	check(inventory._kept_on(23), "The suppressor being fitted would be switched off")
	inventory._update_fit_guides()
	check(guide[0] == 0, "Guide still shown after fitting")
	# Without the SOCOM in the other hand there is nothing to fit it on.
	inventory.hands.left.merge({"state": "object", "side": 0, "id": 23}, true)
	inventory.hands.right.state = "empty"
	inventory._update_fit_guides()
	check(guide[0] == 0 and not inventory._fit_held("left"), "Suppressor offered without the SOCOM held")
	inventory.hands.left.state = "empty"
	inventory.native_weapon = -1
	# Body armour: a held vest is put on at the chest and stays on as part of the body.
	inventory.shot_clock = 20.0
	inventory.hands.right.merge({"state": "object", "side": 0, "id": 8, "source": "backpack"}, true)
	right.position = head.position + Vector3(0.3, 0.2, -0.5)
	inventory._update_fit_guides()
	check(inventory.armor_guide != null and inventory.armor_guide.visible, "No yellow vest at the chest while the armour is held")
	check(not inventory._fit_held("right"), "Armour put on away from the chest")
	right.position = inventory._body_point(inventory.CHEST_SPOT)
	check(inventory._fit_held("right") and inventory.armor_worn and inventory.hands.right.state == "empty" and inventory.take_requests().item == inventory.KEEP, "Armour not put on at the chest")
	check(inventory.worn_mask() & (1 << 8) != 0, "Worn armour is not in the worn mask")
	inventory._update_fit_guides()
	check(not inventory.armor_guide.visible, "Yellow vest still shown once worn")
	inventory.native_item = 8
	inventory.stance = inventory.PRONE
	inventory._enforce_limits()
	check(inventory.take_requests().item == inventory.KEEP, "Lying down took the worn armour off")
	inventory.stance = 0
	# Another item on: the armour stays on beside it (worn mask), never asked for as the item.
	inventory.native_item = 7
	inventory.shot_clock = 21.0
	inventory._keep_armor_on()
	check(inventory.take_requests().item == inventory.KEEP and inventory.armor_worn and inventory.worn_mask() & (1 << 8) != 0, "Worn armour juggled with another item")
	check(inventory._at_chest(inventory._body_point(inventory.CHEST_SPOT)) and not inventory._at_chest(head.position) and not inventory._at_chest(inventory._hip(0)), "Chest zone wrong")
	inventory.armor_worn = false
	inventory.native_item = -1

	# Cinematics and stage changes (elevators): the hip slots, the worn armour and the fitted
	# suppressor's look are kept; adopting the equipment at a new stage does not move them.
	var VrGunsScript = load("res://vr_guns.gd")
	var socom_slot := {"side": inventory.WEAPON, "id": 0}
	var item_slot := {"side": inventory.ITEM, "id": 7}
	inventory.holster = [item_slot.duplicate(), socom_slot.duplicate()]
	inventory.armor_worn = true
	VrGunsScript.suppressed = true
	inventory.take_requests()
	inventory._place_static(30.0)
	var socom_view: Node3D = inventory.holster_views[1]
	check(socom_view != null and (socom_view.find_child("Suppressor", true, false) as Node3D).visible, "Holstered SOCOM does not show its fitted suppressor")
	for frame in 30: inventory.update(false, 30.0 + frame / 30.0, 1.0 / 30.0, func(_side): return false)
	inventory._place_static(31.0)
	check(inventory.holster[0] == item_slot and inventory.holster[1] == socom_slot, "A cinematic changed the hip slots: %s" % [inventory.holster])
	check(inventory.armor_worn, "A cinematic took the worn armour off")
	check(inventory.holster_views[1] == socom_view and (socom_view.find_child("Suppressor", true, false) as Node3D).visible, "Holstered SOCOM lost its suppressor through a cinematic")
	# New stage: the game reports the SOCOM drawn and the armour as the item.
	inventory.native_weapon = 0
	inventory.native_item = 8
	inventory._adopt_equipped()
	check(inventory.holster[0] == item_slot and inventory.holster[1] == socom_slot, "Adopting at a new stage moved the hip slots: %s" % [inventory.holster])
	check(inventory.armor_worn and inventory.take_requests().weapon == -1, "Stage start did not put the SOCOM away or took the armour off")
	# The suppressor flag drops (e.g. lost) and comes back: the cached holster view follows it.
	VrGunsScript.suppressed = false
	inventory._place_static(32.0)
	check(not (inventory.holster_views[1].find_child("Suppressor", true, false) as Node3D).visible, "Holstered SOCOM shows a suppressor that is not fitted")
	VrGunsScript.suppressed = true
	inventory._place_static(33.0)
	check((inventory.holster_views[1].find_child("Suppressor", true, false) as Node3D).visible, "Holstered SOCOM view not rebuilt when the suppressor is fitted again")
	VrGunsScript.suppressed = false
	inventory.holster = [{}, {}]
	inventory._place_static(34.0)
	inventory.armor_worn = false
	inventory.native_weapon = -1
	inventory.native_item = -1
	inventory.take_requests()

	# Mine detector and rope: on as soon as a hand holds them, off when let go (worn mask back on).
	inventory._hold("right", inventory.ITEM, inventory.MINE_DETECTOR, "backpack")
	check(inventory.take_requests().item == inventory.MINE_DETECTOR, "Holding the mine detector did not switch it on")
	inventory.native_item = inventory.MINE_DETECTOR
	inventory._release("right", Vector3(INF, INF, INF))
	check(inventory.take_requests().item == -1, "Letting go of the mine detector left it on")
	inventory.native_item = -1
	inventory.worn[7] = true
	inventory._hold("left", inventory.ITEM, inventory.ROPE, "backpack")
	check(inventory.take_requests().item == inventory.ROPE, "Holding the rope did not equip it")
	inventory.native_item = inventory.ROPE
	inventory._release("left", Vector3(INF, INF, INF))
	check(inventory.take_requests().item == 7, "Letting go of the rope did not put the worn gas mask on again")
	inventory.worn.clear()
	inventory.native_item = -1
	# The terminals (s16d): the PAL key is equipped while a hand holds it, and that hand's
	# trigger is the "use" button, as an empty hand's at the elevators (vr_rig.gd use_pressed,
	# native libhzd/trap.c ExecVrPalEvent puts it in the terminal Snake stands at).
	inventory.take_requests()
	check(inventory.hand_uses("right"), "An empty hand's trigger is no longer the use button")
	inventory._hold("right", inventory.ITEM, VrItems.PAL_KEY, "backpack")
	check(inventory.take_requests().item == VrItems.PAL_KEY, "Holding the PAL key did not equip it")
	inventory.native_item = VrItems.PAL_KEY
	check(inventory.hand_uses("right"), "The trigger of the hand with the PAL key is not the use button")
	inventory._release("right", Vector3(INF, INF, INF))
	check(inventory.take_requests().item == -1, "Letting go of the PAL key left it equipped")
	inventory.native_item = -1
	inventory._hold("left", inventory.ITEM, inventory.MINE_DETECTOR, "backpack")
	check(not inventory.hand_uses("left"), "The mine detector's trigger became the use button")
	inventory._release("left", Vector3(INF, INF, INF))
	inventory.take_requests()
	inventory._hold("left", inventory.WEAPON, 1, "backpack")
	check(not inventory.hand_uses("left"), "A weapon's trigger became the use button (it fires)")
	inventory._release("left", Vector3(INF, INF, INF))
	inventory.take_requests()
	var rig_source := FileAccess.get_file_as_string("res://vr_rig.gd")
	check(rig_source.contains("inventory.hand_uses(pair[1])") and rig_source.contains("use_pressed = true"),
		"vr_rig.gd does not take the PAL key hand's trigger as the use button")
	# The detector beeps over a mine: straight over it fully, beside or high above it not at all.
	inventory.world_scale = 1.0
	inventory.mines = [Vector3(2.0, 0.0, -1.0)]
	check(is_equal_approx(inventory.mine_closeness(Vector3(2.0, 0.3, -1.0)), 1.0), "Detector straight over a mine did not read it")
	check(inventory.mine_closeness(Vector3(2.2, 0.3, -1.0)) > 0.3, "Detector 20 cm beside a mine did not read it")
	check(inventory.mine_closeness(Vector3(2.6, 0.3, -1.0)) == 0.0, "Detector 60 cm beside a mine read it")
	check(inventory.mine_closeness(Vector3(2.0, 2.0, -1.0)) == 0.0, "Detector 2 m above a mine read it")
	inventory.hands.right.state = "object"
	inventory.hands.right.side = inventory.ITEM
	inventory.hands.right.id = inventory.MINE_DETECTOR
	inventory.hand_views.right = null
	inventory.native_item = inventory.MINE_DETECTOR
	right.position = Vector3(2.0, 0.4, -1.0)
	# (Silent here: a playback still mixing at exit leaks in the headless audio server.)
	inventory.remove_child(inventory.beep)
	var detector_view := Node3D.new()
	inventory.hand_views.right = detector_view
	inventory._update_mine_detector(40.0)
	check(inventory.mine_signal > 0.5 and inventory.next_beep > 40.0, "Held detector over a mine did not beep")
	var meter := detector_view.get_node_or_null(^"DetectorMeter")
	check(meter != null and int(meter.get_meta("lit")) == 8, "Detector straight over a mine did not fill its bars")
	right.position = Vector3(2.2, 0.4, -1.0)
	inventory._update_mine_detector(40.5)
	var lit := int(meter.get_meta("lit"))
	check(lit > 0 and lit < 8 and lit == roundi(inventory.mine_signal * 8), "Detector beside a mine did not light part of its bars")
	# The held detector is on through the worn mask even while the game's item is another one;
	# let go it is off.
	inventory.native_item = 7
	check(inventory.item_on(inventory.MINE_DETECTOR), "The held detector is not on beside another item")
	inventory.hands.right.state = "empty"
	inventory.native_item = -1
	inventory._update_mine_detector(41.0)
	check(inventory.mine_signal == 0.0, "Detector that is not switched on beeped")
	# (Let go, the hand view goes and its bars with it.)
	inventory.hand_views.right = null
	detector_view.free()
	inventory.add_child(inventory.beep)
	inventory.hands.right.state = "empty"
	inventory.mines = []
	right.position = Vector3.ZERO
	inventory.take_requests()
	# Stealth: no longer worn at the face; switched on it stays on without a hand, gloves cloaked.
	check(not inventory.WEARABLES.has(inventory.STEALTH), "Stealth is still put on at the face")
	inventory._hold("right", inventory.ITEM, inventory.STEALTH, "backpack")
	check(inventory.take_requests().item == inventory.KEEP, "Taking the stealth switched it on without the trigger")
	inventory.stealth_on = true
	inventory.native_item = inventory.STEALTH
	inventory.gameplay = true
	check(inventory.cloaked(), "Stealth on but the gloves are not cloaked")
	inventory._release("right", Vector3(INF, INF, INF))
	check(inventory.take_requests().item == inventory.KEEP, "Letting go of the switched-on stealth took it off")
	inventory._enforce_limits()
	check(inventory.take_requests().item == inventory.KEEP, "Stealth switched off without a hand")
	# Another item on: the camouflage stays on beside it (worn mask).
	inventory.native_item = 7
	inventory.item_asked_at = -10.0
	inventory.shot_clock = 50.0
	inventory.update(true, 50.0, 1.0 / 90.0, func(_side): return false)
	check(inventory.stealth_on and inventory.cloaked() and inventory.worn_mask() & (1 << inventory.STEALTH) != 0, "Another item switched the camouflage off")
	inventory.stealth_on = false
	inventory.native_item = -1
	check(not inventory.cloaked(), "Gloves still cloaked with the stealth off")
	inventory.gameplay = false
	inventory.take_requests()
	# The gloves fade into the cloak and back.
	var glove = load("res://vr_hand.gd").new()
	root.add_child(glove)
	check(glove.load_hand("right", 1).is_empty(), "Glove model did not load")
	for frame in 60: glove.set_cloak(true, 1.0 / 60.0)
	check(glove.cloak == 1.0 and (glove.glove_meshes[0] as MeshInstance3D).material_override is ShaderMaterial, "Glove not cloaked")
	for frame in 60: glove.set_cloak(false, 1.0 / 60.0)
	check(glove.cloak == 0.0 and (glove.glove_meshes[0] as MeshInstance3D).material_override == null, "Glove still cloaked")
	glove.free()

	# The body zones follow the torso: a glance or flinch (30 degrees) leaves them in place, a
	# real turn (90 degrees) brings the body along to BODY_TWIST behind the head.
	inventory.body_forward = Vector3.ZERO
	inventory._update_body(0.011)
	var tablet_before: Vector3 = inventory._shoulder().origin
	head.rotation = Vector3(0, deg_to_rad(30), 0)
	inventory._update_body(0.011)
	check(inventory._shoulder().origin.distance_to(tablet_before) < 0.05, "A 30 degree glance moved the tablet")
	check(inventory._face().distance_to(head.position + head.basis * Vector3(0, -0.02, -0.08)) < 0.01, "The face did not turn with the head")
	head.rotation = Vector3(0, deg_to_rad(90), 0)
	inventory._update_body(0.011)
	var turned: float = rad_to_deg(Vector3.FORWARD.signed_angle_to(inventory.body_forward, Vector3.UP))
	check(absf(turned - (90.0 - inventory.BODY_TWIST)) < 1.0, "Body did not follow a 90 degree turn (%f)" % turned)
	for frame in 300: inventory._update_body(1.0 / 90.0)
	turned = rad_to_deg(Vector3.FORWARD.signed_angle_to(inventory.body_forward, Vector3.UP))
	check(absf(turned - 90.0) < inventory.BODY_DEADZONE + 0.5, "Body did not settle behind the head (%f)" % turned)
	# Used up: the last ration leaves its hip slot; an owned item stays.
	var stub := GDScript.new()
	stub.source_code = "extends Node
var snap := {}
func get_snapshot() -> Dictionary:
	return snap
"
	stub.reload()
	var fake: Node = stub.new()
	fake.snap = {"entries": [{"side": 0, "id": 13, "quantity": 0, "flags": 0}, {"side": 0, "id": 14, "quantity": 2, "flags": 0}]}
	var real_actions = inventory.actions
	inventory.actions = fake
	inventory.holster[0] = {"side": 0, "id": 13}
	inventory.holster[1] = {"side": 0, "id": 14}
	inventory._drop_used_up()
	check((inventory.holster[0] as Dictionary).is_empty(), "A used-up ration stayed in its hip slot")
	check(int(inventory.holster[1].get("id", -1)) == 14, "An owned item left its hip slot")
	# Card key: in a hip slot the doors take it as equipped; its label follows the owned level.
	check(not inventory.card_holstered(), "No card in the hip slots but card_holstered()")
	inventory.holster[1] = {"side": 0, "id": 17}
	check(inventory.card_holstered(), "The holstered card key was not reported")
	inventory.holster[1] = {"side": 1, "id": 17}
	check(not inventory.card_holstered(), "A weapon with the card's id counted as the card key")
	var card: Node3D = inventory._make_view(0, 17)
	var label := func(level: int) -> bool: return (card.find_child("Level%d" % level, true, false) as Node3D).visible
	check(card.find_child("Level7", true, false) != null, "The card model has no per-level labels")
	check(label.call(1) and not label.call(2), "A new card does not show LV1")
	inventory.entries = [{"side": 0, "id": 17, "quantity": 5, "flags": 0}]
	inventory._follow_card_level()
	check(label.call(5) and not label.call(1), "The card did not switch to LV5")
	var later: Node3D = inventory._make_view(0, 17)
	check((later.find_child("Level5", true, false) as Node3D).visible, "A card made later does not show LV5")
	card.free()
	later.free()
	inventory.actions = real_actions
	# Hand to hand: the right hand holds the binoculars, the left grips them, the right lets go.
	for side in ["left", "right"]:
		inventory.hands[side] = {"state": "empty", "grip": false, "trigger": false, "since": 0.0}
	inventory.hands.right = {"state": "object", "grip": true, "trigger": false, "since": 0.0, "side": 0, "id": 1, "source": "hip", "at_eye": false}
	check(not inventory._can_take("left", Vector3(5, 5, 5)), "A hand far from the item could take it")
	check(inventory._can_take("left", inventory._held_centre("right")), "The free hand on the item could not take it")
	check(not inventory._hand_over("right", 0.0), "The item passed to a hand that did not grip it")
	inventory.hands.left.state = "take"
	inventory.hands.left.grip = true
	check(inventory._hand_over("right", 0.0), "The item did not pass to the hand that gripped it")
	check(inventory.hands.left.state == "object" and int(inventory.hands.left.id) == 1 and int(inventory.hands.left.side) == 0, "The left hand does not hold the binoculars")
	check(inventory.hands.left.source == "hip" and inventory.hands.right.state == "empty", "Handover lost the source or left the right hand full")
	check(inventory.hands.left.grip, "Handover replaced the taking hand's own grip state")
	# The gun passes only to a hand at its support (rig: weapon_taker); grenades never.
	var supported := [false]
	inventory.weapon_taker = func(side: String) -> bool: return supported[0] and side == "left"
	inventory.hands.left = {"state": "empty", "grip": true, "trigger": false, "since": 0.0}
	inventory.hands.right = {"state": "object", "grip": false, "trigger": true, "since": 0.0, "side": 1, "id": 1, "source": "hip", "pull_at": 3.0}
	check(not inventory._hand_over("right", 0.0), "The gun passed without the support grip")
	supported[0] = true
	check(inventory._hand_over("right", 0.0), "The gun did not pass to the supporting hand")
	check(inventory.weapon_hand() == "left" and not inventory.hands.left.has("pull_at"), "The gun is not in the left hand, or carried a trigger pull")
	check(not inventory.hands.left.trigger, "Handover copied the old hand's trigger")
	inventory.weapon_taker = Callable()
	fake.free()
	origin.free()
	# Parsed gun models kept for the whole game (vr_guns.gd).
	var guns = load("res://vr_guns.gd")
	for model in guns._parsed_files.values(): model.free()
	guns._parsed_files.clear()
	print("MGS_VR_INVENTORY_TEST failures=%d" % failures)
	quit(1 if failures else 0)

## Letting go in the air (away from every body place): into a free hip slot, the hand's side
## first; both taken -> back to the backpack. Let go at the backpack, tablet, face, mouth, chest,
## pouch or the open backpack screen -> back to the backpack even with free slots. Put away
## without a hand (thrown grenade, not allowed under water) -> backpack. Taken from a slot ->
## back to that slot.
func _test_air_release(inventory, head: XRCamera3D) -> void:
	var saved_holster: Array = inventory.holster.duplicate(true)
	var saved_left: Dictionary = inventory.hands.left.duplicate(true)
	var saved_right: Dictionary = inventory.hands.right.duplicate(true)
	var ITEM: int = inventory.ITEM
	var WEAPON: int = inventory.WEAPON
	var eye: Vector3 = head.transform.origin
	# In front of the body at arm's length, beside the chest: no body place there.
	var air: Vector3 = eye + Vector3(0.35, -0.3, -0.55)
	var air_left: Vector3 = eye + Vector3(-0.35, -0.3, -0.55)
	for side in ["left", "right"]:
		check(not inventory._at_body_place(side, air) and not inventory._at_body_place(side, air_left), "The test's air points touch a body place")
		check(inventory._slot_near(air) < 0 and inventory._slot_near(air_left) < 0, "The test's air points are at a hip slot")
	var let_go := func(side: String, object_side: int, id: int, at: Vector3, source := "backpack") -> void:
		inventory.hands[side].merge({"state": "object", "side": object_side, "id": id, "source": source}, true)
		inventory._release(side, at)

	# 1. Both slots free: the right hand's object goes to the right hip, the left hand's to the left.
	inventory.holster = [{}, {}]
	let_go.call("right", ITEM, 13, air)
	check(inventory.hands.right.state == "empty", "Let go in the air, the right hand still holds the item")
	check(inventory.holster == [{}, {"side": ITEM, "id": 13}], "Item let go in the air (right hand, both free) not in the right slot: %s" % [inventory.holster])
	inventory.holster = [{}, {}]
	let_go.call("left", WEAPON, 1, air_left)
	check(inventory.holster == [{"side": WEAPON, "id": 1}, {}], "Weapon let go in the air (left hand, both free) not in the left slot: %s" % [inventory.holster])
	# 2. The hand's own side taken: the other free slot.
	inventory.holster = [{}, {"side": ITEM, "id": 14}]
	let_go.call("right", WEAPON, 0, air)
	check(inventory.holster == [{"side": WEAPON, "id": 0}, {"side": ITEM, "id": 14}], "Right side taken: weapon not in the free left slot: %s" % [inventory.holster])
	inventory.holster = [{"side": WEAPON, "id": 1}, {}]
	let_go.call("left", ITEM, 13, air_left)
	check(inventory.holster == [{"side": WEAPON, "id": 1}, {"side": ITEM, "id": 13}], "Left side taken: item not in the free right slot: %s" % [inventory.holster])
	# 3. Both slots taken: back to the backpack, both slots unchanged.
	var full := [{"side": WEAPON, "id": 1}, {"side": ITEM, "id": 14}]
	inventory.holster = full.duplicate(true)
	let_go.call("right", ITEM, 13, air)
	check(inventory.holster == full and inventory._slot_of(ITEM, 13) == -1, "Both slots taken: the item did not go back to the backpack: %s" % [inventory.holster])
	check(inventory.hands.right.state == "empty", "Both slots taken: the hand did not let go")
	let_go.call("left", WEAPON, 0, air_left)
	check(inventory.holster == full and inventory._slot_of(WEAPON, 0) == -1, "Both slots taken: the weapon did not go back to the backpack: %s" % [inventory.holster])
	# 4. A weapon let go in the air is put away (unequipped) while it hangs at the hip.
	inventory.holster = [{}, {}]
	inventory.take_requests()
	inventory.native_weapon = 2
	let_go.call("right", WEAPON, 2, air)
	check(inventory._slot_of(WEAPON, 2) == 1, "The drawn weapon let go in the air did not go to a slot")
	check(inventory.take_requests().weapon == -1, "The drawn weapon let go in the air was not put away")
	inventory.native_weapon = -1
	# The held item is switched off as before.
	inventory.holster = [{}, {}]
	inventory.native_item = 14
	let_go.call("left", ITEM, 14, air_left)
	check(inventory._slot_of(ITEM, 14) == 0 and inventory.take_requests().item == -1, "The item let go in the air was not switched off in its slot")
	inventory.native_item = -1
	# 5. At a hip slot: that slot, even when the other one is free (unchanged behaviour).
	inventory.holster = [{}, {}]
	let_go.call("right", ITEM, 13, inventory._hip(0))
	check(inventory.holster == [{"side": ITEM, "id": 13}, {}], "Let go at the left hip, the item went elsewhere: %s" % [inventory.holster])
	# 6. Taken from a slot and let go in the air: back to its own slot, not the other free one.
	inventory.holster = [{"side": ITEM, "id": 13}, {}]
	let_go.call("right", ITEM, 13, air, "hip")
	check(inventory.holster == [{"side": ITEM, "id": 13}, {}], "Taken from the left slot, let go in the air: not back in its slot: %s" % [inventory.holster])
	# 7. At the body's places: back to the backpack, both slots left free.
	var places := {
		"backpack (on the back)": eye + Vector3(0, -0.5, 0.25),
		"radar tablet": eye + Vector3(0, -0.1, 0.22),
		"face": eye + Vector3(0, 0, -0.1),
		"mouth": inventory.zone_point("mouth"),
		"chest": inventory.zone_point("chest"),
		"magazine pouch": inventory.zone_point("pouch"),
	}
	for place in places:
		var at: Vector3 = places[place]
		check(inventory._at_body_place("right", at), "%s is not a body place" % place)
		for object in [[ITEM, 13], [WEAPON, 1]]:
			inventory.holster = [{}, {}]
			let_go.call("right", object[0], object[1], at)
			check(inventory.holster == [{}, {}], "Let go at the %s, %s went to a slot: %s" % [place, "a weapon" if object[0] == WEAPON else "an item", inventory.holster])
			check(inventory.hands.right.state == "empty", "Let go at the %s, the hand still holds it" % place)
	# The open backpack screen the other hand holds: into the backpack.
	var panel_before: Transform3D = inventory.backpack.transform
	inventory.backpack.transform = Transform3D(Basis(), air)
	inventory.hands.left.state = "backpack"
	check(inventory._at_body_place("right", air), "The open backpack screen is not a body place")
	inventory.holster = [{}, {}]
	let_go.call("right", ITEM, 13, air)
	check(inventory.holster == [{}, {}], "Let go at the open backpack screen, the item went to a slot: %s" % [inventory.holster])
	# Only the other hand's screen counts: the hand holding the backpack is not "at" it.
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "backpack"
	check(not inventory._at_body_place("right", air), "The hand's own open backpack counted as a body place")
	inventory.hands.right.state = "empty"
	inventory.backpack.transform = panel_before
	# 8. Put away without a hand: a thrown grenade empties the hand, not into a slot.
	inventory.holster = [{}, {}]
	inventory.hands.right.merge({"state": "object", "side": WEAPON, "id": 2, "source": "backpack"}, true)
	inventory.empty_weapon_hand()
	check(inventory.hands.right.state == "empty" and inventory.holster == [{}, {}], "A thrown grenade went to a slot: %s" % [inventory.holster])
	# A weapon not allowed under water is put away into the backpack, not a slot.
	inventory.underwater = true
	inventory.hands.left.merge({"state": "object", "side": WEAPON, "id": 0, "source": "backpack"}, true)
	inventory._enforce_limits()
	check(inventory.hands.left.state == "empty" and inventory.holster == [{}, {}], "A weapon put away under water went to a slot: %s" % [inventory.holster])
	inventory.underwater = false
	# 9. The air point is relative to the body: turned around, the same arm-length reach works.
	inventory.holster = [{}, {}]
	var behind_eye: Vector3 = eye + Vector3(0.35, -0.3, 0.55)
	var turned: Vector3 = inventory.body_forward
	inventory.body_forward = Vector3.BACK
	check(not inventory._at_body_place("right", behind_eye), "Turned around, the air in front is a body place")
	let_go.call("left", ITEM, 13, behind_eye)
	check(inventory.holster == [{"side": ITEM, "id": 13}, {}], "Turned around, the item let go in the air did not go to a slot: %s" % [inventory.holster])
	inventory.body_forward = turned
	inventory.take_requests()
	inventory.holster = saved_holster
	for pair in [[inventory.hands.left, saved_left], [inventory.hands.right, saved_right]]:
		(pair[0] as Dictionary).clear()
		(pair[0] as Dictionary).merge(pair[1])
