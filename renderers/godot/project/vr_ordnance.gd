extends Node3D
## VR grenades, C4 and claymores, handled like the real things (models: assets/vr_models).
##
##  - Grenades (frag, stun, chaff): held in the right hand (grip), its trigger holding the
##    spoon (lever) down. The left hand pinches the ring (grip or trigger) and pulls the pin
##    out; the ring stays between its fingers until it opens. With the pin out the grenade is
##    still safe while the trigger holds the spoon. Letting go of the trigger frees the spoon:
##    it flies off and the fuse starts (Square held, the game readies the throw and its fuse
##    runs as in the original, so holding on too long goes off in the hand). A pin pulled
##    without the trigger held frees the spoon at once. Opening the hand (grip) throws
##    (Square released): the native grenade leaves the hand along the dotted arc
##    (MGS_VR_LOB_VALID, weapon/grenade.c); a spoon still held flies off as it leaves. Without
##    the pin out nothing happens.
##  - C4: the block is held in the right hand, the trigger sets it (Square): the game sticks it
##    where the hand points, on the first wall or floor within 2 m (chara/snake/sna_init.c,
##    sna_vr_place_c4), Snake need not touch the wall. The remote sits in the free left hand:
##    one pull of the left trigger flips the cover and detonates (Circle).
##  - Claymore: carried with its legs as modelled; the trigger plants it (Square) on the floor
##    under the hand, its front towards where the hand points (weapon/mine.c). Snake's own step
##    does not set it off until he has once moved clear of it (bullet/jirai.c).
##
##  - Time bomb (an item, held through vr_inventory.gd): no pin; while it is in the hand the
##    same dotted arc shows where it lands, and the trigger throws it along that arc (the
##    game's own item use: Snake's time-bomb throw, weapon/grenade.c GRD_TBOMB). The hand is
##    left empty. See aim_item / throw_item.
##
## The game itself still places, throws and detonates; this only drives its buttons.

const VrGrips = preload("res://vr_grips.gd")
const PAD_CIRCLE := 1 << 5
const PAD_SQUARE := 1 << 7
const GRENADE := "grenade"
const C4 := "c4"
const CLAYMORE := "claymore"
const MODELS := {
	2: {"kind": GRENADE, "file": "vr_grenade_frag"},
	7: {"kind": GRENADE, "file": "vr_grenade_stun"},
	8: {"kind": GRENADE, "file": "vr_grenade_chaff"},
	6: {"kind": C4, "file": "vr_c4"},
	5: {"kind": CLAYMORE, "file": "vr_claymore"},
}
## The left hand (palm, or the glove at its pin pose) must be this close to the ring (m).
const RING_REACH := 0.11
## The pin is out once the left hand has pulled it this far from the grenade (m).
const PIN_PULL := 0.045
const PULSE := 0.12
## Throw: native units per game frame; Snake's own throw is about 197 (bullet/tenage.c gravity 16).
const THROW_SPEED := 210.0
## The arc leaves a little above the line the hand points along.
const THROW_LIFT := 0.18
## Range by aim: up to THROW_NEAR_ANGLE above level the arc is the base one (same speed as
## before, so near throws are unchanged). Raising the hand from there to THROW_FAR_ANGLE
## stretches the landing point steadily out to THROW_MAX_RANGE times the base's longest throw
## (the speed grows to match); aiming higher still keeps the longest throw.
const THROW_NEAR_ANGLE := 15.0
const THROW_FAR_ANGLE := 45.0
const THROW_MAX_RANGE := 4.0
## MgsVrLob (src/mgs_vr.c) clamps each step component to this.
const THROW_STEP_LIMIT := 400.0
const GRAVITY := 16.0
## Square stays pressed at least this long after the pin comes out, so the game sees the
## throw being readied even on a very quick throw.
const MIN_READY := 0.2
## After the release the weapon stays drawn this long: Snake's throw animation lets go of the
## grenade a few frames after Square is released.
const THROW_HOLD := 1.5
const ARC_FRAMES := 150
const ARC_FALLBACK_FRAMES := 45
## Dotted arc (tracked metres, so it looks the same at any world size).
const DOT_SPACING := 0.1
const DOT_RADIUS := 0.0075
const DOT_FLOW := 0.3
const MAX_DOTS := 400
## Landing ring radius in game metres (it marks a place in the world).
const RING_RADIUS := 0.3
const COLORS := {2: Color(1.0, 0.58, 0.22), 7: Color(1.0, 0.97, 0.7), 8: Color(0.55, 0.9, 1.0)}
## Arc colour of a thrown item (the time bomb).
const ITEM_COLOR := Color(1.0, 0.3, 0.25)
## A thrown item keeps its arc this long: Snake's time-bomb throw lets go of it well after the
## item use (chara/snake_vr/sna_init.c, sna_act_helper3_helper_80056650).
const ITEM_THROW_HOLD := 4.0
const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)
## Game frames per second (lob_step is per game frame).
const GAME_FPS := 30.0
## The freed spoon: pushed out from the body and up (tracked m/s), tumbling about its hinge.
const SPOON_POP_OUT := 1.2
const SPOON_POP_UP := 0.9
const SPOON_SPIN := 22.0
const SPOON_LIFE := 3.0
## Share of the throw's speed a spoon let go with the grenade keeps.
const SPOON_CARRY := 0.6
## How long a dropped pin stays in view.
const PIN_LIFE := 3.0

var layer := 1
var left: XRController3D
var right: XRController3D
var left_hand: Node3D
var right_hand: Node3D
var world_scale := 1.0

