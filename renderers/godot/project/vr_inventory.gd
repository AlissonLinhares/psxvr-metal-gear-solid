extends Node3D
## VR body inventory: chest radar tablet, backpack, hip holsters, items and weapons held
## in the hands, and empty-hand grabs. Child of the XROrigin3D; positions are origin-local.
##
##  - Radar: a tablet on the chest. Grip near it to hold it; its screen turns on (live radar
##    from the flat game image). Releasing it puts it back on the chest, screen off.
##  - Backpack: reach behind the head or behind the hips and press the grip; the backpack stays
##    in that hand and its screen shows owned items and weapons in 3D, six per page. With the
##    other hand, hold the trigger and drag sideways to turn pages; grip on an entry to take it.
##  - Holsters: a box on each hip, items left and weapons right. Dropping a picked object in its
##    box holsters it there; dropping it anywhere else returns it to the backpack.
##  - Holding: grip holds (a weapon and an item, each in either hand), the trigger uses:
##    weapons fire (Square), items are switched on (equipped). Rations and medicine are used by
##    bringing them to the mouth; goggles, masks, box, bandana, camouflage and armour are put on
##    by bringing them to the face (grip at the face takes them off). Releasing the grip sends a
##    holstered object back to its hip and leaves the hand empty (weapon/item unequipped).
##  - Empty hand: grip while reaching forward grabs (Square held, Snake turns to the hand);
##    a fast fling while holding throws; shaking chokes harder and snaps the neck.
## Equip and use go through the native inventory actions, as the original menu would.

const ITEM := 0
const VrGuns = preload("res://vr_guns.gd")
const VrItems = preload("res://vr_items.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrLens = preload("res://vr_lens.gd")
const VrBackpackPanel = preload("res://vr_backpack_panel.gd")
const WEAPON := 1
const REACH := 0.16
const PAGE_SIZE := 6
const PAGE_DRAG := 0.06
const MOUTH_REACH := 0.11
const FACE_REACH := 0.16
# Physical lens (MGS_VR_LENS): leaves the eye a little further out than it comes on.
const LENS_RELEASE := 0.21
const SWING_SPEED := 1.4
const SHAKE_SPEED := 1.0
const TAPS_PER_SHAKE := 3
const TAP_UP := 0.05
const TAP_DOWN := 0.05
const THROW_WINDOW := 0.35
const JOB_TIMEOUT := 2.5
# Guard contact, shaped like his native target box (300 wide, 1000 up and down from his
# centre): the hand may touch anywhere from his feet to his head, up to GUARD_REACH from his axis.
const GUARD_REACH := 0.6
const GUARD_HEIGHT := 1.0

const CONSUMABLES := [13, 14, 15]
# Put on at the face/head and kept on after letting go.
const WEARABLES := [2, 3, 4, 5, 6, 7, 8, 10, 11]
# Held to the eye: native subjective view while held there.
const EYE_DEVICES := [1, 12]
const WEAPON_NAMES := ["SOCOM", "FA-MAS", "GRENADE", "NIKITA", "STINGER", "CLAYMORE", "C4", "STUN G.", "CHAFF G.", "PSG1", "FA-MAS"]
const ITEM_NAMES := ["CIGS", "SCOPE", "C.BOX A", "C.BOX B", "C.BOX C", "N.V.G.", "THERM.G", "GAS MASK",
	"B.ARMOR", "KETCHUP", "STEALTH", "BANDANA", "CAMERA", "RATION", "MEDICINE", "DIAZEPAM",
	"PAL KEY", "CARD", "TIME BOMB", "MINE D.", "DISC", "ROPE", "HANDKER.", "SUPPR."]

var layer := 1
var scene_view: Node3D
var actions: Node
var flat_texture: Texture2D
var radar_rect := Callable()
var radar_source: Texture2D
var head: XRCamera3D
var controllers := {}
var hands := {}
var holster := [-1, -1]
var worn: Dictionary = {}
var jobs: Array = []
const KEEP := -2
# _item_grip id for the radar tablet.
const RADAR_GRIP := -100
var requests := {"weapon": KEEP, "item": KEEP, "use": KEEP}
var native_weapon := -1
var native_item := -1
var page := 0
var entries: Array = []
var models: Dictionary = {}
var square_bits := 0
var face_direction := Vector3.ZERO
var gameplay := false
# XROrigin world scale: tablet, holsters and views keep their real size.
var world_scale := 1.0
var guns := VrGuns.new()
var items := VrItems.new()
var adopted := false
# Grabbable guard centres (origin-local), from the native targets.
var targets: Array = []

var radar := Node3D.new()
var radar_screen := MeshInstance3D.new()
var radar_material := ShaderMaterial.new()
var backpack := VrBackpackPanel.new()
var lens: VrLens
# Set when the photo camera's shutter is pressed; the rig sends and clears it.
var shutter := false
# A shot: the native camera follows the lens from the trigger until SHOT_HOLD after the shutter.
const SHOT_DELAY := 0.15
const SHOT_HOLD := 0.4
var shot_armed := false
var shot_at := -10.0
var shot_clock := 0.0
# The flat game screen while the native game takes and saves the photo (set by the rig).
var photo_screen: Texture2D
var ordnance_models := VrOrdnance.new()
# Set by the rig: returns the game's inventory artwork (inventory_art.gd) once the UI is loaded.
var inventory_art := Callable()
# Set by the rig: true while the weapon must stay drawn although the hand opened (a grenade
# leaving the hand). Putting it away waits until then.
var keep_weapon := Callable()
var pending_unequip := -1
var hover_card := -1
var holster_boxes: Array = []
var holster_views: Array = [null, null]
var hand_views := {}

func setup(vr_layer: int, view: Node3D, inventory_actions: Node, texture: Texture2D, camera: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	layer = vr_layer
	scene_view = view
	actions = inventory_actions
	flat_texture = texture
	head = camera
	controllers = {"left": left, "right": right}
	for side in ["left", "right"]:
		hands[side] = {"state": "empty", "grip": false, "trigger": false, "since": 0.0}
		hand_views[side] = null
	_build_radar()
	_build_backpack()
	if VrLens.requested():
		lens = VrLens.new()
		add_child(lens)
		lens.setup(layer)
	for index in 2:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.14, 0.2, 0.12)
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.3, 0.9, 0.4, 0.18) if index == ITEM else Color(0.9, 0.5, 0.2, 0.18)
		mesh.material = material
		box.mesh = mesh
		box.layers = layer
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(box)
		holster_boxes.append(box)

