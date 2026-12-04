extends Node3D
## VR body inventory: radar tablet behind the left shoulder, backpack, hip slots, items and
## weapons held in the hands, and empty-hand grabs. Child of the XROrigin3D; positions are
## origin-local.
##
##  - Body zones follow the torso, not the head (_update_body): looking around, a flinch or a
##    hit does not move them. Entering one with an empty hand gives a light tick.
##  - Radar: a tablet behind the neck. Either hand there and the grip takes it;
##    its screen turns on (live radar from the flat game image). Releasing it puts it back,
##    screen off.
##  - Backpack: either hand anywhere else behind the body and the grip; the backpack stays
##    in that hand and its screen shows owned items and weapons in 3D, six
##    per page. With the other hand, hold the trigger and drag sideways to turn pages; grip on
##    an entry to take it.
##  - Slots: one on each hip, both alike: any weapon or item fits in either. While an object is
##    held their green edges blink. Dropping it in a slot keeps it there (replacing what was
##    in it, which goes back to the backpack); dropping it anywhere else returns it to the
##    backpack. Weapons hang barrel down, grip to the back; items sit fitted inside the slot.
##  - Prone (crawling, also in ducts): the Nikita and the Stinger cannot be held (put away if in
##    a hand); every other weapon and item, the backpack, the hip slots and the radar tablet work
##    as standing (the tablet is black where the game shows no radar).
##  - Under water (Snake's head below the surface): no weapon can be held; items still work.
##  - Holding: grip holds (a weapon and an item, each in either hand), the trigger uses:
##    weapons fire (Square), items are switched on (equipped). Rations and medicine are used by
##    bringing them to the mouth, cigarettes are lit there (kept on); goggles, masks, box and bandana are put on by bringing them
##    to the face (grip at the face takes them off). The mine detector and the rope are on just
##    while held (the detector beeps over mines); the stealth camouflage is switched on and off
##    by the trigger and stays on after letting go (the gloves turn see-through). Releasing the grip sends a
##    holstered object back to its hip and leaves the hand empty (weapon/item unequipped).
##  - Fitted items: with the SOCOM in one hand and the suppressor in the other, a see-through
##    yellow suppressor shows in front of the barrel; the body armour shows one around the chest
##    while held. Letting go of the grip, or pulling the trigger, with the item inside its yellow
##    copy fits it: the suppressor goes on the gun (the game's own fitting, vr_firearm.gd), the
##    armour is worn on the chest. Neither is in the backpack then. Grip at the chest takes the
##    armour off again.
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
# Each half of a tap also lasts TAP_TICKS native game frames (VR states received, see
# native_ticks). With frame pipelining (transport.c) the game reads Godot's replies whenever
# they are ready, up to three frames' worth in one go, and keeps only the newest buttons: a
# 50 ms tap could fall between two reads and the press was lost. Lost presses leave the
# guard's faint above 0, he wakes when let go and raises the alarm.
const TAP_TICKS := 3
const THROW_WINDOW := 0.35
# Holding a guard with both hands and letting go of both together (this close in time) throws
# him, the judo throw of the original.
const BOTH_RELEASE := 0.35
# Holding a guard still chokes him by itself: a Square press every AUTO_SQUEEZE_EVERY, up to
# AUTO_SQUEEZES after the grab. With the grab press that is 9: his faint (10) reaches 0, so a
# guard let go (or breaking free) lies knocked out instead of turning round and raising the
# alarm. Ten presses snap his neck, so only shaking him kills.
const AUTO_SQUEEZE_EVERY := 0.3
const AUTO_SQUEEZES := 8
const JOB_TIMEOUT := 2.5
# Guard contact, shaped like his native target box (300 wide, 1000 up and down from his
# centre): the hand may touch anywhere from his feet to his head, up to GUARD_REACH from his axis.
const GUARD_REACH := 0.6
const GUARD_HEIGHT := 1.0

