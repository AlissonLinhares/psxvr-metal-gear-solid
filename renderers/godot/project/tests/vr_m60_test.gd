extends SceneTree
## VR M60 (vr_guns.gd M60, include/mgs_vr_m60.h): its model and placeholder, the hands (it is
## never the game's weapon, always the VR-fed second gun, alone or beside every other weapon,
## both hands, both release orders), endless full-auto fire with no magazine, the reply that
## names it to the game and the rounds it reports, the lasting unlock of the M60T1 box, the big
## flash, and the escape jeep's mounted gun and pillar taken out of the models.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrJeepGun = preload("res://vr_jeep_gun.gd")
const WEAPON := 1
const M60 := 11
## Native code of the M60 in the reply (mgs_vr_m60.h MGS_VR_M60) + 1 for "named".
const NATIVE_M60 := 11
const OTHERS := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
const FAR := Vector3(INF, INF, INF)
const CONTENT := "res://../../../.local/godot-content"

var failures := 0
var checks := 0
var trackers := {}

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_m60_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_m60_test"
	right.tracker = &"right_m60_test"
	left.position = Vector3(-0.3, 1.2, -0.4)
	right.position = Vector3(0.3, 1.2, -0.4)
	_model()
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	_owned(inventory)
	_hands(inventory)
	_endless_fire(origin, head, left, right)
	_rig_handshake(origin, head, left, right, inventory)
	_fire_cycle(origin, head, left, right)
	_belt_parts(origin, head, left, right)
	_jeep_ride(origin, head, left, right, inventory)
	_support_hand(origin, head, left, right, inventory)
	_chest(inventory, left, right)
	_unlock()
	_all_weapons(inventory)
	_flash(origin)
	_jeep_gun()
	for side in trackers: XRServer.remove_tracker(trackers[side])
	print("MGS_VR_M60_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

func _press(side: String, grip: float, trigger: float) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", grip)
	(trackers[side] as XRControllerTracker).set_input("trigger", trigger)

func _reset(inventory) -> void:
	for side in ["left", "right"]:
		var hand: Dictionary = inventory.hands[side]
		for key in hand.keys():
			if not (key in ["grip", "trigger", "position", "velocity", "zone"]): hand.erase(key)
		hand.state = "empty"
		hand.grip = false
		hand.trigger = false
	inventory.main_side = ""
	inventory.native_weapon = -1
	inventory.native_item = -1
	inventory.pending_unequip = -1
	inventory.keep_weapon = Callable()
	inventory.holster = [{}, {}]
	inventory.stance = 0
	inventory.underwater = false
	inventory.take_requests()

## The model: the real one when installed, else the placeholder; same behaviour either way.
func _model() -> void:
	check(VrGuns.M60 == M60 and VrGuns.has_model(M60) and VrGuns.to_native(M60) == NATIVE_M60, "M60 id / native code")
	check(VrGuns.from_native(NATIVE_M60, false) == M60, "Native code 11 is not the M60")
	for installed in [true, false]:
		VrGuns._m60_installed = installed
		var settings := VrGuns.config(M60)
		check(settings.file == (VrGuns.M60_FILE if installed else "res://vr_models/weapons/vr_gun_psg1.glb"), "M60 file (installed %s)" % installed)
		check(bool(settings.get("endless", false)) and float(settings.get("auto_interval", 0.0)) > 0.0, "M60 is not endless full auto")
		check(float(settings.get("flash", 1.0)) >= 2.0, "M60 flash is not exaggerated")
		check(settings.grips == "weapon/m60" and not settings.has("slide") and not settings.has("calibre"), "M60 grips / no slide / no magazine rounds")
		var guns = VrGuns.new()
		var parts: Dictionary = guns.build(M60, 1)
		check(not parts.is_empty(), "M60 model did not build (installed %s)" % installed)
		if parts.is_empty(): continue
		if installed:
			var players: Array = (parts.model as Node).find_children("*", "AnimationPlayer", true, false)
			check(not players.is_empty() and (players[0] as AnimationPlayer).has_animation(&"fire_cycle"), "M60 model has no fire_cycle animation")
			for part in ["Trigger", "Bolt"]:
				check((parts.model as Node).find_child(part, true, false) != null, "M60 model has no %s" % part)
			# The model's muzzle empty and the configured muzzle agree.
			var muzzle := (parts.model as Node).find_child("Muzzle", true, false) as Node3D
			check(muzzle != null and muzzle.position.distance_to(settings.muzzle) < 0.002, "M60 muzzle differs from the model's")
		else:
			# The placeholder PSG1 shows no scope.
			var scope := (parts.model as Node).find_child("Scope", true, false) as Node3D
			check(scope == null or not scope.visible, "Placeholder shows the PSG1 scope")
		(parts.model as Node).free()
	VrGuns._m60_installed = null
	# The grip editor lists it (vr_grips.json), with main grip, trigger and support poses.
	var grip: Dictionary = VrGrips.grip("weapon/m60")
	check(not grip.is_empty() and grip.get("label") == "M60" and grip.get("model") == "vr_models/weapons/vr_gun_m60.glb", "vr_grips.json has no M60 entry")
	for pose in ["primary", "trigger", "secondary"]:
		check((grip.get("poses", {}) as Dictionary).has(pose), "M60 grip has no %s pose" % pose)
	check(not (grip.get("poses", {}) as Dictionary).has("magazine") and not (grip.get("poses", {}) as Dictionary).has("slide"), "M60 grip has reload poses")

## Regression (Alisson 2026-12-14: "with the M60 early you can shoot the barrels and skip the
## scene"): never in the backpack, whatever the game says; it hangs on the chest on the jeep.
func _owned(inventory) -> void:
	for available in [false, true, false]:
		VrGuns.m60_available = available
		var has := false
		for entry in inventory._owned():
			if int(entry.side) == WEAPON and int(entry.id) == M60: has = true
		check(not has, "M60 in the backpack (available %s)" % available)
	check(inventory._name(WEAPON, M60) == "M60", "M60 name")

## On the jeep the M60 hangs on the chest and grip there takes it; let go it goes back there
## (never to a hip slot); off the jeep it leaves the hand, the chest and the slots.
## Alisson 2026-12-19: "Libere a mp5 tb". With all weapons the game sends VERY_EASY | BOTH_RIFLES
## on any level (mgs_godot_vr.c MgsBothRiflesOffered): the MP5 SD beside the FA-MAS. The M60
## stays the jeep's ("A M60 fica no peito"): all weapons sends no M60 flag (mgs_vr_m60_test).
func _all_weapons(inventory) -> void:
	var VrRig = load("res://vr_rig.gd")
	check(not VrRig.m60_available(VrRig.m60_seen(VrRig.VIEW_GAMEPLAY | VrRig.VIEW_VERY_EASY | VrRig.VIEW_BOTH_RIFLES, -INF, 5.0), 5.0), "All weapons flags made the M60 available")
	_reset(inventory)
	# The rifles: the FA-MAS slot is the MP5 SD, the FA-MAS its own gun beside it.
	var rifles: int = VrRig.VIEW_VERY_EASY | VrRig.VIEW_BOTH_RIFLES
	VrGuns.very_easy = (rifles & VrRig.VIEW_VERY_EASY) != 0
	VrGuns.both_rifles = (rifles & VrRig.VIEW_BOTH_RIFLES) != 0
	check(VrGuns.config(1).file.ends_with("mp5sd.glb") and VrGuns.config(VrGuns.FAMAS).file.ends_with("famas.glb"), "All weapons: MP5 SD / FA-MAS models mixed up")
	check(VrGuns.from_native(1, false) == 1 and VrGuns.from_native(1, true) == VrGuns.FAMAS, "All weapons: native rifle pick not followed")
	check(VrGuns.to_native(VrGuns.FAMAS) == (1 | VrGuns.FAMAS_REQUEST) and VrGuns.to_native(1) == 1, "All weapons: rifle request wrong")
	VrGuns.very_easy = false
	VrGuns.both_rifles = false
	# Without all weapons on NORMAL: the FA-MAS slot is the FA-MAS, nothing else.
	check(VrGuns.config(1).file.ends_with("famas.glb"), "Without all weapons the FA-MAS slot is not the FA-MAS")

func _chest(inventory, left: XRController3D, right: XRController3D) -> void:
	var controllers := {"left": left, "right": right}
	for side in ["right", "left"]:
		var other := "left" if side == "right" else "right"
		_reset(inventory)
		var controller: XRController3D = controllers[side]
		var chest: Vector3 = inventory._body_point(inventory.CHEST_SPOT)
		# Not on the jeep: nothing on the chest, grip there takes no M60.
		VrGuns.m60_available = false
		inventory._place_static(10.0)
		check(not inventory.m60_on_chest() and (inventory.m60_chest_view == null or not inventory.m60_chest_view.visible), "M60 on the chest off the jeep (%s)" % side)
		_put(inventory, controller, side, chest)
		_press(side, 0.0, 0.0)
		_frame(inventory, side, 10.0)
		_press(side, 1.0, 0.0)
		_frame(inventory, side, 10.1)
		check(not inventory._holds_m60(side), "Grip at the chest took an M60 off the jeep (%s)" % side)
		_reset(inventory)
		# On the jeep: shown on the chest, in front of the body.
		VrGuns.m60_available = true
		inventory._place_static(11.0)
		check(inventory.m60_on_chest() and inventory.m60_chest_view != null and inventory.m60_chest_view.visible, "M60 not on the chest on the jeep (%s)" % side)
		var hung: Vector3 = inventory.m60_chest_frame().origin
		check(hung.distance_to(inventory._body_point(inventory.M60_CHEST_SPOT)) < 0.001 and inventory._at_chest(hung), "M60 not at the chest (%s): %s" % [side, hung])
		# Grip at the chest takes it.
		_put(inventory, controller, side, chest)
		_press(side, 0.0, 0.0)
		_frame(inventory, side, 11.0)
		_press(side, 1.0, 0.0)
		_frame(inventory, side, 11.1)
		check(inventory._holds_m60(side) and inventory.second_weapon() == M60, "Grip at the chest did not take the M60 (%s)" % side)
		check(inventory.take_requests().weapon == inventory.KEEP, "Taking the M60 off the chest asked the game (%s)" % side)
		inventory._place_static(11.2)
		check(not inventory.m60_on_chest() and not inventory.m60_chest_view.visible, "M60 on the chest while held (%s)" % side)
		# The other hand grips the chest: nothing more there.
		check(not inventory._can_hold(other, WEAPON, M60), "A second M60 (%s)" % side)
		# Let go beside a free hip slot: back to the chest, not into the slot.
		_press(side, 0.0, 0.0)
		inventory._release(side, inventory._hip(1 if side == "right" else 0))
		check(inventory._slot_of(WEAPON, M60) < 0 and inventory.m60_on_chest(), "Let go, the M60 went to a slot (%s)" % side)
		inventory._release(side, FAR)
		check(inventory._slot_of(WEAPON, M60) < 0, "Let go in the air, the M60 went to a slot (%s)" % side)
		# Off the jeep: out of the hand and off the chest.
		inventory._hold(side, WEAPON, M60, "chest")
		inventory.holster = [{"side": WEAPON, "id": M60}, {}]
		VrGuns.m60_available = false
		inventory._drop_m60()
		check(not inventory._holds_m60(side) and inventory.hands[side].state == "empty", "M60 kept in the hand off the jeep (%s)" % side)
		check(inventory._slot_of(WEAPON, M60) < 0, "M60 kept in a slot off the jeep (%s)" % side)
		inventory._place_static(12.0)
		check(not inventory.m60_chest_view.visible, "M60 on the chest off the jeep (%s)" % side)
	_press("left", 0.0, 0.0)
	_press("right", 0.0, 0.0)
	_reset(inventory)

## Moves the controller so the hand's touch point is at `target` (origin-local).
func _put(inventory, controller: XRController3D, side: String, target: Vector3) -> void:
	controller.position = Vector3.ZERO
	controller.position = target - inventory._hand_position(side)

func _frame(inventory, side: String, now: float) -> void:
	inventory._update_hand(side, now, 1.0 / 90.0, "", func(_s): return false)

## Every other weapon in the other hand, the M60 taken first or second, each hand, both release orders.
func _hands(inventory) -> void:
	var cases := 0
	for side in ["right", "left"]:
		var other := "left" if side == "right" else "right"
		# Alone: never asked of the game, fired as the second gun.
		_reset(inventory)
		inventory._hold(side, WEAPON, M60, "hip")
		check(inventory.take_requests().weapon == inventory.KEEP, "M60 alone (%s) was asked of the game" % side)
		check(inventory.weapon_hand() == "" and not inventory.holding_weapon(), "M60 alone (%s) is the main weapon" % side)
		check(inventory.second_hand() == side and inventory.second_weapon() == M60, "M60 alone (%s) is not fed by VR" % side)
		inventory._release(side, FAR)
		check(inventory.take_requests().weapon == inventory.KEEP, "Letting go of the M60 (%s) changed the game's weapon" % side)
		for id in OTHERS:
			for m60_first in [true, false]:
				for release_m60_first in [true, false]:
					_reset(inventory)
					var label := "%s %d M60-first %s release-M60-first %s" % [side, id, m60_first, release_m60_first]
					if m60_first:
						inventory._hold(side, WEAPON, M60, "hip")
						check(inventory.take_requests().weapon == inventory.KEEP, label + ": M60 asked")
						check(inventory._can_hold(other, WEAPON, id), label + ": cannot pair")
						inventory._hold(other, WEAPON, id, "hip")
					else:
						inventory._hold(other, WEAPON, id, "hip")
						check(inventory.take_requests().weapon == id, label + ": weapon not drawn")
						inventory.native_weapon = id
						check(inventory._can_hold(side, WEAPON, M60), label + ": cannot pair")
						inventory._hold(side, WEAPON, M60, "hip")
					var asked: int = inventory.take_requests().weapon
					check(asked == (id if m60_first else inventory.KEEP), label + ": asked %d" % asked)
					check(asked != M60 and asked != NATIVE_M60, label + ": the M60 was asked of the game")
					inventory.native_weapon = id
					check(inventory.weapon_hand() == other and inventory.native_hand() == other, label + ": main hand %s" % inventory.weapon_hand())
					check(inventory.second_hand() == side and inventory.second_weapon() == M60, label + ": second %s/%d" % [inventory.second_hand(), inventory.second_weapon()])
					if release_m60_first:
						inventory._release(side, FAR)
						check(inventory.take_requests().weapon == inventory.KEEP, label + ": letting go of the M60 changed the game's weapon")
						check(inventory.weapon_hand() == other and inventory.second_hand() == "", label + ": main lost")
						inventory._release(other, FAR)
						check(inventory.take_requests().weapon == -1, label + ": the main one was not put away")
					else:
						inventory._release(other, FAR)
						var put: int = inventory.take_requests().weapon
						check(put == -1, label + ": letting go of the main one asked %d (not put away)" % put)
						inventory.native_weapon = -1
						check(inventory.weapon_hand() == "" and inventory.second_hand() == side and inventory.second_weapon() == M60, label + ": the M60 stopped firing")
						inventory._release(side, FAR)
						check(inventory.take_requests().weapon == inventory.KEEP, label + ": the M60 let go asked the game")
					cases += 1
		# Never two M60s.
		_reset(inventory)
		inventory._hold(side, WEAPON, M60, "hip")
		check(not inventory._can_hold(other, WEAPON, M60), "Two M60s (%s)" % side)
		# Under water: not even the M60.
		_reset(inventory)
		inventory.underwater = true
		check(not inventory._can_hold(side, WEAPON, M60), "M60 under water (%s)" % side)
	check(cases == 2 * OTHERS.size() * 4, "Hand cases: %d" % cases)
	_reset(inventory)

## Endless full auto: about ten rounds a second for as long as the trigger is held, the total
## never drops, no magazine, no pouch, B does nothing, every hand.
func _endless_fire(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	for installed in [true, false]:
		VrGuns._m60_installed = installed
		var gun = load("res://vr_firearm.gd").new()
		origin.add_child(gun)
		gun.setup(1, head, left, right, null, null, false)
		gun.set_second(M60, 999, 1)
		gun._build_gun()
		check(gun.chambered and gun.seated == null and gun.pouch == null, "M60 has a magazine or pouch (installed %s)" % installed)
		check(gun._desired() == 1, "M60 is not ready to fire")
		var shots := 0
		var now := 10.0
		gun.trigger_pull = 0.0
		for frame in 180:
			var before: float = gun.trigger_pull
			gun.trigger_pull = 1.0 if frame < 120 else 0.0
			gun._fire_self(before, now)
			shots += gun.take_shots(8)
			now += 1.0 / 60.0
		# 2 s held at 0.1 s a round: 20 rounds (+1 for the first pull), none after letting go.
		check(shots >= 19 and shots <= 21, "M60 full auto fired %d rounds in 2 s (installed %s)" % [shots, installed])
		check(gun.ammo == 999 and gun.chambered, "M60 ran down (%d)" % gun.ammo)
		# B drops only a seated magazine (vr_firearm.gd update): the M60 never has one.
		check(gun.seated == null and gun.chambered, "The M60 has something for B to drop")
		# Ten more seconds: still firing, still endless.
		shots = 0
		for frame in 600:
			var before: float = gun.trigger_pull
			gun.trigger_pull = 1.0
			gun._fire_self(before, now)
			shots += gun.take_shots(8)
			now += 1.0 / 60.0
		check(shots >= 99 and shots <= 101 and gun.ammo == 999, "M60 long burst: %d rounds, total %d" % [shots, gun.ammo])
		gun._drop_gun()
		gun.queue_free()
	VrGuns._m60_installed = null

## Cross-layer: the reply names the M60 to the game (code 11 + 1) with its rounds and barrel;
## the second handler draws it without waiting for the game (it never reports M60 rounds).
func _rig_handshake(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D, inventory) -> void:
	var VrWeapon = load("res://vr_firearm.gd")
	var rig = load("res://vr_rig.gd").new()
	Cleanup.put(rig, "inventory", inventory)
	Cleanup.put(rig, "left", left)
	Cleanup.put(rig, "right", right)
	Cleanup.put(rig, "head", head)
	Cleanup.put(rig, "weapon_handler", VrWeapon.new())
	Cleanup.put(rig, "weapon_second", VrWeapon.new())
	Cleanup.put(rig, "ordnance", VrOrdnance.new())
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: origin.add_child(node)
	rig.weapon_handler.setup(1, head, left, right, null, null, false)
	rig.weapon_second.setup(1, head, left, right, null, null, false)
	rig.weapon_second.self_fed = true
	rig.ordnance.setup(1, left, right)
	rig.native_flags = rig.VIEW_GAMEPLAY
	for side in ["right", "left"]:
		for beside in [-1, 0, 9, 2]:
			_reset(inventory)
			rig.sent_second = -1
			rig.second_ammo_for = -1
			rig.weapon_second.set_second(-1, 0, 0)
			var other := "left" if side == "right" else "right"
			if beside >= 0:
				inventory._hold(other, WEAPON, beside, "hip")
				inventory.take_requests()
				inventory.native_weapon = beside
			inventory._hold(side, WEAPON, M60, "hip")
			var label := "%s beside %d" % [side, beside]
			var now := 50.0
			var fired := 0
			var named := 0
			_press(side, 1.0, 0.0)
			for frame in 40:
				if frame == 5: _press(side, 1.0, 1.0)
				if frame == 35: _press(side, 1.0, 0.0)
				var reply := PackedByteArray()
				reply.resize(rig.REPLY_BYTES)
				rig._encode_second(reply)
				if reply.decode_s32(148) == NATIVE_M60 + 1:
					named += 1
					var aim := Vector3(reply.decode_float(156), reply.decode_float(160), reply.decode_float(164))
					check(aim.length_squared() > 0.25, label + ": no barrel sent")
					fired += int(reply.decode_u32(152))
				# The game says nothing about M60 rounds (vr_dual.c knows no such gun): no wait.
				rig.second_ammo = 0
				rig.second_max = 0
				rig._set_weapon_hand()
				rig._update_second(true, now, 1.0 / 30.0, false)
				if frame >= 1: check(rig.weapon_second.weapon == M60, label + ": the M60 was not drawn (%d)" % rig.weapon_second.weapon)
				now += 1.0 / 30.0
			_press(side, 0.0, 0.0)
			check(named == 40, label + ": the M60 was named in %d of 40 replies" % named)
			check(fired >= 9 and fired <= 11, label + ": %d rounds reached the game in 1 s held" % fired)
			check(rig.weapon_second.ammo == rig.M60_ROUNDS, label + ": the M60's rounds ran down")
			check(rig.weapon_handler.weapon != M60, label + ": the main handler drew the M60")
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: node.queue_free()
	Cleanup.free_unready(rig)
	_reset(inventory)

## Only the game's jeep flag makes it available, kept a moment over a cut; nothing lasts (no
## unlock file). The tunnel's half-size scene halves the world scale.
func _unlock() -> void:
	var VrRig = load("res://vr_rig.gd")
	check(VrRig.VIEW_M60 == 1 << 20 and VrRig.VIEW_M60_HALF == 1 << 21, "View flag bits differ from mgs_vr_m60.h")
	var seen := -INF
	check(not VrRig.m60_available(seen, 0.0), "M60 available never seen")
	seen = VrRig.m60_seen(VrRig.VIEW_GAMEPLAY | VrRig.VIEW_BOSS, seen, 1.0)
	check(not VrRig.m60_available(seen, 1.0), "M60 available from other flags")
	seen = VrRig.m60_seen(VrRig.VIEW_M60, seen, 2.0)
	check(VrRig.m60_available(seen, 2.0), "M60 not available with the jeep's flag")
	seen = VrRig.m60_seen(0, seen, 3.0)
	check(VrRig.m60_available(seen, 2.0 + VrRig.M60_GRACE - 0.01), "A cut on the jeep took the M60 away")
	check(not VrRig.m60_available(seen, 2.0 + VrRig.M60_GRACE + 0.01), "The M60 stayed after the jeep")
	var rig_text := FileAccess.get_file_as_string("res://vr_rig.gd")
	check(not rig_text.contains("vr_unlocks") and not rig_text.contains("ConfigFile"), "vr_rig.gd keeps a lasting M60 unlock")
	# Regression (Alisson 2026-12-14: "in the next area the world is small again, I feel like a
	# giant"): the tunnel is built at half size; its gunner halves the world scale, nothing else.
	check(VrRig.scene_scale(0) == 1.0 and VrRig.scene_scale(VrRig.VIEW_M60_HALF) == 1.0, "Half scale without the gunner")
	check(VrRig.scene_scale(VrRig.VIEW_M60 | VrRig.VIEW_M60_GUNNER) == 1.0, "Garage jeep not full size")
	check(VrRig.scene_scale(VrRig.VIEW_M60 | VrRig.VIEW_M60_GUNNER | VrRig.VIEW_M60_HALF) == 0.5, "Tunnel not half size")
	var rig = VrRig.new()
	var origin := XROrigin3D.new()
	var head := XRCamera3D.new()
	origin.add_child(head)
	Cleanup.put(rig, "origin", origin)
	Cleanup.put(rig, "head", head)
	rig.standing_height = 1420.0
	var scales := {}
	for half in [false, true, false]:
		rig.scene_scale_now = VrRig.scene_scale(VrRig.VIEW_M60_GUNNER | (VrRig.VIEW_M60_HALF if half else 0))
		rig.scale_pending = false
		rig._apply_recenter(true)
		scales[half] = origin.world_scale
	check(absf(float(scales[true]) - float(scales[false]) * 0.5) < 0.001 and absf(float(scales[false]) - 1.42 / 1.70) < 0.001,
		"World scale in the tunnel %.3f, garage %.3f" % [scales[true], scales[false]])
	# Regression (Alisson 2026-12-14: "in the tunnel I am below the jeep"): the player's real
	# eye height, at that world scale, lands on Snake's eye in both scenes.
	for half in [false, true]:
		var scale_of_scene: float = 0.5 if half else 1.0
		var snake_eye: float = 3000.0 + 1420.0 * scale_of_scene # jeep bed at 3000, Snake's eye above it
		var ground: float = VrRig.eye_ground(snake_eye, 1420.0, scale_of_scene)
		var real_eye: float = 1.70 * float(scales[half]) * 1000.0 # the player's eye in native units
		check(absf(ground + real_eye - snake_eye) < 2.0, "Eye %s: the head at %.0f, Snake's eye at %.0f" % ["tunnel" if half else "garage", ground + real_eye, snake_eye])
		check(ground >= 3000.0 - 1.0, "The floor under the jeep bed (%s): %.0f" % ["tunnel" if half else "garage", ground])
	Cleanup.free_unready(rig) # its origin and head too

## The M60's flame (strength 3) is far bigger than a normal one, and a normal one is unchanged.
func _flash(origin: XROrigin3D) -> void:
	var effects = load("res://vr_effects.gd").new()
	origin.add_child(effects)
	effects.setup(1)
	var sizes := {}
	for strength in [1.0, 3.0]:
		for particle in effects.particles.duplicate(): effects._drop(particle)
		seed(7)
		effects.flash(Transform3D.IDENTITY, 1.0, strength)
		var longest := 0.0
		for particle in effects.particles:
			if particle.get("fixed", false):
				longest = maxf(longest, (particle.node as Node3D).global_transform.basis.z.length())
		sizes[strength] = longest
	check(float(sizes[1.0]) > 0.1 and float(sizes[1.0]) < 0.3, "Normal flame size changed: %f" % float(sizes[1.0]))
	check(float(sizes[3.0]) > 2.5 * float(sizes[1.0]), "M60 flame not bigger: %f vs %f" % [float(sizes[3.0]), float(sizes[1.0])])
	effects.queue_free()

## The escape jeep: its mounted gun and the pillar go, nothing else of the jeep.
func _jeep_gun() -> void:
	check(VrJeepGun.applies("mgs/integral-j/disc2/stage/s19a/26c7.k") and VrJeepGun.applies("mgs/integral-j/disc2/stage/s19br/3fa9.k"), "Jeep models not edited")
	check(not VrJeepGun.applies("mgs/integral-j/disc2/stage/s18a/26c7.k") and not VrJeepGun.applies("mgs/integral-j/disc2/stage/s19a/26d9.k"), "Other models edited")
	check(VrJeepGun.removes("x/x/x/x/s19a/26c7.k", AABB(Vector3(-0.042, -1.435, 0.881), Vector3(0.086, 0.935, 0.087))), "Pillar not removed")
	check(not VrJeepGun.removes("x/x/x/x/s19a/26c7.k", AABB(Vector3(-0.7, -1.0, -1.4), Vector3(1.4, 0.6, 3.0))), "Jeep body removed")
	check(VrJeepGun.removes("x/x/x/x/s19b/3fa9.k", AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))), "Mounted gun kept")
	# On the real prepared models, when this machine has them (the player's own disc).
	for stage in ["s19a", "s19b"]:
		for file in ["26c7.k", "3fa9.k"]:
			var path := ProjectSettings.globalize_path("res://").path_join("../../../.local/godot-content-disc2/%s/%s.gltf" % [stage, file]).simplify_path()
			if not FileAccess.file_exists(path):
				path = ProjectSettings.globalize_path("res://").path_join("../../../.local/godot-content/%s/%s.gltf" % [stage, file]).simplify_path()
			if not FileAccess.file_exists(path):
				print("vr_m60_test: no prepared %s/%s, real-model check skipped" % [stage, file])
				continue
			var document := GLTFDocument.new()
			var state := GLTFState.new()
			if document.append_from_file(path, state) != OK:
				check(false, "Cannot read " + path)
				continue
			var model := document.generate_scene(state) as Node3D
			var before := _surfaces(model)
			var identity := "mgs/integral-j/disc2/stage/%s/%s" % [stage, file]
			var collapsed := VrJeepGun.strip(identity, model)
			var after := _surfaces(model)
			check(after.size() == before.size(), "%s: surface count changed" % identity)
			var gone := 0
			for index in after.size():
				var was: AABB = before[index]
				var now: AABB = after[index]
				if now.size.length() < 1e-6 and was.size.length() > 1e-6: gone += 1
				elif now.size.length() > 1e-6: check(now.is_equal_approx(was), "%s: surface %d moved" % [identity, index])
			if file == "26c7.k":
				check(collapsed == 2 and gone == 2, "%s: pillar surfaces %d/%d (want 2)" % [identity, collapsed, gone])
			else:
				check(collapsed == before.size() and gone == before.size(), "%s: gun surfaces %d of %d" % [identity, collapsed, before.size()])
			# Again on the result: nothing else of the jeep goes.
			VrJeepGun.strip(identity, model)
			check(_surfaces(model) == after, "%s: a second strip took more" % identity)
			model.free()

