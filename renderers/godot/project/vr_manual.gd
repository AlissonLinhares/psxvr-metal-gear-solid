extends Node3D
## VR field manual: a magazine with the VR controls, a VR-only object (never in the game's own
## inventory). Model: assets/vr_models/blender/items/manual.py (vr_item_manual.glb); pages:
## vr_models/items/manual_pages/manual_page_NN.png (00 cover, 02..21 inside, 22 back cover).
## vr_inventory.gd owns the hands: it holds the magazine like an item (side SIDE, id ID) and asks
## this node for the pose, the pickup at the docks and the page turns.
##
##  - At the start of the docks (stage s00a), while the player does not have it, it lies at waist
##    height in front of Snake, blinking, with an arrow and "Press GRIP to pick up". GRIP takes it.
##  - The holding hand has one editable pose per hand (vr_grips.json item/manual "closed" /
##    "closed_right", grip editor "Segurando"), the same whatever the magazine does.
##  - The other hand turns the pages without being held by them: GRIP anywhere on the magazine
##    (editor region "page", the size of the magazine over the right page; the left page is its
##    mirror) starts a turn. On the right page the sheet goes left (the next page, or the cover
##    opens), on the left page it goes right (the page before; before 02 it closes). While GRIP
##    is held the hand closes in a pinch (editor pose "pinch") and the sheet follows the pinch round
##    the spine; the hand itself stays free.
##    held. Let go past halfway, the turn finishes; else the page falls back.
##
## Model frame (Godot, metres): closed and face up (+Y = cover), spine along Z at x = 0, pages
## towards +X, origin in the middle of the spine. "Front" (cover + front half of the pages) and
## "Leaf" (one loose page) turn about their hinge, local Z: 0 deg lying on the right, 180 deg on
## the left.

const VrItems = preload("res://vr_items.gd")
const VrGrips = preload("res://vr_grips.gd")

## The inventory's object side for VR-only objects (the game's are ITEM 0 and WEAPON 1).
const SIDE := 2
const ID := 0
const NAME := "FIELD MANUAL"
const KEY := "item/manual"
## The editor region where the turning hand takes a sheet (the right page; the left is its mirror).
const REGION := "page"
const MODEL := "manual"
const SPAWN_STAGE := "s00a"
## Where it lies at the docks: torso frame (real metres, x right, -z forward) at this share of
## the eye height (the waist).
const SPAWN_OFFSET := Vector3(-0.1, 0.0, -0.45)
const SPAWN_HEIGHT := 0.55
## GRIP this close (real metres) to the lying magazine's centre picks it up.
const PICK_REACH := 0.22
const HINT_PURPLE := Color("#c084fc")
const PAGES := "res://vr_models/items/manual_pages/manual_page_%02d.png"
const COVER := 0
const BACK := 22
const LAST_SPREAD := 10
## Page turn speed once let go (degrees per second) and how fast the page follows the hand.
const SETTLE_SPEED := 540.0
const FOLLOW_SPEED := 900.0
const TEXTURE_CACHE := 12
const SURFACES := ["CoverArt", "BackArt", "PageLeft", "PageRight", "LeafFront", "LeafBack"]

var layer := 1
## The player has picked it up (it is in the backpack, a hip slot or a hand).
var owned := false
## 0 closed; 1..LAST_SPREAD open on pages 2k | 2k+1.
var spread := 0
## The page being turned: {} when none, else part ("Front" / "Leaf"), from (start angle),
## angle (now), held (the turning hand still holds it), target (settling angle once let go).
var turn: Dictionary = {}

var _items := VrItems.new()
var _textures: Dictionary = {}
var _texture_order: Array = []
# Models (weak) made before the cover images loaded: they get them on arrival (backpack thumbnail).
var _waiting: Array = []
var _loading: Dictionary = {}
var _materials: Dictionary = {}
var _blank: StandardMaterial3D
## The lying magazine at the docks (global frame), its hint and where it lies.
var pickup: Node3D
var _pickup_model: Node3D
var _glow := StandardMaterial3D.new()
var _hint: Node3D
var _arrow: MeshInstance3D
var spawned_stage := ""
## Where it lies at the docks, in native world units + yaw (radians about up): beside the duct
## Snake crawls into, as Alisson placed it in the headset (2026-12-19, yaw 41.1 deg).
const SPOT_NATIVE := {"x": -7849.0, "y": 0.0, "z": -1139.0, "yaw": 0.717331}
var spot: Dictionary = SPOT_NATIVE