## The hand that holds the charge; `right` is its controller, `left` the other (set_main swaps).
var main_side := "right"
var weapon := -1
var held := false
var model: Node3D
var parts: Dictionary = {}
## Grenade state: "safe" (pin in), "pulling", "spoon" (pin out, the trigger holds the spoon:
## no fuse yet), "armed" (spoon gone, fuse running), "thrown".
var state := "safe"
var pull_start := Vector3.ZERO
var square_until := 0.0
var circle_until := 0.0
var remote: Node3D
var remote_cover_open := false
## The last C4 was set: the game drops the C4 weapon (none left), but the charges on the walls
## still go off with the remote, one per press (bakudan.c). It stays in the free left hand until
## none is left, or the hand puts it in the backpack or a hip slot (put_remote_away).
var remote_only := false
## The kept remote while another weapon is drawn ({"remote", "parts"}, {} for none): it comes back
## to the free hand once that weapon is put away, or the last charges could never be fired.
var stashed_remote: Dictionary = {}
## The hand put it away itself: it only comes back when it is taken (take_remote).
var remote_put_away := false
var no_remote_since := -1.0
## The game's stage load (inventory epoch): the charges on the walls do not outlive it.
var epoch := -1
const REMOTE_KEEP_AFTER_SET := 3.0
## The game has charges set that have not gone off (MGS_VR_VIEW_C4_SET, vr_rig.gd). Without any,
## the kept remote has nothing to fire and leaves the hand.
var charges_set := true
## The game lists C4 (vr_inventory.gd c4_owned): 1 yes, 0 no, -1 not known.
var c4_owned := -1
const C4_WEAPON := 6
## The kept remote leaves once its reason has been gone this long: the weapon, the charges and
## the list of what is owned reach the hands in different messages.
const REMOTE_SETTLE := 0.5
var no_charges_since := -1.0
var still_owned_since := -1.0
## The C4 was seen used up after its last charge: more found later does not take the remote.
var c4_was_out := false
var flying: Array = []
## The pulled pin, its ring still pinched by the free hand: it falls once that hand opens.
var pin_carried: Node3D
var pin_carry_at := Transform3D.IDENTITY
var pin_carry_glove := false
var pin_carry_fingers: Dictionary = {}
var left_grip_was := false
## Dual wield: the other hand holds a gun, so the grenade hand's thumb flicks the pin out (a
## trigger pull, which then keeps holding the spoon); letting go of the trigger frees the
## spoon, opening the hand throws.
var one_hand := false
var left_trigger_was := false
var right_trigger_was := false
var _materials: Dictionary = {}
## Grenade arc in native world units: release point and velocity per game frame.
var lob_from := Vector3.ZERO
var lob_step := Vector3.ZERO
var lob_aimed := false
## Native prediction (VrState): frames to the first map hit | kind << 16 (1 floor, 2 wall).
var land_hit := 0
var land_point := Vector3.ZERO
var armed_at := 0.0
var ready_until := 0.0
var throw_until := 0.0
## Set when a grenade leaves the hand; the rig empties the hand (vr_inventory.gd), so the next
## grenade has to be taken again from the backpack or the hip.
var thrown_pending := false
var next_tick := 0.0
var arc_dots: MultiMeshInstance3D
var arc_ring: MeshInstance3D
var arc_material: StandardMaterial3D
## Thrown item (time bomb): "" none, "aiming" (held, arc shown), "thrown" (arc frozen).
var item_state := ""
var item_from := Vector3.ZERO
var item_step := Vector3.ZERO
var item_until := 0.0

static func has_model(id: int) -> bool:
	return MODELS.has(id)

static func is_grenade(id: int) -> bool:
	return MODELS.has(id) and MODELS[id].kind == GRENADE

func setup(vr_layer: int, left_controller: XRController3D, right_controller: XRController3D, left_glove: Node3D = null, right_glove: Node3D = null) -> void:
	layer = vr_layer
	left = left_controller
	right = right_controller
	left_hand = left_glove
	right_hand = right_glove

func off_side() -> String:
	return "left" if main_side == "right" else "right"

func set_main(side: String) -> void:
	if side == main_side or not (side in ["left", "right"]): return
	if state == "pulling": _pin_back()
	_drop_pin()
	main_side = side
	var controller := left
	left = right
	right = controller
	var glove := left_hand
	left_hand = right_hand
	right_hand = glove
	left_grip_was = left.get_float(&"grip") > 0.6 or left.get_float(&"trigger") > 0.6
	left_trigger_was = left.get_float(&"trigger") > 0.6
	right_trigger_was = right.get_float(&"trigger") > 0.6

## A vr_grips.json pose for the hand that does it now. In the other hand a grenade is turned
## half round (mirrored across Z) so its ring still faces away from the palm; the C4 remote
## is mirrored around itself.
func grip_pose(pose_name: String) -> Dictionary:
	var side := main_side if pose_name == "right" else off_side()
	var axis := Vector3.AXIS_Z if _is_grenade() else Vector3.AXIS_X
	var plane := 0.0
	if pose_name == "pin" and parts.get("RingGrab") != null: plane = (parts.RingGrab as Node3D).position.z
	elif pose_name == "remote" and parts.has("remote_at"): plane = (parts.remote_at as Transform3D).origin.x
	return VrGrips.pose_for(_grips_key(), pose_name, side, axis, plane)