static func _surfaces(model: Node3D) -> Array:
	var boxes: Array = []
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		if mesh == null: continue
		for surface in mesh.get_surface_count():
			var points: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var box := AABB(points[0], Vector3.ZERO)
			for point in points: box = box.expand(point)
			boxes.append(box)
	return boxes

## Regression (Alisson 2026-12-13: "the M60's ammo animation sticks in a loop when it fires"):
## the model's cycle came looping, so the belt kept feeding after the trigger was let go. One
## cycle per shot, from its start; still once the last one is done.
func _fire_cycle(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	VrGuns._m60_installed = true
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right, null, null, false)
	gun.set_second(M60, 999, 1)
	gun._build_gun()
	var player: AnimationPlayer = gun._anim_player()
	check(player != null and player.has_animation(&"fire_cycle"), "M60 has no fire_cycle player")
	if player != null:
		gun._play_fire_anim()
		check(player.is_playing() and player.current_animation == "fire_cycle" and player.current_animation_position < 0.01, "A shot did not start the cycle")
		check(player.get_animation(&"fire_cycle").loop_mode == Animation.LOOP_NONE, "The fire cycle still loops")
		var length := player.get_animation(&"fire_cycle").length
		# A burst: each shot restarts it from its start.
		for shot in 5:
			player.advance(length * 0.9)
			gun._play_fire_anim()
			check(player.is_playing() and player.current_animation_position < 0.01, "Shot %d did not restart the cycle" % shot)
		# Let go: the cycle ends and stays still.
		player.advance(length * 1.5)
		check(not player.is_playing(), "The belt kept cycling after the last shot")
		var link := (player.get_parent() as Node).find_child("Belt_Link_00", true, false) as Node3D
		if link != null:
			var at := link.position
			player.advance(1.0)
			check(link.position.is_equal_approx(at), "The belt moved with the trigger let go")
	gun._drop_gun()
	gun.queue_free()
	VrGuns._m60_installed = null