## ---------------------------------------------------------------- body anchors

func _yaw_frame() -> Transform3D:
	var local := head.transform
	var forward := -local.basis.z
	forward.y = 0
	forward = forward.normalized() if forward.length_squared() > 1e-4 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(forward, Vector3.UP), local.origin)

func _body_point(offset: Vector3, height_ratio: float = -1.0) -> Vector3:
	var frame := _yaw_frame()
	var point := frame * offset
	if height_ratio >= 0.0: point.y = maxf(head.transform.origin.y * height_ratio, 0.25)
	return point

func _chest() -> Transform3D:
	var frame := _yaw_frame()
	var position := _body_point(Vector3(0.0, -0.36, -0.16))
	return Transform3D(frame.basis * Basis(Vector3.RIGHT, deg_to_rad(-60)), position)

func _hip(index: int) -> Vector3:
	return _body_point(Vector3(-0.21 if index == ITEM else 0.21, 0, -0.04), 0.55)

func _behind_body(position: Vector3) -> bool:
	var frame := _yaw_frame()
	var local := frame.affine_inverse() * position
	# Behind the head plane: above the shoulders, or low at the hips.
	return local.z > 0.04 and (local.y > -0.25 or position.y < head.transform.origin.y * 0.62)

## A hand at the face or on top of the head (where worn items are taken off), never behind it.
func _on_head(position: Vector3) -> bool:
	if position.distance_to(_face()) < FACE_REACH: return true
	return (_yaw_frame().affine_inverse() * position).z < 0.1 and position.distance_to(_body_point(Vector3(0, 0.1, 0.02))) < FACE_REACH

func _mouth() -> Vector3:
	return _body_point(Vector3(0, -0.09, -0.07))

func _face() -> Vector3:
	return _body_point(Vector3(0, -0.02, -0.08))

var palms := {"left": Vector3.ZERO, "right": Vector3.ZERO}
# The VR gloves (vr_hand.gd): items and the radar sit in them on their vr_grips.json poses.
var gloves := {}

func set_gloves(left_glove: Node3D, right_glove: Node3D) -> void:
	gloves = {"left": left_glove, "right": right_glove}

## The glove's grip pose for an item in that hand ({} without one): vr_grips.json "item/<model>".
func _item_grip(side: String, id: int) -> Dictionary:
	if not gloves.has(side): return {}
	var key: String = "item/" + VrItems.TABLET if id == RADAR_GRIP else VrItems.grip_key(id)
	return VrGrips.pose(key, side)

func set_palms(left_palm: Vector3, right_palm: Vector3) -> void:
	palms = {"left": left_palm, "right": right_palm}

## The visible palm (origin-local): what touches holsters, guards, the radar and the backpack.
func _hand_position(side: String) -> Vector3:
	return (controllers[side] as XRController3D).transform * (palms[side] as Vector3)

## ---------------------------------------------------------------- building

func set_radar_texture(texture: Texture2D) -> void:
	radar_source = texture
	radar_material.set_shader_parameter("screen_texture", texture)

func _build_radar() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.142, 0.108)
	radar_screen.position = Vector3(0, 0, 0.0095)
	# Tablet model (vr_items.gd); its display faces -Z, the radar node shows +Z to the player.
	var tablet := items.load_model(VrItems.TABLET, layer)
	var display: Dictionary = VrItems.tablet_screen(tablet) if tablet != null else {}
	if not display.is_empty():
		tablet.rotation = Vector3(0, PI, 0)
		radar.add_child(tablet)
		var centre: Vector3 = tablet.transform * (display.centre as Vector3)
		var half: Vector2 = display.half
		# The radar fills the display exactly, centred on it.
		quad.size = half * 2.0
		radar_screen.position = centre + Vector3(0, 0, 0.0005)
	else:
		if tablet != null: tablet.free()
		_build_radar_frame()
	_build_radar_screen(quad)

