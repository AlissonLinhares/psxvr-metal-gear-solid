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
##    per page. With the other hand, touch a page arrow with the tip of the index finger, or
##    hold the trigger and drag sideways, to turn pages; touch an item with the fingers and
##    grip to take it.
##  - Slots: one on each hip, both alike: any weapon or item fits in either. While an object is
##    held their green edges blink. Dropping it in a slot keeps it there (replacing what was
##    in it, which goes back to the backpack). Let go in the air (away from the backpack, the
##    tablet, the face, mouth, chest and pouch) it goes to a free slot, the hand's side first;
##    with both slots taken, or let go at one of those places, it returns to the backpack.
##    Let go behind the body (the backpack's zone on the back, or over the shoulders) or at the
##    open backpack screen, it goes into the backpack even when it came from a slot, which is
##    then left free (a short buzz); a hand at a hip slot puts it in that slot instead.
##    Put away without a hand (a grenade thrown, a weapon not allowed under water) it returns
##    to the backpack too. Weapons hang barrel down, grip to the back; items sit fitted inside the slot.
##  - Prone (crawling, also in ducts): the Nikita and the Stinger cannot be held (put away if in
##    a hand); every other weapon and item, the backpack, the hip slots and the radar tablet work
##    as standing (the tablet is black where the game shows no radar).
##  - Under water (Snake's head below the surface): no weapon can be held; items still work.
##  - Holding: grip holds (a weapon and an item, each in either hand), the trigger uses:
##    weapons fire (Square), items are switched on (equipped). Rations and medicine are used by
##    bringing them to the mouth, cigarettes are lit there (kept on); goggles, masks, box and bandana are put on by bringing them
##    to the face (grip at the face takes them off). The mine detector and the rope are on just
##    while held (the detector beeps over mines); the stealth camouflage is switched on and off
##    by the trigger and stays on after letting go (the gloves turn see-through). The time bomb is
##    thrown like a grenade: its arc shows while held and the trigger throws it there (standing
##    only, as the original's item use; vr_ordnance.gd aim_item), leaving the hand empty. Releasing the grip sends a
##    holstered object back to its hip (behind the body: into the backpack) and leaves the hand
##    empty (weapon/item unequipped).
##  - Fitted items: with the SOCOM in one hand and the suppressor in the other, a see-through
##    green suppressor shows in front of the barrel; the body armour shows one around the chest
##    while held. Letting go of the grip, or pulling the trigger, with the item inside its green
##    copy fits it: the suppressor goes on the gun (the game's own fitting, vr_firearm.gd), the
##    armour is worn on the chest. Neither is in the backpack then. Grip at the chest takes the
##    armour off again.
##  - Empty hand: grip while reaching forward grabs (Square held, Snake turns to the hand);
##    grabbing while walking (stick held) throws him (the original judo); each pull of the
##    holding hand in towards the chest or head squeezes once (one Square press). A boss
##    (Ninja, Liquid) is never choked: the grab is one press, the game's throw.
## Equip and use go through the native inventory actions, as the original menu would.