## Called every frame. active: gameplay and the right hand holds the equipped weapon.
## left_free: the left hand holds nothing (the C4 remote goes there). gameplay: false while
## the Codec, a menu or a cutscene pauses the hands (an armed grenade is not thrown then).
func update(active: bool, native_weapon: int, left_free: bool, now: float, delta: float, gameplay: bool = true) -> void:
	_update_flying(delta)
	_update_pin_carried()
	if native_weapon != weapon:
		var last_c4_set: bool = MODELS.has(weapon) and MODELS[weapon].kind == C4 and native_weapon < 0 and remote != null and (now - square_until < REMOTE_KEEP_AFTER_SET or (charges_set and c4_owned == 0))
		if native_weapon >= 0:
			# New charges come with their own remote, a fired one is done with; any other weapon
			# only puts it aside.
			if MODELS.has(native_weapon) and MODELS[native_weapon].kind == C4: _forget_remote()
			elif remote_only: _stash_remote()
		# Put away or swapped: a grenade already in the air keeps its arc until it has left.
		if last_c4_set:
			_keep_remote()
			_clear(true)
		elif not (state == "thrown" and now < throw_until): _clear()
		weapon = native_weapon
		if state != "thrown": state = "safe"
	_check_kept_remote(now)
	_find_lost_remote(now)
	if native_weapon < 0 and state != "thrown" and not stashed_remote.is_empty() and not remote_put_away: _restore_remote()
	if remote_only:
		held = false
		_update_remote(left_free and gameplay, now)
		# One press sets off one charge: the cover shuts for the next one. The remote leaves when
		# the game says that none is left (_check_kept_remote).
		if remote_cover_open and now > circle_until + 0.5: remote_cover_open = false
		return
	if state == "thrown" and now >= throw_until:
		state = "safe"
		lob_aimed = false
	held = active and MODELS.has(weapon) and right != null and right.get_has_tracking_data()
	if not held:
		# Opening the hand with the pin out throws (a spoon still held flies off now).
		if (state == "armed" or state == "spoon") and model != null and gameplay: _throw(now)
		if state == "pulling": _pin_back()
		if model != null: model.visible = false
		if remote != null: remote.visible = false
		_light_pin(false)
		left_grip_was = false
		_hide_arc()
		return
	if state == "thrown":
		# The grenade has left the hand; the hand is emptied (take_thrown), nothing reappears.
		if model != null: model.visible = false
		_hide_arc()
		right_trigger_was = right.get_float(&"trigger") > 0.6
		return
	if model == null: _build()
	if model == null: return
	model.visible = true
	var grip := grip_pose("right")
	if not grip.is_empty() and right_hand != null:
		# vr_grips.json: the glove stays on the controller and the charge sits in it.
		right_hand.hold_fingers_at_rest(VrGrips.fingers(grip, main_side))
		model.global_transform = right_hand.rest_global() * VrGrips.hand(grip).affine_inverse()
	else:
		model.global_transform = _in_palm(right, right_hand) * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), Vector3.ZERO) * _hold_offset()
	match MODELS[weapon].kind:
		GRENADE: _update_grenade(now)
		C4: _update_c4(left_free, now)
		CLAYMORE: _update_claymore(now)

## Replace the hand's Square (and add Circle) while an ordnance weapon is held.
func filter(bits: int, now: float) -> int:
	# The pin is out: Square readies the throw; releasing it throws (also after the hand opened,
	# once the game has had time to see the throw readied).
	var readied := _is_grenade() and (state == "armed" or (state == "thrown" and now < ready_until))
	if remote_only and now < circle_until: bits |= PAD_CIRCLE
	if not held: return bits | (PAD_SQUARE if readied else 0)
	bits &= ~PAD_SQUARE
	if readied: bits |= PAD_SQUARE
	if not _is_grenade() and now < square_until: bits |= PAD_SQUARE
	if now < circle_until: bits |= PAD_CIRCLE
	return bits

## True while the left hand is busy with the pin or the remote (other grabs keep off). A left
## hand reaching for the ring is claimed too, so the chest radar or a guard grab never wins.
func claims(side: String) -> bool:
	if remote_only: return side == off_side() and remote != null and remote.visible
	if pin_carried != null and side == off_side(): return true
	if not held or side != off_side(): return false
	if _is_grenade() and one_hand: return false
	if _is_grenade(): return state == "pulling" or (state == "safe" and _ring_near())
	return remote != null and remote.visible

## The weapon stays drawn while a grenade is readied or still leaving the hand (vr_inventory.gd
## delays putting it away), or the game would cancel the throw.
func keeps_weapon() -> bool:
	var now := Time.get_ticks_usec() / 1000000.0
	return _is_grenade() and (state == "spoon" or state == "armed" or (state == "thrown" and now < throw_until))

## The arc sent to the game (MGS_VR_LOB_VALID): aimed while armed, frozen once thrown.
func lob_active() -> bool:
	if not item_state.is_empty(): return true
	return lob_aimed and _is_grenade() and (state == "spoon" or state == "armed" or state == "thrown")

## Called every frame after update(): `controller` holds a throwable item (null for none) and
## `point` is where the item sits (Godot space). Aims and shows its arc; an armed grenade wins.
func aim_item(controller: XRController3D, point: Vector3, now: float) -> void:
	if item_state == "thrown":
		if now < item_until:
			_use_item_lob()
			return
		item_state = ""
		lob_aimed = false
	var grenade_arc := lob_aimed and _is_grenade() and (state == "spoon" or state == "armed" or state == "thrown")
	if controller == null or not controller.get_has_tracking_data() or grenade_arc:
		if item_state == "aiming":
			item_state = ""
			lob_aimed = false
			if not grenade_arc: _hide_arc()
		return
	var forward := -controller.global_transform.basis.z
	if forward.length_squared() < 1e-8: return
	var direction := _native(forward.normalized())
	direction.y += THROW_LIFT
	item_from = _native(point) * 1000.0
	item_step = aimed_step(direction.normalized())
	item_state = "aiming"
	_use_item_lob()
	_draw_arc(now, ITEM_COLOR)

## The held item was thrown (its use was asked for): the arc stays frozen for the game until
## Snake's throw has let go of it.
func throw_item(now: float) -> void:
	if item_state != "aiming": return
	item_state = "thrown"
	item_until = now + ITEM_THROW_HOLD
	_use_item_lob()
	_hide_arc()

func _use_item_lob() -> void:
	lob_from = item_from
	lob_step = item_step
	lob_aimed = true

## Native arc prediction from the VR state: first map hit (native units) and frames | kind << 16.
func set_landing(hit: int, point: Vector3) -> void:
	land_hit = hit
	land_point = point

func _is_grenade() -> bool:
	return MODELS.has(weapon) and MODELS[weapon].kind == GRENADE