func _build_radar_frame() -> void:
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	# Frame around a display with the radar's exact aspect (71 x 54 original pixels).
	box.size = Vector3(0.162, 0.126, 0.018)
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.12, 0.14, 0.13)
	frame.roughness = 0.7
	box.material = frame
	body.mesh = box
	body.layers = layer
	radar.add_child(body)

func _build_radar_screen(quad: QuadMesh) -> void:
	var shader := Shader.new()
	shader.code = "shader_type spatial; render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled; " + \
		"uniform sampler2D screen_texture : source_color, filter_linear; uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0); " + \
		"uniform bool powered = false; " + \
		"void fragment() { vec3 c = texture(screen_texture, region.xy + UV * region.zw).rgb; ALBEDO = powered ? c : vec3(0.01, 0.02, 0.015); }"
	radar_material.shader = shader
	radar_source = flat_texture
	radar_material.set_shader_parameter("screen_texture", flat_texture)
	quad.material = radar_material
	radar_screen.mesh = quad
	radar_screen.layers = layer
	radar.add_child(radar_screen)
	add_child(radar)

func _build_backpack() -> void:
	# Only the inventory screen: no bag model in front of the view.
	backpack.setup(layer)
	add_child(backpack)

func _exit_tree() -> void:
	if is_instance_valid(ordnance_models): ordnance_models.free()

## A 3D view of an item or weapon at its real size: always our own VR models (vr_models/),
## textured. Nothing from the game's 3D models; a missing file shows an empty, plain case.
func _make_view(side: int, id: int) -> Node3D:
	var key := VrGuns.view_key(side, id)
	var root := Node3D.new()
	root.set_meta("key", key)
	var model: Node3D = null
	if side == ITEM and VrItems.has_model(id): model = items.item(id, layer)
	elif side == WEAPON and VrGuns.has_model(id): model = guns.display(id, layer)
	elif side == WEAPON and VrOrdnance.has_model(id): model = ordnance_models.display(id, layer)
	if model == null:
		push_warning("VR inventory: no VR model for %s %d" % ["weapon" if side == WEAPON else "item", id])
		var case := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.07, 0.045, 0.025)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.3, 0.33, 0.3)
		box.material = material
		case.mesh = box
		case.layers = layer
		model = case
	root.add_child(model)
	return root

static func _name(side: int, id: int) -> String:
	if side == WEAPON and id == 1 and VrGuns.very_easy: return "MP5 SD"
	if side == WEAPON: return WEAPON_NAMES[id] if id >= 0 and id < WEAPON_NAMES.size() else "?"
	return ITEM_NAMES[id] if id >= 0 and id < ITEM_NAMES.size() else "?"

static func _fit(view: Node3D, size: float) -> void:
	var box := AABB()
	var first := true
	for mesh in view.find_children("*", "MeshInstance3D", true, false):
		# Measure in the view's frame, through every parent transform (the M4A1's inner nodes
		# are scaled), not in the mesh's own units.
		var chain := Transform3D.IDENTITY
		var current: Node = mesh
		while current != null and current != view:
			chain = (current as Node3D).transform * chain
			current = current.get_parent()
		var aabb: AABB = chain * (mesh as MeshInstance3D).get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	var longest := box.get_longest_axis_size() if not first else size
	view.scale = Vector3.ONE * (size / longest if longest > 0.0 else 1.0)

func _set_view(holder: Node3D, current: Node3D, side: int, id: int) -> Node3D:
	if id < 0:
		if current != null: current.queue_free()
		return null
	var key := VrGuns.view_key(side, id)
	if current != null and current.get_meta("key", "") == key: return current
	if current != null: current.queue_free()
	var view := _make_view(side, id)
	holder.add_child(view)
	return view

## ---------------------------------------------------------------- native inventory

func _snapshot() -> Dictionary:
	return actions.get_snapshot() if actions != null else {}

## Equipped weapon / item as the native game reports them (VR exchange).
func _equipped(side: int) -> int:
	return native_weapon if side == WEAPON else native_item

func _owned() -> Array:
	var owned: Array = []
	for entry in _snapshot().get("entries", []):
		if entry.id < 0: continue
		if entry.side == WEAPON and entry.quantity < 0: continue
		if entry.side == ITEM and entry.quantity <= 0: continue
		owned.append(entry)
		# VERY EASY with all weapons: the FA-MAS beside the MP5 SD.
		if entry.side == WEAPON and entry.id == VrGuns.FAMAS_SLOT and VrGuns.both_rifles:
			var famas: Dictionary = entry.duplicate()
			famas.id = VrGuns.FAMAS
			owned.append(famas)
	return owned

## The hands equip and use directly through the VR exchange (no inventory menu).
func _queue(kind: String, side: int, id: int) -> void:
	if kind == "use": requests.use = id
	elif side == WEAPON: requests.weapon = id
	else: requests.item = id

