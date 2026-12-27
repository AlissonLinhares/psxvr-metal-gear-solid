extends Node3D
## VR backpack screen: a hand-held panel with six item cards per page (3 x 2). Each card shows
## the game's own inventory icon (the same sprite the L2 / R1 menus draw), a lit, textured 3D
## thumbnail of our VR model swaying slowly with its front to the player, the name and the count / ammo, and an EQUIP tag
## on what is equipped. Header: title and page count; footer: page arrows, page dots and the
## controls. Sizes are metres in the panel frame (the owner scales the node by world scale).
## vr_inventory.gd owns the logic: which entries, hover, page turns and taking an item.

const VrGuns = preload("res://vr_guns.gd")
const PAGE_SIZE := 6
const WIDTH := 0.5
const HEIGHT := 0.36
const CARD := Vector2(0.148, 0.112)
const COLUMNS := [-0.158, 0.0, 0.158]
const ROWS := [0.052, -0.072]
const THUMB := 0.068
const ARROW_X := 0.222
const ARROW_Y := -0.152
const PAGE_SLIDE := 0.06
# The free hand is at the screen from 20 cm in front of it to 8 cm behind it and a little outside
# the panel: a grip there is the backpack's, never the face's or a guard's.
const REACH_FRONT := 0.2
const REACH_BACK := 0.08
# Item colliders: the thumbnail's own box, thin ones at least this thick (half sizes), touched by a
# hand this wide. The lit item's box grows a little, so a hand at its edge does not flicker.
const TOUCH_LEAST := Vector3.ONE * 0.025
const TOUCH_HAND := 0.02
const TOUCH_HOLD := 0.01
# Page arrows: the tip of the index finger turns the page where it goes in through the screen, this
# close to an arrow's middle (half sizes, a little past the arrow itself). It counts just in front of
# the plate, and only again once the finger has come back out this far.
const ARROW_TOUCH := Vector2(0.026, 0.022)
const ARROW_FRONT := 0.008
const ARROW_OUT := 0.015
# A longer jump than this in one frame is the tracking, not the finger.
const ARROW_JUMP := 0.25

# MGS-style palette: dark green-black plates, phosphor green lines and text, amber weapons.
const PLATE := Color(0.025, 0.04, 0.035)
const LINE := Color(0.3, 0.85, 0.5)
const TEXT := Color(0.6, 1.0, 0.7)
const DIM := Color(0.3, 0.5, 0.36)
const CARD_COLOR := Color(0.05, 0.09, 0.07)
const CARD_HOVER := Color(0.1, 0.2, 0.14)
const WEAPON_ACCENT := Color(1.0, 0.62, 0.22)
const ITEM_ACCENT := Color(0.35, 0.95, 0.55)
const EQUIP_COLOR := Color(1.0, 0.85, 0.3)
## The VR field manual's card (vr_manual.gd), apart from the game's items.
const MANUAL_ACCENT := Color("#c084fc")

# Game inventory sprite per id (menu/item.c gMenuItemRpkInfo, menu/weapon.c gMenuWeaponRpkInfo).
const ITEM_ICONS := [14, 30, 17, 17, 17, 15, 16, 19, 18, 25, 32, 31, 12, 22, 21, 21, 23, 27, 26, 20, 28, 24, 29, 13]
const WEAPON_ICONS := [1, 3, 5, 10, 9, 8, 7, 6, 11, 4]
const SOCOM_BARE_ICON := 2

## Models with a front (cover, label, screen, lenses...): the rotation, in degrees, that turns it
## to the player, by "side:id". Most are modelled facing forward (-Z, away from the player).
## The rest (guns, grenades, rope...) read best from the side and have no back to hide.
const FRONT := Vector3(0, 180, 0)
const FRONTS := {
	"0:0": FRONT, "0:1": Vector3(0, 135, 0), "0:5": FRONT, "0:6": FRONT, "0:7": FRONT, "0:8": FRONT,
	"0:2": Vector3.ZERO, "0:3": Vector3.ZERO, "0:4": Vector3.ZERO,  # Cardboard boxes: the letter is on the back.
	"0:9": FRONT, "0:10": FRONT, "0:12": FRONT, "0:13": FRONT, "0:14": FRONT, "0:16": FRONT, "0:17": FRONT,
	"0:18": FRONT, "0:20": FRONT, "0:22": FRONT,
	"1:5": FRONT,  # Claymore.
	"2:0": Vector3(90, 0, 0),  # The field manual lies flat, cover up.
}
const SWAY := 25.0
const TILT := 10.0