const ITEM := 0
const VrGuns = preload("res://vr_guns.gd")
const VrItems = preload("res://vr_items.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrHand = preload("res://vr_hand.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrLens = preload("res://vr_lens.gd")
const VrBackpackPanel = preload("res://vr_backpack_panel.gd")
const VrHolsterSaves = preload("res://vr_holster_saves.gd")
const VrManual = preload("res://vr_manual.gd")
## VR-only objects (never in the game's inventory): the field manual (vr_manual.gd).
const MANUAL := VrManual.SIDE
# The C4 remote put away after the last charge was set (vr_ordnance.gd): VR's own, as the manual.
const REMOTE := 3
const REMOTE_ID := 0
const WEAPON := 1
const REACH := 0.16
const PAGE_SIZE := 6
const PAGE_DRAG := 0.06
# The tip of the index finger turns no page until the finger has been off the trigger this long
# (seconds): straightening after a drag pushes it forward. Nor this soon after it turned one.
const ARROW_REST := 0.25
const MOUTH_REACH := 0.11
const FACE_REACH := 0.16
# Physical lens (MGS_VR_LENS): leaves the eye a little further out than it comes on.
const LENS_RELEASE := 0.21
# Choke squeezes: the level distance from the head to the holding hand(s), against half of it
# at the grab (the middle between the grab point and the head). Pulling in past that line is
# one squeeze. The next squeeze needs the hand back out past the line by SQUEEZE_MARGIN first.
# Dragging him moves head and hands together: no squeeze.
# The game wants many more presses (a guard's faint is 10: the grab and nine presses knock him
# out, the tenth press after the grab snaps his neck, sna_init.c choke_count). In VR a squeeze
# is worth SQUEEZE_PRESSES[n] Square presses: the fifth squeeze knocks him out, the sixth snaps
# his neck (user's choice, 2026-12-12).
const SQUEEZE_PRESSES := [2, 2, 2, 2, 1, 1]
const SQUEEZE_MARGIN := 0.04
# A grab this close to the head still puts the line at least this far out (metres).
const SQUEEZE_LINE_MIN := 0.1
# Grabbing while walking or running (left stick) is the original judo throw: the game turns
# the Square press into a throw (sna_init.c chokethrow_begin1); the hand then lets go of him.
const JUDO_PRESS := 0.2
const TAP_UP := 0.05
const TAP_DOWN := 0.05
# Each half of a tap also lasts TAP_TICKS native game frames (VR states received, see
# native_ticks). With frame pipelining (transport.c) the game reads Godot's replies whenever
# they are ready, up to three frames' worth in one go, and keeps only the newest buttons: a
# 50 ms tap could fall between two reads and the press was lost. Lost presses leave the
# guard's faint above 0, he wakes when let go and raises the alarm.
const TAP_TICKS := 3
const JOB_TIMEOUT := 2.5
# Guard contact, shaped like his native target box (300 wide, 1000 up and down from his
# centre): the hand may touch anywhere from his feet to his head, up to GUARD_REACH from his axis.
const GUARD_REACH := 0.6
const GUARD_HEIGHT := 1.0

const CONSUMABLES := [13, 14, 15]
# Put on at the face/head and kept on after letting go.
const WEARABLES := [2, 3, 4, 5, 6, 7, 11]
# Cardboard boxes (60 x 45 x 45 cm) are held by their side, far from the face even when they
# cover the head: they go on when the box itself is over the head (its centre this close to
# the head, metres).
const BOXES := [2, 3, 4]
const BOX_WEAR_REACH := 0.28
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
## Weapon id of the claymore (WEAPON_NAMES).
const CLAYMORE := 5
const C4 := 6
const ROPE := 21
# On while held, off when let go: mine detector, rope, PAL key.
const HELD_ON := [MINE_DETECTOR, ROPE, VrItems.PAL_KEY]
# Held items whose trigger is the "use" button, as an empty hand's (vr_rig.gd use_pressed):
# the PAL key, equipped while held, goes into the terminal Snake stands at (libhzd/trap.c).
const USED_BY_TRIGGER := [VrItems.PAL_KEY]
# Thrown from the hand along the aimed arc by the trigger (the game's own item use).
const TIME_BOMB := 18
const THROWN_ITEMS := [TIME_BOMB]
# Mine detector search head in the model frame (vr_models/items/vr_item_mine_detector.glb).
const MINE_HEAD := Vector3(0.0, -0.465, -0.62)
# Beeps while the head passes over a mine: horizontal reach and height above it (real metres).
const MINE_REACH := 0.4
const MINE_HEIGHT := 1.2
const BEEP_SLOW := 0.5
const BEEP_FAST := 0.06
# Bar meter on the detector's display, in the model frame (items.py mine_detector(): eight
# bars 6.8 mm apart, 4.5 mm wide, 8 mm long growing 3.6 mm each, lying on the control box).
# Lit with the beep's closeness: none when silent, all straight over a mine.
const METER_BARS := 8
const METER_FIRST := Vector3(-0.02375, 0.0618, 0.1566)
const METER_STEP := 0.0068
const METER_COLORS := [Color(0.2, 1.0, 0.35), Color(0.2, 1.0, 0.35), Color(0.2, 1.0, 0.35), Color(0.2, 1.0, 0.35),
		Color(1.0, 0.85, 0.1), Color(1.0, 0.85, 0.1), Color(1.0, 0.18, 0.12), Color(1.0, 0.18, 0.12)]
const BODY_ARMOR := 8
const SUPPRESSOR := 23
# Fitted where their green copy shows: the suppressor on the SOCOM, the armour on the chest.
const FITTED := [BODY_ARMOR, SUPPRESSOR]
const FIT_REACH := 0.08
# The worn vest (vr_item_body_armor.glb: origin at its bottom edge, front -Z, plates up to
# 0.5 m) hangs from the shoulders, in the torso frame (x right, y up, z back, from the neck).
const VEST_SPOT := Vector3(0.0, -0.74, 0.0)
# Its front plate: where the held vest is put on and an empty hand takes it off.
const CHEST_SPOT := Vector3(0.0, -0.42, -0.1)
const CHEST_REACH := 0.2
# The M60 slung across the chest on the escape jeep (torso frame, real metres): in front of
# the vest, barrel down to the left; grip at the chest takes it.
const M60_CHEST_SPOT := Vector3(0.0, -0.45, -0.22)
const M60_CHEST_TILT := -35.0
# After fitting the suppressor the game holds it as the equipped item until the SOCOM is rebuilt.
const FIT_SETTLE := 1.0
# The worn armour is put on again as soon as no other item is on (the game equips one item at a
# time), unless an item was asked for this recently.
const ARMOR_RETRY := 0.5
# Held to the eye: native subjective view while held there.
const EYE_DEVICES := [1, 12]
const WEAPON_NAMES := ["SOCOM", "FA-MAS", "GRENADE", "NIKITA", "STINGER", "CLAYMORE", "C4", "STUN G.", "CHAFF G.", "PSG1", "FA-MAS", "M60"]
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
# The slots kept beside each memory-card save (vr_holster_saves.gd), fed by the rig with the
# native Save/Load screen; a load's slots wait here until its gameplay starts.
var holster_saves := VrHolsterSaves.new()
var restored_holster: Variant = null
# The inventory's epoch when the load finished: the loaded game lists its own in a later one.
var restored_epoch := -1
## The stage (epoch) in which the game last listed anything owned (_drop_spent).
var listed_epoch := -1
## Each gun as its hand left it, by weapon id (vr_firearm.gd snapshot: magazine in or out, its
## rounds, the chambered round, the slide). Put away in a slot or the backpack and taken again,
## a gun comes back as it was kept (an empty one empty); the rig writes it every frame a gun is
## held. Kept beside the saves (vr_holster_saves.gd) and across stages, menus and the Codec; a
## gun no longer owned is forgotten.
var gun_memory := {}
var restored_guns: Variant = null
## The field manual a load restores (true / false), null when no load is pending.
var restored_manual: Variant = null
# Last slots written to the log (MGS_VR holsters ...).
var logged_holster: Array = [{}, {}]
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
# Tablet behind the neck, at the nape (neck frame: x right, y up, z back).
const TABLET_SPOT := Vector3(0.0, -0.12, 0.06)
# Grab zones, in real metres from the eyes (divided by the world scale), body frame (x right,
# y up, z back; it turns with the torso, not with a glance):
#  - tablet: behind the head and over the shoulders, from the shoulder line up;
#  - backpack: on the back, from the shoulder line down to the waist / seat;
#  - face (worn items): in front of the face only (mouth, eyes, forehead and a bit ahead),
#    in the head's own frame (it turns with the head).
const SHOULDER_LINE := -0.25
const BEHIND_EYES := 0.06
const TABLET_TOP := 0.2
const TABLET_HALF_WIDTH := 0.32
const BACK_DEPTH := 0.45
const BACKPACK_HALF_WIDTH := 0.4
const WAIST_LINE := -1.0
const FACE_BOX_MIN := Vector3(-0.13, -0.15, -0.2)
const FACE_BOX_MAX := Vector3(0.13, 0.14, 0.02)
# A hand already in a zone keeps it until it is this far out (no flicker on the borders).
const ZONE_HYSTERESIS := 0.04
var body_forward := Vector3.ZERO
var stance := 0
var slot_materials: Array = []
var worn: Dictionary = {}
## Dual wield (beyond the original, for VR balance): a firearm in one hand and any weapon in the
## other. The game draws the main one (GM_Weapon); the second firearm is fired by vr_firearm.gd
## (self-fed) through the VR reply. Two non-firearms (explosives, launchers) never pair.
const FIREARMS := [0, 1, 9, 10, VrGuns.M60]
## The hand of the main weapon ("" before the first one is held).
var main_side := ""
## Order the hands took their objects in (hand "held_seq"): the gun taken last owns the pouch.
var hold_seq := 0
## Goggles exclude each other, and so do the boxes: one of each group is worn.
const GOGGLES := [5, 6]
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
## The left stick walks Snake (vr_rig.gd): a grab now is the judo throw.
var moving := false
var guns := VrGuns.new()
var items := VrItems.new()
var adopted := false
# Grabbable guard centres (origin-local), from the native targets.
var targets: Array = []
# A boss that can be grabbed (Ninja, Liquid) is here (MGS_VR_VIEW_BOSS): a grab throws him.
var boss := false
# Set by the rig: the SOCOM's green suppressor guide (vr_firearm.gd suppressor_fit /
# show_suppressor_fit). suppressor_fit returns its global transform, or null when the gun in
# the hand takes none.
var suppressor_fit := Callable()
var suppressor_hint := Callable()
var fitting_until := -10.0
var armor_worn := false
var armor_view: Node3D
## The M60 on the chest while Snake mans the escape jeep (its one place; vr_guns.gd).
var m60_chest_view: Node3D
var armor_guide: Node3D
var armor_guide_material := StandardMaterial3D.new()
var item_asked_at := -10.0
# The weapon in a hand is asked of the game again every WEAPON_RETRY while the game has not
# drawn it (it refuses some at times: the Nikita under chaff or jamming, scripted bans).
var weapon_asked_at := -10.0
const WEAPON_RETRY := 0.5
const WEAPON_REFUSED_LOG := 1.0
# Mines near Snake (global), from the native state; the detector beeps over them.
var mines: Array = []
var beep := AudioStreamPlayer.new()
var next_beep := 0.0
# Closeness 0..1 of the mine under the held detector (0 = none), for tests.
var mine_signal := 0.0
# The stealth camouflage was switched on by the trigger: it stays on without a hand.
var stealth_on := false
# Set when the trigger threw the held time bomb; the rig freezes its arc (take_item_thrown).
var item_thrown := false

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
## The VR field manual: picked up at the docks, kept in the backpack, read in the hands.
var manual := VrManual.new()
## Copies of objects let go in the air: thrown on from the hand, lying in the world until the
## object is taken again (vr_loose.gd).
var loose := preload("res://vr_loose.gd").new()
# Set by the rig: returns the game's inventory artwork (inventory_art.gd) once the UI is loaded.
var inventory_art := Callable()
# Set by the rig: true while the weapon must stay drawn although the hand opened (a grenade
# leaving the hand). Putting it away waits until then.
var keep_weapon := Callable()
# Hand to hand: the free hand grips the held object (an item, or the gun at its support), then
# the holding hand lets go and the object passes over; that hand becomes the main one. Set by
# the rig: true while the gun's support grip is held by the hand `side` (vr_firearm.gd).
## The kept C4 remote (vr_ordnance.gd): the hand it is in ("" for none), putting it away, whether it
## is put away, and taking it into a hand.
var remote_side := Callable()
var remote_put_away := Callable()
var remote_waits := Callable()
var remote_take := Callable()
# Grenades, C4 and claymores never change hands (their pin / remote use the free hand).
var weapon_taker := Callable()
# Set by the rig: true while the hand `side` holds its gun only at the support (the grip let go,
# vr_firearm.gd front): its trigger fires nothing.
var weapon_front := Callable()
const TAKE_REACH := 0.12
# What belongs to the hand itself (controller state), not to what it holds.
const HAND_OWN := ["state", "grip", "trigger", "since", "position", "velocity", "zone", "by_trigger", "pull_at", "support"]
var pending_unequip := -1
var hover_card := -1
var holster_boxes: Array = []
var holster_views: Array = [null, null]
var hand_views := {}
# Card key views (hands, holsters, backpack): their label follows the owned level.
var card_views: Array = []
var card_level := 1
## PAL key models made so far and the shape they show (VrItems.show_pal_shape; vr_rig.gd
## passes the game's GM_ShapeKeyState through set_pal_shape).
var pal_views: Array = []
var pal_shape := 0

func setup(vr_layer: int, view: Node3D, inventory_actions: Node, texture: Texture2D, camera: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	holster_saves.name_of = _name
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
	manual.name = "FieldManual"
	add_child(manual)
	manual.setup(layer)
	loose.name = "LooseCopies"
	add_child(loose)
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
		material.albedo_color = Color(0.0, 0.627, 0.282, 0.9)  # radar wall green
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
	var neck := local.origin + local.basis * Vector3(0, 0, NECK_FORWARD * world_scale)
	neck.y = local.origin.y
	return Transform3D(Basis.looking_at(forward, Vector3.UP), neck)

## A point given in real metres in the torso (neck) frame, origin-local (scaled with the world
## like the hands). With `height_ratio` its height is that share of the eye height, plus offset.y.
func _body_point(offset: Vector3, height_ratio: float = -1.0) -> Vector3:
	var frame := _yaw_frame()
	var point := frame * (offset * world_scale)
	if height_ratio >= 0.0: point.y = maxf(head.transform.origin.y * height_ratio, 0.25 * world_scale) + offset.y * world_scale
	return point

## The radar tablet at rest: behind the neck (hidden until a hand takes it).
func _shoulder() -> Transform3D:
	var frame := _yaw_frame()
	return Transform3D(frame.basis, _body_point(TABLET_SPOT))

## A point in real metres from the eyes: in the torso's frame (`body`) or the head's.
func _zone_metres(position: Vector3, body: bool) -> Vector3:
	var basis := _yaw_frame().basis if body else _head_frame().basis
	return (Transform3D(basis, head.transform.origin).affine_inverse() * position) / maxf(world_scale, 1e-3)

## Where the tablet / backpack split sits for a hand that was in `held` last frame.
func _shoulder_split(held: String) -> float:
	return _tablet_bottom(held)

## Bottom of the tablet's zone / top of the backpack's for a hand that was in `held` last frame
## (the zone it was in reaches ZONE_HYSTERESIS further).
func _tablet_bottom(held: String) -> float:
	var bottom: float = (_zone_box("tablet")[0] as Vector3).y
	if held == "radar": return bottom - ZONE_HYSTERESIS
	if held == "backpack": return bottom + ZONE_HYSTERESIS
	return bottom

func _backpack_top(held: String) -> float:
	var top: float = (_zone_box("backpack")[1] as Vector3).y
	if held == "backpack": return top + ZONE_HYSTERESIS
	if held == "radar": return top - ZONE_HYSTERESIS
	return top

## ---------------------------------------------------------------- editable zones
## Body zones come from vr_grips.json "zones" (grip editor, "Corpo"); the constants above are
## the defaults. Boxes [min, max] in real metres from the eyes: "tablet" and "backpack" in the
## torso frame, "face" in the head frame (x right, y up, z back). Spheres: "mouth" / "face_use"
## (head frame at the eyes), "chest" and "hip_left" / "hip_right" (neck frame; hips at
## height_ratio of the eye height), radius "r".
## The hand touches a zone with its ball (VrGrips.hand_reach, 4 cm): the defaults are the
## reaches above shrunk by it, so a palm reaches as far as it did before the ball (the
## split between the tablet and the backpack stays on the shoulder line).
const BALL := 0.04
const ZONE_DEFAULTS := {
	"tablet": [Vector3(-TABLET_HALF_WIDTH + BALL, SHOULDER_LINE, BEHIND_EYES + BALL), Vector3(TABLET_HALF_WIDTH - BALL, TABLET_TOP - BALL, BACK_DEPTH - BALL)],
	"backpack": [Vector3(-BACKPACK_HALF_WIDTH + BALL, WAIST_LINE + BALL, BEHIND_EYES + BALL), Vector3(BACKPACK_HALF_WIDTH - BALL, SHOULDER_LINE, BACK_DEPTH - BALL)],
	"face": [FACE_BOX_MIN + Vector3.ONE * BALL, FACE_BOX_MAX - Vector3.ONE * BALL],
}
const SPHERE_DEFAULTS := {
	"mouth": [Vector3(0, -0.09, -0.07), MOUTH_REACH - BALL],
	"face_use": [Vector3(0, -0.02, -0.08), FACE_REACH - BALL],
	"chest": [CHEST_SPOT, CHEST_REACH - BALL],
	"hip_left": [Vector3(-0.21, 0, -0.04), REACH - BALL],
	"hip_right": [Vector3(0.21, 0, -0.04), REACH - BALL],
	# Magazine pouch at the front of the belt (vr_firearm.gd): hip height, 12 cm up.
	"pouch": [Vector3(0, 0.12, -0.18), 0.14 - BALL],
}
const HIP_HEIGHT_RATIO := 0.55

func _zone_box(name: String) -> Array:
	var fallback: Array = ZONE_DEFAULTS[name]
	return [VrGrips.zone_vector(name, "min", fallback[0]), VrGrips.zone_vector(name, "max", fallback[1])]

func _zone_centre(name: String) -> Vector3:
	return VrGrips.zone_vector(name, "p", SPHERE_DEFAULTS[name][0])

func _zone_radius(name: String) -> float:
	return VrGrips.zone_float(name, "r", SPHERE_DEFAULTS[name][1])

## How near (origin units) the hand's touch point must come to a sphere zone's centre: the zone's
## radius (times `factor`, for release hysteresis) plus the hand ball's, scaled with the world.
func _reach(name: String, factor: float = 1.0) -> float:
	return (_zone_radius(name) * factor + VrGrips.hand_reach()) * world_scale

## Distance (real metres) from a point to a box [low, high]: 0 inside.
static func _box_gap(local: Vector3, low: Vector3, high: Vector3) -> float:
	return local.distance_to(local.clamp(low, high))

static func _in_box(local: Vector3, low: Vector3, high: Vector3, margin: float = 0.0) -> bool:
	for axis in 3:
		if local[axis] <= low[axis] - margin or local[axis] >= high[axis] + margin: return false
	return true

## The tablet's grab zone (either hand): behind the head and over the shoulders, above the
## shoulder line. Never at the face.
func _at_shoulder(position: Vector3, held: String = "") -> bool:
	return not _on_head(position) and _tablet_gap(position, held) < VrGrips.hand_reach()

## Real metres from the hand's touch point to the tablet's zone (0 inside). The zone the hand
## was in last frame (`held`) reaches ZONE_HYSTERESIS further (not past the back).
func _tablet_gap(position: Vector3, held: String = "") -> float:
	var box := _zone_box("tablet")
	var margin := ZONE_HYSTERESIS if held == "radar" else 0.0
	var low: Vector3 = (box[0] as Vector3) - Vector3(margin, 0, margin)
	low.y = _tablet_bottom(held)
	var high: Vector3 = (box[1] as Vector3) + Vector3(margin, margin, 0)
	return _box_gap(_zone_metres(position, true), low, high)

## Bending over to the floor puts the hands behind and far below the eyes, inside the backpack's
## box: no backpack while the head looks steeply down or for a hand near the floor.
const BACKPACK_FLOOR_CLEAR := 0.5
const BACKPACK_MAX_LOOK_DOWN := 45.0

## The same for the backpack's zone (INF while bent over or at the floor).
func _backpack_gap(position: Vector3, held: String = "") -> float:
	if position.y / maxf(world_scale, 1e-3) < BACKPACK_FLOOR_CLEAR: return INF
	if -head.transform.basis.z.normalized().y > sin(deg_to_rad(BACKPACK_MAX_LOOK_DOWN)): return INF
	var box := _zone_box("backpack")
	var margin := ZONE_HYSTERESIS if held == "backpack" else 0.0
	var low: Vector3 = (box[0] as Vector3) - Vector3.ONE * margin
	var high := Vector3((box[1] as Vector3).x + margin, _backpack_top(held), (box[1] as Vector3).z)
	return _box_gap(_zone_metres(position, true), low, high)

## A sphere zone's centre, origin-local ("pouch" and the hips at their share of the eye height).
func zone_point(name: String) -> Vector3:
	if name in ["hip_left", "hip_right", "pouch"]:
		return _body_point(_zone_centre(name), VrGrips.zone_float(name, "height_ratio", HIP_HEIGHT_RATIO))
	if name in ["mouth", "face_use"]: return _head_frame() * (_zone_centre(name) * world_scale)
	return _body_point(_zone_centre(name))

## Slot 0 on the left hip, slot 1 on the right.
func _hip(index: int) -> Vector3:
	var name := "hip_left" if index == 0 else "hip_right"
	return _body_point(_zone_centre(name), VrGrips.zone_float(name, "height_ratio", HIP_HEIGHT_RATIO))

## The hip slot's reach (its zone's radius).
func _hip_reach(index: int) -> float:
	return _reach("hip_left" if index == 0 else "hip_right")

func _slot_of(object_side: int, id: int) -> int:
	for index in 2:
		var slot: Dictionary = holster[index]
		if not slot.is_empty() and int(slot.side) == object_side and int(slot.id) == id: return index
	return -1

## The slot whose box the hand is in, -1 for none.
func _slot_near(position: Vector3) -> int:
	var best := -1
	for index in 2:
		var distance := position.distance_to(_hip(index))
		if distance < _hip_reach(index) and (best < 0 or distance < position.distance_to(_hip(best))): best = index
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
		if not still:
			print("MGS_VR holster %s emptied: %s is no longer owned" % ["left" if index == 0 else "right", _name(int(slot.side), int(slot.id))])
			holster[index] = {}

## What is used up in the hand (the last C4 or claymore set, the last ration eaten, the last
## medicine, an item the game took away) leaves that hand empty: the game no longer has it, so it
## would stay there as a copy that does nothing (the C4 with its remote on it). A grenade leaves
## by its throw (empty_weapon_hand). A script that bans equipment lists nothing for a while: the
## hands keep what they hold, unless it was just used up or a new stage began without it.
func _drop_spent() -> void:
	var snapshot := _snapshot()
	if snapshot.get("entries", []).is_empty(): return
	var owned := {}
	for entry in snapshot.entries:
		if int(entry.id) >= 0 and int(entry.quantity) >= (0 if int(entry.side) == WEAPON else 1): owned[[int(entry.side), int(entry.id)]] = true
	var epoch := int(snapshot.get("epoch", -1))
	var known := not owned.is_empty() or epoch != listed_epoch
	if not owned.is_empty(): listed_epoch = epoch
	# The FA-MAS beside the MP5 SD is listed as the game's one rifle.
	if VrGuns.both_rifles and owned.has([WEAPON, VrGuns.FAMAS_SLOT]): owned[[WEAPON, VrGuns.FAMAS]] = true
	var throwing := keep_weapon.is_valid() and bool(keep_weapon.call())
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state != "object" or int(hand.side) == MANUAL or _holds_m60(side): continue
		var object_side := int(hand.side)
		var id := int(hand.id)
		if owned.has([object_side, id]) or (object_side == WEAPON and throwing): continue
		if not known and not (object_side == ITEM and CONSUMABLES.has(id) and bool(hand.get("used", false))): continue
		print("MGS_VR %s hand emptied: %s is no longer owned" % [side, _name(object_side, id)])
		_unstow(object_side, id)
		hand.erase("by_trigger")
		hand.state = "empty"
		if object_side == ITEM and _equipped(ITEM) == id and not _kept_on(id): _queue("equip", ITEM, _back_on(id))

## Whether the game lists C4: 1 yes, 0 no, -1 not known (a scripted scene lists nothing).
func c4_owned() -> int:
	var known := -1
	for entry in _snapshot().get("entries", []):
		if int(entry.id) < 0: continue
		if int(entry.side) == WEAPON and int(entry.id) == C4 and int(entry.quantity) >= 0: return 1
		known = 0
	return known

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

## The native Save/Load screen (save_state.gd current view, {} when closed), every frame:
## saving stores the slots beside the save, loading takes back the slots stored with it.
func observe_saves(view: Dictionary) -> void:
	var restored: Variant = holster_saves.observe(view, holster, gun_memory, manual.owned)
	if holster_saves.restored_guns != null:
		# A load: its guns as saved (none stored: as the game loads them). The field manual as
		# the save had it; a save written before it existed comes with it (a later stage has no
		# docks to find it at).
		restored_guns = holster_saves.restored_guns
		restored_manual = true if holster_saves.restored_manual == null else bool(holster_saves.restored_manual)
		holster_saves.restored_guns = null
		holster_saves.restored_manual = null
		restored_epoch = int(_snapshot().get("epoch", -1))
	if restored == null: return
	restored_holster = restored
	restored_epoch = int(_snapshot().get("epoch", -1))

## A loaded save's slots go on the hips once its gameplay lists the inventory (a stage after
## the one the load was chosen in); whatever the save no longer owns is dropped by
## _drop_used_up as usual.
func _apply_restored_holster() -> void:
	if restored_holster == null and restored_guns == null and restored_manual == null: return
	var snapshot := _snapshot()
	if snapshot.get("entries", []).is_empty() or int(snapshot.get("epoch", -1)) == restored_epoch: return
	if restored_guns != null:
		gun_memory = (restored_guns as Dictionary).duplicate(true)
		restored_guns = null
		print("MGS_VR guns restored: %s" % gun_memory)
	if restored_manual != null:
		manual.owned = bool(restored_manual)
		restored_manual = null
		print("MGS_VR field manual restored: %s" % ("owned" if manual.owned else "not picked up"))
	if restored_holster == null: return
	holster = (restored_holster as Array).duplicate(true)
	restored_holster = null
	print("MGS_VR holsters restored: %s" % holster_saves.describe_slots(holster))

## A gun the game no longer lists (a new game, taken away at the torture) is forgotten: found
## again later it comes as the game loads it. Scripted scenes list nothing: nothing is known.
func _forget_unowned_guns() -> void:
	if gun_memory.is_empty(): return
	var listed := false
	var owned := {}
	for entry in _owned():
		listed = true
		if int(entry.side) == WEAPON: owned[int(entry.id)] = true
	if not listed: return
	for id in gun_memory.keys():
		if not owned.has(int(id)): gun_memory.erase(id)

## Every change of the slots goes to the log.
func _log_holster() -> void:
	if holster == logged_holster: return
	logged_holster = holster.duplicate(true)
	print("MGS_VR holsters now: %s" % holster_saves.describe_slots(holster))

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
const ZONE_DOUBLE_TAP := 0.08

func _zone_tick(controller: XRController3D, zone: String) -> void:
	match zone:
		"radar": controller.trigger_haptic_pulse(&"haptic", 0.0, 0.45, 0.025, 0.0)
		"backpack": controller.trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.08, 0.0)
		"head": controller.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)