func take_requests() -> Dictionary:
	var taken := requests.duplicate()
	requests = {"weapon": KEEP, "item": KEEP, "use": KEEP}
	return taken

func _run_jobs(_now: float) -> void:
	pass

## ---------------------------------------------------------------- per frame

## Returns PlayStation bits: Square for firing / grabbing / throwing.
func update(active: bool, now: float, delta: float, magazine_busy: Callable) -> int:
	gameplay = active
	face_direction = Vector3.ZERO
	_run_jobs(now)
	visible = active
	shot_clock = now
	if shot_armed and now >= shot_at:
		shot_armed = false
		shutter = active
	if not active and photo_screen != null and not camera_hand().is_empty():
		# The photo is taken and saved on the camera's own display; the hands hold still.
		visible = true
		for side in hands: _place_hand_view(side)
		if lens != null: lens.show_picture(hands[camera_hand()].id, (hand_views[camera_hand()] as Node3D).global_transform, photo_screen)
		return 0
	if not active:
		# Codec, menus and cutscenes pause the hands; what they hold stays held, and the
		# equipped weapon/item is not re-holstered when gameplay resumes.
		_release_all()
		if lens != null: lens.hide_lens()
		return 0
	entries = _sorted(_owned())
	if backpack.art == null and inventory_art.is_valid(): backpack.art = inventory_art.call()
	if not adopted:
		_adopt_equipped()
		adopted = true
	if pending_unequip >= 0 and not (keep_weapon.is_valid() and bool(keep_weapon.call())):
		# The thrown grenade has left: now the empty hand puts the weapon away (unless it took
		# a weapon again meanwhile).
		var holding_again := holding_weapon()
		if not holding_again and _equipped(WEAPON) == pending_unequip: _queue("equip", WEAPON, -1)
		pending_unequip = -1
	var bits := 0
	var backpack_hand := ""
	for side in ["left", "right"]:
		if hands[side].state == "backpack": backpack_hand = side
	for side in ["left", "right"]:
		bits |= _update_hand(side, now, delta, backpack_hand, magazine_busy)
	_place_static(now)
	_update_lens(delta)
	return bits

## Something equipped outside the hands (save, cutscene, start of a stage) goes to its holster
## and is put away, so the hands start empty; worn items stay worn.
func _adopt_equipped() -> void:
	var weapon := _equipped(WEAPON)
	if weapon >= 0 and not _in_hand(WEAPON, weapon):
		holster[WEAPON] = weapon
		_queue("equip", WEAPON, -1)
	var item := _equipped(ITEM)
	if item >= 0 and not worn.has(item) and not _in_hand(ITEM, item):
		if WEARABLES.has(item):
			worn[item] = true
		else:
			holster[ITEM] = item
			_queue("equip", ITEM, -1)

func _release_all() -> void:
	for side in hands:
		var hand: Dictionary = hands[side]
		# Transient states end; held objects stay in the hand.
		if hand.state in ["grab", "assist", "backpack", "radar"]:
			hand.state = "empty"