var layer := 1
## Optional font for the labels (default font when null: crisp at any size).
var font: Font
## The inventory artwork (inventory_art.gd: textures / offsets by sprite index) or null.
var art: RefCounted
var slots: Array = []
var title := Label3D.new()
var page_label := Label3D.new()
var hint := Label3D.new()
var arrows: Array = []
var dots: Array = []
var grid := Node3D.new()
var shown_page := -1
var slide := 0.0
# Which way the page is being turned (flash_arrow), 0 when it changed by itself.
var turning := 0
var _materials: Dictionary = {}
# Thumbnails already built, by "side:id": turning pages does not reload the models.
var _views: Dictionary = {}

func setup(view_layer: int) -> void:
	layer = view_layer
	_plate(self, Vector2(WIDTH, HEIGHT), Vector3(0, 0, -0.004), PLATE)
	_frame(self, Vector2(WIDTH, HEIGHT), Vector3.ZERO, 0.003, LINE)
	# Header: title, page count and a rule under them.
	_plate(self, Vector2(WIDTH - 0.02, 0.038), Vector3(0, 0.152, -0.002), Color(0.04, 0.08, 0.06))
	_label(title, "INVENTORY", Vector3(-WIDTH / 2 + 0.02, 0.152, 0.002), 0.0007, TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	_label(page_label, "1 / 1", Vector3(WIDTH / 2 - 0.02, 0.152, 0.002), 0.0005, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	_plate(self, Vector2(WIDTH - 0.02, 0.002), Vector3(0, 0.131, 0.0), LINE)
	add_child(grid)
	for index in PAGE_SIZE:
		slots.append(_build_card(index))
	# Footer: arrows (one blinks as its page turns), page dots and the controls.
	for direction in [-1, 1]:
		var arrow := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.03, 0.026, 0.004)
		prism.material = _material(LINE)
		arrow.mesh = prism
		arrow.layers = layer
		arrow.position = Vector3(ARROW_X * direction, ARROW_Y, 0.002)
		arrow.rotation.z = deg_to_rad(-90.0 * direction)
		add_child(arrow)
		arrows.append(arrow)
	_label(hint, "TOUCH ARROW OR TRIGGER+DRAG: PAGE     TOUCH+GRIP: TAKE", Vector3(0, ARROW_Y - 0.012, 0.002), 0.00042, DIM, HORIZONTAL_ALIGNMENT_CENTER)
	# Page dots between the arrows, under the hint.
	for index in 8:
		var dot := _plate(self, Vector2(0.008, 0.008), Vector3(0, ARROW_Y + 0.008, 0.002), DIM)
		dot.visible = false
		dots.append(dot)
	visible = false

func _build_card(index: int) -> Dictionary:
	var card := Node3D.new()
	card.position = Vector3(COLUMNS[index % 3], ROWS[index / 3], 0.0)
	grid.add_child(card)
	var background := _plate(card, CARD, Vector3.ZERO, CARD_COLOR)
	var frame := _frame(card, CARD, Vector3(0, 0, 0.001), 0.0015, DIM)
	# Category stripe on the left edge (amber weapons, green items).
	var stripe := _plate(card, Vector2(0.004, CARD.y - 0.01), Vector3(-CARD.x / 2 + 0.006, 0, 0.001), ITEM_ACCENT)
	var icon := Sprite3D.new()
	icon.pixel_size = 0.0014
	icon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	icon.shaded = false
	icon.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	icon.layers = layer
	icon.position = Vector3(-CARD.x / 2 + 0.012, CARD.y / 2 - 0.006, 0.002)
	icon.set_meta("corner", icon.position)
	card.add_child(icon)
	var name_label := Label3D.new()
	_label(name_label, "", Vector3(-CARD.x / 2 + 0.012, -CARD.y / 2 + 0.01, 0.003), 0.00045, TEXT, HORIZONTAL_ALIGNMENT_LEFT, card)
	var count := Label3D.new()
	_label(count, "", Vector3(CARD.x / 2 - 0.008, -CARD.y / 2 + 0.01, 0.003), 0.00045, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, card)
	var equip := Label3D.new()
	_label(equip, "EQUIPPED", Vector3(CARD.x / 2 - 0.008, CARD.y / 2 - 0.011, 0.003), 0.00036, EQUIP_COLOR, HORIZONTAL_ALIGNMENT_RIGHT, card)
	# The thumbnail sits in front of the card with its own small light (VR layer only), so the
	# textures read in the dark parts of the levels too.
	var holder := Node3D.new()
	holder.position = Vector3(0.008, 0.004, 0.036)
	card.add_child(holder)
	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 0.05, 0.12)
	light.omni_range = 0.25
	light.light_energy = 0.55
	light.light_cull_mask = layer
	light.shadow_enabled = false
	card.add_child(light)
	return {"node": card, "background": background, "frame": frame, "stripe": stripe, "icon": icon,
		"name": name_label, "count": count, "equip": equip, "holder": holder, "light": light,
		"view": null, "entry": {}, "hover": 0.0}