## Moves the controller so the firearm's off hand palm is at `target` (world).
func _palm_to(gun, controller: XRController3D, target: Vector3) -> void:
	for step in 3:
		controller.global_position += target - gun._left_palm()

## Regression (Alisson 2026-12-13: "the hand does not take the M60's handguard"): the second
## gun's other hand was always busy (it holds the main gun in dual wield), so the free hand of
## the M60 held alone never took its support. Alone, either hand: the free hand at the
## handguard claims it and supports it; with a gun in the other hand that hand stays busy.
func _support_hand(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D, inventory) -> void:
	var VrWeapon = load("res://vr_firearm.gd")
	var rig = load("res://vr_rig.gd").new()
	Cleanup.put(rig, "inventory", inventory)
	Cleanup.put(rig, "left", left)
	Cleanup.put(rig, "right", right)
	Cleanup.put(rig, "head", head)
	Cleanup.put(rig, "weapon_handler", VrWeapon.new())
	Cleanup.put(rig, "weapon_second", VrWeapon.new())
	Cleanup.put(rig, "ordnance", VrOrdnance.new())
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: origin.add_child(node)
	rig.weapon_handler.setup(1, head, left, right, null, null, false)
	rig.weapon_second.setup(1, head, left, right, null, null, false)
	rig.weapon_second.self_fed = true
	rig.ordnance.setup(1, left, right)
	rig.native_flags = rig.VIEW_GAMEPLAY
	for side in ["right", "left"]:
		for beside in [-1, 0, 9]:
			_reset(inventory)
			rig.sent_second = -1
			rig.second_ammo_for = -1
			rig.weapon_second.set_second(-1, 0, 0)
			var other := "left" if side == "right" else "right"
			var other_controller: XRController3D = left if other == "left" else right
			left.position = Vector3(-0.3, 1.2, -0.4)
			right.position = Vector3(0.3, 1.2, -0.4)
			if beside >= 0:
				inventory._hold(other, WEAPON, beside, "hip")
				inventory.take_requests()
				inventory.native_weapon = beside
			inventory._hold(side, WEAPON, M60, "hip")
			_press(side, 1.0, 0.0)
			_press(other, 0.0, 0.0)
			var label := "M60 in the %s hand, %s" % [side, "the other hand free" if beside < 0 else "a gun (%d) in the other" % beside]
			var now := 70.0
			for frame in 3:
				rig._set_weapon_hand()
				rig._update_second(true, now, 1.0 / 90.0, false)
				now += 1.0 / 90.0
			var gun = rig.weapon_second
			check(gun.weapon == M60 and gun.held and gun.gun != null and gun.main_side == side, label + ": not drawn")
			if gun.gun == null: continue
			check(gun.off_busy == (beside >= 0), label + ": other hand busy %s" % gun.off_busy)
			# The free hand at the support point, then the grip pressed.
			var support: Vector3 = (gun.gun as Node3D).global_transform * (gun.settings.support * gun.world_scale)
			_palm_to(gun, other_controller, support)
			check(gun.claims(other) == (beside < 0), label + ": the handguard claimed %s" % gun.claims(other))
			_press(other, 1.0, 0.0)
			for frame in 3:
				rig._set_weapon_hand()
				rig._update_second(true, now, 1.0 / 90.0, false)
				now += 1.0 / 90.0
			check(gun.support == (beside < 0), label + ": support %s" % gun.support)
			# The watch: the M60's endless belt, with one hand or two on it.
			var shown: Array = rig._guns_in_hands()
			check(shown.size() == 1 and shown[0].endless and shown[0].side == side, label + ": on the watch as %s" % [shown])
			# Let go of the handguard.
			_press(other, 0.0, 0.0)
			rig._update_second(true, now, 1.0 / 90.0, false)
			check(not gun.support, label + ": still supported after letting go")
			check(rig._guns_in_hands().size() == 1, label + ": off the watch with one hand on it")
			_press(side, 0.0, 0.0)
	for node in [rig.weapon_handler, rig.weapon_second, rig.ordnance]: node.queue_free()
	Cleanup.free_unready(rig)
	_reset(inventory)