## The backpack's zone: on the back below the shoulder line, down to the waist / seat.
func _behind_body(position: Vector3, held: String = "") -> bool:
	return _backpack_gap(position, held) < VrGrips.hand_reach()

## What an empty hand at this point would take: "head" (a worn item), "radar", "backpack" or "".
## One answer per point: the face (with something worn), the tablet above the shoulder line,
## the hip slots, the backpack below it. The zone the hand was in last frame (`held`) keeps it
## ZONE_HYSTERESIS past its border.
func _zone(position: Vector3, held: String = "") -> String:
	if not worn.is_empty() and _on_head(position): return "head"
	# The hand's ball can touch the tablet and the backpack at once: the nearer zone wins (the
	# one it was in when both hold it).
	var reach := VrGrips.hand_reach()
	var tablet := INF if _on_head(position) else _tablet_gap(position, held)
	var pack := _backpack_gap(position, held)
	if tablet < reach and (tablet < pack or (tablet == pack and held != "backpack")): return "radar"
	if position.distance_to(_hip(0)) < _hip_reach(0) or position.distance_to(_hip(1)) < _hip_reach(1): return ""
	return "backpack" if pack < reach else ""

## A grip on the open backpack that took nothing: why, in the log (for reports from the headset).
func _log_missed_card(side: String, position: Vector3) -> void:
	var card := _touched_card(side, position)
	var entry: Dictionary = backpack.slots[card].entry if card >= 0 else {}
	var why := "no item touched" if card < 0 else "not allowed now (prone/water)" if not _allowed(int(entry.side), int(entry.id)) else "already on / stowed"
	print("MGS_VR backpack grip by %s hand took nothing: %s %s" % [side, why, _name(int(entry.side), int(entry.id)) if not entry.is_empty() else ""])

## The hand is at the backpack screen the other hand holds open: the screen wins over the
## face (it is held in front of it), so a grip there takes the card, never the worn item.
func _on_open_backpack(side: String, position: Vector3, backpack_hand: String) -> bool:
	return not backpack_hand.is_empty() and backpack_hand != side and VrBackpackPanel.near(_on_backpack(position))

## A hand in front of the face (mouth, eyes, forehead and a little ahead): where worn items are
## taken off. Not the crown, the sides or the back of the head.
func _on_head(position: Vector3) -> bool:
	var box := _zone_box("face")
	return _box_gap(_zone_metres(position, false), box[0], box[1]) < VrGrips.hand_reach()

## The face turns with the head (not with the torso): level frame at the eyes.
func _head_frame() -> Transform3D:
	return Transform3D(Basis.looking_at(_flat_forward(head.transform.basis), Vector3.UP), head.transform.origin)

func _mouth() -> Vector3:
	return _head_frame() * (_zone_centre("mouth") * world_scale)

## How far the held wearable is from where it goes on, in units of its reach (below 1: on).
## Boxes: the box's centre against the head; the others: the hand against the face.
func _wear_distance(side: String, position: Vector3, id: int) -> float:
	if BOXES.has(id):
		return _held_centre(side).distance_to(head.transform.origin) / (BOX_WEAR_REACH * maxf(world_scale, 1e-3))
	return position.distance_to(_face()) / maxf(_reach("face_use"), 1e-4)

func _face() -> Vector3:
	return _head_frame() * (_zone_centre("face_use") * world_scale)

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
## The hand's touch ball centre: the grip editor's "hand_collider" point when set.
func _hand_position(side: String) -> Vector3:
	var scale := maxf(world_scale, 1e-3)
	return (controllers[side] as XRController3D).transform * (VrGrips.hand_touch(side, (palms[side] as Vector3) / scale) * scale)

## The fingertips of the empty hand whose touch point is at `position` (origin-local); `position`
## itself without the gloves.
func _fingertips(side: String, position: Vector3) -> Vector3:
	var glove: Node3D = gloves.get(side)
	if not (glove is VrHand): return position
	var scale := maxf(world_scale, 1e-3)
	var ahead: Vector3 = glove.fingertips_in_controller - VrGrips.hand_touch(side, (palms[side] as Vector3) / scale)
	return position + (controllers[side] as XRController3D).transform.basis * (ahead * scale)

## The tip of the glove's index finger as posed now (origin-local); null without the glove, while it
## holds something and while the finger is bent on the trigger.
func _index_tip(side: String) -> Variant:
	var glove: Node3D = gloves.get(side)
	if not (glove is VrHand) or not glove.is_inside_tree() or glove.skeleton == null or glove.holding: return null
	if glove.trigger > VrHand.INDEX_ON_TRIGGER + 0.05: return null
	var bone: int = glove.skeleton.find_bone("Index_Tip" + ("_L" if side == "left" else "_R"))
	return _local_of_point(glove.skeleton.global_transform * glove.skeleton.get_bone_global_pose(bone).origin) if bone >= 0 else null

## The page arrow the free hand's index fingertip just touched: 1 the right one (next page), -1 the
## left one, 0 none. One touch is one page: the finger must come back out in front of the screen
## before it can touch again, so staying in, sliding about or pulling out turns nothing.
func _touched_arrow(side: String, now: float) -> int:
	var hand: Dictionary = hands[side]
	var tip: Variant = _index_tip(side) if hand.state == "empty" and not hand.trigger else null
	if tip == null or not backpack.visible:
		hand.erase("arrow_from")
		hand["arrow_after"] = now + ARROW_REST
		return 0
	var at := _on_backpack(tip)
	if not hand.has("arrow_from"):
		if at.z > VrBackpackPanel.ARROW_FRONT + VrBackpackPanel.ARROW_OUT and now >= float(hand.get("arrow_after", 0.0)): hand["arrow_from"] = at
		return 0
	var from: Vector3 = hand.arrow_from
	hand["arrow_from"] = at
	if at.z > VrBackpackPanel.ARROW_FRONT: return 0
	hand.erase("arrow_from")
	var arrow: int = backpack.arrow_between(from, at)
	if arrow != 0: hand["arrow_after"] = now + ARROW_REST
	return arrow

## The card on the open backpack whose item that hand touches, or -1.
func _touched_card(side: String, position: Vector3) -> int:
	return backpack.touched(_on_backpack(_fingertips(side, position)), _on_backpack(position), hover_card)

## Where the hand touches items on the ground (origin-local), null while it is not tracked:
## vr_rig.gd sends it to the game, which picks up what it touches (game/item.c).
func touch_point(side: String) -> Variant:
	var controller: XRController3D = controllers.get(side)
	if controller == null or not controller.get_has_tracking_data(): return null
	return _hand_position(side)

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
	if side == MANUAL: model = manual.make_model(layer)
	if side == REMOTE: model = ordnance_models.display_remote(layer)
	if side == ITEM and VrItems.has_model(id): model = items.item(id, layer)
	if side == ITEM and id == VrItems.CARD and model != null:
		VrItems.show_card_level(model, card_level)
		card_views = card_views.filter(func(view) -> bool: return is_instance_valid(view))
		card_views.append(model)
	elif side == ITEM and id == VrItems.PAL_KEY and model != null:
		VrItems.show_pal_shape(model, pal_shape)
		pal_views = pal_views.filter(func(view) -> bool: return is_instance_valid(view))
		pal_views.append(model)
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

## The card key is in one of the hip holsters (the game's doors take it as equipped there).
func card_holstered() -> bool:
	return holstered(VrItems.CARD)

## The item is in one of the hip holsters (the card for doors, the handkerchief for the dogs).
func holstered(id: int) -> bool:
	for slot in holster:
		if not (slot as Dictionary).is_empty() and int(slot.side) == ITEM and int(slot.id) == id: return true
	return false

## The card key's label shows the level owned now (LV1..LV7), also on cards already made.
func _follow_card_level() -> void:
	var level := card_level
	for entry in entries:
		if int(entry.side) == ITEM and int(entry.id) == VrItems.CARD and int(entry.quantity) > 0: level = int(entry.quantity)
	if level == card_level: return
	card_level = level
	card_views = card_views.filter(func(view) -> bool: return is_instance_valid(view))
	for view in card_views: VrItems.show_card_level(view, card_level)

## The PAL key changes shape with the room's temperature in the game (GM_ShapeKeyState: 0
## normal, 1 hot, 2 cold); every PAL key model, in a hand, a holster or the inventory, follows.
func set_pal_shape(shape: int) -> void:
	if shape == pal_shape: return
	pal_shape = shape
	pal_views = pal_views.filter(func(view) -> bool: return is_instance_valid(view))
	for view in pal_views: VrItems.show_pal_shape(view, pal_shape)

static func _name(side: int, id: int) -> String:
	if side == MANUAL: return VrManual.NAME
	if side == REMOTE: return "C4 REMOTE"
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

## How an object sits in a slot (slot frame: x right, y up, z back; index 0 is the left hip).
## Weapons hang barrel (-Z) down and grip (-Y) back, held at their grip; items are centred and
## shrunk to fit inside, standing flat against the leg. Weapons too big for it shrink to fit too.
static func _slot_pose(view: Node3D, object_side: int, id: int, index := 1) -> Transform3D:
	if view.has_meta("slot_pose"): return view.get_meta("slot_pose")
	var bounds := _bounds(view)
	var pose := Transform3D.IDENTITY
	if object_side == WEAPON and VrOrdnance.is_grenade(id):
		# Grenades stand upright in the slot (fuze up, model +Y), like the guns hang.
		pose = Transform3D(Basis.IDENTITY, -bounds.get_center())
	elif object_side == WEAPON and id == CLAYMORE:
		# The claymore stands on its legs flat against the leg, its front facing out.
		var turn := Basis(Vector3.UP, deg_to_rad(90.0 if index == 0 else -90.0))
		pose = Transform3D(turn, -(turn * bounds.get_center()))
	elif object_side == WEAPON:
		var turn := Basis(Vector3.RIGHT, deg_to_rad(-90))
		var anchor := bounds.get_center()
		if VrGuns.has_model(id): anchor = VrGuns.gun_in_hand(id).affine_inverse() * VrHand.FIT
		pose = Transform3D(turn, -(turn * anchor))
	elif object_side == ITEM and id == MINE_DETECTOR:
		# Only the control box with its bar display shows in the slot, at real size (the whole
		# metre-long detector was too big at the hip): display out, search-head end up.
		_show_detector_box_only(view)
		var out := -1.0 if index == 0 else 1.0
		var turn := Basis(Vector3(0, 0, -out), Vector3(out, 0, 0), Vector3(0, -1, 0))
		pose = Transform3D(turn, -(turn * DETECTOR_BOX.get_center()))
	else:
		# Flat against the leg: the narrower horizontal side goes across it (a ration, a card
		# or the cigs lie along the thigh, not sticking out from it).
		var turn := Basis(Vector3.UP, deg_to_rad(90)) if bounds.size.x > bounds.size.z else Basis.IDENTITY
		var turned: AABB = Transform3D(turn, Vector3.ZERO) * bounds
		var fill := 1.0
		for axis in 3:
			if turned.size[axis] > 1e-4: fill = minf(fill, SLOT_SIZE[axis] * ITEM_FILL / turned.size[axis])
		pose = Transform3D(turn.scaled(Vector3.ONE * fill), -turned.get_center() * fill)
	if object_side == WEAPON:
		pose = _shrink_into_slot(pose, bounds)
	view.set_meta("slot_pose", pose)
	return pose