const CONSUMABLES := [13, 14, 15]
# Put on at the face/head and kept on after letting go.
const WEARABLES := [2, 3, 4, 5, 6, 7, 11]
# Put on at the mouth and kept on (smoked) after letting go: cigarettes. Grip at the face takes them back.
const CIGS := 0
const MOUTH_WEAR := [CIGS]
const STEALTH := 10
# Ketchup (d_blood.c): lying still with it on, a Circle press bursts it where the game allows
# it (the cell), the fake-death trick. Held while prone it is switched on and squeezed by
# itself once Snake has lain still a moment; the trigger squeezes it again.
const KETCHUP := 9
const KETCHUP_STILL := 0.6
const KETCHUP_PRESS := 0.2
const MINE_DETECTOR := 19
const ROPE := 21
# On while held, off when let go: mine detector, rope.
const HELD_ON := [MINE_DETECTOR, ROPE]
# Mine detector search head in the model frame (vr_models/items/vr_item_mine_detector.glb).
const MINE_HEAD := Vector3(0.0, -0.465, -0.62)
# Beeps while the head passes over a mine: horizontal reach and height above it (real metres).
const MINE_REACH := 0.4
const MINE_HEIGHT := 1.2
const BEEP_SLOW := 0.5
const BEEP_FAST := 0.06
const BODY_ARMOR := 8
const SUPPRESSOR := 23
# Fitted where their yellow copy shows: the suppressor on the SOCOM, the armour on the chest.
const FITTED := [BODY_ARMOR, SUPPRESSOR]
const FIT_REACH := 0.08
# The worn vest (vr_item_body_armor.glb: origin at its bottom edge, front -Z, plates up to
# 0.5 m) hangs from the shoulders, in the torso frame (x right, y up, z back, from the neck).
const VEST_SPOT := Vector3(0.0, -0.74, 0.0)
# Its front plate: where the held vest is put on and an empty hand takes it off.
const CHEST_SPOT := Vector3(0.0, -0.42, -0.1)
const CHEST_REACH := 0.2
# After fitting the suppressor the game holds it as the equipped item until the SOCOM is rebuilt.
const FIT_SETTLE := 1.0
# The worn armour is put on again as soon as no other item is on (the game equips one item at a
# time), unless an item was asked for this recently.
const ARMOR_RETRY := 0.5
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
# Hip slots (0 left, 1 right): {} or {"side": ITEM/WEAPON, "id": id}. Either takes anything.
var holster: Array = [{}, {}]
const SLOT_SIZE := Vector3(0.12, 0.17, 0.1)
const SLOT_EDGE := 0.004
# Items fill at most this share of the slot on every axis.
const ITEM_FILL := 0.9
const SLOT_BLINK_HZ := 1.5
# Native stance (VR exchange, set by vr_rig.gd): 0 standing, 1 crouching, 2 prone (ducts too).
const PRONE := 2
# Weapons that cannot be held lying down (or in a duct): Nikita, Stinger.
const NOT_PRONE := [3, 4]
# Set by vr_rig.gd: Snake's head is under water (no weapon then).
var underwater := false
# Body (torso) facing: see _update_body.
const BODY_TWIST := 40.0
const BODY_DEADZONE := 8.0
const BODY_SETTLE := 1.2
const NECK_FORWARD := 0.08
# Tablet behind the neck, at the nape (neck frame: x right, y up, z back), and its grab sphere:
# a hand behind the neck, from the back of the head down to the top of the shoulder blades.
const TABLET_SPOT := Vector3(0.0, -0.12, 0.06)
const TABLET_REACH := 0.17
# Behind this plane (metres behind the neck) is the back.
const BACK_PLANE := 0.02
var body_forward := Vector3.ZERO
var stance := 0
var slot_materials: Array = []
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
# Native game frames seen (one VR state each, counted by vr_rig.exchange); -1 = unknown
# (taps then last only TAP_UP / TAP_DOWN).
var native_ticks := -1
var face_direction := Vector3.ZERO
var gameplay := false
# XROrigin world scale: tablet, holsters and views keep their real size.
var world_scale := 1.0
var guns := VrGuns.new()
var items := VrItems.new()
var adopted := false
# Grabbable guard centres (origin-local), from the native targets.
var targets: Array = []
# Set by the rig: the SOCOM's yellow suppressor guide (vr_firearm.gd suppressor_fit /
# show_suppressor_fit). suppressor_fit returns its global transform, or null when the gun in
# the hand takes none.
var suppressor_fit := Callable()
var suppressor_hint := Callable()
var fitting_until := -10.0
var armor_worn := false
var armor_view: Node3D
var armor_guide: Node3D
var armor_guide_material := StandardMaterial3D.new()
var item_asked_at := -10.0
# Mines near Snake (global), from the native state; the detector beeps over them.
var mines: Array = []
var beep := AudioStreamPlayer.new()
var next_beep := 0.0
# Closeness 0..1 of the mine under the held detector (0 = none), for tests.
var mine_signal := 0.0
# The stealth camouflage was switched on by the trigger: it stays on without a hand.
var stealth_on := false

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
	beep.name = "MineBeep"
	beep.stream = _beep_stream()
	beep.volume_db = -6.0
	add_child(beep)
	if VrLens.requested():
		lens = VrLens.new()
		add_child(lens)
		lens.setup(layer)
	for index in 2:
		var slot := Node3D.new()
		var edges := Node3D.new()
		edges.name = "Edges"
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.25, 1.0, 0.35, 0.9)
		_build_edges(edges, material)
		slot.add_child(edges)
		add_child(slot)
		holster_boxes.append(slot)
		slot_materials.append(material)

## The twelve edges of a slot: thin green bars, no faces.
func _build_edges(parent: Node3D, material: Material) -> void:
	var half := SLOT_SIZE / 2.0
	for axis in 3:
		var a := (axis + 1) % 3
		var b := (axis + 2) % 3
		for corner in 4:
			var bar := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			var size := Vector3.ONE * SLOT_EDGE
			size[axis] = SLOT_SIZE[axis] + SLOT_EDGE
			mesh.size = size
			mesh.material = material
			bar.mesh = mesh
			var at := Vector3.ZERO
			at[a] = half[a] * (1.0 if corner & 1 else -1.0)
			at[b] = half[b] * (1.0 if corner & 2 else -1.0)
			bar.position = at
			bar.layers = layer
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(bar)

## ---------------------------------------------------------------- body anchors

static func _flat_forward(basis: Basis) -> Vector3:
	var forward := -basis.z
	forward.y = 0
	if forward.length_squared() < 1e-4:
		# Looking straight up or down: the head's up (or down) points where the face is.
		forward = basis.y if basis.z.y > 0.0 else -basis.y
		forward.y = 0
	return forward.normalized() if forward.length_squared() > 1e-4 else Vector3.FORWARD