## Draws one page. entries: owned {side, id, quantity}; equipped: [item, weapon] ids;
## hover: card index whose item the other hand touches (-1 none); make_view(side, id) builds a model.
func show_page(entries: Array, page: int, pages: int, equipped: Array, hover: int, now: float, delta: float, make_view: Callable, names: Callable) -> void:
	if shown_page >= 0 and page != shown_page:
		# Cards slide in from the side the page came from.
		var forward := page > shown_page
		if shown_page == pages - 1 and page == 0: forward = true
		elif shown_page == 0 and page == pages - 1: forward = false
		# With two pages both ways lead to the other one: the arrow or the drag tells which it was.
		if turning != 0: forward = turning > 0
		slide = PAGE_SLIDE if forward else -PAGE_SLIDE
	turning = 0
	shown_page = page
	slide = move_toward(slide, 0.0, delta * 0.6)
	grid.position.x = slide
	page_label.text = "PAGE %d / %d" % [page + 1, pages]
	(arrows[0] as Node3D).visible = pages > 1
	(arrows[1] as Node3D).visible = pages > 1
	for index in dots.size():
		var dot: MeshInstance3D = dots[index]
		dot.visible = pages > 1 and index < pages
		dot.position.x = (index - (mini(pages, dots.size()) - 1) / 2.0) * 0.016
		dot.material_override = _material(TEXT if index == page else DIM.darkened(0.4))
	for index in PAGE_SIZE:
		var slot: Dictionary = slots[index]
		var at := page * PAGE_SIZE + index
		var entry: Dictionary = entries[at] if at < entries.size() else {}
		slot.entry = entry
		var filled := not entry.is_empty()
		var hovered := filled and index == hover
		slot.hover = move_toward(float(slot.hover), 1.0 if hovered else 0.0, delta * 8.0)
		var glow: float = slot.hover
		(slot.background as MeshInstance3D).material_override = _material(CARD_COLOR.lerp(CARD_HOVER, glow) if filled else PLATE)
		for line in (slot.frame as Node3D).get_children():
			(line as MeshInstance3D).material_override = _material(DIM.lerp(TEXT, glow) if filled else DIM.darkened(0.5))
		(slot.stripe as Node3D).visible = filled
		(slot.icon as Node3D).visible = false
		(slot.equip as Node3D).visible = false
		(slot.light as Node3D).visible = filled
		if not filled:
			(slot.name as Label3D).text = ""
			(slot.count as Label3D).text = ""
			_park(slot)
			continue
		var side: int = entry.side
		var id: int = entry.id
		(slot.stripe as MeshInstance3D).material_override = _material(WEAPON_ACCENT if side == 1 else MANUAL_ACCENT if side > 1 else ITEM_ACCENT)
		_set_icon(slot.icon, side, id, equipped)
		# VR-only objects (side 2, the field manual) are never the game's equipped one.
		(slot.equip as Node3D).visible = side < equipped.size() and equipped[side] == id
		(slot.name as Label3D).text = String(names.call(side, id))
		(slot.count as Label3D).text = count_text(side, id, int(entry.quantity))
		var key := VrGuns.view_key(side, id)
		if slot.view == null or (slot.view as Node3D).get_meta("key", "") != key:
			_park(slot)
			var view: Node3D = _views.get(key)
			if view == null:
				view = make_view.call(side, id)
				view.set_meta("key", key)
				fit(view, THUMB)
				view.set_meta("base_scale", view.scale.x)
				view.set_meta("touch_half", touch_half(view, "%d:%d" % [side, id]))
				view.set_meta("phase", float(index) * 0.9)
				_views[key] = view
			if view.get_parent() != null:
				for other in slots:
					if other.view == view: other.view = null
				view.get_parent().remove_child(view)
			(slot.holder as Node3D).add_child(view)
			slot.view = view
		var thumb: Node3D = slot.view
		thumb.scale = Vector3.ONE * float(thumb.get_meta("base_scale", 1.0)) * (1.0 + 0.18 * glow)
		var sway := sin(now * 0.9 + float(thumb.get_meta("phase", 0.0))) * deg_to_rad(SWAY)
		var front := "%d:%d" % [side, id]
		if FRONTS.has(front):
			# Front to the player, swaying gently, seen a little from above; hovered: it stops
			# square to the player, so it can be read. It never shows its back or its edge.
			thumb.quaternion = front_turn(FRONTS[front], sway * (1.0 - glow))
			continue
		# Resting: side view (models are long along z) swaying gently; hovered: it turns round.
		var spin: float = thumb.get_meta("spin", 0.0)
		spin = spin + delta * 2.2 if glow > 0.5 else move_toward(spin, roundf(spin / TAU) * TAU, delta * 3.0)
		thumb.set_meta("spin", spin)
		thumb.rotation = Vector3(deg_to_rad(-TILT), deg_to_rad(90.0) + sway + spin, 0)