## A weapon bigger than its slot (rifles, launchers, the claymore...) is shrunk, keeping its pose,
## until it fits inside like the items do, and centred there; one that already fits is unchanged.
## Only the hip view: the gun in the hand keeps its real size.
static func _shrink_into_slot(pose: Transform3D, bounds: AABB) -> Transform3D:
	var posed: AABB = pose * bounds
	var fill := 1.0
	for axis in 3:
		if posed.size[axis] > 1e-4: fill = minf(fill, SLOT_SIZE[axis] * ITEM_FILL / posed.size[axis])
	if fill >= 1.0: return pose
	var shrunk := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * fill), Vector3.ZERO) * pose
	return Transform3D(shrunk.basis, shrunk.origin - (shrunk * bounds).get_center())

## The detector's control box, display and knobs in the model frame (items.py mine_detector():
## Control and Knob around box_c, above the shaft and the cable coil).
const DETECTOR_BOX := AABB(Vector3(-0.05, 0.004, 0.064), Vector3(0.1, 0.086, 0.127))
const BOX_ONLY_SHADER := """
shader_type spatial;
uniform sampler2D albedo_texture : source_color, filter_nearest;
uniform sampler2D roughness_texture : hint_roughness_r, filter_nearest;
uniform sampler2D metallic_texture : hint_default_black, filter_nearest;
uniform vec3 box_min;
uniform vec3 box_max;
varying vec3 model_vertex;
void vertex() { model_vertex = VERTEX; }
void fragment() {
	if (any(lessThan(model_vertex, box_min)) || any(greaterThan(model_vertex, box_max))) discard;
	ALBEDO = texture(albedo_texture, UV).rgb;
	ROUGHNESS = texture(roughness_texture, UV).r;
	METALLIC = texture(metallic_texture, UV).r;
}
"""

## Hides all of the detector but its control box (the slot view only; the hand keeps it whole).
static func _show_detector_box_only(view: Node3D) -> void:
	for node in view.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var source := mesh.material_override as StandardMaterial3D
		if source == null: continue
		var shader := Shader.new()
		shader.code = BOX_ONLY_SHADER
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("albedo_texture", source.albedo_texture)
		material.set_shader_parameter("roughness_texture", source.roughness_texture)
		material.set_shader_parameter("metallic_texture", source.metallic_texture)
		# The box in the mesh's own frame (the glb may nest it under a node).
		var chain := Transform3D.IDENTITY
		var walk: Node = mesh
		while walk != view and walk is Node3D:
			chain = (walk as Node3D).transform * chain
			walk = walk.get_parent()
		var box: AABB = chain.affine_inverse() * DETECTOR_BOX
		material.set_shader_parameter("box_min", box.position)
		material.set_shader_parameter("box_max", box.end)
		mesh.material_override = material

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
	# The field manual is VR's own: always the last entry of the backpack once picked up, while
	# the game lists its inventory (scripted scenes list nothing).
	if manual.owned and not (_snapshot().get("entries", []) as Array).is_empty():
		owned.append({"side": MANUAL, "id": VrManual.ID, "quantity": 1})
	if remote_waits.is_valid() and bool(remote_waits.call()) and not (_snapshot().get("entries", []) as Array).is_empty():
		owned.append({"side": REMOTE, "id": REMOTE_ID, "quantity": 1})
	# The M60 (vr_guns.gd) is never in the backpack: it hangs on the chest on the jeep alone.
	return owned

## The hands equip and use directly through the VR exchange (no inventory menu).
func _queue(kind: String, side: int, id: int) -> void:
	if kind == "use":
		requests.use = id
		print("MGS_VR use item %s" % _name(side, id))
	elif side == WEAPON:
		requests.weapon = id
		weapon_asked_at = shot_clock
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
	_follow_card_level()
	if backpack.art == null and inventory_art.is_valid(): backpack.art = inventory_art.call()
	_apply_restored_holster()
	_forget_unowned_guns()
	_drop_spent()
	if not adopted:
		_adopt_equipped()
		adopted = true
	if pending_unequip >= 0 and not (keep_weapon.is_valid() and bool(keep_weapon.call())):
		# The thrown grenade has left: now the empty hand puts the weapon away (unless it took
		# a weapon again meanwhile).
		var holding_again := holding_weapon()
		if not holding_again and _equipped(WEAPON) == pending_unequip: _queue("equip", WEAPON, -1)
		# The other hand still holds a gun (dual wield): the game draws that one now.
		elif holding_again and _equipped(WEAPON) == pending_unequip: _queue("equip", WEAPON, int(hands[weapon_hand()].id))
		pending_unequip = -1
	_enforce_limits()
	_keep_armor_on()
	_drop_m60()
	var bits := 0
	var backpack_hand := ""
	for side in ["left", "right"]:
		if hands[side].state == "backpack": backpack_hand = side
	for side in ["left", "right"]:
		bits |= _update_hand(side, now, delta, backpack_hand, magazine_busy)
	_update_manual(now, delta)
	_update_loose(delta)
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

## Worn items stay on together (VR: the game is told through the worn mask, MgsVrItemOn), so
## the armour, the camouflage and the face items no longer take turns as the one item. What is
## no longer owned comes off.
func _keep_armor_on() -> void:
	if not armor_worn and not stealth_on and worn.is_empty(): return
	var listed := false
	var owned := {}
	for entry in _snapshot().get("entries", []):
		if int(entry.side) != ITEM or int(entry.id) < 0: continue
		listed = true
		if int(entry.quantity) > 0: owned[int(entry.id)] = true
	# Without any item listed (scripted scenes switch equipment off) nothing is known.
	if not listed: return
	if armor_worn and not owned.has(BODY_ARMOR): armor_worn = false
	if stealth_on and not owned.has(STEALTH) and not _in_hand(ITEM, STEALTH): stealth_on = false
	for id in worn.keys():
		if not owned.has(int(id)): worn.erase(id)

## A ration in a hip slot is "equipped" as in the original: the game eats it by itself when
## Snake's life runs out (sna_init.c). It is on through the worn mask, beside everything else.
const RATION := 13

## Items on beside the game's one item (MgsVrWornMask): worn ones, the armour, the camouflage,
## a ration in a hip slot and the items that are on while held (mine detector, ...).
func worn_mask() -> int:
	var mask := 0
	for id in worn: mask |= 1 << int(id)
	if armor_worn: mask |= 1 << BODY_ARMOR
	if stealth_on: mask |= 1 << STEALTH
	if _slot_of(ITEM, RATION) >= 0: mask |= 1 << RATION
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state == "object" and int(hand.side) == ITEM and HELD_ON.has(int(hand.id)) and int(hand.id) < 24:
			mask |= 1 << int(hand.id)
	return mask & 0xFFFFFF

## The item is on: the game's one item, or in the worn mask.
func item_on(id: int) -> bool:
	return _equipped(ITEM) == id or (id >= 0 and id < 24 and (worn_mask() & (1 << id)) != 0)

## Puts a face / mouth item on beside the others (its group's other member comes off).
func _wear(id: int) -> void:
	for group in [GOGGLES, BOXES]:
		if (group as Array).has(id):
			for other in group: worn.erase(other)
	worn.erase(id)
	worn[id] = true

## The item the game should have as its one item once `except` is off: a worn box (the box is
## Snake's own equipment), else the last item put on, else none.
func _back_on(except: int = -1) -> int:
	var last := -1
	for on in worn:
		if int(on) == except: continue
		if BOXES.has(int(on)): return int(on)
		last = int(on)
	return last

## Taken off the head: the last item put on.
func _last_worn() -> int:
	var keys := worn.keys()
	return int(keys[keys.size() - 1]) if not keys.is_empty() else -1