## The torso's facing, as VR games estimate it (Alyx, Boneworks): looking around does not turn
## the body. It follows the head only when the head turns past BODY_TWIST, and settles back
## behind it at BODY_SETTLE while the head stays turned less (so a flinch, a hit or a glance
## over the shoulder leaves the back, shoulders and hips where they were).
func _update_body(delta: float) -> void:
	var looking := _flat_forward(head.transform.basis)
	if body_forward == Vector3.ZERO:
		body_forward = looking
		return
	var twist := body_forward.signed_angle_to(looking, Vector3.UP)
	var limit := deg_to_rad(BODY_TWIST)
	if absf(twist) > limit:
		body_forward = body_forward.rotated(Vector3.UP, twist - signf(twist) * limit)
	elif absf(twist) > deg_to_rad(BODY_DEADZONE):
		body_forward = body_forward.rotated(Vector3.UP, twist * clampf(BODY_SETTLE * delta, 0.0, 1.0))
	body_forward = body_forward.normalized()

func _yaw_frame() -> Transform3D:
	var local := head.transform
	var forward := body_forward if body_forward != Vector3.ZERO else _flat_forward(local.basis)
	# Turning about the neck, not the eyes: the eyes sit NECK_FORWARD in front of it.
	var neck := local.origin + local.basis * Vector3(0, 0, NECK_FORWARD)
	neck.y = local.origin.y
	return Transform3D(Basis.looking_at(forward, Vector3.UP), neck)

func _body_point(offset: Vector3, height_ratio: float = -1.0) -> Vector3:
	var frame := _yaw_frame()
	var point := frame * offset
	if height_ratio >= 0.0: point.y = maxf(head.transform.origin.y * height_ratio, 0.25)
	return point

## The radar tablet at rest: behind the neck (hidden until a hand takes it).
func _shoulder() -> Transform3D:
	var frame := _yaw_frame()
	return Transform3D(frame.basis, _body_point(TABLET_SPOT))

## The tablet's grab zone: a sphere behind the neck (either hand). It wins over
## the backpack, which takes everything else behind the body.
func _at_shoulder(position: Vector3) -> bool:
	return position.distance_to(_body_point(TABLET_SPOT)) < TABLET_REACH

## Slot 0 on the left hip, slot 1 on the right.
func _hip(index: int) -> Vector3:
	return _body_point(Vector3(-0.21 if index == 0 else 0.21, 0, -0.04), 0.55)

func _slot_of(object_side: int, id: int) -> int:
	for index in 2:
		var slot: Dictionary = holster[index]
		if not slot.is_empty() and int(slot.side) == object_side and int(slot.id) == id: return index
	return -1

## The slot whose box the hand is in, -1 for none.
func _slot_near(position: Vector3, reach: float) -> int:
	var best := -1
	for index in 2:
		var distance := position.distance_to(_hip(index))
		if distance < reach and (best < 0 or distance < position.distance_to(_hip(best))): best = index
	return best

## A slot keeps only what is still owned: a used-up item (last ration, medicine...) or a spent
## weapon (last claymore, grenade, C4) leaves its slot empty. Scripted scenes that list nothing
## leave the slots alone.
func _drop_used_up() -> void:
	if _snapshot().get("entries", []).is_empty(): return
	var owned := _owned()
	for index in 2:
		var slot: Dictionary = holster[index]
		if slot.is_empty(): continue
		var still := false
		for entry in owned:
			if int(entry.side) == int(slot.side) and int(entry.id) == int(slot.id): still = true
		if not still: holster[index] = {}

func _unstow(object_side: int, id: int) -> void:
	for index in 2:
		if _slot_of(object_side, id) == index: holster[index] = {}

## Puts an object in a slot without a hand: a free one (weapons try the right first, items the
## left), else the one holding the same kind.
func _stow(object_side: int, id: int) -> void:
	if _slot_of(object_side, id) >= 0: return
	var order := [1, 0] if object_side == WEAPON else [0, 1]
	for index in order:
		if (holster[index] as Dictionary).is_empty():
			holster[index] = {"side": object_side, "id": id}
			return
	for index in order:
		if int(holster[index].side) == object_side:
			holster[index] = {"side": object_side, "id": id}
			return

## Under water no weapon can be held; prone (crawling, ducts) the launchers cannot.
func _allowed(object_side: int, id: int) -> bool:
	if object_side != WEAPON: return true
	if underwater: return false
	return stance != PRONE or not NOT_PRONE.has(id)

func prone() -> bool:
	return stance == PRONE

## Ketchup held while lying down: on, then a Circle press once Snake lies still (the left stick
## released), again on each trigger pull. Standing up re-arms the automatic squeeze.
func _squeeze_ketchup(hand: Dictionary, controller: XRController3D, trigger_pressed: bool, now: float) -> int:
	if _equipped(ITEM) != KETCHUP:
		if requests.item == KEEP and shot_clock - item_asked_at > ARMOR_RETRY: _queue("equip", ITEM, KETCHUP)
		hand["still_since"] = now
		return 0
	var stick: Vector2 = (controllers.left as XRController3D).get_vector2(&"primary") if controllers.has("left") else Vector2.ZERO
	if stick.length() > 0.2 or not hand.has("still_since"): hand["still_since"] = now
	var still := now - float(hand.get("still_since", now)) >= KETCHUP_STILL
	if trigger_pressed or (still and not bool(hand.get("squeezed", false))):
		hand["squeezed"] = true
		hand["squeeze_until"] = now + KETCHUP_PRESS
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.15, 0.0)
	return PadBits.CIRCLE if now < float(hand.get("squeeze_until", -1.0)) else 0