## Native world units -> Godot renderer space (vr_rig.gd NATIVE_TO_GODOT).
const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)

## The lying magazine's global transform for `at` (SPOT_NATIVE: native units + yaw) in the scene
## `scene_xform` (scene_view's global transform), with the cover (model +Y) up in the player's
## world `up` (the XROrigin's +Y). In the game the rig flips the VR world upside down when the
## native camera's up is Godot -Y (vr_rig.gd _update_up), so the model's +Y in the scene frame
## points at the floor there: then it is turned over about its own Z (the top edge keeps its
## direction, the cover comes up readable and the hint above it).
static func spot_transform(at: Dictionary, scene_xform: Transform3D, up: Vector3) -> Transform3D:
	var native := Vector3(float(at.x), float(at.y), float(at.z))
	var world_up := up.normalized() if up.length_squared() > 1e-8 else Vector3.UP
	var lying := Basis(scene_xform.basis.y.normalized(), float(at.yaw)) * scene_xform.basis.orthonormalized()
	# Turned over about its own Z (Alisson 2026-12-20: the top edge keeps pointing where it did, so
	# the cover text faces the player, not upside down).
	if lying.y.dot(world_up) < 0.0: lying = lying * Basis(Vector3.BACK, PI)
	return Transform3D(lying, scene_xform * (native * NATIVE_TO_GODOT))

func setup(view_layer: int) -> void:
	layer = view_layer
	_blank = _page_material(null)
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow.albedo_color = Color(HINT_PURPLE, 0.0)
	_glow.no_depth_test = false
	pickup = Node3D.new()
	pickup.name = "ManualPickup"
	pickup.top_level = true
	pickup.visible = false
	add_child(pickup)
	_build_hint()

## ---------------------------------------------------------------- the model

## A new magazine model (Node3D, real size), closed, page images on.
func make_model(view_layer: int = -1) -> Node3D:
	var model := _items.load_model(MODEL, layer if view_layer < 0 else view_layer)
	if model == null: return null
	var leaf := model.find_child("Leaf", true, false) as Node3D
	if leaf != null: leaf.visible = false
	for part in ["Front", "Leaf"]:
		var node := model.find_child(part, true, false) as Node3D
		if node != null: node.set_meta("rest", node.transform)
	apply(model, true)
	if not (_materials.has(COVER) and _materials.has(BACK)): _waiting.append(weakref(model))
	return model

## Puts the current state on a model: hinge angles, the turning page and the page images.
## `closed` shows it shut whatever the state (backpack thumbnail, hip slot, lying at the docks).
func apply(model: Node, closed: bool = false) -> void:
	if model == null: return
	var angles := {"Front": 0.0 if closed else front_angle(), "Leaf": leaf_angle()}
	for part in angles:
		var node := model.find_child(part, true, false) as Node3D
		if node == null: continue
		var rest: Transform3D = node.get_meta("rest", node.transform)
		node.transform = rest * Transform3D(Basis(Vector3(0, 0, 1), deg_to_rad(angles[part])), Vector3.ZERO)
		if part == "Leaf": node.visible = not closed and is_leaf_turn()
	var faces := faces_for(0 if closed else spread, {} if closed else turn)
	for name in SURFACES:
		var mesh := model.find_child(name, true, false) as MeshInstance3D
		if mesh == null: continue
		mesh.material_override = _page_for(int(faces.get(name, -1)))

## Front cover angle now (0 closed, 180 open).
func front_angle() -> float:
	if not turn.is_empty() and turn.part == "Front": return float(turn.angle)
	return 0.0 if spread == 0 else 180.0

func leaf_angle() -> float:
	return float(turn.angle) if is_leaf_turn() else 0.0

func is_leaf_turn() -> bool:
	return not turn.is_empty() and turn.part == "Leaf"