func _release_all() -> void:
	for side in hands:
		var hand: Dictionary = hands[side]
		# Transient states end; held objects stay in the hand.
		if hand.state in ["grab", "assist", "backpack", "radar", "take", "page", "support"]:
			hand.state = "empty"
	manual.release_turn()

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
	# Speed and spin of the throw (loose copies): smoothed over the last frames, the release
	# frame alone is already slowing down.
	var basis_now := controller.transform.basis.orthonormalized()
	hand["throw_velocity"] = (hand.get("throw_velocity", Vector3.ZERO) as Vector3).lerp(hand.velocity, THROW_SMOOTHING)
	hand["throw_spin"] = (hand.get("throw_spin", Vector3.ZERO) as Vector3).lerp(_spin(hand.get("basis", basis_now), basis_now, delta), THROW_SMOOTHING)
	hand["basis"] = basis_now
	if not controller.get_has_tracking_data(): return 0
	# Feel the zones: entering one, the empty hand gets its own tick (tablet: a sharp double
	# tap; backpack: a long soft buzz; head with something worn: one firm tap).
	var zone := _zone(position, String(hand.get("zone", ""))) if hand.state == "empty" else ""
	if zone != String(hand.get("zone", "")) and not zone.is_empty():
		_zone_tick(controller, zone)
		hand["tick_again_at"] = now + ZONE_DOUBLE_TAP if zone == "radar" else -1.0
	elif zone == "radar" and now >= float(hand.get("tick_again_at", -1.0)) and float(hand.get("tick_again_at", -1.0)) > 0.0:
		_zone_tick(controller, zone)
		hand["tick_again_at"] = -1.0
	hand["zone"] = zone
	var other := "left" if side == "right" else "right"
	if hand.state == "empty" and grip_released and remote_side.is_valid() and String(remote_side.call()) == side: _put_remote_away(side, position)
	if hand.state == "empty" and hands[other].state == "grab" and (grip_pressed or trigger_pressed):
		# The second hand joins the grab: both hands hold the guard.
		hand.state = "assist"
	elif hand.state == "empty" and trigger_pressed and _start_page_turn(side):
		# TRIGGER on the manual the other hand holds pinches a sheet (as its cover says).
		hand.state = "page"
		hand["support"] = false
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
	elif hand.state == "empty" and grip_pressed and manual.can_pick_up(_global_point(position), world_scale):
		# The field manual lying at the docks: GRIP takes it.
		manual.pick_up()
		_hold(side, MANUAL, VrManual.ID, "world")
		print("MGS_VR field manual picked up by the %s hand" % side)
	elif hand.state == "empty" and grip_pressed and _can_take(side, position):
		# The free hand grips the item the other hand holds: it takes it once that one lets go.
		# The field manual is held with both hands meanwhile, each glove at its own side.
		hand.state = "support" if int(hands[other].side) == MANUAL else "take"
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.2, 0.03, 0.0)
	elif hand.state == "empty" and grip_pressed and not bool(magazine_busy.call(side)) and _take_loose(side, position):
		pass # A thrown or dropped copy caught in the air or picked up from the floor.
	elif hand.state == "empty" and (grip_pressed or trigger_pressed) and not worn.is_empty() and not bool(magazine_busy.call(side)) and _on_head(position) and not _on_open_backpack(side, position, backpack_hand):
		# Grip or trigger at the head takes the last worn item back into the hand; the others
		# stay on.
		var on := _last_worn()
		worn.erase(on)
		if _equipped(ITEM) == on or _equipped(ITEM) == -1: _queue("equip", ITEM, _back_on())
		_hold(side, ITEM, on, "backpack")
		if grip_pressed: hand.erase("by_trigger")
		else: hand["by_trigger"] = true
		hand["used"] = true
	elif hand.state == "empty" and grip_pressed and m60_on_chest() and not bool(magazine_busy.call(side)) and _at_chest(position) \
		and _can_hold(side, WEAPON, VrGuns.M60):
		# On the escape jeep the M60 hangs on the chest: grip there takes it.
		_hold(side, WEAPON, VrGuns.M60, "chest")
	elif hand.state == "empty" and grip_pressed and armor_worn and not bool(magazine_busy.call(side)) and _at_chest(position):
		# Grip at the chest takes the worn armour back into the hand.
		armor_worn = false
		if _equipped(ITEM) == BODY_ARMOR: _queue("equip", ITEM, _back_on())
		_hold(side, ITEM, BODY_ARMOR, "backpack")
	elif hand.state == "empty" and not bool(magazine_busy.call(side)):
		if grip_pressed:
			_grab(side, position, backpack_hand, now)
			if _on_open_backpack(side, position, backpack_hand) and hand.state == "empty": _log_missed_card(side, position)
		# The trigger alone also grabs an enemy (spec: trigger or grip on contact).
		# (Not while the other hand holds the backpack: the trigger turns its pages.)
		elif trigger_pressed and not grip and (backpack_hand.is_empty() or backpack_hand == side): _reach_grab(side, position, now)
	elif hand.state == "empty" and grip_pressed and _on_open_backpack(side, position, backpack_hand):
		print("MGS_VR backpack grip by %s hand took nothing: the hand is busy with the gun or the C4 remote" % side)
	elif hand.state == "assist":
		if (not grip and not trigger) or hands[other].state != "grab":
			if hands[other].state == "grab": hands[other]["assist_left_at"] = now
			hand.state = "empty"
	elif hand.state == "take":
		# Opened first, or the other hand no longer holds an item: nothing passes over.
		if not grip or hands[other].state != "object" or not (int(hands[other].side) in [ITEM, MANUAL]): hand.state = "empty"
	elif hand.state == "support":
		# Both hands hold the field manual: this glove sits at its side of the magazine
		# (_place_manual_support). GRIP opened: it stays in the other hand. TRIGGER on a page
		# turns it, and the hand comes back to its side afterwards.
		if not grip or _manual_hand().is_empty() or _manual_hand() == side:
			hand.state = "empty"
		elif trigger_pressed and _start_page_turn(side):
			hand.state = "page"
			hand["support"] = true
			controller.trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
	elif hand.state == "object" and int(hand.side) == MANUAL and trigger_pressed and hands[other].state == "support" \
		and _begin_page_turn(side):
		# Both hands hold the field manual and the one it hangs from turns a page: the magazine
		# stays in the other hand while this one turns, then this one comes back to its side.
		_pass_object(side, other)
		hand.state = "page"
		hand["support"] = true
	elif hand.state == "page":
		# Turning a page of the field manual the other hand holds: the hand stays free (nothing
		# is placed in it); the page follows it until the trigger opens.
		if not trigger or _manual_hand().is_empty() or _manual_hand() == side:
			manual.release_turn()
			# Still gripping it with both hands: back to its side of the magazine.
			var back_to_side: bool = bool(hand.get("support", false)) and grip and not _manual_hand().is_empty() and _manual_hand() != side
			hand.state = "support" if back_to_side else "empty"
		else:
			# The fingers close in a pinch on the sheet; the sheet follows the pinch.
			var pinch := VrManual.pinch(side)
			if not pinch.is_empty() and gloves.has(side): (gloves[side] as Node3D).hold_fingers_at_rest(VrGrips.fingers(pinch, side))
			manual.follow(_manual_point(side, true), delta)
	elif hand.state == "grab":
		if not grip and not trigger:
			var assisted: bool = hands[other].state == "assist" and (hands[other].grip or hands[other].trigger)
			if assisted:
				# Keep holding with the other hand.
				hands[other].state = "grab"
				hands[other]["grab_since"] = hand.grab_since
				hands[other]["taps"] = hand.get("taps", 0)
				for key in ["judo", "squeeze_from", "squeeze_armed", "squeezes"]:
					if hand.has(key): hands[other][key] = hand[key]
					else: hands[other].erase(key)
				hands[other]["assist_left_at"] = now
				hand.state = "empty"
			else:
				return _end_grab(side, hand, now)
	elif hand.state == "object" and bool(hand.get("by_trigger", false)):
		# Taken off the face with the trigger: held while the trigger or grip is held.
		if not grip and not trigger:
			hand.erase("by_trigger")
			if not _hand_over(side, now) and not _fit_held(side): _release(side, position)
	elif grip_released and hand.state != "empty":
		# Held by the other hand too: it passes over. Let go inside its green copy, a fitted
		# item goes on; anything else is let go.
		if not _hand_over(side, now) and not _fit_held(side): _release(side, position)
	var bits := 0
	match hand.state:
		"object":
			var object_side: int = hand.side
			if object_side == MANUAL:
				pass # held on its pose (_place_hand_view); the other hand turns the pages
			elif object_side == WEAPON:
				# Only the main weapon is the game's; the second gun is drawn by vr_firearm.gd.
				if side == weapon_hand(): _keep_asking_weapon(side, hand, now)
				# Grip holds the weapon, the trigger fires.
				if trigger_pressed: hand["pull_at"] = now
				# A quick pull still lasts long enough for the 30 Hz game to see it.
				if (trigger or now - float(hand.get("pull_at", -1.0)) < 0.08) and _equipped(WEAPON) == hand.id and not _front_only(side):
					# Native single shots leave as Square goes down (sna_init.c, VR): a pull is a
					# short tap; the FA-MAS fires while Square is held. With physical
					# lenses the PSG1 and the launchers fire like the SOCOM.
					if (hand.id != 0 and not (hand.id in [3, 4, 9] and lens != null)) or now - float(hand.get("pull_at", now)) < 0.08: bits |= PadBits.SQUARE
			else:
				if lens != null and VrLens.has_optic(hand.id):
					# Physical lens: the native scope is never equipped; the trigger steps the zoom.
					var reach := LENS_RELEASE * world_scale if bool(hand.get("at_eye", false)) else _reach("face_use")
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
					# Never switched on in the hand: the trigger fits it when inside its green copy.
					if trigger_pressed: _fit_held(side)
				elif HELD_ON.has(hand.id):
					# On while held (the trigger does nothing): asked again if the game dropped it.
					# Two of them held: the one the game has stays (the other is on by the mask).
					var other_on: bool = hands[other].state == "object" and int(hands[other].get("side", -1)) == ITEM and HELD_ON.has(int(hands[other].get("id", -1))) and _equipped(ITEM) == int(hands[other].id)
					if not other_on and _equipped(ITEM) != hand.id and requests.item == KEEP and shot_clock - item_asked_at > ARMOR_RETRY:
						_queue("equip", ITEM, hand.id)
				elif hand.id == KETCHUP and stance == PRONE:
					bits |= _squeeze_ketchup(hand, controller, trigger_pressed, now)
					hand["prone_held"] = true
				elif hand.id == KETCHUP and bool(hand.get("prone_held", false)):
					# Up again: the next lie-down squeezes by itself again.
					for key in ["prone_held", "squeezed", "still_since", "squeeze_until"]: hand.erase(key)
				elif THROWN_ITEMS.has(hand.id):
					# Never switched on: the trigger throws it along the arc the rig shows. The game
					# only lets Snake throw it standing (menu/item.c MENU_ItemUse).
					if trigger_pressed and stance == 0:
						_queue("use", ITEM, hand.id)
						item_thrown = true
						controller.trigger_haptic_pulse(&"haptic", 0.0, 0.7, 0.08, 0.0)
						_unstow(ITEM, hand.id)
						hand.state = "empty"
					elif trigger_pressed:
						controller.trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
				elif hand.id == STEALTH:
					if trigger_pressed:
						stealth_on = not stealth_on
						# A worn box stays the game's item (the camouflage is on by the worn mask).
						if stealth_on and not BOXES.has(_back_on()): _queue("equip", ITEM, STEALTH)
						elif _equipped(ITEM) == STEALTH: _queue("equip", ITEM, _back_on())
						controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5 if stealth_on else 0.25, 0.08, 0.0)
				elif trigger_pressed and not bool(hand.get("by_trigger", false)):
					_queue("equip", ITEM, _back_on() if _equipped(ITEM) == hand.id else hand.id)
				# A worn item taken off can be put on again once it has left the face.
				if WEARABLES.has(hand.id) and _wear_distance(side, position, int(hand.id)) > 1.6: hand.erase("used")
				if MOUTH_WEAR.has(hand.id) and position.distance_to(_mouth()) > _reach("mouth", 2.0): hand.erase("used")
				if MOUTH_WEAR.has(hand.id) and position.distance_to(_mouth()) < _reach("mouth") and not hand.get("used", false):
					hand["used"] = true
					_wear(int(hand.id))
					_queue("equip", ITEM, _back_on())
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
					hand.state = "empty"
					_unstow(ITEM, hand.id)
				elif CONSUMABLES.has(hand.id) and position.distance_to(_mouth()) < _reach("mouth") and not hand.get("used", false):
					hand["used"] = true
					_queue("use", ITEM, hand.id)
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
				elif WEARABLES.has(hand.id) and _wear_distance(side, position, int(hand.id)) < 1.0 and not hand.get("used", false):
					hand["used"] = true
					_wear(int(hand.id))
					_queue("equip", ITEM, _back_on())
					controller.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.1, 0.0)
					hand.state = "empty"
					_unstow(ITEM, hand.id)
				elif EYE_DEVICES.has(hand.id) and not (lens != null and VrLens.has_optic(hand.id)):
					# Scope / camera: on while held at the eye, off when lowered.
					var at_eye := position.distance_to(_face()) < _reach("face_use")
					if at_eye != bool(hand.get("at_eye", false)):
						hand["at_eye"] = at_eye
						_queue("equip", ITEM, hand.id if at_eye else _back_on())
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
	# Radar tablet behind the neck (either hand); the zone the hand was felt in decides.
	var zone := _zone(position, String(hand.get("zone", "")))
	if zone == "radar":
		hand.state = "radar"
		return
	# Whatever sits in the slot the hand is in (either hip, any kind): the hips win over the
	# backpack.
	for index in 2:
		var slot: Dictionary = holster[index]
		if slot.is_empty() or position.distance_to(_hip(index)) >= _hip_reach(index): continue
		if _can_hold(side, int(slot.side), int(slot.id)):
			_hold(side, int(slot.side), int(slot.id), "hip")
			return
	# Backpack behind the head or hips (but not at a slot).
	var at_hip := position.distance_to(_hip(0)) < _hip_reach(0) or position.distance_to(_hip(1)) < _hip_reach(1)
	if backpack_hand.is_empty() and not at_hip and zone == "backpack":
		hand.state = "backpack"
		return
	# Entry on the open backpack screen.
	if not backpack_hand.is_empty() and backpack_hand != side:
		var card := _touched_card(side, position)
		var entry: Dictionary = backpack.slots[card].entry if card >= 0 else {}
		if not entry.is_empty() and int(entry.side) == MANUAL:
			# The field manual: into the hand (one hand at a time).
			if _can_hold(side, MANUAL, int(entry.id)): _hold(side, MANUAL, int(entry.id), "backpack")
			else: (controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
			return
		if not entry.is_empty():
			# The camouflage is taken out still on: the trigger in the hand switches it off.
			var stealth_back: bool = int(entry.side) == ITEM and int(entry.id) == STEALTH and not _in_hand(ITEM, STEALTH)
			var worn_on: bool = int(entry.side) == ITEM and worn.has(int(entry.id))
			if (_equipped(entry.side) == entry.id or worn_on) and not _in_hand(entry.side, entry.id) and not stealth_back:
				# Taking what is already on takes it off: it stays in the backpack.
				worn.erase(entry.id)
				if _equipped(entry.side) == entry.id: _queue("equip", entry.side, _back_on() if int(entry.side) == ITEM else -1)
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
			elif not _allowed(int(entry.side), int(entry.id)):
				# Under water no weapon comes out; prone / in a duct no launcher.
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.03, 0.0)
			elif _can_hold(side, int(entry.side), int(entry.id)):
				_hold(side, entry.side, entry.id, "backpack")
			else:
				# A hand already holds one of that kind: the entry goes straight to a slot.
				_stow(int(entry.side), int(entry.id))
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
			return
		# Grip at the screen without touching an item: nothing (no guard grab through it).
		if _on_open_backpack(side, position, backpack_hand): return
	# Grabbing a guard is unarmed only: with a weapon drawn Square fires it.
	if native_weapon < 0: _reach_grab(side, position, now)

## The centre of the guard a hand at this point touches (native targets), null for none.
func _touched_guard(position: Vector3) -> Variant:
	var touched: Variant = null
	var nearest := GUARD_REACH
	for centre in targets:
		var offset: Vector3 = position - (centre as Vector3)
		if absf(offset.y) > GUARD_HEIGHT: continue
		var distance := Vector2(offset.x, offset.z).length()
		if distance < nearest:
			nearest = distance
			touched = centre
	return touched

## A guard is grabbed with both hands: the hand closing on him (grip or trigger) grabs only while
## the other one, empty, is already closed on the same guard; then it holds him too ("assist").
## Order and timing are free: the second hand to close starts the grab. One hand alone, or a hand
## holding a gun or an item, grabs nobody. Once he is held, either hand keeps him (as before).
func _reach_grab(side: String, position: Vector3, now: float) -> void:
	var hand: Dictionary = hands[side]
	var touched: Variant = _touched_guard(position)
	if touched == null: return
	var other: Dictionary = hands["left" if side == "right" else "right"]
	if other.state != "empty" or not (bool(other.get("grip", false)) or bool(other.get("trigger", false))) \
			or not other.has("position") or _touched_guard(other.position) != touched:
		return
	other.state = "assist"
	hand["toward"] = (touched as Vector3) - head.transform.origin
	hand.state = "grab"
	hand["grab_since"] = now
	hand["gap_until"] = 0.0
	hand.erase("assist_left_at")
	hand["throw_at"] = -1.0
	for key in ["judo", "squeeze_from", "squeeze_armed", "squeezes", "taps"]: hand.erase(key)
	# A boss (Ninja, Liquid) is thrown, never choked: the grab is one press, like walking.
	if boss: hand["judo"] = true

## The hand that holds a weapon (the main one) / an item (the first), "" for none.
func _hand_with(object_side: int) -> String:
	if object_side == WEAPON: return weapon_hand()
	for side in hands:
		if hands[side].state == "object" and hands[side].side == object_side: return side
	return ""

## The hand that holds this weapon / item, "" for none.
func _hand_holding(object_side: int, id: int) -> String:
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state == "object" and int(hand.side) == object_side and int(hand.id) == id: return side
	return ""

func _in_hand(object_side: int, id: int) -> bool:
	return not _hand_holding(object_side, id).is_empty()

func _holds_weapon(side: String) -> bool:
	return hands[side].state == "object" and int(hands[side].side) == WEAPON

## The hand of the main weapon (the one the game draws). Never the M60's: the game does not
## draw it, it is always the second gun (fed and fired by vr_firearm.gd).
func weapon_hand() -> String:
	if main_side in hands and _holds_weapon(main_side) and not _holds_m60(main_side): return main_side
	for side in hands:
		if _holds_weapon(side) and not _holds_m60(side):
			main_side = side
			return side
	return ""