## The backpack: anywhere behind the body (back, shoulders, behind the head, low back), as a
## large forgiving zone; the tablet's sphere and the hip slots are carved out of it.
func _behind_body(position: Vector3) -> bool:
	var local := _yaw_frame().affine_inverse() * position
	return local.z > BACK_PLANE and local.y < 0.3 and position.y > head.transform.origin.y * 0.3

## What an empty hand at this point would take: "radar", "backpack" or "".
func _zone(position: Vector3) -> String:
	if _at_shoulder(position): return "radar"
	if position.distance_to(_hip(0)) < REACH * 1.3 or position.distance_to(_hip(1)) < REACH * 1.3: return ""
	return "backpack" if _behind_body(position) else ""

## A hand at the face or on top of the head (where worn items are taken off), never behind it.
func _on_head(position: Vector3) -> bool:
	if position.distance_to(_face()) < FACE_REACH: return true
	return (_head_frame().affine_inverse() * position).z < 0.1 and position.distance_to(_head_frame() * Vector3(0, 0.1, 0.02)) < FACE_REACH

## The face turns with the head (not with the torso): level frame at the eyes.
func _head_frame() -> Transform3D:
	return Transform3D(Basis.looking_at(_flat_forward(head.transform.basis), Vector3.UP), head.transform.origin)

func _mouth() -> Vector3:
	return _head_frame() * Vector3(0, -0.09, -0.07)

func _face() -> Vector3:
	return _head_frame() * Vector3(0, -0.02, -0.08)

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

## The view's contents' box in the view's own frame (its own transform left out).
static func _bounds(view: Node3D) -> AABB:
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
	return box

static func _fit(view: Node3D, size: float) -> void:
	var box := _bounds(view)
	var longest := box.get_longest_axis_size() if box.has_volume() else size
	view.scale = Vector3.ONE * (size / longest if longest > 0.0 else 1.0)

## How an object sits in a slot (slot frame: x right, y up, z back). Weapons hang barrel
## (-Z) down and grip (-Y) back, held at their grip; items are centred and shrunk to fit inside.
static func _slot_pose(view: Node3D, object_side: int, id: int) -> Transform3D:
	if view.has_meta("slot_pose"): return view.get_meta("slot_pose")
	var bounds := _bounds(view)
	var pose := Transform3D.IDENTITY
	if object_side == WEAPON and VrOrdnance.is_grenade(id):
		# Grenades stand upright in the slot (fuze up, model +Y), like the guns hang.
		pose = Transform3D(Basis.IDENTITY, -bounds.get_center())
	elif object_side == WEAPON:
		var turn := Basis(Vector3.RIGHT, deg_to_rad(-90))
		var anchor := bounds.get_center()
		if VrGuns.has_model(id): anchor = VrGuns.gun_in_hand(id).affine_inverse().origin
		pose = Transform3D(turn, -(turn * anchor))
	else:
		var fill := 1.0
		for axis in 3:
			if bounds.size[axis] > 1e-4: fill = minf(fill, SLOT_SIZE[axis] * ITEM_FILL / bounds.size[axis])
		pose = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * fill), -bounds.get_center() * fill)
	view.set_meta("slot_pose", pose)
	return pose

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
		# Worn on the chest / being fitted on the gun: part of the body, not in the backpack.
		if entry.side == ITEM and entry.id == BODY_ARMOR and armor_worn: continue
		if entry.side == ITEM and entry.id == SUPPRESSOR and shot_clock < fitting_until: continue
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
	else:
		requests.item = id
		item_asked_at = shot_clock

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
	_update_body(delta)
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
	_enforce_limits()
	_keep_armor_on()
	_keep_ration_ready()
	# Another item switched on (one at a time in the game): the camouflage is off.
	if stealth_on and _equipped(ITEM) != STEALTH and requests.item == KEEP and shot_clock - item_asked_at > ARMOR_RETRY:
		stealth_on = false
	var bits := 0
	var backpack_hand := ""
	for side in ["left", "right"]:
		if hands[side].state == "backpack": backpack_hand = side
	for side in ["left", "right"]:
		bits |= _update_hand(side, now, delta, backpack_hand, magazine_busy)
	_update_fit_guides()
	_place_static(now)
	_update_mine_detector(now)
	_update_lens(delta)
	return bits

## Something equipped outside the hands (save, cutscene, start of a stage) goes to its holster
## and is put away, so the hands start empty; worn items stay worn.
func _adopt_equipped() -> void:
	var weapon := _equipped(WEAPON)
	if weapon >= 0 and not _in_hand(WEAPON, weapon):
		_stow(WEAPON, weapon)
		_queue("equip", WEAPON, -1)
	var item := _equipped(ITEM)
	if item == BODY_ARMOR and not _in_hand(ITEM, item):
		armor_worn = true
	elif item == STEALTH and not _in_hand(ITEM, item):
		stealth_on = true
	elif item >= 0 and not _kept_on(item) and not _in_hand(ITEM, item):
		if WEARABLES.has(item) or MOUTH_WEAR.has(item):
			worn[item] = true
		else:
			_stow(ITEM, item)
			_queue("equip", ITEM, -1)