func _update_grenade(now: float) -> void:
	var left_pinch := (left.get_float(&"grip") > 0.6 or left.get_float(&"trigger") > 0.6) and not one_hand
	var pressed := left_pinch and not left_grip_was
	left_grip_was = left_pinch
	# The grenade hand's trigger holds the spoon down.
	var right_trigger := right.get_float(&"trigger") > 0.6
	var pin: Node3D = parts.get("Pin")
	if one_hand and state == "pulling": _pin_back()
	if one_hand and state == "safe" and pin != null and right_trigger and not right_trigger_was:
		# One hand: the thumb flicks the pin out; the trigger still pressed holds the spoon.
		_fly(pin, -model.global_transform.basis.x.normalized() * 0.5 * world_scale)
		parts.erase("Pin")
		_light_pin(false)
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
		_pin_out(now, right_trigger)
	var hand := _palm(left, left_hand)
	# The free hand at the ring, not pinching yet: the pin turns green (the guns' guide style).
	_light_pin(state == "safe" and not left_pinch and pin != null and _ring_near())
	if state == "safe" and pressed and pin != null and _ring_near():
		state = "pulling"
		pull_start = model.global_transform.affine_inverse() * hand
		left.trigger_haptic_pulse(&"haptic", 0.0, 0.25, 0.03, 0.0)
	if state == "pulling":
		if not left_pinch or pin == null:
			_pin_back()
		else:
			# Measured on the grenade: pulling both hands apart works as well as pulling the left.
			var local := model.global_transform.affine_inverse() * hand
			var pulled := local.distance_to(pull_start)
			# The pin slides out along its own axis as the hand pulls away.
			pin.transform = (parts.pin_rest as Transform3D).translated(Vector3(minf(pulled, PIN_PULL), 0, 0))
			# The left glove pinches the ring and follows the pin (vr_grips.json "pin").
			var pin_grip := grip_pose("pin")
			var hand_pose := left.global_transform
			var on_glove := not pin_grip.is_empty() and left_hand != null
			if on_glove:
				var travel := (pin.get_parent() as Node3D).global_transform * pin.transform * (parts.pin_rest as Transform3D).affine_inverse() * (pin.get_parent() as Node3D).global_transform.affine_inverse()
				hand_pose = travel * model.global_transform * VrGrips.hand(pin_grip)
				left_hand.hold_fingers(hand_pose, VrGrips.fingers(pin_grip, off_side()))
			if pulled > PIN_PULL:
				# The ring stays between the fingers: the pin goes with the free hand.
				parts.erase("Pin")
				_carry_pin(pin, hand_pose, on_glove, VrGrips.fingers(pin_grip, off_side()) if on_glove else {})
				left.trigger_haptic_pulse(&"haptic", 0.0, 0.6, 0.06, 0.0)
				right.trigger_haptic_pulse(&"haptic", 0.0, 0.3, 0.04, 0.0)
				_pin_out(now, right_trigger)
	# Pin out, spoon held: letting go of the trigger frees the spoon and starts the fuse.
	if state == "spoon" and not right_trigger: _release_spoon(now)
	right_trigger_was = right_trigger
	if state != "spoon" and state != "armed":
		_hide_arc()
		return
	_aim_lob()
	_draw_arc(now)
	# The fuse runs from the moment the spoon is off (Square held, as the original's readied
	# throw): a light tick every second reminds the hand that holds it.
	if state == "armed" and now >= next_tick:
		next_tick = now + 1.0
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.15, 0.02, 0.0)

## The pin is out: the spoon stays while the trigger holds it, else it flies off at once.
func _pin_out(now: float, spoon_held: bool) -> void:
	state = "spoon"
	if not spoon_held: _release_spoon(now)

## The spoon springs off (it swings out about its hinge at the top and flies), the striker
## fires: the fuse runs from now (Square held from here on, filter()).
func _release_spoon(now: float, carry := Vector3.ZERO) -> void:
	var spoon: Node3D = parts.get("Spoon")
	if spoon != null and model != null:
		var basis := model.global_transform.basis
		# vr_grenade_*.glb: the spoon lies along the body's -Z side, hinged at the top.
		var out := -basis.z.normalized()
		var up := basis.y.normalized()
		_fly(spoon, carry + (out * SPOON_POP_OUT + up * SPOON_POP_UP) * world_scale, Vector3.RIGHT * SPOON_SPIN, SPOON_LIFE)
		parts.erase("Spoon")
	state = "armed"
	armed_at = now
	next_tick = now + 1.0
	if right != null: right.trigger_haptic_pulse(&"haptic", 0.0, 0.5, 0.05, 0.0)

## The pulled pin goes with the free hand (its ring pinched) until that hand opens.
func _carry_pin(pin: Node3D, hand_pose: Transform3D, on_glove: bool, fingers: Dictionary) -> void:
	_drop_pin()
	var at := pin.global_transform
	pin.get_parent().remove_child(pin)
	add_child(pin)
	pin.global_transform = at
	pin_carried = pin
	pin_carry_at = hand_pose.affine_inverse() * at
	pin_carry_glove = on_glove
	pin_carry_fingers = fingers

func _update_pin_carried() -> void:
	if pin_carried == null: return
	if not is_instance_valid(pin_carried):
		pin_carried = null
		return
	var tracked := left != null and left.get_has_tracking_data()
	var pinch := tracked and (left.get_float(&"grip") > 0.6 or left.get_float(&"trigger") > 0.6)
	if not pinch:
		_drop_pin()
		return
	if pin_carry_glove and left_hand != null:
		left_hand.hold_fingers_at_rest(pin_carry_fingers)
		pin_carried.global_transform = left_hand.rest_global() * pin_carry_at
	else:
		pin_carried.global_transform = left.global_transform * pin_carry_at

## The free hand opened: the pin with its ring falls away.
func _drop_pin() -> void:
	if pin_carried == null: return
	if is_instance_valid(pin_carried): _fly(pin_carried, Vector3.DOWN * 0.2 * world_scale, Vector3.RIGHT * 4.0, PIN_LIFE)
	pin_carried = null