func _update_hand(side: String, now: float, delta: float, backpack_hand: String, magazine_busy: Callable) -> int:
	var controller: XRController3D = controllers[side]
	var hand: Dictionary = hands[side]
	var grip: bool = controller.get_float(&"grip") > 0.6
	var trigger: bool = controller.get_float(&"trigger") > 0.6
	var grip_pressed: bool = grip and not hand.grip
	var grip_released: bool = hand.grip and not grip
	var trigger_pressed: bool = trigger and not hand.trigger
	hand.grip = grip
	hand.trigger = trigger
	var position := _hand_position(side)
	var previous: Vector3 = hand.get("position", position)
	hand["velocity"] = (position - previous) / delta if delta > 0.0 else Vector3.ZERO
	hand["position"] = position
	if not controller.get_has_tracking_data(): return 0
	var other := "left" if side == "right" else "right"
	if hand.state == "empty" and hands[other].state == "grab" and (grip_pressed or trigger_pressed):
		# The second hand joins the grab: both hands hold the guard.
		hand.state = "assist"
	elif hand.state == "empty" and (grip_pressed or trigger_pressed) and worn.has(_equipped(ITEM)) and _hand_with(ITEM).is_empty() and not bool(magazine_busy.call(side)) and _on_head(position):
		# Grip or trigger at the head takes the worn item back into the hand.
		var on := _equipped(ITEM)
		worn.erase(on)
		_queue("equip", ITEM, -1)
		_hold(side, ITEM, on, "backpack")
		if grip_pressed: hand.erase("by_trigger")
		else: hand["by_trigger"] = true
		hand["used"] = true
	elif hand.state == "empty" and not bool(magazine_busy.call(side)):
		if grip_pressed: _grab(side, position, backpack_hand, now)
		# The trigger alone also grabs an enemy (spec: trigger or grip on contact).
		# (Not while the other hand holds the backpack: the trigger turns its pages.)
		elif trigger_pressed and not grip and (backpack_hand.is_empty() or backpack_hand == side): _reach_grab(side, position, now)
	elif hand.state == "assist":
		if (not grip and not trigger) or hands[other].state != "grab": hand.state = "empty"
	elif hand.state == "grab":
		if not grip and not trigger:
			var assisted: bool = hands[other].state == "assist" and (hands[other].grip or hands[other].trigger)
			if assisted:
				# Keep holding with the other hand.
				hands[other].state = "grab"
				hands[other]["grab_since"] = hand.grab_since
				hands[other]["taps"] = 0
				hands[other]["swing_at"] = hand.get("swing_at", -10.0)
				hand.state = "empty"
			else:
				return _end_grab(side, hand, now)
	elif hand.state == "object" and bool(hand.get("by_trigger", false)):
		# Taken off the face with the trigger: held while the trigger or grip is held.
		if not grip and not trigger:
			hand.erase("by_trigger")
			_release(side, position)
	elif grip_released and hand.state != "empty":
		_release(side, position)
	var bits := 0
	match hand.state:
		"object":
			var object_side: int = hand.side
			if object_side == WEAPON:
				# Grip holds the weapon, the trigger fires.
				if trigger_pressed: hand["pull_at"] = now
				# A quick pull still lasts long enough for the 30 Hz game to see it.
				if (trigger or now - float(hand.get("pull_at", -1.0)) < 0.08) and _equipped(WEAPON) == hand.id:
					# Native single shots leave as Square goes down (sna_init.c, VR): a pull is a
					# short tap; the FA-MAS fires while Square is held. With physical
					# lenses the PSG1 and the launchers fire like the SOCOM.
					if (hand.id != 0 and not (hand.id in [3, 4, 9] and lens != null)) or now - float(hand.get("pull_at", now)) < 0.08: bits |= PadBits.SQUARE
			else:
				if lens != null and VrLens.has_optic(hand.id):
					# Physical lens: the native scope is never equipped; the trigger steps the zoom.
					var reach := LENS_RELEASE if bool(hand.get("at_eye", false)) else FACE_REACH
					hand["at_eye"] = position.distance_to(_face()) < reach
					if VrLens.takes_photos(hand.id):
						# Photo camera: on while held (its display shows the picture), never the native
						# view. The trigger lines the native camera up with the lens, then shoots.
						hand["at_eye"] = true
						var wanted: int = hand.id if bool(hand.at_eye) else -1
						if (bool(hand.at_eye) or _equipped(ITEM) == hand.id) and _equipped(ITEM) != wanted: _queue("equip", ITEM, wanted)
						if bool(hand.at_eye):
							var tilt: float = (controllers.right as XRController3D).get_vector2(&"primary").y
							if absf(tilt) > 0.3: lens.change_zoom(tilt, delta)
							if trigger_pressed and _equipped(ITEM) == hand.id and now > shot_at + SHOT_HOLD:
								shot_at = now + SHOT_DELAY
								shot_armed = true
								controller.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.04, 0.0)
					elif trigger_pressed and bool(hand.at_eye):
						lens.next_level()
						controller.trigger_haptic_pulse(&"haptic", 0.0, 0.2, 0.03, 0.0)
				elif trigger_pressed and not bool(hand.get("by_trigger", false)):
					_queue("equip", ITEM, -1 if _equipped(ITEM) == hand.id else hand.id)
				# A worn item taken off can be put on again once it has left the face.
				if WEARABLES.has(hand.id) and position.distance_to(_face()) > FACE_REACH * 1.6: hand.erase("used")
				if CONSUMABLES.has(hand.id) and position.distance_to(_mouth()) < MOUTH_REACH and not hand.get("used", false):
					hand["used"] = true
					_queue("use", ITEM, hand.id)
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
				elif WEARABLES.has(hand.id) and position.distance_to(_face()) < FACE_REACH and not hand.get("used", false):
					hand["used"] = true
					worn.clear()
					worn[hand.id] = true
					_queue("equip", ITEM, hand.id)
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
					hand.state = "empty"
					if holster[ITEM] == hand.id: holster[ITEM] = -1
				elif EYE_DEVICES.has(hand.id) and not (lens != null and VrLens.has_optic(hand.id)):
					# Scope / camera: on while held at the eye, off when lowered.
					var at_eye := position.distance_to(_face()) < FACE_REACH
					if at_eye != bool(hand.get("at_eye", false)):
						hand["at_eye"] = at_eye
						_queue("equip", ITEM, hand.id if at_eye else -1)
		"backpack":
			_update_backpack(side, now)
		"grab":
			bits |= _update_grab(side, hand, now)
	_place_hand_view(side)
	return bits