## One drive: the jeep carries Snake's eye forward 4 cm a native frame (about 2.6 m/s) for a
## second while the player stands 40 cm off the tracking centre (looking round, aiming). The
## game does not move a gunner under the head (a room-scale jump is ignored). Returns how far
## the view fell behind the jeep.
func _drive(rig, gunner: bool) -> float:
	rig.native_flags = rig.VIEW_GAMEPLAY | (rig.VIEW_M60_GUNNER if gunner else 0)
	rig.have_eye = false
	rig.center = Vector3.ZERO
	rig.body_shift = Vector3.ZERO
	rig.jump_wait_until = 0.0
	rig.jump_sent = false
	rig.jump_blocked = false
	rig.still_since = Time.get_ticks_usec() / 1000000.0
	var basis: Basis = rig.flip * Basis(Vector3.UP, rig.turn_yaw)
	var head_offset := Vector3(0.4, 0, 0)
	var eye := Vector3(1, 1.6, 2)
	var start_view: Vector3 = Vector3.ZERO
	for frame in 90:
		eye += Vector3(0, 0, -0.04)
		rig._push_eye(eye)
		var now := Time.get_ticks_usec() / 1000000.0
		rig._update_follow(true, basis, rig._smoothed_eye(now), head_offset)
		if rig.body_shift != Vector3.ZERO:
			# Sent (vr_rig.gd reply); the gunner is not moved by it.
			rig.jump_wait_until = now + rig.FOLLOW_LAND_TIMEOUT
			rig.jump_sent = true
			rig.jump_sent_at = now
			rig.body_shift = Vector3.ZERO
		# Where the player's head is in the world: on the anchor, off the tracking centre.
		var view: Vector3 = rig.eye_current - basis * rig.center + basis * head_offset
		if frame == 0: start_view = view - eye
		OS.delay_msec(11)
	var lag: Vector3 = (rig.eye_current - basis * rig.center + basis * head_offset) - eye - start_view
	return Vector2(lag.x, lag.z).length()