## The left hand is at the ring: its palm near the ring marker, or the glove near the
## vr_grips.json "pin" pose (where the hand sits when it pinches the ring).
func _ring_near() -> bool:
	if model == null or not parts.has("Pin") or left == null or not left.get_has_tracking_data(): return false
	# Editable region (grip editor "pin" collider, grenade frame), else the built-in reach.
	var shapes := VrGrips.colliders(_grips_key(), "pin")
	if VrGrips.has_colliders(_grips_key()): return VrGrips.depth(shapes, model.global_transform.affine_inverse() * _touch(left, left_hand), VrGrips.hand_reach()) < 1.0
	var reach := RING_REACH * world_scale
	if _palm(left, left_hand).distance_to(_marker_world("RingGrab")) < reach: return true
	var pin_grip := grip_pose("pin")
	if pin_grip.is_empty() or left_hand == null: return false
	var wanted := (model.global_transform * VrGrips.hand(pin_grip)).origin
	return left_hand.rest_global().origin.distance_to(wanted) < reach

var pin_lit: Array = []
var pin_material: StandardMaterial3D

func _light_pin(on: bool) -> void:
	var lit := not pin_lit.is_empty()
	if on == lit: return
	for mesh in pin_lit:
		if is_instance_valid(mesh): (mesh as MeshInstance3D).material_overlay = null
	pin_lit = []
	if not on: return
	if pin_material == null:
		pin_material = StandardMaterial3D.new()
		pin_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pin_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pin_material.albedo_color = Color(0.0, 0.627, 0.282, 0.01)  # radar green, as the gun guides
	var pin: Node3D = parts.get("Pin")
	if pin is MeshInstance3D: pin_lit.append(pin)
	for node in pin.find_children("*", "MeshInstance3D", true, false): pin_lit.append(node)
	for mesh in pin_lit: (mesh as MeshInstance3D).material_overlay = pin_material

## The pin slips back in (the ring was let go before it came out).
func _pin_back() -> void:
	state = "safe"
	var pin: Node3D = parts.get("Pin")
	if pin != null and parts.has("pin_rest"): pin.transform = parts.pin_rest

## Release point and velocity (native units per game frame) from the grenade in the right hand,
## along where the controller points, slightly lifted.
func _aim_lob() -> void:
	if model == null or right == null: return
	var forward := -right.global_transform.basis.z
	if forward.length_squared() < 1e-8: return
	var direction := _native(forward.normalized())
	direction.y += THROW_LIFT
	lob_from = _native(model.global_transform.origin) * 1000.0
	lob_step = aimed_step(direction.normalized())
	lob_aimed = true

## Velocity (native units per game frame) for a throw aimed along `direction` (native, unit).
## Below THROW_NEAR_ANGLE: the base speed. Above it the flat-ground range grows linearly with
## the angle up to THROW_MAX_RANGE x the base's longest (45 degrees), the launch angle held
## at THROW_FAR_ANGLE past that.
static func aimed_step(direction: Vector3) -> Vector3:
	var angle := rad_to_deg(asin(clampf(direction.y, -1.0, 1.0)))
	if angle <= THROW_NEAR_ANGLE: return direction * THROW_SPEED
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 1e-8: flat = Vector3(0, 0, 1)
	var launch := deg_to_rad(minf(angle, THROW_FAR_ANGLE))
	var aimed := flat.normalized() * cos(launch) + Vector3.UP * sin(launch)
	# Flat-ground range in units of the base speed's longest throw (THROW_SPEED^2 / g).
	var t := clampf((angle - THROW_NEAR_ANGLE) / (THROW_FAR_ANGLE - THROW_NEAR_ANGLE), 0.0, 1.0)
	var wanted := lerpf(sin(deg_to_rad(2.0 * THROW_NEAR_ANGLE)), THROW_MAX_RANGE, t)
	var step := aimed * THROW_SPEED * sqrt(wanted / sin(2.0 * launch))
	# Keep within what the game accepts, so the arc shown is the one it flies.
	var biggest := maxf(absf(step.x), maxf(absf(step.y), absf(step.z)))
	if biggest > THROW_STEP_LIMIT: step *= THROW_STEP_LIMIT / biggest
	return step

## The grenade leaves the hand along the aimed arc (Square released after MIN_READY).
func _throw(now: float) -> void:
	if model == null: return
	if not lob_aimed: _aim_lob()
	# A spoon still held is let go with the grenade: it springs off as the grenade leaves,
	# carried along part of the way, and the fuse starts now.
	if state == "spoon" or parts.has("Spoon"):
		_release_spoon(now, lob_step * NATIVE_TO_GODOT * GAME_FPS * SPOON_CARRY)
	state = "thrown"
	thrown_pending = true
	ready_until = maxf(now, armed_at + MIN_READY)
	throw_until = now + THROW_HOLD
	right.trigger_haptic_pulse(&"haptic", 0.0, 0.7, 0.08, 0.0)
	_hide_arc()
	# The game draws the grenade in flight; the hand is left empty (take_thrown).
	model.queue_free()
	model = null
	parts = {}

## True once after a grenade was thrown: the rig then empties the hand that held it.
func take_thrown() -> bool:
	var was := thrown_pending
	thrown_pending = false
	return was

## Native world units <-> Godot renderer space (vr_rig.gd NATIVE_TO_GODOT).
static func _native(godot: Vector3) -> Vector3:
	return Vector3(godot.x, -godot.y, -godot.z)

## Positions of the arc (native units), one per game frame, as bullet/tenage.c moves a grenade.
static func arc_points(from: Vector3, step: Vector3, frames: int) -> PackedVector3Array:
	var points := PackedVector3Array()
	var at := from
	var velocity := step
	for frame in frames + 1:
		points.append(at)
		at += velocity
		velocity.y -= GRAVITY
	return points