## Under water (every weapon) or lying down / in a duct (the launchers): a weapon that cannot
## be held there is put away, as if let go (back to its slot or the backpack).
func _enforce_limits() -> void:
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state == "object" and not _allowed(int(hand.side), int(hand.id)):
			hand.erase("by_trigger")
			_release(side, Vector3(INF, INF, INF))
	# Drawn without a hand (e.g. just before diving or lying down): put away too.
	var weapon := _equipped(WEAPON)
	if weapon >= 0 and not _allowed(WEAPON, weapon) and pending_unequip < 0:
		_queue("equip", WEAPON, -1)

## Items that stay on without a hand: worn ones, the armour on the chest, the suppressor while
## the game fits it.
func _kept_on(item: int) -> bool:
	return worn.has(item) or (item == BODY_ARMOR and armor_worn) or (item == SUPPRESSOR and shot_clock < fitting_until) or (item == STEALTH and stealth_on)

## The game equips one item at a time: the worn armour protects while it is the item, so it is
## put on again whenever no other item is on. It comes off when it is no longer owned.
func _keep_armor_on() -> void:
	if not armor_worn: return
	var listed := false
	var owned := false
	for entry in _snapshot().get("entries", []):
		if int(entry.side) != ITEM or int(entry.id) < 0: continue
		listed = true
		if int(entry.id) == BODY_ARMOR and int(entry.quantity) > 0: owned = true
	# Without any item listed (scripted scenes switch equipment off) nothing is known.
	if listed and not owned:
		armor_worn = false
		return
	if _equipped(ITEM) == -1 and requests.item == KEEP and shot_clock - item_asked_at > ARMOR_RETRY:
		_queue("equip", ITEM, BODY_ARMOR)