func _holds_m60(side: String) -> bool:
	return _holds_weapon(side) and int(hands[side].id) == VrGuns.M60

## The hand of the second firearm (dual wield), fired by VR: a gun the game has not drawn while
## the other hand holds the main weapon, or while a thrown grenade still keeps that one drawn.
func second_hand() -> String:
	# The M60 is always fed by VR, alone or beside another weapon.
	for side in hands:
		if _holds_m60(side): return side
	for side in hands:
		var hand: Dictionary = hands[side]
		if not _holds_weapon(side) or not FIREARMS.has(int(hand.id)) or int(hand.id) == _equipped(WEAPON): continue
		var other := "left" if side == "right" else "right"
		if (_holds_weapon(other) and side != weapon_hand()) or (pending_unequip >= 0 and _equipped(WEAPON) == pending_unequip):
			return side
	return ""

## The hand of the gun taken last while both hands hold a weapon, else "".
func later_weapon_hand() -> String:
	if not (_holds_weapon("left") and _holds_weapon("right")): return ""
	return "left" if int(hands.left.get("held_seq", 0)) > int(hands.right.get("held_seq", 0)) else "right"

func second_weapon() -> int:
	var side := second_hand()
	return int(hands[side].id) if not side.is_empty() else -1

## The hand that holds the weapon the game has drawn, else the main hand.
func native_hand() -> String:
	var native := _equipped(WEAPON)
	if native >= 0:
		var side := _hand_holding(WEAPON, native)
		if not side.is_empty(): return side
	return weapon_hand()

## Whether the empty hand `side` may take this weapon / item beside what the other hand holds:
## two items (not the same one), or a firearm with any weapon (not the same gun).
func _can_hold(side: String, object_side: int, id: int) -> bool:
	if object_side == MANUAL: return not _in_hand(MANUAL, id)
	# The remote is never out beside a drawn weapon (vr_ordnance.gd puts it aside).
	if object_side == REMOTE: return not holding_weapon()
	if not _allowed(object_side, id): return false
	var other := "left" if side == "right" else "right"
	var hand: Dictionary = hands[other]
	if hand.state != "object" or int(hand.side) != object_side: return true
	var held := int(hand.id)
	if held == id: return false
	if object_side == ITEM: return true
	# The MP5 SD and the FA-MAS share the game's rifle.
	if [held, id].has(VrGuns.FAMAS) and [held, id].has(VrGuns.FAMAS_SLOT): return false
	return FIREARMS.has(held) or FIREARMS.has(id)

func _hold(side: String, object_side: int, id: int, source: String) -> void:
	var hand: Dictionary = hands[side]
	if object_side == REMOTE:
		# vr_ordnance.gd holds it in the hand, which counts as empty but busy (claims).
		_unstow(REMOTE, id)
		remote_take.call(side)
		(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)
		return
	# Taken again (slot, backpack or the copy itself): its loose copy is gone.
	loose.remove(object_side, id)
	var other := "left" if side == "right" else "right"
	var paired := object_side == WEAPON and _holds_weapon(other)
	hold_seq += 1
	hand["held_seq"] = hold_seq
	hand.state = "object"
	hand["side"] = object_side
	hand["id"] = id
	hand["source"] = source
	hand.erase("at_eye")
	hand.erase("undrawn_since")
	hand.erase("undrawn_logged")
	if object_side == WEAPON and id == VrGuns.M60:
		# The M60 is never the game's weapon: nothing to ask, the other hand's stays main.
		if paired: main_side = other
	elif object_side == WEAPON:
		# Beside a weapon already held, a firearm is the second gun; anything else (grenades,
		# C4, launchers) becomes the game's weapon and the firearm turns second.
		if not paired or not FIREARMS.has(id) or int(hands[other].id) == VrGuns.M60:
			main_side = side
			_queue("equip", WEAPON, id)
		else:
			main_side = other
	elif HELD_ON.has(id):
		var other_on: bool = hands[other].state == "object" and int(hands[other].get("side", -1)) == ITEM and HELD_ON.has(int(hands[other].get("id", -1)))
		if not other_on: _queue("equip", ITEM, id)
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.05, 0.0)

## GRIP opened with the kept C4 remote in the hand: over a hip slot it goes there, behind the body
## or at the open backpack into the backpack. Anywhere else it stays in the hand.
func _put_remote_away(side: String, position: Vector3) -> void:
	var slot := _slot_near(position)
	if slot < 0 and not _into_backpack(side, position): return
	remote_put_away.call()
	if slot >= 0: holster[slot] = {"side": REMOTE, "id": REMOTE_ID}
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.35, 0.06, 0.0)

## The empty hand `side` touches the item the other hand holds.
func _can_take(side: String, position: Vector3) -> bool:
	var other := "left" if side == "right" else "right"
	var holder: Dictionary = hands[other]
	if holder.state != "object" or not (int(holder.side) in [ITEM, MANUAL]): return false
	if int(holder.side) == MANUAL:
		# Field manual: GRIP anywhere on it (its "page" region, either page) takes it over.
		var held_view: Node3D = hand_views.get(other)
		if held_view == null or not held_view.is_inside_tree(): return false
		var scale := maxf(held_view.global_transform.basis.get_scale().x, 1e-3)
		return manual.touches(held_view.global_transform.affine_inverse() * _global_point(position), VrGrips.hand_reach() * maxf(world_scale, 1e-3) / scale)
	# Editable region (grip editor "take" collider, item frame) for items held on a grip pose.
	var key := VrItems.grip_key(int(holder.id))
	var shapes := VrGrips.colliders(key, "take")
	var view: Node3D = hand_views.get(other)
	if VrGrips.has_colliders(key) and view != null and view.is_inside_tree() and not _item_grip(other, int(holder.id)).is_empty():
		var global_point := global_transform * position if is_inside_tree() else position
		return VrGrips.depth(shapes, view.global_transform.affine_inverse() * global_point, VrGrips.hand_reach()) < 1.0
	return position.distance_to(_held_centre(other)) < TAKE_REACH

## The hand `side` lets go of what it holds while the other hand holds it too (an item it
## took hold of, or the gun at its support): the object passes over, nothing is put away.
## The game keeps it equipped; the rig moves the gun / its trigger to the new hand.
func _hand_over(side: String, _now: float) -> bool:
	var hand: Dictionary = hands[side]
	if hand.state != "object": return false
	var other := "left" if side == "right" else "right"
	var taker: Dictionary = hands[other]
	match int(hand.side):
		ITEM:
			if taker.state != "take" or not bool(taker.grip): return false
		MANUAL:
			# Held with both hands (or the other one turning a page with GRIP still closed).
			if not _manual_support(other) or not bool(taker.grip): return false
			if taker.state == "page": manual.release_turn()
		WEAPON:
			if taker.state != "empty" or not weapon_taker.is_valid() or not bool(weapon_taker.call(other)): return false
		_:
			return false
	_pass_object(side, other)
	return true

## The free hand took the grip of the gun that the hand `side` holds only at its support
## (vr_firearm.gd front): the gun passes to it at once and becomes its gun hand's again, while
## `side` stays on the support. Nothing is put away or drawn again.
func pass_weapon(side: String) -> bool:
	if not (side in hands) or not _holds_weapon(side): return false
	var other := "left" if side == "right" else "right"
	if hands[other].state != "empty": return false
	_pass_object(side, other)
	return true

func _front_only(side: String) -> bool:
	return weapon_front.is_valid() and bool(weapon_front.call(side))

func _pass_object(side: String, other: String) -> void:
	var hand: Dictionary = hands[side]
	var taker: Dictionary = hands[other]
	if int(hand.side) == WEAPON and main_side == side: main_side = other
	for key in hand:
		if not (key in HAND_OWN): taker[key] = hand[key]
	taker.state = "object"
	taker.erase("by_trigger")
	taker.erase("pull_at")
	hand.state = "empty"
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.2, 0.04, 0.0)
	(controllers[other] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)

func _release(side: String, position: Vector3) -> void:
	var hand: Dictionary = hands[side]
	var was_main: bool = hand.state == "object" and int(hand.side) == WEAPON and weapon_hand() == side
	var other := "left" if side == "right" else "right"
	# A grenade with its pin out is thrown as the hand opens (vr_ordnance.gd): it leaves as
	# empty_weapon_hand does, never into a slot, the backpack or a loose copy on the floor.
	# With the pin in it is let go like anything else.
	if was_main and VrOrdnance.is_grenade(int(hand.id)) and keep_weapon.is_valid() and bool(keep_weapon.call()):
		position = Vector3(INF, INF, INF)
	if hand.state == "object":
		var object_side: int = hand.side
		var id: int = hand.id
		var target := _slot_near(position)
		var drawn_at: Variant = _loose_frame(side, object_side, id)
		if object_side == MANUAL:
			# The page being turned lands where it was heading; the turning hand is free again.
			manual.settle_now()
			if hands[other].state in ["page", "support"]: hands[other].state = "empty"
		if object_side == WEAPON and id == VrGuns.M60:
			pass # never in a slot or the backpack: back on the chest
		elif target >= 0:
			# Into this slot (either one, any kind); what was in it goes back to the backpack.
			_unstow(object_side, id)
			holster[target] = {"side": object_side, "id": id}
		elif _into_backpack(side, position):
			# Let go behind the body or at the open backpack screen: back into the backpack,
			# also when it came from a slot (that slot is left free).
			_unstow(object_side, id)
			(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.35, 0.06, 0.0)
			print("MGS_VR %s put back in the backpack by the %s hand" % [_name(object_side, id), side])
		elif hand.source == "hip" and _slot_of(object_side, id) >= 0:
			# Back to its slot; a copy flies on from the hand (not at the body's places).
			if position.is_finite() and not _at_body_place(side, position): _drop_loose(side, object_side, id, drawn_at, position)
		else:
			_unstow(object_side, id)
			# Let go in the air (not at the body's places): into a free slot, the hand's own
			# side first; with both slots taken it goes back to the backpack. The field manual
			# goes back to the backpack (into a slot only when dropped in one).
			var free := _free_slot(side) if object_side != MANUAL and position.is_finite() and not _at_body_place(side, position) else -1
			if free >= 0:
				holster[free] = {"side": object_side, "id": id}
				(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.2, 0.04, 0.0)
			# Put away all the same; a copy flies on from the hand (not at the body's places).
			if position.is_finite() and not _at_body_place(side, position): _drop_loose(side, object_side, id, drawn_at, position)
		# The hand is left empty: put the weapon away, switch the held item off (not worn ones).
		if object_side == WEAPON and was_main and _holds_weapon(other) and not _holds_m60(other):
			# Dual wield: the other hand's gun becomes the main weapon (once a thrown grenade
			# has left, pending_unequip).
			main_side = other
			if _equipped(WEAPON) == id and keep_weapon.is_valid() and bool(keep_weapon.call()): pending_unequip = id
			elif _equipped(WEAPON) != int(hands[other].id): _queue("equip", WEAPON, int(hands[other].id))
		elif object_side == WEAPON and _equipped(WEAPON) == id:
			if keep_weapon.is_valid() and bool(keep_weapon.call()): pending_unequip = id
			else: _queue("equip", WEAPON, -1)
		elif object_side == ITEM and (_equipped(ITEM) == id or (HELD_ON.has(id) and requests.item == id)) and not _kept_on(id):
			# Whatever is worn at the face is the game's item again.
			_queue("equip", ITEM, _back_on(id))
	hand.state = "empty"

## ---------------------------------------------------------------- loose copies

## How much of this frame's hand speed / spin goes into the throw's (the rest: earlier frames).
const THROW_SMOOTHING := 0.5

## Where the object the hand `side` holds is drawn (global, scale included): the gun as
## vr_firearm.gd places it, an item's hand view, else (grenades, C4: vr_ordnance.gd) the palm.
func _loose_frame(side: String, object_side: int, id: int) -> Variant:
	var controller: XRController3D = controllers.get(side)
	if controller == null or not controller.is_inside_tree(): return null
	if object_side == WEAPON and VrGuns.has_model(id):
		var in_hand := VrGuns.gun_in_hand(id, side)
		return controller.global_transform * Transform3D(in_hand.basis, in_hand.origin * world_scale).scaled_local(Vector3.ONE * world_scale)
	var view = hand_views.get(side)
	if view != null and is_instance_valid(view) and (view as Node3D).is_inside_tree(): return (view as Node3D).global_transform
	return controller.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), (palms[side] as Vector3) + Vector3(0, 0.02, -0.03) * world_scale)

## Let go in the air: the object is already put away (slot or backpack); a copy of it flies on
## with the hand's speed and spin and lies on the floor until the object is taken again (the
## field manual too, as it was: open on its page or shut). Not the M60 (back on the chest).
func _drop_loose(side: String, object_side: int, id: int, at: Variant, position: Vector3) -> void:
	if at == null or not position.is_finite(): return
	if object_side == WEAPON and id == VrGuns.M60: return
	var hand: Dictionary = hands[side]
	var to_global := global_transform.basis if is_inside_tree() else Basis.IDENTITY
	var velocity: Vector3 = to_global * (hand.get("throw_velocity", Vector3.ZERO) as Vector3)
	var spin: Vector3 = to_global * (hand.get("throw_spin", Vector3.ZERO) as Vector3)
	# The floor under the player now: the XROrigin (the inventory's parent).
	var origin_xform: Transform3D = (get_parent() as Node3D).global_transform if get_parent() is Node3D else global_transform
	var view := _make_view(object_side, id)
	if object_side == MANUAL: manual.apply(view)
	loose.drop(object_side, id, view, at, velocity, spin, origin_xform.origin, origin_xform.basis.y, scene_view)
	print("MGS_VR %s let go in the air by the %s hand: put away, a copy thrown at %.1f m/s" % [_name(object_side, id), side, velocity.length() / maxf(world_scale, 1e-3)])