## The holding hand's pose for the glove of `side` ({} without one in vr_grips.json): one pose
## per hand, the same with the magazine closed, open or turning a page, held with one hand or
## both (Alisson 2026-12-19: the grip hands always in the same places, no open_left). The
## magazine's body (Back) stays put in the hand as it opens: only Front and Leaf turn.
func grip(side: String) -> Dictionary:
	return VrGrips.pose_for(KEY, "closed", side)

## Which page image goes on each surface for a spread and a turn in progress.
## Leaf forward from spread k: it carries the right page (2k+1, its front) over to the left,
## its back being the next left page (2k+2), and uncovers the next right page (2k+3).
## Leaf back from spread k: it carries the left page (2k, its back) over to the right, its front
## being the previous right page (2k-1), and uncovers the previous left page (2k-2).
static func faces_for(at_spread: int, turning: Dictionary) -> Dictionary:
	var left := 2 * maxi(at_spread, 1)
	var faces := {"CoverArt": COVER, "BackArt": BACK, "PageLeft": left, "PageRight": left + 1}
	if not turning.is_empty() and turning.part == "Leaf":
		if int(turning.direction) > 0:
			faces.merge({"PageRight": left + 3, "LeafFront": left + 1, "LeafBack": left + 2}, true)
		else:
			faces.merge({"PageLeft": left - 2, "LeafFront": left - 1, "LeafBack": left}, true)
	return faces

## ---------------------------------------------------------------- page turns

## The free hand closed its grip at `point` (the magazine's frame, metres; `reach` the hand's
## touch radius there): starts a turn when it is at an outer edge. True when a turn started.
func begin_turn(point: Vector3, reach: float) -> bool:
	if not turn.is_empty() and bool(turn.held): return false
	if not turn.is_empty(): _finish(float(turn.target))
	var part := ""
	var direction := 0
	if spread == 0:
		if _touches(point, reach):
			part = "Front"
			direction = 1
	elif _touches(point, reach):
		if spread < LAST_SPREAD:
			part = "Leaf"
			direction = 1
	elif _touches(Vector3(-point.x, point.y, point.z), reach):
		part = "Front" if spread == 1 else "Leaf"
		direction = -1
	if part.is_empty(): return false
	var from := 0.0 if direction > 0 else 180.0
	turn = {"part": part, "direction": direction, "from": from, "angle": from, "held": true, "target": from}
	return true

## While the turning hand holds the page: it follows the hand round the spine (the hand's
## position projected on the plane across the spine, `point` in the magazine's frame).
func follow(point: Vector3, delta: float) -> void:
	if turn.is_empty() or not bool(turn.held): return
	turn.angle = move_toward(float(turn.angle), hand_angle(point), FOLLOW_SPEED * delta)

## Angle of a point round the spine (0 = flat on the right, 180 = flat on the left), from the
## hinge line; points below the pages stay on their side.
static func hand_angle(point: Vector3, hinge_height: float = 0.0025) -> float:
	var y := point.y - hinge_height
	if y <= 0.0: return 0.0 if point.x >= 0.0 else 180.0
	return clampf(rad_to_deg(atan2(y, point.x)), 0.0, 180.0)

## The turning hand let go: past halfway the turn finishes, else the page falls back.
func release_turn() -> void:
	if turn.is_empty() or not bool(turn.held): return
	turn.held = false
	turn.target = 180.0 if float(turn.angle) > 90.0 else 0.0

## Animates a page let go. Returns 1 when a turn just finished (the page changed), -1 when it
## fell back, 0 otherwise.
func update(delta: float) -> int:
	if turn.is_empty() or bool(turn.held): return 0
	turn.angle = move_toward(float(turn.angle), float(turn.target), SETTLE_SPEED * delta)
	if not is_equal_approx(float(turn.angle), float(turn.target)): return 0
	return _finish(float(turn.target))

## The magazine left the hand mid-turn: the page lands where it was heading at once.
func settle_now() -> void:
	if turn.is_empty(): return
	if bool(turn.held): release_turn()
	_finish(float(turn.target))

func _finish(target: float) -> int:
	var from := float(turn.from)
	var part := String(turn.part)
	var direction := int(turn.direction)
	turn = {}
	if is_equal_approx(target, from): return -1
	if part == "Front": spread = 1 if direction > 0 else 0
	else: spread = clampi(spread + direction, 1, LAST_SPREAD)
	_prefetch()
	return 1