## A thumbnail's rotation: its front turned to the player (FRONTS), then the sway and the tilt.
static func front_turn(degrees: Vector3, sway: float) -> Quaternion:
	var facing := Basis.from_euler(degrees * (PI / 180.0))
	return (Basis(Vector3.RIGHT, deg_to_rad(TILT)) * Basis(Vector3.UP, sway) * facing).get_rotation_quaternion()

## Takes a card's thumbnail off it; kept for later pages.
func _park(slot: Dictionary) -> void:
	if slot.view == null: return
	var view: Node3D = slot.view
	# Another card may have taken it already this frame.
	if view.get_parent() == slot.holder: (slot.holder as Node3D).remove_child(view)
	slot.view = null

func _exit_tree() -> void:
	for view in _views.values():
		if is_instance_valid(view) and (view as Node).get_parent() == null: (view as Node).free()

## Count shown on a card: ammo for weapons, number for consumables, level for the card key.
static func count_text(side: int, id: int, quantity: int) -> String:
	if side == 1: return "%d" % quantity if quantity > 0 else ""
	if id == 17: return "LV.%d" % quantity
	if id in [13, 14, 15, 9] or quantity > 1: return "x%d" % quantity
	return ""

## Game icon sprite index for an entry (the SOCOM without suppressor has its own sprite).
static func icon_index(side: int, id: int, suppressed: bool) -> int:
	if side > 1: return -1  # VR-only objects have no game sprite
	if side == 1:
		if id == 10: id = 1  # The FA-MAS beside the MP5 SD (vr_guns.gd FAMAS).
		if id == 0 and not suppressed: return SOCOM_BARE_ICON
		return WEAPON_ICONS[id] if id >= 0 and id < WEAPON_ICONS.size() else -1
	return ITEM_ICONS[id] if id >= 0 and id < ITEM_ICONS.size() else -1

func _set_icon(icon: Sprite3D, side: int, id: int, _equipped: Array) -> void:
	if art == null: return
	var index := icon_index(side, id, VrGuns.suppressed)
	var textures: Dictionary = art.get("textures") if art.get("textures") is Dictionary else {}
	if not textures.has(index): return
	var texture: Texture2D = textures[index]
	icon.texture = texture
	# Hang the (centred) sprite from the card's top-left corner.
	var corner: Vector3 = icon.get_meta("corner")
	icon.position = corner + Vector3(texture.get_width(), -texture.get_height(), 0) * (icon.pixel_size / 2.0)
	icon.visible = true

## Half size of a fitted thumbnail's collider in the card's frame, as it rests there.
static func touch_half(view: Node3D, key: String) -> Vector3:
	var resting := Basis(front_turn(FRONTS[key], 0.0)) if FRONTS.has(key) else Basis.from_euler(Vector3(deg_to_rad(-TILT), PI / 2, 0))
	var turned: AABB = Transform3D(resting, Vector3.ZERO) * AABB(Vector3.ZERO, view.get_meta("size", Vector3.ONE * THUMB))
	# A model standing diagonally (the scope) has a box wider than itself: cut to its length.
	return (turned.size / 2.0).clamp(TOUCH_LEAST, Vector3.ONE * THUMB / 2.0)

## The item box of a card in the panel frame.
func item_box(index: int) -> AABB:
	var slot: Dictionary = slots[index]
	var half: Vector3 = (slot.view as Node3D).get_meta("touch_half") if slot.view != null else Vector3.ONE * THUMB / 2.0
	return AABB(grid.position + (slot.node as Node3D).position + (slot.holder as Node3D).position - half, half * 2.0)

