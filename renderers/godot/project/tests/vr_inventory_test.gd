extends SceneTree
## VR body inventory (vr_inventory.gd): grabbing/choking/throwing, holster priority over the
## backpack, backpack entries for the hand that holds the backpack, model fitting.

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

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
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	# Shaking a held guard: 3-4 swings must give about ten Square presses.
	var hand: Dictionary = inventory.hands.right
	hand.state = "grab"
	hand.grab_since = 0.0
	hand.velocity = Vector3.ZERO
	var presses := 0
	var last := 0
	var now := 0.2
	for frame in 180:
		now += 1.0 / 90.0
		# Four swings in 0.66 s, then hold still while the queued taps play out.
		hand.velocity = Vector3(1.8 if int(frame / 12) % 2 == 0 else -1.8, 0, 0) if frame < 60 else Vector3.ZERO
		var square: int = inventory._update_grab("right", hand, now) & (1 << 7)
		if square and not last: presses += 1
		last = square
	check(presses >= 9, "Four swings gave only %d Square presses" % presses)
	hand.swing_at = now - 0.1
	check(inventory._end_grab("right", hand, now) == (1 << 20), "Letting go right after a swing did not throw")
	hand.state = "grab"
	hand.swing_at = now - 2.0
	check(inventory._end_grab("right", hand, now) == 0, "Letting go without a swing threw")
	# Reaching for a guard: his shoulder at arm's length grabs, empty air beside or above him does not.
	inventory.targets = [Vector3(0, 1.0, -1.0)]
	hand.state = "empty"
	inventory._reach_grab("right", Vector3(0.1, 1.55, -0.5), now)
	check(hand.state == "grab", "A hand on the guard's shoulder did not grab him")
	hand.state = "empty"
	inventory._reach_grab("right", Vector3(0, 1.0, -0.3), now)
	check(hand.state == "empty", "A hand 0.7 m from the guard grabbed him")
	inventory._reach_grab("right", Vector3(0, 2.2, -1.0), now)
	check(hand.state == "empty", "A hand above the guard's head grabbed him")
	inventory.targets = []
	hand.state = "empty"
	# A hand at the right hip takes the holstered weapon, never the backpack.
	inventory.holster[1] = 1
	var hip: Vector3 = inventory._hip(1)
	inventory._grab("right", hip, "", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.id == 1, "Hip holster lost to the backpack")
	inventory.hands.right.state = "empty"
	# Backpack in the right hand: a weapon picked with the left goes to the right holster.
	inventory.holster[1] = -1
	inventory.hands.right.state = "backpack"
	var slot: Dictionary = inventory.backpack.slots[0]
	slot.entry = {"side": 1, "id": 0, "quantity": 12}
	inventory._grab("left", (slot.node as Node3D).position, "right", now)
	check(inventory.weapon_hand() == "left" and inventory.hands.left.id == 0, "Left hand could not take a weapon from the backpack")
	# One weapon at a time: the next one goes to the holster.
	inventory.hands.left.state = "backpack"
	inventory.hands.right.state = "object"
	inventory.hands.right.side = 1
	inventory.hands.right.id = 0
	slot.entry = {"side": 1, "id": 1, "quantity": 12}
	inventory._grab("right", (slot.node as Node3D).position, "left", now)
	check(inventory.holster[1] == 1 and inventory.hands.right.id == 0, "Second weapon did not go to the holster")
	# Items in the right hand, weapons from the hip with the left.
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	inventory.holster[0] = 13
	inventory._grab("right", inventory._hip(0), "", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.side == 0, "Right hand could not take the holstered item")
	inventory._grab("left", inventory._hip(1), "", now)
	check(inventory.weapon_hand() == "left" and inventory.holding_weapon(), "Left hand could not take the holstered weapon")
	inventory.hands.left.state = "empty"
	inventory.hands.right.state = "empty"
	inventory.holster = [-1, -1]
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
	check(inventory._on_head(inventory._face()) and inventory._on_head(head.position + Vector3(0, 0.18, 0)), "Head not recognised")
	check(not inventory._on_head(head.position + Vector3(0, 0, 0.2)) and not inventory._on_head(head.position + Vector3(0, -0.4, -0.3)), "Head zone too large")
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
		# Trigger tap on the right arrow: next page.
		left.position = Vector3(inventory.backpack.ARROW_X, inventory.backpack.ARROW_Y, 0.02)
		inventory.hands.left.trigger = true
		inventory._update_backpack("right", now + turn * 0.02 + 0.01)
		inventory.hands.left.trigger = false
		inventory._update_backpack("right", now + turn * 0.02 + 0.015)
		left.position = Vector3(5, 5, 5)
	check(inventory.page == 0, "Six arrow taps over six pages did not come back to page 1 (page %d)" % inventory.page)
	# Swipe left with the trigger held: next page.
	left.position = Vector3(0.05, 0, 0.03)
	inventory.hands.left.trigger = true
	inventory._update_backpack("right", now + 1.0)
	left.position = Vector3(-0.06, 0, 0.03)
	inventory._update_backpack("right", now + 1.02)
	check(inventory.page == 1, "Swiping left did not turn to the next page")
	inventory.hands.left.trigger = false
	inventory._update_backpack("right", now + 1.03)
	# Hovering a card lights it.
	left.position = (inventory.backpack.slots[2].node as Node3D).position + Vector3(0, 0, 0.03)
	inventory._update_backpack("right", now + 1.1)
	check(inventory.hover_card == 2, "Hovered card not detected")
	check(inventory.backpack.cursor.visible, "No cursor on the screen under the hand")
	# Generous contact: 15 cm in front of the screen and just outside a card still hovers it.
	left.position = (inventory.backpack.slots[0].node as Node3D).position + Vector3(-0.085, 0.07, 0.15)
	inventory._update_backpack("right", now + 1.15)
	check(inventory.hover_card == 0, "Card not hovered from 15 cm / just outside its edge")
	# Trigger tap anywhere on the left third: previous page.
	var before: int = inventory.page
	left.position = Vector3(-0.15, 0.05, 0.1)
	inventory.hands.left.trigger = true
	inventory._update_backpack("right", now + 1.2)
	inventory.hands.left.trigger = false
	inventory._update_backpack("right", now + 1.25)
	check(inventory.page == posmod(before - 1, 6), "Trigger tap on the left third did not go back a page")
	left.position = Vector3(2, 2, 2)
	inventory._update_backpack("right", now + 1.3)
	check(not inventory.backpack.cursor.visible, "Cursor shown with the hand away from the screen")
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
	origin.free()
	print("MGS_VR_INVENTORY_TEST failures=%d" % failures)
	quit(1 if failures else 0)