## A ration in a hip slot is "equipped" as in the original: the game eats it by itself when
## Snake's life runs out (sna_init.c). It is switched on whenever no other item is on (the
## worn armour comes first), so holding or wearing something else still wins.
const RATION := 13
func _keep_ration_ready() -> void:
	if armor_worn or _slot_of(ITEM, RATION) < 0: return
	if _equipped(ITEM) != -1 or requests.item != KEEP or shot_clock - item_asked_at <= ARMOR_RETRY: return
	for side in hands:
		if hands[side].state == "object" and int(hands[side].side) == ITEM: return
	for entry in _owned():
		if int(entry.side) == ITEM and int(entry.id) == RATION:
			_queue("equip", ITEM, RATION)
			return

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
	# Feel the zones: a light tick when the empty hand enters the tablet's or the backpack's.
	var zone := _zone(position) if hand.state == "empty" else ""
	if zone != String(hand.get("zone", "")) and not zone.is_empty():
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.3 if zone == "radar" else 0.15, 0.03, 0.0)
	hand["zone"] = zone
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
	elif hand.state == "empty" and grip_pressed and armor_worn and _hand_with(ITEM).is_empty() and not bool(magazine_busy.call(side)) and _at_chest(position):
		# Grip at the chest takes the worn armour back into the hand.
		armor_worn = false
		if _equipped(ITEM) == BODY_ARMOR: _queue("equip", ITEM, -1)
		_hold(side, ITEM, BODY_ARMOR, "backpack")
	elif hand.state == "empty" and not bool(magazine_busy.call(side)):
		if grip_pressed: _grab(side, position, backpack_hand, now)
		# The trigger alone also grabs an enemy (spec: trigger or grip on contact).
		# (Not while the other hand holds the backpack: the trigger turns its pages.)
		elif trigger_pressed and not grip and (backpack_hand.is_empty() or backpack_hand == side): _reach_grab(side, position, now)
	elif hand.state == "assist":
		if (not grip and not trigger) or hands[other].state != "grab":
			if hands[other].state == "grab": hands[other]["assist_left_at"] = now
			hand.state = "empty"
	elif hand.state == "grab":
		if not grip and not trigger:
			var assisted: bool = hands[other].state == "assist" and (hands[other].grip or hands[other].trigger)
			if assisted:
				# Keep holding with the other hand.
				hands[other].state = "grab"
				hands[other]["grab_since"] = hand.grab_since
				hands[other]["taps"] = 0
				hands[other]["swing_at"] = hand.get("swing_at", -10.0)
				hands[other]["auto_squeezes"] = hand.get("auto_squeezes", AUTO_SQUEEZES)
				hands[other]["next_squeeze"] = hand.get("next_squeeze", 0.0)
				hands[other]["assist_left_at"] = now
				hand.state = "empty"
			else:
				return _end_grab(side, hand, now)
	elif hand.state == "object" and bool(hand.get("by_trigger", false)):
		# Taken off the face with the trigger: held while the trigger or grip is held.
		if not grip and not trigger:
			hand.erase("by_trigger")
			if not _fit_held(side): _release(side, position)
	elif grip_released and hand.state != "empty":
		# Let go inside its yellow copy, a fitted item goes on; anything else is let go.
		if not _fit_held(side): _release(side, position)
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
				elif FITTED.has(hand.id):
					# Never switched on in the hand: the trigger fits it when inside its yellow copy.
					if trigger_pressed: _fit_held(side)
				elif HELD_ON.has(hand.id):
					# On while held (the trigger does nothing): asked again if the game dropped it.
					if _equipped(ITEM) != hand.id and requests.item == KEEP and shot_clock - item_asked_at > ARMOR_RETRY:
						_queue("equip", ITEM, hand.id)
				elif hand.id == KETCHUP and stance == PRONE:
					bits |= _squeeze_ketchup(hand, controller, trigger_pressed, now)
					hand["prone_held"] = true
				elif hand.id == KETCHUP and bool(hand.get("prone_held", false)):
					# Up again: the next lie-down squeezes by itself again.
					for key in ["prone_held", "squeezed", "still_since", "squeeze_until"]: hand.erase(key)
				elif hand.id == STEALTH:
					if trigger_pressed:
						stealth_on = not (stealth_on and _equipped(ITEM) == STEALTH)
						_queue("equip", ITEM, STEALTH if stealth_on else -1)
						controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5 if stealth_on else 0.25, 0.08, 0.0)
				elif trigger_pressed and not bool(hand.get("by_trigger", false)):
					_queue("equip", ITEM, -1 if _equipped(ITEM) == hand.id else hand.id)
				# A worn item taken off can be put on again once it has left the face.
				if WEARABLES.has(hand.id) and position.distance_to(_face()) > FACE_REACH * 1.6: hand.erase("used")
				if MOUTH_WEAR.has(hand.id) and position.distance_to(_mouth()) > MOUTH_REACH * 2.0: hand.erase("used")
				if MOUTH_WEAR.has(hand.id) and position.distance_to(_mouth()) < MOUTH_REACH and not hand.get("used", false):
					hand["used"] = true
					worn.clear()
					worn[hand.id] = true
					_queue("equip", ITEM, hand.id)
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
					hand.state = "empty"
					_unstow(ITEM, hand.id)
				elif CONSUMABLES.has(hand.id) and position.distance_to(_mouth()) < MOUTH_REACH and not hand.get("used", false):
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
					_unstow(ITEM, hand.id)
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
	for key in ["prone_held", "squeezed", "still_since", "squeeze_until"]: hand.erase(key)
	# Radar tablet behind the neck (either hand).
	if _zone(position) == "radar":
		hand.state = "radar"
		return
	# Whatever sits in the slot the hand is in (either hip, any kind): the hips win over the
	# backpack.
	for index in 2:
		var slot: Dictionary = holster[index]
		if slot.is_empty() or position.distance_to(_hip(index)) >= REACH: continue
		if _hand_with(int(slot.side)).is_empty() and _allowed(int(slot.side), int(slot.id)):
			_hold(side, int(slot.side), int(slot.id), "hip")
			return
	# Backpack behind the head or hips (but not at a slot).
	var at_hip := position.distance_to(_hip(0)) < REACH * 1.3 or position.distance_to(_hip(1)) < REACH * 1.3
	if backpack_hand.is_empty() and not at_hip and _zone(position) == "backpack":
		hand.state = "backpack"
		return
	# Entry on the open backpack screen.
	if not backpack_hand.is_empty() and backpack_hand != side:
		var card := backpack.card_at(_on_backpack(position))
		var entry: Dictionary = backpack.slots[card].entry if card >= 0 else {}
		if not entry.is_empty():
			# The camouflage is taken out still on: the trigger in the hand switches it off.
			var stealth_back: bool = int(entry.side) == ITEM and int(entry.id) == STEALTH and _hand_with(ITEM).is_empty()
			if _equipped(entry.side) == entry.id and not _in_hand(entry.side, entry.id) and not stealth_back:
				# Taking what is already on takes it off: it stays in the backpack.
				worn.erase(entry.id)
				_queue("equip", entry.side, -1)
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
			elif not _allowed(int(entry.side), int(entry.id)):
				# Under water no weapon comes out; prone / in a duct no launcher.
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
			elif _hand_with(entry.side).is_empty():
				_hold(side, entry.side, entry.id, "backpack")
			else:
				# A hand already holds one of that kind: the entry goes straight to a slot.
				_stow(int(entry.side), int(entry.id))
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
		hand.erase("assist_left_at")
		hand["throw_at"] = -1.0
		hand["auto_squeezes"] = 0
		hand["next_squeeze"] = now + 0.1 + AUTO_SQUEEZE_EVERY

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
	elif HELD_ON.has(id): _queue("equip", ITEM, id)
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)

func _release(side: String, position: Vector3) -> void:
	var hand: Dictionary = hands[side]
	if hand.state == "object":
		var object_side: int = hand.side
		var id: int = hand.id
		var target := _slot_near(position, REACH * 1.2)
		if target >= 0:
			# Into this slot (either one, any kind); what was in it goes back to the backpack.
			_unstow(object_side, id)
			holster[target] = {"side": object_side, "id": id}
		elif hand.source == "hip" and _slot_of(object_side, id) >= 0:
			pass # back to its slot
		else:
			_unstow(object_side, id)
		# The hand is left empty: put the weapon away, switch the held item off (not worn ones).
		if object_side == WEAPON and _equipped(WEAPON) == id:
			if keep_weapon.is_valid() and bool(keep_weapon.call()): pending_unequip = id
			else: _queue("equip", WEAPON, -1)
		elif object_side == ITEM and (_equipped(ITEM) == id or (HELD_ON.has(id) and requests.item == id)) and not _kept_on(id):
			# Whatever is worn at the face goes on again (the game equips one item at a time).
			var back_on := -1
			for on in worn:
				if int(on) != id: back_on = int(on)
			_queue("equip", ITEM, back_on)
	hand.state = "empty"

## ---------------------------------------------------------------- fitted items

func _at_chest(position: Vector3) -> bool:
	return position.distance_to(_body_point(CHEST_SPOT)) < CHEST_REACH