## Where the dotted arc ends: at the native hit (snapped onto this frame's arc), else after a
## short stretch without a marker. Returns [points (Godot space), hit kind, surface normal].
func _arc_path() -> Array:
	var kind := land_hit >> 16
	var frames := land_hit & 0xffff
	var native: PackedVector3Array
	var normal := Vector3.UP
	if kind > 0 and frames > 0:
		native = arc_points(lob_from, lob_step, mini(frames + 3, ARC_FRAMES))
		# The prediction is one game frame old: end the arc where it passes closest to the hit.
		var best := INF
		var best_at := native.size() - 1
		var best_point := native[best_at]
		for index in native.size() - 1:
			for part in 4:
				var point := native[index].lerp(native[index + 1], part / 4.0)
				var distance := point.distance_squared_to(land_point)
				if distance < best:
					best = distance
					best_at = index
					best_point = point
		if best > 600.0 * 600.0:
			# Too far from this frame's arc (the hand moved fast): wait for the next prediction.
			kind = 0
			native = arc_points(lob_from, lob_step, ARC_FALLBACK_FRAMES)
		else:
			native.resize(best_at + 1)
			native.append(best_point)
			if kind == 2:
				var along := lob_step + Vector3.DOWN * GRAVITY * best_at
				normal = Vector3(-along.x, 0, -along.z).normalized() if Vector2(along.x, along.z).length() > 1.0 else Vector3.UP
	else:
		kind = 0
		native = arc_points(lob_from, lob_step, ARC_FALLBACK_FRAMES)
	var points := PackedVector3Array()
	for point in native: points.append(point * NATIVE_TO_GODOT)
	return [points, kind, _native(normal)]

func _draw_arc(now: float, tint: Variant = null) -> void:
	_ensure_arc()
	var path := _arc_path()
	var points: PackedVector3Array = path[0]
	var kind: int = path[1]
	var color: Color = tint if tint is Color else COLORS.get(weapon, Color.WHITE)
	arc_material.albedo_color = color
	arc_material.emission = color
	# Dots evenly spaced along the arc, drifting from the hand towards the landing point.
	var spacing := DOT_SPACING * world_scale
	var offset := fmod(now * DOT_FLOW * world_scale, spacing)
	var skip := 0.06 * world_scale
	var dot := Basis.IDENTITY.scaled(Vector3.ONE * world_scale)
	var transforms: Array[Transform3D] = []
	var walked := 0.0
	var next := offset + skip
	for index in points.size() - 1:
		var a := points[index]
		var b := points[index + 1]
		var length := a.distance_to(b)
		while next <= walked + length and transforms.size() < MAX_DOTS:
			transforms.append(Transform3D(dot, a.lerp(b, (next - walked) / maxf(length, 1e-6))))
			next += spacing
		walked += length
	var multimesh := arc_dots.multimesh
	multimesh.visible_instance_count = transforms.size()
	for index in transforms.size(): multimesh.set_instance_transform(index, transforms[index])
	arc_dots.visible = true
	arc_ring.visible = kind > 0
	if kind > 0:
		var normal: Vector3 = path[2]
		var side := normal.cross(Vector3.FORWARD if absf(normal.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		var pulse := 1.0 + 0.08 * sin(now * 7.0)
		var basis := Basis(side, normal, side.cross(normal)).scaled(Vector3.ONE * pulse)
		arc_ring.global_transform = Transform3D(basis, points[points.size() - 1] + normal * 0.015)

func _hide_arc() -> void:
	if arc_dots != null: arc_dots.visible = false
	if arc_ring != null: arc_ring.visible = false

func _ensure_arc() -> void:
	if arc_dots != null: return
	arc_material = StandardMaterial3D.new()
	arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arc_material.emission_enabled = true
	arc_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	arc_material.albedo_color = Color.WHITE
	var sphere := SphereMesh.new()
	sphere.radius = DOT_RADIUS
	sphere.height = DOT_RADIUS * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	sphere.material = arc_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = sphere
	multimesh.instance_count = MAX_DOTS
	multimesh.visible_instance_count = 0
	arc_dots = MultiMeshInstance3D.new()
	arc_dots.name = "GrenadeArc"
	arc_dots.multimesh = multimesh
	arc_dots.top_level = true
	arc_dots.layers = layer
	arc_dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The dots move every frame: no culling box to keep up to date.
	arc_dots.extra_cull_margin = 16384.0
	add_child(arc_dots)
	arc_dots.global_transform = Transform3D.IDENTITY
	var torus := TorusMesh.new()
	torus.inner_radius = RING_RADIUS * 0.86
	torus.outer_radius = RING_RADIUS
	torus.rings = 32
	torus.ring_segments = 6
	torus.material = arc_material
	arc_ring = MeshInstance3D.new()
	arc_ring.name = "GrenadeLanding"
	arc_ring.mesh = torus
	arc_ring.top_level = true
	arc_ring.layers = layer
	arc_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arc_ring)
	_hide_arc()

func _update_c4(left_free: bool, now: float) -> void:
	var trigger := right.get_float(&"trigger") > 0.6
	if trigger and not right_trigger_was:
		square_until = now + PULSE
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	right_trigger_was = trigger
	_update_remote(left_free, now)

func _update_remote(left_free: bool, now: float) -> void:
	if remote == null: return
	remote.visible = left_free
	if not left_free: return
	var remote_grip := grip_pose("remote")
	if not remote_grip.is_empty() and left_hand != null:
		# vr_grips.json "remote" is in the charge's model frame; the remote node is the Remote
		# part's frame inside it.
		left_hand.hold_fingers_at_rest(VrGrips.fingers(remote_grip, off_side()))
		remote.global_transform = left_hand.rest_global() * VrGrips.hand(remote_grip).affine_inverse() * (parts.remote_at as Transform3D)
	else:
		remote.global_transform = _in_palm(left, left_hand) * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * world_scale), Vector3.ZERO) * (parts.remote_offset as Transform3D)
	var left_trigger := left.get_float(&"trigger") > 0.6
	if left_trigger and not left_trigger_was:
		# One trigger pull fires: the thumb flips the safety cover and presses in the same move.
		remote_cover_open = true
		circle_until = now + PULSE
		left.trigger_haptic_pulse(&"haptic", 0.0, 0.8, 0.08, 0.0)
	left_trigger_was = left_trigger
	var cover: Node3D = parts.get("RemoteCover")
	if cover != null: cover.transform = (parts.cover_rest as Transform3D) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-110.0) if remote_cover_open else 0.0), Vector3.ZERO)
	var button: Node3D = parts.get("RemoteButton")
	if button != null: button.transform = (parts.button_rest as Transform3D).translated(Vector3(0, -0.003 if now < circle_until else 0.0, 0))