## The point (model frame) is on the magazine: its "page" region or the left page's mirror.
func touches(point: Vector3, reach: float) -> bool:
	return _touches(point, reach) or (spread > 0 and _touches(Vector3(-point.x, point.y, point.z), reach))

func _touches(point: Vector3, reach: float) -> bool:
	var shapes := VrGrips.colliders(KEY, REGION)
	if shapes.is_empty(): shapes = default_shapes()
	return VrGrips.depth(shapes, point, reach) < 1.0

## Built-in region (the grip editor's default) when vr_grips.json has none: the right page (or
## the closed cover) and a little above it, where fingers touching the sheet are.
static func default_shapes() -> Array:
	return [{"shape": "box", "p": [0.105, 0.025, 0.0], "q": [0, 0, 0, 1], "half": [0.115, 0.035, 0.148]}]

## The turning hand's fingers while it holds a sheet ({} without a "pinch" pose).
static func pinch(side: String) -> Dictionary:
	return VrGrips.pose_for(KEY, "pinch", side)

## ---------------------------------------------------------------- page images

func _page_for(page: int) -> Material:
	if page < 0: return _blank
	if _materials.has(page): return _materials[page]
	if not _loading.has(page): _load_async(page)
	return _blank

func _page_material(texture: Texture2D) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	# Printed pages read in the dark parts of the levels too: lit by themselves.
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.92, 0.92, 0.92) if texture != null else Color(0.85, 0.85, 0.82)
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material

## Pages load off the main thread (1024 x 1341 each); the surface stays plain paper meanwhile.
func _load_async(page: int) -> void:
	var path := ProjectSettings.globalize_path(PAGES % page)
	if not FileAccess.file_exists(PAGES % page) and not FileAccess.file_exists(path): return
	var me: WeakRef = weakref(self)
	_loading[page] = WorkerThreadPool.add_task(func() -> void:
		var image := Image.load_from_file(path)
		if image != null: image.generate_mipmaps()
		var owner: Object = me.get_ref()
		if owner != null: owner.call_deferred("_loaded", page, image))

## Freed with pages still loading: wait for them (their results are dropped).
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for task in _loading.values(): WorkerThreadPool.wait_for_task_completion(int(task))
		_loading.clear()

func _loaded(page: int, image: Image) -> void:
	if _loading.has(page):
		WorkerThreadPool.wait_for_task_completion(int(_loading[page]))
		_loading.erase(page)
	if image == null or image.is_empty(): return
	_materials[page] = _page_material(ImageTexture.create_from_image(image))
	if page == COVER or page == BACK: _dress_waiting(page)
	_texture_order.erase(page)
	_texture_order.append(page)
	# Keep the pages near the open spread; the oldest others go.
	while _texture_order.size() > TEXTURE_CACHE:
		var old: int = _texture_order.pop_front()
		if old in _wanted():
			# Everything left is still wanted: keep it.
			_texture_order.append(old)
			break
		_materials.erase(old)

## Puts a cover image that just loaded on the models made without it.
func _dress_waiting(page: int) -> void:
	var faces := faces_for(0, {})
	for model_ref in _waiting:
		var model := (model_ref as WeakRef).get_ref() as Node
		if model == null: continue
		for name in SURFACES:
			var mesh := model.find_child(name, true, false) as MeshInstance3D
			if mesh != null and int(faces.get(name, -1)) == page and mesh.material_override == _blank: mesh.material_override = _materials[page]
	if _materials.has(COVER) and _materials.has(BACK): _waiting.clear()

func _wanted() -> Array:
	var left := 2 * maxi(spread, 1)
	return [COVER, BACK, left - 2, left - 1, left, left + 1, left + 2, left + 3]

func _prefetch() -> void:
	for page in _wanted():
		if page >= COVER and page <= BACK and page != 1: _page_for(page)

## ---------------------------------------------------------------- lying at the docks