## Where the vest hangs when worn (origin-local).
func _vest_frame() -> Transform3D:
	var frame := _yaw_frame()
	return Transform3D(frame.basis, _body_point(VEST_SPOT)).scaled_local(Vector3.ONE * world_scale)

## Centre of the object a hand holds (origin-local): the middle of its model, else the palm.
func _held_centre(side: String) -> Vector3:
	var view: Node3D = hand_views.get(side)
	if view == null or not view.is_inside_tree(): return _hand_position(side)
	return _local_of_point(view.global_transform * _bounds(view).get_center())

func _local_of_point(point: Vector3) -> Vector3:
	return global_transform.affine_inverse() * point if is_inside_tree() else point

## Where the item held in this hand goes (origin-local), or null: the suppressor in front of the
## barrel of the SOCOM in the other hand, the armour on the chest.
func _fit_spot(side: String, id: int) -> Variant:
	if id == BODY_ARMOR: return _body_point(CHEST_SPOT)
	if id != SUPPRESSOR or not suppressor_fit.is_valid(): return null
	var other := "left" if side == "right" else "right"
	if not _in_hand(WEAPON, 0) or weapon_hand() != other or _equipped(WEAPON) != 0: return null
	var spot = suppressor_fit.call()
	return _local_of_point((spot as Transform3D).origin) if spot is Transform3D else null

## The item held in this hand is inside its yellow copy.
func _fit_touching(side: String, id: int) -> bool:
	var spot = _fit_spot(side, id)
	if spot == null: return false
	if id == BODY_ARMOR:
		# The vest at the chest: its middle there, or the hand that holds it against the chest.
		return _held_centre(side).distance_to(spot) < CHEST_REACH or _at_chest(_hand_position(side))
	return _held_centre(side).distance_to(spot) < FIT_REACH * world_scale

## Fits the item this hand holds when it is inside its yellow copy; true when it did.
func _fit_held(side: String) -> bool:
	var hand: Dictionary = hands[side]
	if hand.state != "object" or int(hand.side) != ITEM or not FITTED.has(int(hand.id)): return false
	var id := int(hand.id)
	if not _fit_touching(side, id): return false
	hand.erase("by_trigger")
	hand.state = "empty"
	_unstow(ITEM, id)
	if id == SUPPRESSOR:
		# Equipped as the item, as the original menu does: the game fits it on the SOCOM it
		# holds (socom.c) and takes the item away.
		fitting_until = shot_clock + FIT_SETTLE
		_queue("equip", ITEM, SUPPRESSOR)
		var other := "left" if side == "right" else "right"
		(controllers[other] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.08, 0.0)
	else:
		# One item at a time: whatever was worn at the face comes off.
		worn.clear()
		armor_worn = true
		_queue("equip", ITEM, BODY_ARMOR)
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.08, 0.0)
	return true

## The yellow copies: the suppressor's on the gun (vr_firearm.gd), the vest's around the chest.
func _update_fit_guides() -> void:
	var suppressor_state := 0
	var armor_state := 0
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state != "object" or int(hand.side) != ITEM: continue
		var id := int(hand.id)
		if not FITTED.has(id) or _fit_spot(side, id) == null: continue
		var state := 2 if _fit_touching(side, id) else 1
		if id == SUPPRESSOR: suppressor_state = state
		else: armor_state = state
	if suppressor_hint.is_valid(): suppressor_hint.call(suppressor_state)
	_show_armor_guide(armor_state)

func _show_armor_guide(state: int) -> void:
	if state > 0 and armor_guide == null:
		armor_guide = _make_view(ITEM, BODY_ARMOR)
		armor_guide_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		armor_guide_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		armor_guide_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		for mesh in armor_guide.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).material_override = armor_guide_material
		add_child(armor_guide)
	if armor_guide == null: return
	armor_guide.visible = state > 0
	armor_guide_material.albedo_color = Color(1.0, 0.85, 0.1, 0.6 if state > 1 else 0.3)
	if state > 0: armor_guide.transform = _vest_frame()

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
	if int(hand.get("auto_squeezes", AUTO_SQUEEZES)) < AUTO_SQUEEZES and now >= float(hand.get("next_squeeze", 0.0)):
		hand["taps"] = int(hand.get("taps", 0)) + 1
		hand["auto_squeezes"] = int(hand.auto_squeezes) + 1
		hand["next_squeeze"] = now + AUTO_SQUEEZE_EVERY
	# Tap = Square up for a moment, then down again (the game counts the press).
	if now < float(hand.get("tap_until", 0.0)) or (native_ticks >= 0 and native_ticks < int(hand.get("tap_ticks_until", 0))):
		return 0 if bool(hand.get("tap_up", false)) else PadBits.SQUARE
	if int(hand.get("taps", 0)) > 0:
		hand["tap_ticks_until"] = native_ticks + TAP_TICKS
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
	# Let go right after swinging him, or of both hands together: throw.
	var both := now - float(hand.get("assist_left_at", -10.0)) < BOTH_RELEASE
	hand.erase("assist_left_at")
	if both or now - float(hand.get("swing_at", -10.0)) < THROW_WINDOW:
		(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.9, 0.12, 0.0)
		return PadBits.THROW
	return 0

## ---------------------------------------------------------------- mine detector