## Grip at a loose copy (in the air or on the floor): the object comes back into this hand,
## from its slot when it is in one, else from the backpack.
func _take_loose(side: String, position: Vector3) -> bool:
	if loose.copies.is_empty(): return false
	var found: Dictionary = loose.reached(global_transform * position if is_inside_tree() else position, world_scale)
	if found.is_empty(): return false
	var object_side := int(found.side)
	var id := int(found.id)
	if not _can_hold(side, object_side, id): return false
	_hold(side, object_side, id, "hip" if _slot_of(object_side, id) >= 0 else "backpack")
	print("MGS_VR %s caught / picked up by the %s hand" % [_name(object_side, id), side])
	return true

## Copies fall and settle; those of objects no longer owned go, a new stage clears them.
func _update_loose(delta: float) -> void:
	var stage := String(scene_view.get("scene_stage")) if scene_view != null and scene_view.get("scene_stage") != null else ""
	# Scripted scenes list nothing: then no copy counts as used up.
	var listed := not (_snapshot().get("entries", []) as Array).is_empty()
	var owned: Array = _owned() if listed else []
	var keep := func(object_side: int, id: int) -> bool:
		if not listed: return true
		for entry in owned:
			if int(entry.side) == object_side and int(entry.id) == id: return true
		return false
	loose.prune(keep, stage)
	loose.update(delta, world_scale)

## Rotation from `was` to `now` over `delta` seconds: axis * rad/s (same frame as the bases).
static func _spin(was: Basis, now: Basis, delta: float) -> Vector3:
	if delta <= 0.0: return Vector3.ZERO
	var turn := Quaternion(now * was.inverse()).normalized()
	if turn.w < 0.0: turn = -turn
	var angle := turn.get_angle()
	if angle < 1e-5: return Vector3.ZERO
	return turn.get_axis().normalized() * angle / delta

## A free hip slot for an object let go in the air: the releasing hand's side first (left hand,
## left hip), else the other one; -1 with both taken.
func _free_slot(side: String) -> int:
	for index in ([0, 1] if side == "left" else [1, 0]):
		if (holster[index] as Dictionary).is_empty(): return index
	return -1

## Let go here the object goes back into the backpack, wherever it came from: behind the body
## (the backpack's zone on the back, or the tablet's behind the head and over the shoulders,
## torso frame) or at the open backpack screen the other hand holds. The hip slots win over it
## (_release checks them first). Never for a put-away without a hand (position INF).
func _into_backpack(side: String, position: Vector3) -> bool:
	if not position.is_finite(): return false
	var other := "left" if side == "right" else "right"
	if hands[other].state == "backpack" and VrBackpackPanel.near(_on_backpack(position)): return true
	return _behind_body(position) or _at_shoulder(position)

## Let go at one of the body's places that do something with a hand: the backpack (on the back,
## or its screen the other hand holds open), the radar tablet, the face, the mouth, the chest
## and the magazine pouch. There the object goes back to the backpack, never to a free slot.
func _at_body_place(side: String, position: Vector3) -> bool:
	var other := "left" if side == "right" else "right"
	if hands[other].state == "backpack" and VrBackpackPanel.near(_on_backpack(position)): return true
	if _behind_body(position) or _at_shoulder(position) or _on_head(position): return true
	for name in ["mouth", "face_use", "chest", "pouch"]:
		if position.distance_to(zone_point(name)) < _reach(name): return true
	return false

## ---------------------------------------------------------------- field manual

## The hand holding the field manual, "" for none.
func _manual_hand() -> String:
	return _hand_holding(MANUAL, VrManual.ID)

## A point given origin-local, in the global frame.
func _global_point(position: Vector3) -> Vector3:
	return global_transform * position if is_inside_tree() else position

## The other hand holds the field manual with this one (GRIP closed on it), also while it turns
## a page with the trigger.
func _manual_support(side: String) -> bool:
	var hand: Dictionary = hands[side]
	return hand.state == "support" or (hand.state == "page" and bool(hand.get("support", false)))

## The pose of the hand holding the manual: always its own (vr_manual.gd), with one hand or both,
## open or closed: the magazine never moves in the anchor hand when the other hand joins.
func _manual_grip(side: String) -> Dictionary:
	return manual.grip(side)

## The hand helping to hold the manual: its glove locked on the magazine at its own pose (the
## magazine hangs from the other hand at that hand's own pose: neither changes, open or closed).
func _place_manual_support() -> void:
	var holder := _manual_hand()
	if holder.is_empty(): return
	var other := "left" if holder == "right" else "right"
	if hands[other].state != "support" or not gloves.has(other): return
	var view: Node3D = hand_views.get(holder)
	if view == null or not view.is_inside_tree(): return
	var pose := manual.grip(other)
	if pose.is_empty(): return
	(gloves[other] as Node3D).hold_fingers(view.global_transform * VrGrips.hand(pose), VrGrips.fingers(pose, other))

## The hand's touch point in the held manual's own frame (metres of the model), or far away
## when it is not held.
## With `pinch`, the point between the thumb and index tips of the glove (where the sheet is held)
## instead of the hand's touch point.
func _manual_point(side: String, pinch: bool = false) -> Vector3:
	var holder := _manual_hand()
	var view: Node3D = hand_views.get(holder) if not holder.is_empty() else null
	if view == null or not view.is_inside_tree(): return Vector3(INF, INF, INF)
	var tip: Variant = _pinch_tip(side) if pinch else null
	var point: Vector3 = tip if tip != null else _global_point(_hand_position(side))
	return view.global_transform.affine_inverse() * point

## The middle of the glove's thumb and index fingertips (global), null without the glove.
func _pinch_tip(side: String) -> Variant:
	var glove: Node3D = gloves.get(side)
	if glove == null or not glove.is_inside_tree() or not (glove.get("skeleton") is Skeleton3D): return null
	var skeleton: Skeleton3D = glove.get("skeleton")
	var suffix := "_L" if side == "left" else "_R"
	var thumb := skeleton.find_bone("Thumb_Tip" + suffix)
	var index := skeleton.find_bone("Index_Tip" + suffix)
	if thumb < 0 or index < 0: return null
	var between := (skeleton.get_bone_global_pose(thumb).origin + skeleton.get_bone_global_pose(index).origin) / 2.0
	return skeleton.global_transform * between

## The empty hand closed its grip on the manual the other hand holds (its "page" region: the right
## page, or the left one as its mirror): it starts turning a sheet.
func _start_page_turn(side: String) -> bool:
	if _manual_hand() == side: return false
	return _begin_page_turn(side)

## The hand at `side` (the free one, or the one holding the magazine with both) starts turning a
## sheet where it touches the magazine.
func _begin_page_turn(side: String) -> bool:
	var holder := _manual_hand()
	if holder.is_empty(): return false
	var view: Node3D = hand_views.get(holder)
	if view == null or not view.is_inside_tree(): return false
	# The hand's touch radius in the model's units (the view may be scaled with the world).
	var scale := maxf(view.global_transform.basis.get_scale().x, 1e-3)
	return manual.begin_turn(_manual_point(side), VrGrips.hand_reach() * maxf(world_scale, 1e-3) / scale)

## Every gameplay frame: a page let go finishes (or falls back) and the manual lies at the docks
## until it is picked up.
func _update_manual(now: float, delta: float) -> void:
	var finished := manual.update(delta)
	var holder := _manual_hand()
	_place_manual_support()
	if finished != 0 and not holder.is_empty():
		(controllers[holder] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.25 if finished > 0 else 0.1, 0.03, 0.0)
	var stage := String(scene_view.get("scene_stage")) if scene_view != null and scene_view.get("scene_stage") != null else ""
	var spot := func() -> Transform3D:
		# The spot Alisson chose by the duct (native units, scene frame), lying on the floor, cover
		# up in the player's world (the rig may turn the world upside down: vr_manual.gd).
		if scene_view != null and scene_view.is_inside_tree():
			return VrManual.spot_transform(manual.spot, scene_view.global_transform, _world_up())
		# Not chosen yet: flat at the waist in front of Snake, cover up and readable (top edge
		# away from the player, spine on the left).
		var frame := _yaw_frame()
		var at := _body_point(VrManual.SPAWN_OFFSET, VrManual.SPAWN_HEIGHT)
		var lying := Transform3D(frame.basis, at)
		return global_transform * lying if is_inside_tree() else lying
	var eyes := head.global_transform.origin if head != null and head.is_inside_tree() else Vector3.ZERO
	manual.update_pickup(gameplay, stage, spot, eyes, world_scale, now, _world_up())

## Native world units -> Godot renderer space (vr_rig.gd NATIVE_TO_GODOT).
const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)

## Up in the player's world: the XROrigin's +Y (vr_rig.gd turns it to Godot -Y when the native
## camera's up is -Y), as the loose copies' floor uses it.
func _world_up() -> Vector3:
	var origin := get_parent() as Node3D
	if origin != null and origin.is_inside_tree(): return origin.global_transform.basis.y.normalized()
	return global_transform.basis.y.normalized() if is_inside_tree() else Vector3.UP

## ---------------------------------------------------------------- fitted items

func _at_chest(position: Vector3) -> bool:
	return position.distance_to(_body_point(_zone_centre("chest"))) < _reach("chest")

## Where the vest hangs when worn (origin-local).
## The M60 hangs on the chest only while it may be held (manning the escape jeep) and no hand
## holds it.
func m60_on_chest() -> bool:
	return VrGuns.m60_available and _hand_holding(WEAPON, VrGuns.M60).is_empty()

## Where the M60 hangs: across the chest, barrel to the left and down.
func m60_chest_frame() -> Transform3D:
	var basis := _yaw_frame().basis * Basis(Vector3.UP, PI / 2.0) * Basis(Vector3.RIGHT, deg_to_rad(M60_CHEST_TILT))
	return Transform3D(basis, _body_point(M60_CHEST_SPOT)).scaled_local(Vector3.ONE * world_scale)

## The M60 exists only on the jeep: when it may no longer be held it leaves the hands.
func _drop_m60() -> void:
	if VrGuns.m60_available: return
	for side in hands:
		if _holds_m60(side):
			print("MGS_VR M60 left the %s hand: off the escape jeep" % side)
			hands[side].state = "empty"
	_unstow(WEAPON, VrGuns.M60)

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
	if id == BODY_ARMOR: return _body_point(_zone_centre("chest"))
	if id != SUPPRESSOR or not suppressor_fit.is_valid(): return null
	var other := "left" if side == "right" else "right"
	if _hand_holding(WEAPON, 0) != other or _equipped(WEAPON) != 0: return null
	var spot = suppressor_fit.call()
	return _local_of_point((spot as Transform3D).origin) if spot is Transform3D else null

## The item held in this hand is inside its green copy.
func _fit_touching(side: String, id: int) -> bool:
	var spot = _fit_spot(side, id)
	if spot == null: return false
	if id == BODY_ARMOR:
		# The vest at the chest: its middle there, or the hand that holds it against the chest.
		return _held_centre(side).distance_to(spot) < _zone_radius("chest") * world_scale or _at_chest(_hand_position(side))
	return _held_centre(side).distance_to(spot) < FIT_REACH * world_scale

## Fits the item this hand holds when it is inside its green copy; true when it did.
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
		# On through the worn mask: whatever is worn at the face stays on.
		armor_worn = true
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.08, 0.0)
	return true

## The green copies: the suppressor's on the gun (vr_firearm.gd), the vest's around the chest.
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
	armor_guide_material.albedo_color = Color(0.0, 0.627, 0.282, 0.6 if state > 1 else 0.3)
	if state > 0: armor_guide.transform = _vest_frame()

func _local_of(node: Node3D) -> Vector3:
	return global_transform.affine_inverse() * node.global_transform.origin

## A point (origin-local) in the backpack panel's frame, metres.
func _on_backpack(position: Vector3) -> Vector3:
	return backpack.transform.affine_inverse() * position

## Backpack held in one hand, used with the other. Touching a page arrow with the tip of the index
## finger turns the page (right arrow = next page), and so does holding the trigger and dragging the
## hand sideways (left = next page). Touching an item lights it, and the grip takes it.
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
			other_hand["drag_x"] = at.x
		elif float(other_hand.get("drag_x", INF)) != INF:
			var moved: float = at.x - float(other_hand.drag_x)
			if absf(moved) > PAGE_DRAG:
				_turn_page(-1 if moved > 0.0 else 1, pages, other)
				other_hand["drag_x"] = at.x
	elif not other_hand.trigger:
		other_hand.erase("drag_x")
	var arrow := _touched_arrow(other, now)
	if arrow != 0: _turn_page(arrow, pages, other)
	# The item the free hand touches lights up, with a light tick (not while it drags a page).
	var card := _touched_card(other, _hand_position(other)) if free and not other_hand.trigger else -1
	if card != hover_card and card >= 0: controller.trigger_haptic_pulse(&"haptic", 0.0, 0.12, 0.02, 0.0)
	hover_card = card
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
	# Weapons, then items, then the field manual (VR's own) always last.
	var rank := func(entry: Dictionary) -> int: return -1 if int(entry.side) == MANUAL else int(entry.side)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(rank.call(a)) > int(rank.call(b)) if int(a.side) != int(b.side) else int(a.id) < int(b.id))
	return sorted