func _update_claymore(now: float) -> void:
	var trigger := right.get_float(&"trigger") > 0.6
	if trigger and not right_trigger_was:
		square_until = now + PULSE
		right.trigger_haptic_pulse(&"haptic", 0.0, 0.4, 0.05, 0.0)
	right_trigger_was = trigger
	# The legs stay as modelled (open): turning them about the case's X axis swung one leg of
	# each pair up through the case and the other out in front of it.
	for name in ["LegLeft", "LegRight"]:
		var leg: Node3D = parts.get(name)
		if leg != null and parts.has(name + "_rest"): leg.transform = parts[name + "_rest"]

## Another weapon is drawn before the last charges were fired: their remote is put aside.
func _stash_remote() -> void:
	remote.visible = false
	stashed_remote = {"remote": remote, "parts": parts}
	remote = null
	parts = {}
	remote_only = false

## The hand the kept remote is in, "" for none (or while that hand holds something else).
func remote_side() -> String:
	return off_side() if remote_only and remote != null and remote.visible else ""

## The hand puts the kept remote into the backpack or a hip slot.
func put_remote_away() -> void:
	if not remote_only: return
	_stash_remote()
	remote_put_away = true
	print("MGS_VR C4 remote put away")

## The kept remote is put away, or waits until the drawn weapon is.
func remote_waits() -> bool:
	return not stashed_remote.is_empty()

## The empty hand `side` takes the kept remote again.
func take_remote(side: String) -> void:
	if stashed_remote.is_empty(): return
	set_main("left" if side == "right" else "right")
	# Still drawn in the game for a moment: the remote comes once that weapon is gone.
	remote_put_away = false
	if weapon >= 0 or state == "thrown": return
	_restore_remote()
	remote.visible = true
	print("MGS_VR C4 remote taken by the %s hand" % side)

## Charges are set and no C4 is left, but there is no remote (the last one was set as a gun was
## drawn...): there is always one to fire them.
func _find_lost_remote(now: float) -> void:
	if not charges_set or c4_owned != 0 or weapon >= 0 or remote_only or remote != null or model != null or not stashed_remote.is_empty() or state != "safe":
		no_remote_since = -1.0
		return
	if no_remote_since < 0.0: no_remote_since = now
	if now - no_remote_since <= REMOTE_SETTLE: return
	no_remote_since = -1.0
	weapon = C4_WEAPON
	_build()
	weapon = -1
	if remote == null: return
	_clear(true)
	_keep_remote()

func _keep_remote() -> void:
	remote_only = true
	remote_cover_open = false
	no_charges_since = -1.0
	still_owned_since = -1.0
	c4_was_out = false
	print("MGS_VR C4 remote kept in the hand")

func _restore_remote() -> void:
	_clear()
	remote = stashed_remote.remote
	parts = stashed_remote.parts
	stashed_remote = {}
	remote_only = true
	remote_put_away = false
	remote_cover_open = false
	# A trigger still held from the other weapon does not fire the charges.
	left_trigger_was = left != null and left.get_float(&"trigger") > 0.6

## The kept remote (in the hand or put aside) is only for the last charges, until they are gone:
## it leaves when none is set (fired just before the C4 ran out, blown up with the guard that
## carried it, lost by a continue, or never set: the trigger pulled with nothing in reach), and
## when the C4 was only put away: taking it again brings its own remote.
func _check_kept_remote(now: float) -> void:
	if not remote_only and stashed_remote.is_empty(): return
	if charges_set: no_charges_since = -1.0
	elif no_charges_since < 0.0: no_charges_since = now
	if c4_owned == 0: c4_was_out = true
	if c4_owned != 1 or c4_was_out: still_owned_since = -1.0
	elif still_owned_since < 0.0: still_owned_since = now
	var why := ""
	if no_charges_since >= 0.0 and now - no_charges_since > REMOTE_SETTLE: why = "no charge is set"
	elif still_owned_since >= 0.0 and now - still_owned_since > REMOTE_SETTLE: why = "the C4 was only put away"
	if why.is_empty(): return
	print("MGS_VR C4 remote gone: %s" % why)
	_forget_remote()

## The kept remote goes away for good, in the hand or put aside.
func _forget_remote() -> void:
	if not stashed_remote.is_empty(): (stashed_remote.remote as Node3D).queue_free()
	stashed_remote = {}
	remote_put_away = false
	if remote_only: _end_remote()

## A stage load clears the charges, and with them their remote.
func set_epoch(now_epoch: int) -> void:
	if now_epoch < 0 or now_epoch == epoch: return
	if epoch >= 0:
		_forget_remote()
		square_until = 0.0
	epoch = now_epoch

func _end_remote() -> void:
	remote_only = false
	if remote != null: remote.queue_free()
	remote = null
	parts = {}
	remote_cover_open = false
	weapon = -1

## vr_grips.json entry of the held charge.
func _grips_key() -> String:
	if remote_only: return "ordnance/c4"
	return "ordnance/" + String(MODELS[weapon].file).trim_prefix("vr_") if MODELS.has(weapon) else ""

## How each kind sits in the palm (model frame: Godot, fuze / top along +Y).
func _hold_offset() -> Transform3D:
	match MODELS[weapon].kind:
		GRENADE: return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)), Vector3(0, -0.01, 0))
		C4: return Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(0, -0.02, 0))
		_: return Transform3D(Basis.IDENTITY, Vector3(0, -0.06, 0.0))