func _grab(side: String, position: Vector3, backpack_hand: String, now: float) -> void:
	var hand: Dictionary = hands[side]
	hand.erase("used")
	# Radar tablet on the chest.
	if position.distance_to(_chest().origin) < REACH:
		hand.state = "radar"
		return
	# Holstered item (left hip) or weapon (right hip) first: the hips win over the backpack.
	for index in 2:
		if holster[index] >= 0 and position.distance_to(_hip(index)) < REACH and _hand_with(index).is_empty():
			_hold(side, index, holster[index], "hip")
			return
	# Backpack behind the head or hips (but not at a holster).
	var at_hip := position.distance_to(_hip(ITEM)) < REACH * 1.3 or position.distance_to(_hip(WEAPON)) < REACH * 1.3
	if backpack_hand.is_empty() and not at_hip and _behind_body(position):
		hand.state = "backpack"
		return
	# Entry on the open backpack screen.
	if not backpack_hand.is_empty() and backpack_hand != side:
		var card := backpack.card_at(_on_backpack(position))
		var entry: Dictionary = backpack.slots[card].entry if card >= 0 else {}
		if not entry.is_empty():
			if _equipped(entry.side) == entry.id and not _in_hand(entry.side, entry.id):
				# Taking what is already on takes it off: it stays in the backpack.
				worn.erase(entry.id)
				_queue("equip", entry.side, -1)
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
			elif _hand_with(entry.side).is_empty():
				_hold(side, entry.side, entry.id, "backpack")
			else:
				# A hand already holds one of that kind: the entry goes straight to its holster.
				holster[int(entry.side)] = int(entry.id)
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
			return
		# Grip on the panel but not on a card: nothing (no guard grab through the screen).
		if card < 0 and absf(_on_backpack(position).x) < VrBackpackPanel.WIDTH / 2 and absf(_on_backpack(position).y) < VrBackpackPanel.HEIGHT / 2 and absf(_on_backpack(position).z) < 0.12:
			return
	# Grabbing a guard is unarmed only: with a weapon drawn Square fires it.
	if native_weapon < 0: _reach_grab(side, position, now)

## Empty hand touching a guard: grab. Guard centres come from the native targets.
func _reach_grab(side: String, position: Vector3, now: float) -> void:
	var hand: Dictionary = hands[side]
	var touched := Vector3.ZERO
	var nearest := GUARD_REACH
	for centre in targets:
		var offset: Vector3 = position - (centre as Vector3)
		if absf(offset.y) > GUARD_HEIGHT: continue
		var distance := Vector2(offset.x, offset.z).length()
		if distance < nearest:
			nearest = distance
			touched = centre
	if nearest < GUARD_REACH:
		hand["toward"] = touched - head.transform.origin
		hand.state = "grab"
		hand["grab_since"] = now
		hand["gap_until"] = 0.0
		hand["throw_at"] = -1.0

## The hand that holds a weapon / an item, "" for none (the game equips one of each).
func _hand_with(object_side: int) -> String:
	for side in hands:
		if hands[side].state == "object" and hands[side].side == object_side: return side
	return ""

func _in_hand(object_side: int, id: int) -> bool:
	var side := _hand_with(object_side)
	return not side.is_empty() and hands[side].id == id

func weapon_hand() -> String:
	return _hand_with(WEAPON)

func _hold(side: String, object_side: int, id: int, source: String) -> void:
	var hand: Dictionary = hands[side]
	hand.state = "object"
	hand["side"] = object_side
	hand["id"] = id
	hand["source"] = source
	hand.erase("at_eye")
	if object_side == WEAPON: _queue("equip", WEAPON, id)
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)

func _release(side: String, position: Vector3) -> void:
	var hand: Dictionary = hands[side]
	if hand.state == "object":
		var object_side: int = hand.side
		var id: int = hand.id
		if position.distance_to(_hip(object_side)) < REACH * 1.2:
			holster[object_side] = id
		elif hand.source == "hip" and holster[object_side] == id:
			pass # back to its hip
		elif holster[object_side] == id:
			holster[object_side] = -1
		# The hand is left empty: put the weapon away, switch the held item off (not worn ones).
		if object_side == WEAPON and _equipped(WEAPON) == id:
			if keep_weapon.is_valid() and bool(keep_weapon.call()): pending_unequip = id
			else: _queue("equip", WEAPON, -1)
		elif object_side == ITEM and _equipped(ITEM) == id and not worn.has(id):
			_queue("equip", ITEM, -1)
	hand.state = "empty"

func _local_of(node: Node3D) -> Vector3:
	return global_transform.affine_inverse() * node.global_transform.origin

## A point (origin-local) in the backpack panel's frame, metres.
func _on_backpack(position: Vector3) -> Vector3:
	return backpack.transform.affine_inverse() * position