## Held and on: beeps (and ticks the controller) faster the closer its search head passes over
## a mine.
func _update_mine_detector(now: float) -> void:
	mine_signal = 0.0
	var side := _hand_with(ITEM)
	if side.is_empty() or int(hands[side].id) != MINE_DETECTOR or _equipped(ITEM) != MINE_DETECTOR: return
	var closeness := mine_closeness(_mine_head(side))
	mine_signal = closeness
	if closeness <= 0.0:
		next_beep = 0.0
		return
	if now < next_beep: return
	next_beep = now + lerpf(BEEP_SLOW, BEEP_FAST, closeness)
	beep.pitch_scale = 1.0 + 0.35 * closeness
	if beep.is_inside_tree(): beep.play()
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.25 + 0.55 * closeness, 0.03, 0.0)

## Where the held detector's search head is (global).
func _mine_head(side: String) -> Vector3:
	var view: Node3D = hand_views.get(side)
	if view != null and view.is_inside_tree(): return view.global_transform * MINE_HEAD
	var controller: XRController3D = controllers[side]
	return controller.global_transform.origin if controller.is_inside_tree() else _hand_position(side)

## 0 when no mine is under the point (global), rising to 1 straight over one.
func mine_closeness(point: Vector3) -> float:
	var scale := maxf(world_scale, 1e-3)
	var best := 0.0
	for mine in mines:
		var offset: Vector3 = (point - (mine as Vector3)) / scale
		if offset.y < -0.25 or offset.y > MINE_HEIGHT: continue
		var across := Vector2(offset.x, offset.z).length()
		if across < MINE_REACH: best = maxf(best, 1.0 - across / MINE_REACH)
	return best

## A short sine beep (the detector's tone).
static func _beep_stream() -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * 0.05)
	var data := PackedByteArray()
	data.resize(count * 2)
	for index in count:
		var t := float(index) / rate
		var envelope := minf(1.0, minf(index, count - index) / (rate * 0.005))
		data.encode_s16(index * 2, int(sin(TAU * 2000.0 * t) * envelope * 20000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream

## The stealth camouflage is on: the gloves are drawn see-through.
func cloaked() -> bool:
	return gameplay and _equipped(ITEM) == STEALTH

func grabbing() -> bool:
	return hands.left.state in ["grab", "assist"] or hands.right.state in ["grab", "assist"]

func hand_empty(side: String) -> bool:
	return hands[side].state == "empty"

## A grenade was thrown: the hand that held it is left empty (as if let go away from the hip
## slots), so the next one is taken again from the backpack, or from the hip slot it came from.
## The weapon is put away once the throw is over (keep_weapon -> pending_unequip).
func empty_weapon_hand() -> void:
	var side := weapon_hand()
	if side.is_empty(): return
	hands[side].erase("by_trigger")
	_release(side, Vector3(INF, INF, INF))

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
	# Radar: behind the neck unless a hand holds it.
	var radar_hand := ""
	for side in hands:
		if hands[side].state == "radar": radar_hand = side
	# At rest it is hidden: on the back it is never in sight, and looking down it must not
	# show under the chin as if on the chest.
	radar.visible = not radar_hand.is_empty()
	if radar_hand.is_empty():
		radar.transform = _shoulder().scaled_local(Vector3.ONE * world_scale)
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
	# The worn vest on the torso, part of the body.
	if armor_worn and armor_view == null:
		armor_view = _make_view(ITEM, BODY_ARMOR)
		add_child(armor_view)
	if armor_view != null:
		armor_view.visible = armor_worn
		if armor_worn: armor_view.transform = _vest_frame()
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
	# Hip slots: green edges blinking while an object is held (steady when the hand is in one),
	# and what each holds, unless that object is in a hand. A weapon that cannot be held now
	# (under water, a launcher prone) is not shown in its slot.
	var in_hand: Array = []
	var holding_hands: Array = []
	for side in hands:
		if hands[side].state == "object":
			in_hand.append({"side": int(hands[side].side), "id": int(hands[side].id)})
			holding_hands.append(side)
	_drop_used_up()
	var picking := not in_hand.is_empty()
	var blink := 0.35 + 0.55 * (0.5 + 0.5 * sin(now * TAU * SLOT_BLINK_HZ))
	for index in 2:
		var box: Node3D = holster_boxes[index]
		box.position = _hip(index)
		box.rotation = _yaw_frame().basis.get_euler()
		box.scale = Vector3.ONE * world_scale
		# Lying down and in ducts the hips are in the floor or the duct walls: the slots and what
		# they hold would float through them, so they are hidden (they still work by touch).
		box.visible = stance != PRONE
		var inside := false
		for side in holding_hands:
			if _slot_near(_hand_position(side), REACH * 1.2) == index: inside = true
		(box.get_node("Edges") as Node3D).visible = picking
		var edge_material: StandardMaterial3D = slot_materials[index]
		edge_material.albedo_color = Color(0.25, 1.0, 0.35, 1.0 if inside else blink)
		var slot: Dictionary = holster[index]
		var shown := not slot.is_empty() and not in_hand.has(slot) and _allowed(int(slot.side), int(slot.id))
		holster_views[index] = _set_view(box, holster_views[index], int(slot.side) if shown else ITEM, int(slot.id) if shown else -1)
		if holster_views[index] != null:
			var view: Node3D = holster_views[index]
			view.transform = _slot_pose(view, int(slot.side), int(slot.id))

class PadBits:
	const CIRCLE := 1 << 5
	const SQUARE := 1 << 7
	# Not a pad bit: asks the rig to send the native throw event.
	const THROW := 1 << 20