## Regression (Alisson 2026-12-14: "when the jeep moves the character stays behind on the
## ground"): room-scale follow sent Snake jumps under the head, and while one was pending the
## jeep's motion was taken out of the view, so the view stayed while the jeep drove on. Manning
## the jeep: no jumps, the view rides with the jeep, the jeep's eye sets the height (not the
## road under it), and its turns turn the view; anywhere else room-scale works as before.
func _jeep_ride(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D, inventory) -> void:
	var VrWeapon = load("res://vr_firearm.gd")
	var rig = load("res://vr_rig.gd").new()
	Cleanup.put(rig, "inventory", inventory)
	Cleanup.put(rig, "left", left)
	Cleanup.put(rig, "right", right)
	Cleanup.put(rig, "head", head)
	_reset(inventory)
	check(rig.VIEW_M60_GUNNER == 1 << 22, "Gunner flag bit differs from mgs_vr_m60.h")
	var gunner_lag: float = _drive(rig, true)
	check(gunner_lag < 0.05, "Manning the jeep: the view fell %.2f m behind it" % gunner_lag)
	var walking_lag: float = _drive(rig, false)
	# On foot too: no jump is asked for while the game moves Snake (vr_room_follow_test.gd).
	check(walking_lag < 0.05, "On foot the view fell %.2f m behind a Snake moved by the game" % walking_lag)
	# The jeep's turns turn the view (short way round), nothing else does.
	check(is_equal_approx(rig.ride_step(NAN, 1.0), 0.0) and is_equal_approx(rig.ride_step(0.2, 0.5), 0.3), "ride_step")
	check(is_equal_approx(rig.ride_step(PI - 0.1, -PI + 0.1), 0.2), "ride_step does not wrap")
	rig.native_flags = rig.VIEW_GAMEPLAY | rig.VIEW_M60_GUNNER
	rig.needs_recenter = false
	rig.turn_yaw = 0.0
	rig.ride_yaw = NAN
	for degrees in [0, 10, 25, 25, 60, -30]:
		var radians := deg_to_rad(float(degrees))
		# Native facing (x, z): the jeep's heading.
		rig.facing = (rig.flip * Vector3(-sin(radians), 0, -cos(radians))).normalized()
		rig._ride_turn(true)
	check(absf(rig.turn_yaw - deg_to_rad(-30.0)) < 0.001, "The view did not turn with the jeep: %f" % rad_to_deg(rig.turn_yaw))
	rig.native_flags = rig.VIEW_GAMEPLAY
	var before: float = rig.turn_yaw
	rig.facing = (rig.flip * Vector3(-1, 0, 0)).normalized()
	rig._ride_turn(true)
	rig.facing = (rig.flip * Vector3(0, 0, -1)).normalized()
	rig._ride_turn(true)
	check(rig.turn_yaw == before, "On foot Snake's facing turned the view")
	# The source: the eye on the jeep, not the road, gives the height (vr_rig.gd floor_ok).
	var text := FileAccess.get_file_as_string("res://vr_rig.gd")
	check(text.contains("if native_flags & VIEW_M60_GUNNER: floor_ok = false"), "On the jeep the road under it sets the height")
	_jeep_scale(rig)
	Cleanup.free_unready(rig)
	_reset(inventory)

