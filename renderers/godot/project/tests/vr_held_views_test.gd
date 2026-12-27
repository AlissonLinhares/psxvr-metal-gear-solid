extends SceneTree
## Everything a hand can hold shows at its real size, in that hand: every item (in either
## hand, taken from the backpack or a hip slot, at more than one world scale) and every
## weapon (guns through vr_firearm.gd, ordnance through vr_ordnance.gd, and their hip views).
## Guards against regressions such as an invisible Nikita or a pencil-sized mine detector.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrHand = preload("res://vr_hand.gd")
const VrItems = preload("res://vr_items.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## Longest side of the visible meshes under `node`, measured in the node's own frame and
## scaled to global metres (a rotated box would read larger in global axes). 0 when nothing
## shows. `only` limits it to one child (a gun's model, not its laser beam).
static func _visible_size(node: Node3D, only: Node3D = null) -> float:
	var box := AABB()
	var first := true
	var top := only if only != null else node
	for mesh in top.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		if not instance.is_visible_in_tree() or instance.mesh == null: continue
		var aabb: AABB = (node.global_transform.affine_inverse() * instance.global_transform) * instance.get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	if first: return 0.0
	return box.get_longest_axis_size() * node.global_transform.basis.get_scale().x

## Longest side of a fresh model of the object at scale 1 (its real size).
func _real_size(inventory, object_side: int, id: int) -> float:
	var view: Node3D = inventory._make_view(object_side, id)
	root.add_child(view)
	var size := _visible_size(view)
	view.free()
	return size

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	left.position = Vector3(-0.25, 1.1, -0.3)
	right.position = Vector3(0.25, 1.1, -0.3)
	for node in [head, left, right]: origin.add_child(node)
	# Gloves as vr_rig.gd builds them.
	var left_glove := VrHand.new()
	var right_glove := VrHand.new()
	for pair in [[left, left_glove, "left"], [right, right_glove, "right"]]:
		var error: String = pair[1].load_hand(pair[2], 1 << 16)
		check(error.is_empty(), "Glove %s did not load: %s" % [pair[2], error])
		pair[0].add_child(pair[1])
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	inventory.set_palms(left_glove.palm_in_controller, right_glove.palm_in_controller)
	inventory.set_gloves(left_glove, right_glove)
	var controllers := {"left": left, "right": right}

	# Items: every one with a VR model, either hand, from the backpack or a hip slot, at world
	# scales 1 and 0.6 (a tall player / big world) and 1.4.
	var item_ids: Array = []
	for id in inventory.ITEM_NAMES.size():
		if VrItems.has_model(id): item_ids.append(id)
	check(item_ids.size() >= 15, "Too few item models found (%d)" % item_ids.size())
	for scale in [1.0, 0.6, 1.4]:
		inventory.world_scale = scale
		# As vr_rig.gd: the gloves scale with everything else.
		for glove in [left_glove, right_glove]: glove.set_world_scale(scale)
		for id in item_ids:
			var real: float = _real_size(inventory, inventory.ITEM, id)
			check(real > 0.01, "%s model is empty or tiny (%f m)" % [inventory._name(0, id), real])
			for side in ["left", "right"]:
				for source in ["backpack", "hip"]:
					inventory.hands[side].state = "empty"
					inventory._place_hand_view(side)
					inventory._hold(side, inventory.ITEM, id, source)
					inventory._place_hand_view(side)
					var view: Node3D = inventory.hand_views[side]
					var label := "%s in the %s hand (from the %s, world scale %.1f)" % [inventory._name(0, id), side, source, scale]
					check(view != null and view.is_inside_tree() and view.is_visible_in_tree(), label + " is not shown")
					if view == null: continue
					var size := _visible_size(view)
					check(absf(size / maxf(real * scale, 1e-4) - 1.0) < 0.25, "%s is %.3f m, should be about %.3f m" % [label, size, real * scale])
					# Held in that hand: the object's middle within its own size of the controller.
					var middle: Vector3 = view.global_transform * inventory._bounds(view).get_center()
					var reach: float = middle.distance_to((controllers[side] as Node3D).global_transform.origin)
					check(reach < (real * 0.75 + 0.15) * scale, "%s sits %.2f m from the controller" % [label, reach])
					if id == inventory.MINE_DETECTOR:
						# Its display bars (lit by a mine) do not change its size.
						inventory._update_detector_meter(side, 0.6)
						check(absf(_visible_size(view) - size) < 0.01 * scale, label + " changed size with its display lit")
					inventory.hands[side].state = "empty"
					inventory._place_hand_view(side)
	inventory.world_scale = 1.0
	for glove in [left_glove, right_glove]: glove.set_world_scale(1.0)

	# The real flow: one hand holds the open backpack, the other takes the entry from its card
	# (Nikita, the mine detector and every other item / weapon owned).
	for entry_side in [inventory.WEAPON, inventory.ITEM]:
		var names: Array = inventory.WEAPON_NAMES if entry_side == inventory.WEAPON else inventory.ITEM_NAMES
		for id in names.size():
			if entry_side == inventory.ITEM and not VrItems.has_model(id): continue
			if entry_side == inventory.WEAPON and not (VrGuns.has_model(id) or VrOrdnance.has_model(id)): continue
			for taker in ["right", "left"]:
				var holder := "left" if taker == "right" else "right"
				inventory.hands[taker].state = "empty"
				inventory.hands[holder].state = "backpack"
				inventory.native_weapon = -1
				inventory.native_item = -1
				inventory.take_requests()
				var slot = inventory.backpack.slots[0]
				slot.entry = {"side": entry_side, "id": id, "quantity": 1}
				inventory._grab(taker, (slot.node as Node3D).position, holder, 0.0)
				var label := "%s taken from the backpack by the %s hand" % [inventory._name(entry_side, id), taker]
				var held: Dictionary = inventory.hands[taker]
				check(held.state == "object" and int(held.side) == entry_side and int(held.id) == id, label + " is not in that hand")
				if entry_side == inventory.WEAPON and id == VrGuns.M60:
					# The M60 is never the game's weapon: VR fires it as the second gun (vr_m60_test.gd).
					check(int(inventory.take_requests().weapon) == inventory.KEEP and inventory.second_hand() == taker, label + " is not fired as the second gun")
				elif entry_side == inventory.WEAPON:
					check(int(inventory.take_requests().weapon) == id, label + " was not equipped")
				else:
					inventory._place_hand_view(taker)
					var view: Node3D = inventory.hand_views[taker]
					var real: float = _real_size(inventory, entry_side, id)
					check(view != null and absf(_visible_size(view) / maxf(real, 1e-4) - 1.0) < 0.25, label + " does not show at its real size")
				inventory.hands[taker].state = "empty"
				inventory.hands[holder].state = "empty"
				inventory._place_hand_view(taker)

	# A weapon the game has not drawn (Nikita under chaff, a scripted ban): the hand still shows
	# it at its real size, asks the game again, and hides it once the game draws the real one.
	for taker in ["right", "left"]:
		inventory.native_weapon = -1
		inventory.hands[taker].state = "empty"
		inventory._hold(taker, inventory.WEAPON, 3, "backpack")
		inventory.take_requests()
		inventory.shot_clock = inventory.weapon_asked_at + 1.0
		inventory._keep_asking_weapon(taker, inventory.hands[taker], inventory.shot_clock)
		check(int(inventory.take_requests().weapon) == 3, "The undrawn Nikita was not asked for again (%s hand)" % taker)
		inventory._place_hand_view(taker)
		var view: Node3D = inventory.hand_views[taker]
		var real: float = _real_size(inventory, inventory.WEAPON, 3)
		check(view != null and view.is_visible_in_tree() and absf(_visible_size(view) / real - 1.0) < 0.25, "The undrawn Nikita is invisible in the %s hand" % taker)
		var static_screen := view.find_child("NoSignal", true, false) as MeshInstance3D if view != null else null
		check(static_screen != null and static_screen.is_visible_in_tree(), "The undrawn Nikita's monitor shows no static (%s hand)" % taker)
		if static_screen != null:
			var on_monitor: float = (view.global_transform.affine_inverse() * static_screen.global_transform.origin).distance_to(Vector3(-0.149, 0.15, 0.059))
			check(on_monitor < 0.01, "The static is not on the Nikita's monitor (%.3f m off)" % on_monitor)
		inventory.native_weapon = 3
		inventory._place_hand_view(taker)
		check(inventory.hand_views[taker] == null, "The Nikita shows twice once the game draws it (%s hand)" % taker)
		inventory.native_weapon = -1
		inventory.hands[taker].state = "empty"
		inventory._place_hand_view(taker)
	inventory.shot_clock = 0.0

	# Something worn at the face (gas mask) while the backpack is held open in front of it: a grip
	# on a card takes the card, not the mask.
	inventory.worn = {7: true}
	inventory.native_item = 7
	for taker in ["right", "left"]:
		var holder := "left" if taker == "right" else "right"
		inventory.hands[holder].state = "backpack"
		inventory.hands[taker].state = "empty"
		inventory._place_static(0.0)
		var slot = inventory.backpack.slots[0]
		slot.entry = {"side": inventory.WEAPON, "id": 3, "quantity": 16}
		var card: Vector3 = inventory.backpack.transform * (slot.node as Node3D).position
		check(inventory._on_open_backpack(taker, card, holder), "The %s hand on the open backpack is not seen there" % taker)
		check(not inventory._on_open_backpack(taker, card, ""), "A closed backpack still wins over the face")
		inventory.hands[holder].state = "empty"
	inventory.worn = {}
	inventory.native_item = -1

	# Hip slots: the mine detector shows only its control box with the bar display, at real
	# size, inside the slot; the rest of it is cut away (the metre-long pole was too big there),
	# while the one in the hand stays whole.
	for index in 2:
		var detector: Node3D = inventory._make_view(inventory.ITEM, inventory.MINE_DETECTOR)
		root.add_child(detector)
		var pose: Transform3D = inventory._slot_pose(detector, inventory.ITEM, inventory.MINE_DETECTOR, index)
		var shown: AABB = pose * inventory.DETECTOR_BOX
		var limit: Vector3 = inventory.SLOT_SIZE / 2.0 + Vector3.ONE * 0.01
		check((absf(shown.position.x) <= limit.x and absf(shown.end.x) <= limit.x
			and absf(shown.position.y) <= limit.y and absf(shown.end.y) <= limit.y and absf(shown.position.z) <= limit.z and absf(shown.end.z) <= limit.z),
			"The mine detector's box does not fit its hip slot (%s)" % shown)
		check(absf(pose.basis.get_scale().x - 1.0) < 0.01, "The mine detector's box is not at real size in its slot")
		var display_out: Vector3 = pose.basis * Vector3.UP
		check(display_out.x * (-1.0 if index == 0 else 1.0) > 0.9, "The detector display on the %s hip does not face out" % ("left" if index == 0 else "right"))
		var cut := 0
		for mesh in detector.find_children("*", "MeshInstance3D", true, false):
			var material := (mesh as MeshInstance3D).material_override as ShaderMaterial
			if material == null: continue
			cut += 1
			var box := AABB(material.get_shader_parameter("box_min"), material.get_shader_parameter("box_max") - material.get_shader_parameter("box_min"))
			check(box.size.length() < 0.2, "The detector slot view shows more than its control box (%s)" % box)
			check(material.get_shader_parameter("albedo_texture") != null, "The detector box lost its texture")
		check(cut > 0, "The whole mine detector shows in the hip slot")
		detector.free()
	var whole: Node3D = inventory._make_view(inventory.ITEM, inventory.MINE_DETECTOR)
	for mesh in whole.find_children("*", "MeshInstance3D", true, false):
		check(not ((mesh as MeshInstance3D).material_override is ShaderMaterial), "The detector in the hand is cut down to its box")
	whole.free()

	# Flat things lie along the leg (slot x is across the leg): the ration, the claymore on
	# either hip, the cards and the cigs.
	var flat := [[inventory.ITEM, inventory.RATION], [inventory.ITEM, inventory.CIGS], [inventory.ITEM, 17],
		[inventory.WEAPON, inventory.CLAYMORE]]
	for pair in flat:
		for index in 2:
			var thing: Node3D = inventory._make_view(pair[0], pair[1])
			root.add_child(thing)
			var posed: AABB = inventory._slot_pose(thing, pair[0], pair[1], index) * inventory._bounds(thing)
			check(posed.size.x < posed.size.z, "%s sticks out of the %s hip instead of lying along the leg (%s)" %
				[inventory._name(pair[0], pair[1]), "left" if index == 0 else "right", posed.size])
			if pair[1] == inventory.CLAYMORE and pair[0] == inventory.WEAPON:
				var front: Vector3 = (inventory._slot_pose(thing, pair[0], pair[1], index).basis * Vector3.FORWARD).normalized()
				check(front.x * (-1.0 if index == 0 else 1.0) > 0.9, "The claymore on the %s hip faces the leg" % ("left" if index == 0 else "right"))
				check(absf(posed.get_center().length()) < 0.01, "The claymore is not centred in its slot")
			thing.free()

	# Hip slot views of every weapon: shown, at real size.
	for id in inventory.WEAPON_NAMES.size():
		if not (VrGuns.has_model(id) or VrOrdnance.has_model(id)): continue
		var real: float = _real_size(inventory, inventory.WEAPON, id)
		check(real > 0.05, "%s model is empty or tiny (%f m)" % [inventory._name(1, id), real])

	# Guns in the hand (vr_firearm.gd): every gun, either hand, at two world scales.
	var firearm = load("res://vr_firearm.gd").new()
	origin.add_child(firearm)
	firearm.setup(1 << 16, head, left, right, left_glove, right_glove)
	for scale in [1.0, 0.6]:
		firearm.world_scale = scale
		for id in inventory.WEAPON_NAMES.size():
			if not VrGuns.has_model(id): continue
			var real: float = _real_size(inventory, inventory.WEAPON, id)
			for side in ["right", "left"]:
				var label := "%s in the %s hand (world scale %.1f)" % [inventory._name(1, id), side, scale]
				firearm.set_native(-1, 0, 0, 0)
				firearm.set_main(side)
				firearm.set_native(id, 5, 5, 10)
				firearm._build_gun()
				check(firearm.gun != null, label + " was not built")
				if firearm.gun == null: continue
				for frame in 30: firearm._place_gun(1.0 / 90.0)
				var size := _visible_size(firearm.gun, firearm.parts.model)
				check(size > 0.0 and firearm.gun.is_visible_in_tree(), label + " is invisible")
				check(absf(size / maxf(real * scale, 1e-4) - 1.0) < 0.35, "%s is %.3f m, should be about %.3f m" % [label, size, real * scale])
				var hand: Vector3 = (controllers[side] as Node3D).global_transform.origin
				var nearest := INF
				for mesh in firearm.gun.find_children("*", "MeshInstance3D", true, false):
					nearest = minf(nearest, ((mesh as MeshInstance3D).global_transform * (mesh as MeshInstance3D).get_aabb()).get_center().distance_to(hand))
				check(nearest < 0.6, "%s is %.2f m away from the hand" % [label, nearest])
		firearm.set_native(-1, 0, 0, 0)
	print("MGS_VR_HELD_VIEWS_TEST mine_detector=%.3f m nikita=%.3f m" % [_real_size(inventory, inventory.ITEM, inventory.MINE_DETECTOR), _real_size(inventory, inventory.WEAPON, 3)])
	print("MGS_VR_HELD_VIEWS_TEST failures=%d" % failures)
	Cleanup.release(self)
	quit(1 if failures > 0 else 0)