func _build() -> void:
	var file: String = MODELS[weapon].file
	var document := GLTFDocument.new()
	var state_gltf := GLTFState.new()
	if document.append_from_file("res://vr_models/weapons/%s.glb" % file, state_gltf) != OK: return
	model = document.generate_scene(state_gltf) as Node3D
	if model == null: return
	var material := _material(file)
	parts = {}
	for node in model.find_children("*", "Node3D", true, false):
		parts[String(node.name)] = node
		if node is MeshInstance3D:
			node.material_override = material
			node.layers = layer
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for name in ["Pin", "RemoteCover", "RemoteButton", "LegLeft", "LegRight"]:
		if parts.has(name): parts[name + "_rest"] = (parts[name] as Node3D).transform
	if parts.has("Pin"): parts["pin_rest"] = parts.Pin_rest
	if parts.has("RemoteCover"): parts["cover_rest"] = parts.RemoteCover_rest
	if parts.has("RemoteButton"): parts["button_rest"] = parts.RemoteButton_rest
	add_child(model)
	# The C4 remote is its own object, carried by the left hand.
	if parts.has("Remote"):
		var remote_node: Node3D = parts.Remote
		var at := remote_node.transform
		# The Remote part in the model frame (its parents included).
		var remote_at := Transform3D.IDENTITY
		var current: Node = remote_node.get_parent()
		while current != null and current != model:
			remote_at = (current as Node3D).transform * remote_at
			current = current.get_parent()
		parts["remote_at"] = remote_at * at
		remote = Node3D.new()
		remote.name = "C4Remote"
		add_child(remote)
		for name in ["Remote", "RemoteButton", "RemoteCover"]:
			var node: Node3D = parts[name]
			var local := at.affine_inverse() * node.transform
			node.get_parent().remove_child(node)
			remote.add_child(node)
			node.transform = local
			parts[name + "_rest"] = local
		parts["cover_rest"] = parts.RemoteCover_rest
		parts["button_rest"] = parts.RemoteButton_rest
		parts["remote_offset"] = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60.0)), Vector3(0, 0, 0))
		remote_cover_open = false
		remote.visible = false

## Static display copy of an ordnance model (backpack thumbnails, holster), remote included.
func display(id: int, view_layer: int) -> Node3D:
	if not MODELS.has(id): return null
	var file: String = MODELS[id].file
	var document := GLTFDocument.new()
	var state_gltf := GLTFState.new()
	if document.append_from_file("res://vr_models/weapons/%s.glb" % file, state_gltf) != OK: return null
	var copy := document.generate_scene(state_gltf) as Node3D
	if copy == null: return null
	var material := _material(file)
	for mesh in copy.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.layers = view_layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return copy

## Display copy of the C4's remote alone (put away without any charge left).
func display_remote(view_layer: int) -> Node3D:
	var copy := display(C4_WEAPON, view_layer)
	if copy == null: return null
	for mesh in copy.find_children("*", "MeshInstance3D", true, false):
		if not String(mesh.name).begins_with("Remote"): mesh.free()
	return copy

func _clear(keep_remote := false) -> void:
	pin_lit = []
	if model != null: model.queue_free()
	model = null
	lob_aimed = false
	_hide_arc()
	# The last C4 set: only the remote stays (its parts live under it).
	if keep_remote: return
	if remote != null: remote.queue_free()
	remote = null
	parts = {}
	remote_cover_open = false
	lob_aimed = false
	_hide_arc()

## Loose parts (pin, spoon) fall away, tumbling about `spin` (local axis * rad/s), and disappear.
func _fly(node: Node3D, velocity: Vector3, spin := Vector3.RIGHT * 12.0, life := 2.0) -> void:
	var at := node.global_transform
	if node.get_parent() != self:
		node.get_parent().remove_child(node)
		add_child(node)
	node.global_transform = at
	flying.append({"node": node, "velocity": velocity, "spin": spin, "life": life})

func _update_flying(delta: float) -> void:
	for item in flying.duplicate():
		item.velocity += Vector3.DOWN * 9.8 * world_scale * delta
		(item.node as Node3D).global_position += item.velocity * delta
		var spin: Vector3 = item.spin
		if spin.length_squared() > 1e-8: (item.node as Node3D).rotate_object_local(spin.normalized(), spin.length() * delta)
		item.life -= delta
		if item.life <= 0.0:
			(item.node as Node3D).queue_free()
			flying.erase(item)

func _marker_world(name: String) -> Vector3:
	var node: Node3D = parts.get(name)
	return node.global_position if node != null else Vector3.INF

func _palm(controller: XRController3D, glove: Node3D) -> Vector3:
	var palm: Vector3 = glove.palm_in_controller if glove != null else Vector3.ZERO
	return controller.global_transform * (palm * world_scale)

## The hand's touch ball centre (grip editor "hand_collider", else the palm), global.
func _touch(controller: XRController3D, glove: Node3D) -> Vector3:
	var palm: Vector3 = glove.palm_in_controller if glove != null else Vector3.ZERO
	# `left` is the free hand (off_side), `right` the one that holds the charge.
	var side := off_side() if controller == left else main_side
	return controller.global_transform * (VrGrips.hand_touch(side, palm) * world_scale)

func _in_palm(controller: XRController3D, glove: Node3D) -> Transform3D:
	return Transform3D(controller.global_transform.basis, _palm(controller, glove))

func _material(file: String) -> StandardMaterial3D:
	if _materials.has(file): return _materials[file]
	var material := StandardMaterial3D.new()
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.albedo_texture = _texture("res://vr_models/weapons/%s_albedo.png" % file)
	material.roughness_texture = _texture("res://vr_models/weapons/%s_roughness.png" % file)
	material.roughness = 1.0
	material.metallic_texture = _texture("res://vr_models/weapons/%s_metallic.png" % file)
	material.metallic = 1.0
	_materials[file] = material
	return material

static func _texture(path: String) -> Texture2D:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null: return null
	return ImageTexture.create_from_image(image)