## Regression (Alisson 2026-12-14: "in the jeep the world gets much smaller, I feel like a giant"):
## the jeep's eye above the road (bed + Snake) was taken for his standing height, which sets the
## world scale. On the jeep the height (and so the scale) stays the one measured on foot.
func _jeep_scale(rig) -> void:
	for gunner in [false, true]:
		rig.native_flags = rig.VIEW_GAMEPLAY
		rig.standing_height = 1480.0
		rig.height_measured = true
		rig._measure_height(1480.0, 0, 0)
		var on_foot: float = rig.standing_height
		if gunner: rig.native_flags |= rig.VIEW_M60_GUNNER
		for frame in 60: rig._measure_height(1850.0, 0, 0) # the eye on the jeep, over the road
		if gunner:
			check(is_equal_approx(rig.standing_height, on_foot), "Manning the jeep changed the world scale height: %.0f -> %.0f" % [on_foot, rig.standing_height])
		else:
			check(rig.standing_height > on_foot + 300.0, "On foot the height no longer follows Snake (%.0f): test does not reproduce" % rig.standing_height)
	# Fresh height on the jeep (a load in the tunnel): samples never come from the jeep.
	rig.native_flags = rig.VIEW_GAMEPLAY | rig.VIEW_M60_GUNNER
	rig.height_samples.clear()
	rig.height_measured = false
	for frame in 30: rig._measure_height(1850.0, 0, 0)
	check(rig.height_samples.is_empty() and not rig.height_measured, "The jeep's eye was sampled as Snake's height")
	rig.height_measured = true
	rig.native_flags = rig.VIEW_GAMEPLAY