## Every gameplay frame: shows the magazine at the docks while the player does not have it.
## `stage` the current stage; `spot` (global) where it should lie if it appears now; `head` the
## eyes (global) for the hint to face; `world_scale` the world's scale.
## `up` is the player's world up (the XROrigin's +Y): the rig turns the whole VR world upside down
## when the native camera's up is Godot -Y (vr_rig.gd _update_up), so never Vector3.UP.
func update_pickup(active: bool, stage: String, spot: Callable, head: Vector3, world_scale: float, now: float, up: Vector3 = Vector3.UP) -> void:
	if owned or stage != SPAWN_STAGE:
		pickup.visible = false
		if stage != SPAWN_STAGE: spawned_stage = ""
		return
	if spawned_stage != stage:
		if not active: return
		if _pickup_model == null:
			_pickup_model = make_model()
			if _pickup_model == null: return
			pickup.add_child(_pickup_model)
			for mesh in _pickup_model.find_children("*", "MeshInstance3D", true, false):
				(mesh as MeshInstance3D).material_overlay = _glow
			_prefetch()
		pickup.global_transform = spot.call()
		spawned_stage = stage
		print("MGS_VR field manual lies at %s" % pickup.global_transform.origin)
	pickup.visible = true
	pickup.scale = Vector3.ONE * world_scale
	apply(_pickup_model, true)
	# Blinks (a soft purple glow) and the arrow bobs over it.
	_glow.albedo_color = Color(HINT_PURPLE, 0.12 + 0.28 * (0.5 + 0.5 * sin(now * TAU * 1.2)))
	_arrow.position.y = 0.13 + 0.015 * sin(now * TAU * 0.9)
	var world_up := up.normalized() if up.length_squared() > 1e-8 else Vector3.UP
	var to_eye := head - _hint.global_transform.origin
	to_eye -= world_up * to_eye.dot(world_up)
	var facing := -to_eye.normalized() if to_eye.length_squared() > 1e-4 else world_up.cross(Vector3.RIGHT if absf(world_up.x) < 0.9 else Vector3.FORWARD).normalized()
	# Upright in the player's world (the arrow above the magazine, never under the floor).
	_hint.global_transform = Transform3D(Basis.looking_at(facing, world_up).scaled(Vector3.ONE * world_scale), _hint.global_transform.origin)

## The hand at `point` (global, real metres scaled by `world_scale`) reaches the lying magazine.
func can_pick_up(point: Vector3, world_scale: float) -> bool:
	if owned or not pickup.visible or _pickup_model == null: return false
	var centre := pickup.global_transform * Vector3(0.105, 0.0025, 0.0)
	return point.distance_to(centre) < PICK_REACH * world_scale

func pick_up() -> void:
	owned = true
	pickup.visible = false

## Arrow and "Press GRIP to pick up" (GRIP in purple) over the lying magazine.
func _build_hint() -> void:
	_hint = Node3D.new()
	_hint.name = "Hint"
	pickup.add_child(_hint)
	_hint.position = Vector3(0.105, 0.0, 0.0)
	var anchor := Node3D.new()
	_hint.add_child(anchor)
	_arrow = MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.05, 0.05, 0.012)
	var arrow_material := StandardMaterial3D.new()
	arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arrow_material.albedo_color = HINT_PURPLE
	prism.material = arrow_material
	_arrow.mesh = prism
	_arrow.rotation.z = PI   # point down at the magazine
	_arrow.layers = layer
	_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anchor.add_child(_arrow)
	# Three labels side by side: only the button name is coloured.
	var parts := [["Press ", Color.WHITE], ["GRIP", HINT_PURPLE], [" to pick up", Color.WHITE]]
	var labels: Array = []
	var widths: Array = []
	var total := 0.0
	for part in parts:
		var label := Label3D.new()
		label.text = part[0]
		label.modulate = part[1]
		label.font_size = 48
		label.pixel_size = 0.0007
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.85)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.shaded = false
		label.double_sided = true
		label.no_depth_test = true
		label.layers = layer
		var font := label.font if label.font != null else ThemeDB.fallback_font
		var width := font.get_string_size(String(part[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x * label.pixel_size
		labels.append(label)
		widths.append(width)
		total += width
		anchor.add_child(label)
	var x := -total / 2.0
	for index in labels.size():
		(labels[index] as Label3D).position = Vector3(x, 0.2, 0.0)
		x += float(widths[index])