## Backpack held in one hand; the other hand points at it. Trigger: a tap on an arrow turns
## the page, or hold it and swipe sideways (left = next page). Grip on a card takes the item.
func _update_backpack(side: String, now: float) -> void:
	var other := "left" if side == "right" else "right"
	var other_hand: Dictionary = hands[other]
	var controller: XRController3D = controllers[other]
	var pages := maxi(1, ceili(float(entries.size()) / PAGE_SIZE))
	page = clampi(page, 0, pages - 1)
	var at := _on_backpack(_hand_position(other))
	var trigger_was: bool = other_hand.get("page_trigger", false)
	other_hand["page_trigger"] = other_hand.trigger
	var free: bool = other_hand.state == "empty"
	if free and other_hand.trigger and pages > 1:
		if not trigger_was:
			# Tap on the left / right third: previous / next page. In the middle: swipe.
			other_hand["drag_x"] = at.x
			var arrow := backpack.arrow_at(at)
			if arrow != 0:
				_turn_page(arrow, pages, other)
				other_hand["drag_x"] = INF
		elif float(other_hand.get("drag_x", INF)) != INF:
			var moved: float = at.x - float(other_hand.drag_x)
			if absf(moved) > PAGE_DRAG:
				_turn_page(-1 if moved > 0.0 else 1, pages, other)
				other_hand["drag_x"] = at.x
	elif not other_hand.trigger:
		other_hand.erase("drag_x")
	# Hover: the card under the free hand lights up, with a light tick on entering it.
	var card := backpack.card_at(at) if free else -1
	if card >= 0 and (backpack.slots[card].entry as Dictionary).is_empty(): card = -1
	if card != hover_card and card >= 0: controller.trigger_haptic_pulse(&"haptic", 0.0, 0.12, 0.02, 0.0)
	hover_card = card
	backpack.set_cursor(at, free)
	var delta := now - float(backpack.get_meta("last_now", now))
	backpack.set_meta("last_now", now)
	backpack.show_page(entries, page, pages, [_equipped(ITEM), _equipped(WEAPON)], hover_card, now, clampf(delta, 0.0, 0.1),
		_make_view, func(object_side: int, id: int) -> String: return _name(object_side, id))

func _turn_page(direction: int, pages: int, side: String) -> void:
	page = posmod(page + direction, pages)
	backpack.flash_arrow(direction)
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.04, 0.0)

## Backpack order: weapons first, then items, each in id order (stable pages).
static func _sorted(owned: Array) -> Array:
	var sorted := owned.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.side) > int(b.side) if int(a.side) != int(b.side) else int(a.id) < int(b.id))
	return sorted

## Holding a guard: Square stays pressed. Swinging him (either hand) adds quick Square taps,
## so three or four swings snap his neck; letting go right after a swing throws him.
func _update_grab(side: String, hand: Dictionary, now: float) -> int:
	var controller: XRController3D = controllers[side]
	var held_for: float = now - float(hand.grab_since)
	# Turn Snake towards the guard the hand touched, then press Square (native choke search).
	if held_for < 0.25:
		face_direction = hand.get("toward", _hand_position(side) - head.transform.origin)
		face_direction.y = 0
	if held_for < 0.1: return 0
	var other := "left" if side == "right" else "right"
	var velocity: Vector3 = hand.velocity
	if hands[other].state == "assist" and (hands[other].velocity as Vector3).length() > velocity.length():
		velocity = hands[other].velocity
	var previous: Vector3 = hand.get("swing_velocity", Vector3.ZERO)
	hand["swing_velocity"] = velocity
	if velocity.length() > SWING_SPEED: hand["swing_at"] = now
	# A swing changing direction counts as one shake: queue taps.
	if velocity.length() > SHAKE_SPEED and previous.length() > SHAKE_SPEED and velocity.dot(previous) < 0.0 and now >= float(hand.get("next_shake", 0.0)):
		hand["taps"] = int(hand.get("taps", 0)) + TAPS_PER_SHAKE
		hand["next_shake"] = now + 0.1
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.05, 0.0)
	# Tap = Square up for a moment, then down again (the game counts the press).
	if now < float(hand.get("tap_until", 0.0)):
		return 0 if bool(hand.get("tap_up", false)) else PadBits.SQUARE
	if int(hand.get("taps", 0)) > 0:
		if bool(hand.get("tap_up", false)):
			hand["tap_up"] = false
			hand["taps"] = int(hand.taps) - 1
			hand["tap_until"] = now + TAP_DOWN
			return PadBits.SQUARE
		hand["tap_up"] = true
		hand["tap_until"] = now + TAP_UP
		return 0
	hand["tap_up"] = false
	return PadBits.SQUARE

func _end_grab(side: String, hand: Dictionary, now: float) -> int:
	hand.state = "empty"
	hand["taps"] = 0
	var other := "left" if side == "right" else "right"
	if hands[other].state == "assist": hands[other].state = "empty"
	# Let go right after swinging him: throw.
	if now - float(hand.get("swing_at", -10.0)) < THROW_WINDOW:
		(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.9, 0.12, 0.0)
		return PadBits.THROW
	return 0

func grabbing() -> bool:
	return hands.left.state in ["grab", "assist"] or hands.right.state in ["grab", "assist"]

func hand_empty(side: String) -> bool:
	return hands[side].state == "empty"

func holding_weapon() -> bool:
	return not weapon_hand().is_empty()