## Regression (Alisson 2026-12-14: "I can't see the cases come out, they stop half way, the belt
## does not move"): the 0.1 s cycle only starts its case and link out of the gun. Every shot now
## throws a real spent case and belt link from the model's ports; they fly out to the right,
## fall, bounce and rest on the floor long after the cycle, then go (with a cap). The cycle's
## own case and link are hidden; its belt and bolt move during each shot.
func _belt_parts(origin: XROrigin3D, head: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	VrGuns._m60_installed = true
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right, null, null, false)
	gun.set_second(M60, 999, 1)
	gun._build_gun()
	check(gun.gun != null, "M60 not built")
	if gun.gun == null:
		gun.queue_free()
		return
	var model: Node = gun.parts.model
	# The cycle's own case leaves the gun (a real one takes over at its last frame); its link is
	# replaced by a thrown one.
	var own_case := model.find_child("Case", true, false) as MeshInstance3D
	var own_link := model.find_child("Link", true, false) as MeshInstance3D
	check(own_case != null and own_case.visible, "The cycle's own case is hidden")
	check(own_link != null and not own_link.visible, "The cycle's own link is shown (it stops half way)")
	var ports: Dictionary = gun.parts.get("ports", {})
	check(ports.has("Ejection") and ports.has("LinkEjection"), "M60 ports missing: %s" % ports)
	gun.rounds.clear()
	var floor_y: float = (origin.global_transform.origin).y
	var now := 100.0
	var handoff: Dictionary = gun.settings.case_handoff
	for shot in 6:
		gun._throw_belt_parts(now)
		# The case leaves the cycle at its hand-over time, not before.
		check(gun.rounds.flying.size() == shot * 2 + 1, "Shot %d: the case was thrown before the cycle let it go" % shot)
		gun._throw_due_cases(now + float(handoff.time) - 0.001)
		check(gun.rounds.flying.size() == shot * 2 + 1, "Shot %d: the case left early" % shot)
		gun._throw_due_cases(now + float(handoff.time))
		now += 0.1
	check(gun.rounds.flying.size() == 12, "6 shots threw %d parts (a case and a link each)" % gun.rounds.flying.size())
	var gun_right := (gun.gun as Node3D).global_transform.basis.x.normalized()
	for item in gun.rounds.flying:
		var velocity: Vector3 = item.velocity
		check(velocity.dot(gun_right) > 0.5, "A part did not fly out to the right")
	# Fly for three seconds: past the 0.1 s cycle they are still there, then on the floor.
	for frame in 180:
		gun.rounds.update(now, 1.0 / 60.0, 1.0)
		now += 1.0 / 60.0
	check(gun.rounds.flying.size() == 12, "Parts went before landing: %d left" % gun.rounds.flying.size())
	var resting := 0
	for item in gun.rounds.flying:
		if item.still: resting += 1
		var height := ((item.node as Node3D).global_position - (item.floor as Vector3)).dot(item.up as Vector3)
		check(height < 0.05, "A part did not reach the floor (%.2f m above)" % height)
	check(resting == 12, "Only %d of 12 parts came to rest" % resting)
	# Then they go.
	gun.rounds.update(now + gun.rounds.LIFETIME + 1.0, 1.0 / 60.0, 1.0)
	check(gun.rounds.flying.is_empty(), "Old cases stayed for good")
	# A long burst: never more than the cap.
	for shot in 100:
		gun._throw_belt_parts(now + shot * 0.1)
		gun._throw_due_cases(now + shot * 0.1 + 0.0958)
	check(gun.rounds.flying.size() <= gun.rounds.LIMIT, "No cap on cases: %d" % gun.rounds.flying.size())
	gun.rounds.clear()
	# The cycle moves the belt and the bolt during the shot.
	var player: AnimationPlayer = gun._anim_player()
	var link := model.find_child("Belt_Link_00", true, false) as Node3D
	var bolt := model.find_child("Bolt", true, false) as Node3D
	if player != null and link != null and bolt != null:
		gun._play_fire_anim()
		player.advance(0.0)
		var link_at := link.position
		var bolt_at := bolt.position
		player.advance(0.05)
		check(link.position.distance_to(link_at) > 0.001, "The belt does not move during a shot")
		check(bolt.position.distance_to(bolt_at) > 0.001, "The bolt does not move during a shot")
		# The hand-over point: where the cycle's case is at its last frame (m60.py).
		player.advance(float(handoff.time) - 0.05)
		var case_in_gun := (gun.gun as Node3D).global_transform.affine_inverse() * own_case.global_position
		check(case_in_gun.distance_to(handoff.at as Vector3) < 0.02, "The real case does not start where the cycle's ends (%s)" % case_in_gun)
		# The charging handle's own animation is there and firing never plays it.
		check(player.has_animation(&"charge"), "M60 has no charge animation")
		# Regression: imported at the model's rate, not resampled to 30 fps (4 keys in a cycle).
		var cycle := player.get_animation(&"fire_cycle")
		var case_track := cycle.find_track(NodePath("M60/Case"), Animation.TYPE_POSITION_3D)
		check(case_track >= 0 and cycle.track_get_key_count(case_track) >= 20, "The fire cycle was resampled (%d case keys)" % (cycle.track_get_key_count(case_track) if case_track >= 0 else -1))
		var handle := model.find_child("Charging_Handle", true, false) as Node3D
		if handle != null:
			var handle_at := handle.position
			for shot in 5:
				gun._play_fire_anim()
				player.advance(0.05)
				check(player.current_animation == "fire_cycle", "Firing played %s" % player.current_animation)
			check(handle.position.is_equal_approx(handle_at), "Firing moves the charging handle")
	gun._drop_gun()
	gun.queue_free()
	VrGuns._m60_installed = null