## Holding a guard: Square stays pressed (the choke). Pumping him back and forth snaps his
## neck; walking into him with the stick held throws him instead (judo, as in the original).
func _update_grab(side: String, hand: Dictionary, now: float) -> int:
	var controller: XRController3D = controllers[side]
	var held_for: float = now - float(hand.grab_since)
	# Turn Snake towards the guard the hand touched, then press Square (native choke search).
	if held_for < 0.25:
		face_direction = hand.get("toward", _hand_position(side) - head.transform.origin)
		face_direction.y = 0
	if held_for < 0.1: return 0
	var other := "left" if side == "right" else "right"
	# The Square press decides it: still = choke, walking = judo throw. A throw is one press;
	# then the hands let go of him (no squeezes, nothing to snap).
	if not hand.has("judo"):
		hand["judo"] = moving
		if moving: print("MGS_VR grab while walking: judo throw")
	if bool(hand.judo):
		if held_for < 0.1 + JUDO_PRESS: return PadBits.SQUARE
		hand.state = "empty"
		hand["taps"] = 0
		if hands[other].state == "assist": hands[other].state = "empty"
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.9, 0.12, 0.0)
		return 0
	_count_squeezes(side, hand)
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

## Letting go just lets go: he drops (knocked out once the hold has choked him out). The judo
## throw is the original one now: grab while walking (_update_grab).
func _end_grab(side: String, hand: Dictionary, _now: float) -> int:
	hand.state = "empty"
	hand["taps"] = 0
	var other := "left" if side == "right" else "right"
	if hands[other].state == "assist": hands[other].state = "empty"
	hand.erase("assist_left_at")
	return 0

## Level distance (metres) from the head to the hands holding the guard (both: their middle).
func _grab_reach(side: String, hand: Dictionary) -> float:
	var at: Vector3 = hand.get("position", _hand_position(side))
	var other := "left" if side == "right" else "right"
	if hands[other].state == "assist": at = (at + (hands[other].get("position", at) as Vector3)) / 2.0
	var offset := at - head.transform.origin
	return Vector2(offset.x, offset.z).length() / maxf(world_scale, 1e-3)

## Squeezes of the held guard (see SQUEEZE_MARGIN): each pull in past the middle between the
## grab and the head is one Square press; the hand must go back out past it for the next.
func _count_squeezes(side: String, hand: Dictionary) -> void:
	var controller: XRController3D = controllers[side]
	var reach := _grab_reach(side, hand)
	if not hand.has("squeeze_from"): hand["squeeze_from"] = reach
	var line := maxf(float(hand.squeeze_from) / 2.0, SQUEEZE_LINE_MIN)
	if not hand.has("squeeze_armed"): hand["squeeze_armed"] = reach > line
	if bool(hand.squeeze_armed) and reach < line:
		hand["squeeze_armed"] = false
		var count := int(hand.get("squeezes", 0))
		hand["squeezes"] = count + 1
		hand["taps"] = int(hand.get("taps", 0)) + (int(SQUEEZE_PRESSES[count]) if count < SQUEEZE_PRESSES.size() else 1)
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
		print("MGS_VR choke squeeze %d (reach %.2f m, line %.2f)" % [count + 1, reach, line])
	elif not bool(hand.squeeze_armed) and reach > line + SQUEEZE_MARGIN:
		hand["squeeze_armed"] = true
		controller.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.03, 0.0)

## ---------------------------------------------------------------- mine detector

## Held and on: beeps (and ticks the controller) faster the closer its search head passes over
## a mine.
func _update_mine_detector(now: float) -> void:
	mine_signal = 0.0
	var side := _hand_holding(ITEM, MINE_DETECTOR)
	if side.is_empty(): return
	if not item_on(MINE_DETECTOR):
		_update_detector_meter(side, 0.0)
		return
	var closeness := mine_closeness(_mine_head(side))
	mine_signal = closeness
	_update_detector_meter(side, closeness)
	if closeness <= 0.0:
		next_beep = 0.0
		return
	if now < next_beep: return
	next_beep = now + lerpf(BEEP_SLOW, BEEP_FAST, closeness)
	beep.pitch_scale = 1.0 + 0.35 * closeness
	if beep.is_inside_tree(): beep.play()
	(controllers[side] as XRController3D).trigger_haptic_pulse(&"haptic", 0.0, 0.25 + 0.55 * closeness, 0.03, 0.0)

## Lights the display's bars with the beep: round(closeness * 8) of them, green, yellow, red.
## Our own bars cover the model's painted ones, which stay dark when unlit.
func _update_detector_meter(side: String, closeness: float) -> void:
	var view: Node3D = hand_views.get(side)
	if view == null: return
	var meter := view.get_node_or_null(^"DetectorMeter") as Node3D
	if meter == null:
		meter = _detector_meter()
		view.add_child(meter)
	var lit := roundi(clampf(closeness, 0.0, 1.0) * METER_BARS)
	meter.set_meta("lit", lit)
	for k in METER_BARS:
		(meter.get_child(k) as MeshInstance3D).material_override = _meter_material(k, k < lit)

func _detector_meter() -> Node3D:
	var meter := Node3D.new()
	meter.name = "DetectorMeter"
	for k in METER_BARS:
		var length := 0.008 + 0.0036 * k
		var box := BoxMesh.new()
		box.size = Vector3(0.0047, 0.0014, length + 0.0002)
		var bar := MeshInstance3D.new()
		bar.mesh = box
		bar.layers = layer
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar.position = METER_FIRST + Vector3(METER_STEP * k, 0.0, -length / 2.0)
		meter.add_child(bar)
	return meter

var _meter_materials := {}

func _meter_material(k: int, on: bool) -> StandardMaterial3D:
	var key := k * 2 + int(on)
	if not _meter_materials.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var color: Color = METER_COLORS[k]
		material.albedo_color = color if on else color.darkened(0.88)
		_meter_materials[key] = material
	return _meter_materials[key]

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
	return gameplay and (stealth_on or _equipped(ITEM) == STEALTH)

func grabbing() -> bool:
	return hands.left.state in ["grab", "assist"] or hands.right.state in ["grab", "assist"]

func hand_empty(side: String) -> bool:
	return hands[side].state == "empty"

## The trigger of this hand is the "use" button: the hand is empty, or holds the PAL key.
func hand_uses(side: String) -> bool:
	var hand: Dictionary = hands[side]
	if hand.state == "empty": return true
	return hand.state == "object" and int(hand.get("side", -1)) == ITEM and USED_BY_TRIGGER.has(int(hand.get("id", -1)))

## A grenade was thrown: the hand that held it is left empty (as if let go away from the hip
## slots), so the next one is taken again from the backpack, or from the hip slot it came from.
## The weapon is put away once the throw is over (keep_weapon -> pending_unequip).
func empty_weapon_hand() -> void:
	var side := weapon_hand()
	if side.is_empty(): return
	hands[side].erase("by_trigger")
	_release(side, Vector3(INF, INF, INF))

## The hand holding a throwable item (the time bomb), "" for none.
func thrower_hand() -> String:
	for side in hands:
		var hand: Dictionary = hands[side]
		if hand.state == "object" and int(hand.side) == ITEM and THROWN_ITEMS.has(int(hand.id)): return side
	return ""

## Where the held item is (global), for the start of its arc.
func held_point(side: String) -> Vector3:
	var view: Node3D = hand_views.get(side)
	if view != null and view.is_inside_tree(): return view.global_transform.origin
	return (controllers[side] as XRController3D).global_transform.origin

## True once after the trigger threw the held item.
func take_item_thrown() -> bool:
	var was := item_thrown
	item_thrown = false
	return was

func holding_weapon() -> bool:
	return not weapon_hand().is_empty()

## The game has not drawn the weapon this hand holds (yet): it is asked again, and after a
## second the log says so (the game's own rule, e.g. no Nikita under chaff or jamming).
func _keep_asking_weapon(side: String, hand: Dictionary, now: float) -> void:
	if _equipped(WEAPON) == int(hand.id):
		hand.erase("undrawn_since")
		return
	# A thrown grenade still keeps the game's weapon drawn (dual wield: the gun waits).
	if pending_unequip >= 0: return
	if not hand.has("undrawn_since"): hand["undrawn_since"] = now
	if requests.weapon == KEEP and shot_clock - weapon_asked_at > WEAPON_RETRY: _queue("equip", WEAPON, int(hand.id))
	if now - float(hand.undrawn_since) > WEAPON_REFUSED_LOG and not bool(hand.get("undrawn_logged", false)):
		hand["undrawn_logged"] = true
		print("MGS_VR the game has not drawn %s for the %s hand (chaff, jamming or a scripted ban?)" % [_name(WEAPON, int(hand.id)), side])

const NIKITA := 3
# The Nikita monitor's picture (vr_models/weapons/vr_gun_nikita.glb "Screen" marker, the
# centre of its face; nikita.py: 0.082 x 0.052 m at the monitor's 1.25 scale), facing +Z.
const NIKITA_SCREEN := Vector2(0.1, 0.063)
const NO_SIGNAL_SHADER := """shader_type spatial; render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 cell = floor(UV * vec2(96.0, 60.0));
	float frame = floor(TIME * 24.0);
	float grain = hash(cell + frame * vec2(17.0, 31.0));
	float roll = 0.75 + 0.25 * sin((UV.y + TIME * 0.7) * 40.0);
	ALBEDO = vec3(grain * roll * 0.85);
}"""

static var _no_signal_material: ShaderMaterial

## Static ("no signal") on the Nikita monitor of a hand view.
func _add_no_signal(view: Node3D) -> void:
	var marker := view.find_child("Screen", true, false) as Node3D
	if marker == null: return
	if _no_signal_material == null:
		var shader := Shader.new()
		shader.code = NO_SIGNAL_SHADER
		_no_signal_material = ShaderMaterial.new()
		_no_signal_material.shader = shader
	var quad := QuadMesh.new()
	quad.size = NIKITA_SCREEN
	quad.material = _no_signal_material
	var screen := MeshInstance3D.new()
	screen.name = "NoSignal"
	screen.mesh = quad
	screen.layers = layer
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.position = Vector3(0, 0, 0.0008)
	marker.add_child(screen)

## A weapon in the hand that the game has not drawn: shown as its model in the hand (never an
## invisible hand), until vr_firearm.gd / vr_ordnance.gd draw the real one.
func _weapon_waiting(side: String) -> bool:
	var hand: Dictionary = hands[side]
	return hand.state == "object" and int(hand.side) == WEAPON and _equipped(WEAPON) != int(hand.id) and side != second_hand()

func _place_hand_view(side: String) -> void:
	var hand: Dictionary = hands[side]
	var controller: XRController3D = controllers[side]
	if _weapon_waiting(side):
		var id := int(hand.id)
		hand_views[side] = _set_view(controller, hand_views[side], WEAPON, id)
		if hand_views[side] != null:
			var view: Node3D = hand_views[side]
			if VrGuns.has_model(id):
				# As vr_firearm.gd _place_gun puts it: in the glove, at any world scale.
				var in_hand := VrGuns.gun_in_hand(id, side)
				view.transform = Transform3D(in_hand.basis, in_hand.origin * world_scale).scaled_local(Vector3.ONE * world_scale)
				# The Nikita's monitor shows static: no guidance signal here (chaff, jamming).
				if id == NIKITA and view.find_child("NoSignal", true, false) == null: _add_no_signal(view)
			else:
				view.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), (palms[side] as Vector3) + Vector3(0, 0.02, -0.03) * world_scale)
		return
	var show: bool = hand.state == "object" and not (hand.side == WEAPON)
	hand_views[side] = _set_view(controller, hand_views[side], int(hand.side) if show else ITEM, hand.id if show else -1)
	if hand_views[side] != null:
		var is_manual: bool = int(hand.side) == MANUAL
		var grip: Dictionary = (_manual_grip(side) if gloves.has(side) else {}) if is_manual else _item_grip(side, hand.id)
		if is_manual: manual.apply(hand_views[side])
		if not grip.is_empty():
			# vr_grips.json: real size, in the glove at its grip pose, fingers posed.
			var glove: Node3D = gloves[side]
			glove.hold_fingers_at_rest(VrGrips.fingers(grip, side))
			(hand_views[side] as Node3D).transform = glove.rest_local() * VrGrips.hand(grip).affine_inverse()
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
			radar.transform = controller.transform * glove.rest_local() * VrGrips.hand(grip).affine_inverse()
		else:
			radar.transform = (controller.transform * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35)), (palms[radar_hand] as Vector3) + Vector3(0, 0.03, -0.09) * world_scale)).scaled_local(Vector3.ONE * world_scale)
	radar_material.set_shader_parameter("powered", not radar_hand.is_empty())
	if radar_rect.is_valid():
		var rect: Rect2 = radar_rect.call()
		var size := Vector2(radar_source.get_size())
		if rect.size.x > 0.0 and size.x > 0.0:
			radar_material.set_shader_parameter("region", Vector4(rect.position.x / size.x, rect.position.y / size.y, rect.size.x / size.x, rect.size.y / size.y))
	# The M60 on the chest (escape jeep), until a hand takes it.
	if m60_on_chest() and m60_chest_view == null:
		m60_chest_view = _make_view(WEAPON, VrGuns.M60)
		add_child(m60_chest_view)
	if m60_chest_view != null:
		m60_chest_view.visible = m60_on_chest()
		if m60_chest_view.visible: m60_chest_view.transform = m60_chest_frame()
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
	_log_holster()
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
			if _slot_near(_hand_position(side)) == index: inside = true
		(box.get_node("Edges") as Node3D).visible = picking
		var edge_material: StandardMaterial3D = slot_materials[index]
		edge_material.albedo_color = Color(0.0, 0.627, 0.282, 1.0 if inside else blink)
		var slot: Dictionary = holster[index]
		var shown := not slot.is_empty() and not in_hand.has(slot) and _allowed(int(slot.side), int(slot.id))
		holster_views[index] = _set_view(box, holster_views[index], int(slot.side) if shown else ITEM, int(slot.id) if shown else -1)
		if holster_views[index] != null:
			var view: Node3D = holster_views[index]
			view.transform = _slot_pose(view, int(slot.side), int(slot.id), index)

class PadBits:
	const CIRCLE := 1 << 5
	const SQUARE := 1 << 7
	# Not a pad bit: asks the rig to send the native throw event.
	const THROW := 1 << 20