func _place_hand_view(side: String) -> void:
	var hand: Dictionary = hands[side]
	var controller: XRController3D = controllers[side]
	var show: bool = hand.state == "object" and not (hand.side == WEAPON)
	hand_views[side] = _set_view(controller, hand_views[side], ITEM, hand.id if show else -1)
	if hand_views[side] != null:
		var grip := _item_grip(side, hand.id)
		if not grip.is_empty():
			# vr_grips.json: real size, in the glove at its grip pose, fingers posed.
			var glove: Node3D = gloves[side]
			glove.hold_fingers_at_rest(VrGrips.fingers(grip, side))
			(hand_views[side] as Node3D).transform = glove.rest.scaled_local(Vector3.ONE * world_scale) * VrGrips.hand(grip).affine_inverse()
		else:
			# In the palm of the glove, not in front of the controller.
			(hand_views[side] as Node3D).transform = Transform3D.IDENTITY
			(hand_views[side] as Node3D).position = (palms[side] as Vector3) + Vector3(0, 0.02, -0.03) * world_scale
			_fit(hand_views[side], 0.11)
			(hand_views[side] as Node3D).scale *= world_scale

## The photo camera's lens (global) while a shot is taken, else null.
func photo_lens() -> Variant:
	if lens == null or not lens.active or not VrLens.takes_photos(lens.shown_id): return null
	if shot_clock > shot_at + SHOT_HOLD: return null
	return lens.camera.global_transform

## The hand holding the photo camera ("" when none, or with lenses off).
func camera_hand() -> String:
	if lens == null: return ""
	for side in hands:
		if hands[side].state == "object" and hands[side].side == ITEM and VrLens.takes_photos(hands[side].id) and hand_views[side] != null: return side
	return ""

## The magnified view in the eyepieces of the optic held at the eye (vr_lens.gd).
func _update_lens(delta: float) -> void:
	if lens == null: return
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state != "object" or hand.side != ITEM or not VrLens.has_optic(hand.id) or not bool(hand.get("at_eye", false)): continue
		if hand_views[side] == null: continue
		lens.show_lens(hand.id, (hand_views[side] as Node3D).global_transform, scene_view.camera if scene_view != null else null, delta)
		return
	lens.hide_lens()

func _place_static(now: float) -> void:
	# Radar: on the chest unless a hand holds it.
	var radar_hand := ""
	for side in hands:
		if hands[side].state == "radar": radar_hand = side
	if radar_hand.is_empty():
		radar.transform = _chest().scaled_local(Vector3.ONE * world_scale)
	else:
		var controller: XRController3D = controllers[radar_hand]
		var grip := _item_grip(radar_hand, RADAR_GRIP)
		if not grip.is_empty():
			var glove: Node3D = gloves[radar_hand]
			glove.hold_fingers_at_rest(VrGrips.fingers(grip, radar_hand))
			radar.transform = controller.transform * glove.rest.scaled_local(Vector3.ONE * world_scale) * VrGrips.hand(grip).affine_inverse()
		else:
			radar.transform = (controller.transform * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35)), (palms[radar_hand] as Vector3) + Vector3(0, 0.03, -0.09) * world_scale)).scaled_local(Vector3.ONE * world_scale)
	radar_material.set_shader_parameter("powered", not radar_hand.is_empty())
	if radar_rect.is_valid():
		var rect: Rect2 = radar_rect.call()
		var size := Vector2(radar_source.get_size())
		if rect.size.x > 0.0 and size.x > 0.0:
			radar_material.set_shader_parameter("region", Vector4(rect.position.x / size.x, rect.position.y / size.y, rect.size.x / size.x, rect.size.y / size.y))
	# Backpack: in the hand that holds it, screen towards the player.
	var bag_hand := ""
	for side in hands:
		if hands[side].state == "backpack": bag_hand = side
	backpack.visible = not bag_hand.is_empty()
	if backpack.visible:
		var controller: XRController3D = controllers[bag_hand]
		var at := controller.transform.origin + (head.transform.origin - controller.transform.origin).normalized() * 0.02
		var facing := (head.transform.origin - at)
		facing.y = 0
		if facing.length_squared() > 1e-4:
			backpack.transform = Transform3D(Basis.looking_at(-facing.normalized(), Vector3.UP), at + Vector3(0, 0.12, 0) * world_scale).scaled_local(Vector3.ONE * world_scale)
	# Hip holsters: boxes and what they hold, unless that object is in a hand.
	var in_hand := [-1, -1]
	for side in hands:
		if hands[side].state == "object": in_hand[hands[side].side] = hands[side].id
	var picking: bool = in_hand[ITEM] >= 0 or in_hand[WEAPON] >= 0
	for index in 2:
		var box: MeshInstance3D = holster_boxes[index]
		# The target boxes show while an object is held; the holstered object always shows.
		box.transparency = 0.0 if picking else 1.0
		box.position = _hip(index)
		box.rotation = _yaw_frame().basis.get_euler()
		box.scale = Vector3.ONE * world_scale
		var shown: int = holster[index] if holster[index] != in_hand[index] else -1
		holster_views[index] = _set_view(box, holster_views[index], index, shown)
		if holster_views[index] != null:
			(holster_views[index] as Node3D).position = Vector3.ZERO
			(holster_views[index] as Node3D).scale = Vector3.ONE
			(holster_views[index] as Node3D).rotation = Vector3(0, 0, deg_to_rad(90)) if index == WEAPON else Vector3.ZERO

class PadBits:
	const SQUARE := 1 << 7
	# Not a pad bit: asks the rig to send the native throw event.
	const THROW := 1 << 20