## Card whose item the hand touches, or -1. The hand goes from its fingertips to its palm (panel
## frame, metres), so fingers pushed through an item still touch it; of two items, the one nearer
## the fingertips. `lit`: the card lit now.
func touched(tips: Vector3, palm: Vector3, lit := -1) -> int:
	var best := -1
	var nearest := INF
	for index in PAGE_SIZE:
		if (slots[index].entry as Dictionary).is_empty(): continue
		var box := item_box(index).grow(TOUCH_HAND + (TOUCH_HOLD if index == lit else 0.0))
		var contact: Variant = tips if box.has_point(tips) else box.intersects_segment(tips, palm)
		if contact == null: continue
		var distance := tips.distance_to(contact)
		if distance < nearest:
			best = index
			nearest = distance
	return best

## The free hand is at the screen (panel frame, metres).
static func near(local: Vector3) -> bool:
	return local.z < REACH_FRONT and local.z > -REACH_BACK and absf(local.x) < WIDTH / 2 + 0.06 and absf(local.y) < HEIGHT / 2 + 0.06

## The page arrow a fingertip goes in through on its way between two points (panel frame, metres):
## 1 the right one, -1 the left one, 0 none.
func arrow_between(from: Vector3, to: Vector3) -> int:
	if from.z <= ARROW_FRONT or to.z > ARROW_FRONT or from.distance_to(to) > ARROW_JUMP: return 0
	var through := from.lerp(to, (from.z - ARROW_FRONT) / (from.z - to.z))
	for direction in [-1, 1]:
		var arrow: Node3D = arrows[0 if direction < 0 else 1]
		if arrow.visible and absf(through.x - arrow.position.x) < ARROW_TOUCH.x and absf(through.y - arrow.position.y) < ARROW_TOUCH.y: return direction
	return 0

func flash_arrow(direction: int) -> void:
	turning = direction
	var arrow: Node3D = arrows[0 if direction < 0 else 1]
	arrow.scale = Vector3.ONE * 1.4
	create_tween().tween_property(arrow, "scale", Vector3.ONE, 0.15)

static func fit(view: Node3D, size: float) -> void:
	var box := AABB()
	var first := true
	for mesh in view.find_children("*", "MeshInstance3D", true, false):
		var chain := Transform3D.IDENTITY
		var current: Node = mesh
		while current != null and current != view:
			chain = (current as Node3D).transform * chain
			current = current.get_parent()
		var aabb: AABB = chain * (mesh as MeshInstance3D).get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	if first: return
	var longest := box.get_longest_axis_size()
	var factor := size / longest if longest > 0.0 else 1.0
	view.scale = Vector3.ONE * factor
	view.set_meta("size", box.size * factor)
	# Centre the model on the holder so it turns in place.
	for child in view.get_children():
		if child is Node3D: (child as Node3D).position -= box.get_center()

## ---------------------------------------------------------------- building blocks

func _material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if _materials.has(key): return _materials[key]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	_materials[key] = material
	return material

func _plate(parent: Node3D, size: Vector2, at: Vector3, color: Color) -> MeshInstance3D:
	var plate := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	plate.mesh = quad
	plate.material_override = _material(color)
	plate.layers = layer
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.position = at
	parent.add_child(plate)
	return plate

func _frame(parent: Node3D, size: Vector2, at: Vector3, thickness: float, color: Color) -> Node3D:
	var frame := Node3D.new()
	frame.position = at
	parent.add_child(frame)
	for edge in [[Vector2(size.x, thickness), Vector3(0, size.y / 2, 0)], [Vector2(size.x, thickness), Vector3(0, -size.y / 2, 0)],
			[Vector2(thickness, size.y), Vector3(-size.x / 2, 0, 0)], [Vector2(thickness, size.y), Vector3(size.x / 2, 0, 0)]]:
		_plate(frame, edge[0], edge[1], color)
	return frame

func _label(label: Label3D, text: String, at: Vector3, pixel: float, color: Color, align: HorizontalAlignment, parent: Node3D = null) -> void:
	label.text = text
	label.pixel_size = pixel
	label.font_size = 32
	label.outline_size = 0
	label.modulate = color
	label.horizontal_alignment = align
	label.position = at
	label.layers = layer
	label.shaded = false
	label.double_sided = false
	if font != null: label.font = font
	(parent if parent != null else self).add_child(label)
