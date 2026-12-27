extends SceneTree
## VR firearm ammunition model (vr_firearm.gd): chamber + magazine, magazine-count requests,
## no phantom shots while a request is in flight, slide lock on the last round.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")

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
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right)
	# FA-MAS drawn as the game loads it: 25 + 1 chambered.
	gun.set_native(1, 26, 26, 120)
	gun._build_gun()
	check(gun.chambered and gun.seated_rounds == 25, "Drawn gun not chambered with a full magazine")
	check(gun.take_request() == gun.KEEP, "A freshly drawn gun asked to change the magazine")
	# The other hand: controllers swap roles, the free hand changes, and it goes back.
	gun.set_main("left")
	check(gun.right == left and gun.left == right and gun.off_side() == "right" and not gun.claims("left"), "Gun did not move to the left hand")
	check(gun.grip_pose("primary").get("hand") == "left" and gun.grip_pose("magazine").get("hand") == "right", "Grip poses did not follow the hand")
	gun.set_main("right")
	check(gun.right == right and gun.left == left, "Gun did not go back to the right hand")
	gun.set_native(1, 23, 26, 117)
	check(gun.seated_rounds == 22 and gun.chambered, "Three shots not taken from the magazine")
	# Drop the magazine: only the chambered round can still fire.
	gun._eject(0.0)
	check(gun.take_request() == 1, "Dropping the magazine did not leave one chambered round")
	# The native side still reports the old count for a frame: no phantom shots.
	gun.set_native(1, 23, 26, 117)
	check(gun.chambered and gun.floor_magazines.size() == 1, "Stale magazine count was read as shots")
	# The dropped magazine's rounds are back in the reserve at once, and it disappears on the floor.
	check(gun._reserve() == 116, "The dropped magazine's rounds were not given back (%d)" % gun._reserve())
	for step in 120: gun._update_floor(float(step) / 60.0, 1.0 / 60.0)
	check(gun.floor_magazines.is_empty(), "The dropped magazine did not disappear")
	check(gun._reserve() == 116, "Rounds lost after the magazine disappeared")
	gun.set_native(1, 1, 26, 117)
	check(gun.chambered and gun.awaiting == gun.KEEP, "Confirmed magazine count not accepted")
	# New magazine, no rack needed (a round is chambered).
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = mini(gun._capacity(), gun._reserve())
	gun._sync()
	var wanted: int = gun.take_request()
	check(wanted == gun.seated_rounds + 1, "Inserted magazine count wrong: %d" % wanted)
	gun.set_native(1, 1, 26, 117)
	check(gun.seated_rounds > 0 and gun.chambered, "Stale count after inserting fired phantom rounds")
	gun.set_native(1, wanted, 26, 117)
	# Empty it: the slide locks back and nothing more can fire.
	var count: int = wanted
	while count > 0:
		count -= 1
		gun.set_native(1, count, 26, 117 - (wanted - count))
	check(not gun.chambered and gun.slide_locked == bool(gun.settings.get("locks_open", true)), "Empty gun slide hold-open wrong for its locks_open setting")
	check(gun._desired() == 0, "Empty gun still allowed to fire")
	# Unchambered with a magazine: cannot fire until racked.
	gun.chambered = false
	gun.seated_rounds = 10
	check(gun._desired() == 0, "Magazine without a chambered round allowed firing")
	gun.rack_armed = true
	gun._finish_rack()
	check(gun.chambered and gun.seated_rounds == 9 and gun._desired() == 10, "Racking did not chamber a round")
	# Nikita: no native magazine. Drawn with an empty tube, the native side is told so.
	gun.set_native(3, 0, 0, 5)
	check(gun.take_request() == 0 and not gun.chambered, "Drawn launcher not empty")
	gun._build_gun()
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = 1
	if gun.settings.get("chambers_on_seat", false):
		gun.seated_rounds = 0
		gun.chambered = true
		gun.slide_locked = false
	gun._sync()
	check(gun.take_request() == 1, "Loaded tube not reported to the native side")
	gun.set_native(3, 0, 0, 5)
	check(gun.chambered, "Launcher fired with no drop in the total")
	gun.set_native(3, 0, 0, 4)
	check(not gun.chambered and gun.take_request() == 0, "Launch did not empty the tube")
	check(gun.seated == null, "Launched missile stayed in the tube")
	# Taking a loaded missile out of the Stinger unloads it.
	gun.set_native(4, 0, 0, 5)
	gun.take_request()
	gun._build_gun()
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.chambered = true
	gun._eject(0.0)
	check(gun.launcher.unloading and not gun.chambered, "Stinger missile did not start sliding out")
	for step in 60: gun.launcher.update(0.0, 1.0 / 60.0)
	check(not gun.chambered and gun._desired() == 0 and gun._reserve() == gun.ammo, "Stinger still loaded without its missile, or the missile was lost")
	# The belt missile stands nose up, shrunk to fit the pouch.
	check((gun._pouch_transform().basis * Vector3.FORWARD).normalized().y > 0.99, "Belt missile not upright")
	check(gun.pouch_fit < 1.0, "The Stinger missile is not shrunk in the pouch")
	var belt: Transform3D = gun._pouch_transform()
	gun.pouch.global_transform = belt
	var longest := 0.0
	for mesh in gun.pouch.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = (mesh as MeshInstance3D).global_transform * (mesh as MeshInstance3D).get_aabb()
		longest = maxf(longest, box.get_longest_axis_size())
	check(longest <= gun.POUCH_SIZE + 0.01, "The belt missile is bigger than the pouch (%f m)" % longest)
	check((belt * gun._hold_point()).distance_to(gun._pouch_transform() * gun._hold_point()) < 1e-4 and gun._near_pouch(belt * gun._hold_point()), "The shrunk missile is out of the pouch's reach")
	_grabs(gun)
	_front_hold(gun, left, right)
	_both_rifles(gun)
	_launchers(gun)
	_action(gun)
	_hand_on_action(gun)
	_cartridges()
	_laser(gun, right)
	_two_hands(gun)
	_weapon_switch(gun)
	_knocked_down(gun)
	_ammo_status(gun)
	origin.free()
	print("MGS_VR_FIREARM_TEST failures=%d" % failures)
	Cleanup.release(self)
	quit(1 if failures else 0)

## The rounds for the watch: whatever is in the gun, with one hand on it or two.
func _ammo_status(gun) -> void:
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(1, 26, 26, 120)
	gun._build_gun()
	check(gun.ammo_status().is_empty(), "A gun not in the hand is on the watch")
	gun.held = true
	for support in [false, true]:
		gun.support = support
		check(gun.ammo_status().rounds == 26 and gun.ammo_status().capacity == 26 and not gun.ammo_status().endless, "Full gun: %s" % gun.ammo_status())
	gun.set_native(1, 23, 26, 117)
	check(gun.ammo_status().rounds == 23, "Shots not taken off the watch: %s" % gun.ammo_status())
	gun._eject(0.0)
	check(gun.ammo_status().rounds == 1, "Magazine dropped, one chambered: %s" % gun.ammo_status())
	gun.held = false
	gun._drop_gun()
	# A launcher's tube: one missile or none.
	gun.set_native(3, 0, 0, 5)
	gun._build_gun()
	gun.held = true
	check(gun.ammo_status().rounds == 0 and gun.ammo_status().capacity == 1, "Empty tube: %s" % gun.ammo_status())
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = 1
	check(gun.ammo_status().rounds == 1, "Missile running home: %s" % gun.ammo_status())
	gun.seated_rounds = 0
	gun.chambered = true
	check(gun.ammo_status().rounds == 1, "Loaded tube: %s" % gun.ammo_status())
	gun.held = false
	gun._drop_gun()

## The handguard and the charging handle never fight for the hand.
func _grabs(gun) -> void:
	var glove = load("res://vr_hand.gd").new()
	glove.load_hand("left", 1)
	root.add_child(glove)
	gun.left_hand = glove
	var pulls := 0
	for item in [[1, true], [1, false], [9, false], [0, false]]:
		VrGuns.very_easy = item[1]
		gun.set_native(-1, 0, 0, 0)
		gun.set_native(item[0], 10, 25, 100)
		gun._build_gun()
		var key: String = gun.settings.grips
		for pose in ["secondary", "slide"]:
			var palm: Vector3 = gun.left_hand.rest.affine_inverse() * gun.left_hand.palm_in_controller if gun.left_hand != null else Vector3.ZERO
			var at: Vector3 = gun.settings.support if pose == "secondary" else gun.settings.slide_grab
			if gun.left_hand != null: at = VrGrips.hand(VrGrips.pose(key, pose)) * palm
			check(gun._near_slide(at) == (pose == "slide"), "%s: the %s pose grabs the wrong part" % [key, pose])
			# Editor regions: a gun without a "support" one (SOCOM) is held two-handed at its grip.
			var has_support := not VrGrips.has_colliders(key) or not VrGrips.colliders(key, "support").is_empty()
			check(gun._near_support(at) == (pose == "secondary" and has_support), "%s: the %s pose misses its part" % [key, pose])
			if pose == "secondary" and not has_support: check(gun._near_grip(at), "%s: the cupped support pose is not at the grip" % key)
			# Touching a region without gripping outlines its parts in green; a grip clears it.
			if VrGrips.has_colliders(key) and pose == "slide":
				gun._update_outline(at, false)
				check(gun.outlined_region == "slide" and not gun.outlined.is_empty() and gun.outlined.all(func(mesh): return mesh.material_overlay != null), "%s: touching the slide outlines nothing" % key)
				gun._update_outline(at, true)
				check(gun.outlined.is_empty(), "%s: the outline stays while gripping" % key)
			# Touching the support (or a one-handed gun's grip) shows the green support hand.
			if VrGrips.has_colliders(key) and pose == "secondary":
				gun._update_outline(at, false)
				if gun.settings.get("two_handed", false):
					check(gun.outlined_region == "support" and not gun.outlined.is_empty() and (gun.ghost_hand == null or not gun.ghost_hand.visible), "%s: touching the support does not light the handguard" % key)
				else:
					check(gun.ghost_hand != null and gun.ghost_hand.visible, "%s: touching the grip shows no green hand" % key)
				gun._update_outline(at, true)
				check(gun.ghost_hand == null or not gun.ghost_hand.visible, "%s: the green hand stays while gripping" % key)
		# FA-MAS / MP5 / PSG1: the free hand at the well pulls the seated magazine out (lit first),
		# and it is not seated again until the hand has left the well.
		if gun.settings.get("pull_magazine", false) and VrGrips.has_colliders(key) and gun.seated != null:
			var well: Vector3 = VrGrips._vector((VrGrips.colliders(key, "well")[0] as Dictionary).p)
			check(gun._region_at(well) == "well", "%s: the hand at the well does not reach the magazine" % key)
			gun._update_outline(well, false)
			check(gun.outlined_region == "well" and not gun.outlined.is_empty(), "%s: the seated magazine is not lit" % key)
			gun._pull_magazine()
			pulls += 1
			check(gun.seated == null and gun.hand_magazine != null and gun.pulled_out, "%s: the magazine was not pulled out" % key)
			# Let go at the pouch: the magazine goes back in and its rounds return to the reserve.
			var reserve: int = gun._reserve()
			var rounds: int = gun.hand_rounds
			var floor: int = gun.floor_magazines.size()
			check(gun._near_pouch(gun._pouch_transform() * gun._hold_point()), "%s: the pouch is out of reach" % key)
			gun._stow_magazine()
			check(gun.hand_magazine == null and gun._reserve() == reserve + rounds and gun.floor_magazines.size() == floor, "%s: the magazine did not go back into the pouch" % key)
		gun._drop_gun()
	check(pulls == 3, "Magazines pulled out by hand on %d guns, not FA-MAS, MP5 and PSG1" % pulls)
	VrGuns.very_easy = false
	gun.left_hand = null
	glove.free()

## Regression (Alisson 2026-12-18: "only the pistol changes hands; the long guns' grip should
## light green and take the gun too; holding the support and letting go of the grip, the hand
## should stay on the support instead of the gun going back"). Two-handed guns: the free hand
## at the grip lights it green and takes the gun when the gun hand lets go; the gun hand
## letting go while the other holds the support leaves the gun in that hand, at the support,
## not firing; taking the grip again makes the other hand the gun hand with the support kept.
func _front_hold(gun, left: XRController3D, right: XRController3D) -> void:
	var gloves := {}
	for side in ["left", "right"]:
		var glove = load("res://vr_hand.gd").new()
		glove.load_hand(side, 1)
		(left if side == "left" else right).add_child(glove)
		gloves[side] = glove
	var tried := 0
	for item in [[1, false], [1, true], [9, false], [3, false], [4, false], [0, false]]:
		VrGuns.very_easy = item[1]
		gun.left_hand = gloves.left
		gun.right_hand = gloves.right
		gun.left = left
		gun.right = right
		gun.main_side = "right"
		gun.set_native(-1, 0, 0, 0)
		gun.set_native(item[0], 10, 25, 100)
		gun._build_gun()
		gun.held = true
		var key: String = gun.settings.grips
		var name: String = key
		var two_handed: bool = gun.settings.get("two_handed", false)
		if not VrGrips.has_colliders(key) or VrGrips.colliders(key, "grip").is_empty():
			gun._drop_gun()
			continue
		tried += 1
		var grip_at := VrGrips._vector((VrGrips.colliders(key, "grip")[0] as Dictionary).p)
		check(gun._near_grip(grip_at), "%s: the free hand at the grip does not reach it" % name)
		if two_handed:
			# Touching the grip (not pressing) lights its faces green; gripping clears them.
			gun._update_outline(grip_at, false)
			check(gun.outlined_region == "grip" and not gun.outlined.is_empty() and gun.outlined.all(func(mesh): return mesh.visible and mesh.has_meta(&"guide")), "%s: touching the grip does not light it green" % name)
			gun._update_outline(grip_at, true)
			check(gun.outlined.is_empty() and gun.grip_views.all(func(mesh): return not mesh.visible), "%s: the green grip stays while gripping" % name)
		# The free hand holds the grip: the gun passes over when the gun hand lets go.
		gun.taking = true
		check(gun.takes_over("left") and not gun.takes_over("right"), "%s: the hand at the grip does not take the gun" % name)
		gun.set_main("left")
		check(gun.main_side == "left" and not gun.front and not gun.support and gun.front_hand() == "", "%s: taken at the grip, the gun is not in the new hand's grip" % name)
		gun.set_main("right")
		# The free hand on the support, the gun hand lets go.
		gun.support = true
		check(gun.takes_over("left") == two_handed, "%s: the support hand keeping the gun should be %s" % [name, two_handed])
		if not two_handed:
			gun.support = false
			gun._drop_gun()
			continue
		gun.set_main("left")
		check(gun.front and not gun.support and gun.front_hand() == "left", "%s: the gun did not stay in the support hand" % name)
		gun.swap_left = 0.0
		gun._place_gun(1.0 / 90.0)
		var pose: Dictionary = gun._front_pose()
		var at_hand: Transform3D = VrGrips.hand(pose) if not pose.is_empty() else gun.settings.secondary_pose
		var glove_at: Transform3D = gun.gun.global_transform * at_hand
		check(glove_at.origin.distance_to(gloves.left.rest_global().origin) < 1e-3, "%s: the gun does not hang from the support hand (%.4f m)" % [name, glove_at.origin.distance_to(gloves.left.rest_global().origin)])
		gun._update_trigger()
		check(gun.trigger_pull == 0.0 and not gun._finger_on_trigger(), "%s: the support hand works the trigger" % name)
		# There, the support is not offered again; the grip is, and it is lit.
		gun._update_outline(gun.gun.global_transform * VrGrips._vector((VrGrips.colliders(key, "support")[0] as Dictionary).p), false)
		check(gun.outlined_region != "support", "%s: the held support is offered again" % name)
		gun._update_outline(gun.gun.global_transform * grip_at, false)
		check(gun.outlined_region == "grip", "%s: the free grip is not lit while held at the support" % name)
		# The other hand takes the grip: it is the gun hand again, the support stays held.
		gun.regrip = true
		check(gun.claims("right") and gun.take_regrip() and not gun.regrip, "%s: taking the grip back was not asked" % name)
		check(not gun.take_regrip(), "%s: the grip was asked twice" % name)
		gun.set_main("right")
		check(gun.main_side == "right" and gun.support and not gun.front and gun.front_hand() == "", "%s: taking the grip back lost the support hand" % name)
		gun.support = false
		gun._drop_gun()
		check(not gun.front and not gun.taking and gun.grip_views.is_empty(), "%s: hand state kept after the gun was put away" % name)
	check(tried == 6, "Hand swap tried on %d guns" % tried)
	VrGuns.very_easy = false
	gun.left_hand = null
	gun.right_hand = null
	gun.held = false
	gun.main_side = "right"
	for side in gloves: gloves[side].free()

## VERY EASY with all weapons: the FA-MAS is its own gun beside the MP5 SD.
func _both_rifles(gun) -> void:
	VrGuns.very_easy = true
	check(VrGuns.config(1).file.ends_with("mp5sd.glb") and VrGuns.config(VrGuns.FAMAS).file.ends_with("famas.glb"), "VERY EASY rifles mixed up")
	check(VrGuns.from_native(1, true) == VrGuns.FAMAS and VrGuns.from_native(1, false) == 1 and VrGuns.from_native(4, true) == 4, "Native rifle misread")
	check(VrGuns.to_native(VrGuns.FAMAS) == 65 and VrGuns.to_native(1) == 1 and VrGuns.to_native(-2) == -2, "Rifle request wrong")
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(VrGuns.FAMAS, 26, 26, 100)
	gun._build_gun()
	check(gun.uses_vr_model() and gun.settings.grips == "weapon/famas", "Picked FA-MAS not built")
	gun._drop_gun()
	VrGuns.very_easy = false

## The missile runs along the tube with the hand, then home; the launch sends it out.
func _launchers(gun) -> void:
	for id in [3, 4]:
		gun.set_native(-1, 0, 0, 0)
		gun.set_native(id, 0, 0, 5)
		gun.take_request()
		gun._build_gun()
		var rail: Dictionary = gun.settings.rail
		var well: Vector3 = gun.settings.well
		for part in (["breech", "monitor", "joystick"] if id == 3 else ["uncage"]):
			check(gun.parts.moving.has(part), "Launcher %d lost its %s" % [id, part])
		gun.hand_magazine = gun.guns.magazine(gun.parts, 1)
		gun.add_child(gun.hand_magazine)
		gun.hand_rounds = 1
		var at := func(along: float) -> Vector3: return gun.gun.global_transform * (well + Vector3(0, 0, float(rail.out) * along))
		check(not gun.launcher.guide(at.call(0.5)), "Launcher %d caught the missile from afar" % id)
		check(gun.launcher.guide(at.call(0.2)) and gun.launcher.railed, "Launcher %d did not take the missile" % id)
		# Out of the tree the hand missile has no place of its own: 0.4 m from the palm.
		gun.launcher.hand_offset = 0.4
		var far := 0.6
		gun.launcher.guide(at.call(0.1))
		check(is_equal_approx(far - gun.launcher.out, 0.1), "Launcher %d missile does not follow the hand" % id)
		gun.launcher.guide(at.call(0.0))
		check(gun.seated != null and gun.hand_magazine == null and not gun.chambered, "Launcher %d armed before the missile was home" % id)
		gun.launcher.update(0.0, 0.1)
		if id == 3: check(gun.launcher.breech > 0.0, "Nikita breech stayed shut while loading")
		for step in 60: gun.launcher.update(0.0, 1.0 / 60.0)
		check(gun.chambered and gun._desired() == 1 and gun.seated.position.length() < 0.001, "Launcher %d missile not home" % id)
		check(gun.launcher.breech == 0.0, "Breech stayed open")
		gun.set_native(id, 0, 0, 4)
		check(gun.seated == null and gun.launcher.launched.size() == 1 and gun.launcher.puffs.size() > 0, "Launcher %d launch not shown" % id)
		for step in 90:
			gun.launcher.update(0.0, 1.0 / 60.0)
			gun.launcher.update_puffs(1.0 / 60.0)
		check(gun.launcher.launched.is_empty() and gun.launcher.puffs.is_empty(), "Launcher %d launch never ended" % id)
		gun._drop_gun()

## Trigger, bolt / slide cycle, ejected cases and hand racking on every gun with cartridges.
func _action(gun) -> void:
	var guns := [[0, 13, false], [1, 26, false], [9, 6, false], [1, 31, true]]
	for entry in guns:
		gun.guns.very_easy = entry[2]
		gun.set_native(-1, 0, 0, 0)
		gun.awaiting = gun.KEEP
		gun.set_native(entry[0], entry[1], entry[1], 120)
		gun._build_gun()
		gun.take_request()
		var name := "%s%s" % [entry[0], " MP5" if entry[2] else ""]
		check(gun.parts.moving.has("trigger"), "Gun %s has no moving trigger" % name)
		check(gun.settings.has("bolt") == gun.parts.moving.has("bolt"), "Gun %s bolt part missing" % name)
		check(gun.round_view != null and gun.seated.get_node("TopRound").visible, "Gun %s cartridges missing" % name)
		# Trigger: proportional, pulled towards the hand (+Z).
		var trigger: Node3D = gun.parts.moving.trigger
		var tip := Vector3(0, -0.02, 0)
		var low := (trigger.transform * tip).z
		gun.trigger_pull = 0.5
		gun._place_action(0.0)
		var half := (trigger.transform * tip).z
		gun.trigger_pull = 1.0
		gun._place_action(0.0)
		var full := (trigger.transform * tip).z
		check(half > low + 0.001 and full > half + 0.001 and absf((full - low) / (half - low) - 2.0) < 0.1, "Gun %s trigger not proportional: %f %f %f" % [name, low, half, full])
		# One shot: the action goes fully back, throws one case, closes again.
		var moved: Node3D = gun.parts.moving.get("bolt", gun.parts.slide)
		var rest := moved.position.z
		var farthest := 0.0
		gun.set_native(entry[0], entry[1] - 1, entry[1], 119)
		var handle_farthest := 0.0
		for step in 40:
			gun._update_cycle(0.005)
			handle_farthest = maxf(handle_farthest, gun.slide_back)
			gun._place_gun(0.005)
			gun._place_action(0.0)
			farthest = maxf(farthest, moved.position.z - rest)
		var travel: float = gun.settings.get("bolt_travel", gun.settings.slide_travel)
		check(farthest > travel * 0.95, "Gun %s action moved %f of %f" % [name, farthest, travel])
		check(absf(moved.position.z - rest) < 0.0005 and gun.rounds.flying.size() == 1, "Gun %s did not close or eject one case" % name)
		# The charging handle (or the slide) rides back with every shot and is home again after.
		check(handle_farthest > minf(gun.settings.slide_travel, travel) * 0.95 and is_equal_approx(gun.slide_back, 0.0), "Gun %s charging handle did not cycle with the shot (%f)" % [name, handle_farthest])
		# By hand: the chambered round is thrown out, the next one is fed, none is lost.
		var before: int = gun.seated_rounds
		gun.racking = true
		gun.rack_start = 0.0
		gun._update_rack(gun.gun.global_transform * Vector3(0, 0, gun.settings.slide_travel), 0.0)
		gun._update_cycle(0.01)
		gun._place_action(0.0)
		check(not gun.chambered and gun.round_view.visible and gun.rounds.flying.size() == 2, "Gun %s racking did not throw the live round" % name)
		gun._update_rack(gun.gun.global_transform * Vector3.ZERO, 0.0)
		check(gun.chambered and gun.seated_rounds == before - 1 and not gun.racking, "Gun %s racking did not feed the next round" % name)
		gun.rounds.update(0.0, 0.01, 1.0)
		gun.rounds.clear()
		gun._drop_gun()
	gun.guns.very_easy = false

## The off hand on the slide / charging handle. SOCOM slide and FA-MAS lever ride with every
## real shot: merely held, they stop the gun firing until let go. The MP5 and PSG1 handles stay
## put when firing: held at rest, the gun still fires; pulled back, it does not.
func _hand_on_action(gun) -> void:
	var guns := [[0, 13, false, true], [1, 26, false, true], [1, 31, true, false], [9, 6, false, false]]
	for entry in guns:
		gun.guns.very_easy = entry[2]
		gun.set_native(-1, 0, 0, 0)
		gun.awaiting = gun.KEEP
		gun.set_native(entry[0], entry[1], entry[1], 120)
		gun._build_gun()
		gun.take_request()
		var name := "%s%s" % [entry[0], " MP5" if entry[2] else ""]
		var blocks: bool = entry[3]
		check(bool(gun.settings.get("handle_rides", false)) == blocks, "Gun %s handle_rides setting wrong" % name)
		var loaded: int = gun._desired()
		check(gun.chambered and loaded > 0, "Gun %s not loaded before the hand test" % name)
		# Hand closes on the handle at rest (not pulled).
		gun.racking = true
		gun.rack_start = 0.0
		gun.rack_armed = false
		gun._update_rack(gun.gun.global_transform * Vector3.ZERO, 0.0)
		gun._update_cycle(0.01)
		check(gun._action_held() == blocks, "Gun %s: holding the handle at rest %s" % [name, "did not block firing" if blocks else "blocked firing"])
		gun.out_of_battery = gun._action_held()
		gun._sync()
		check(gun._desired() == (0 if blocks else loaded), "Gun %s: wrong rounds offered with the hand on the handle (%d)" % [name, gun._desired()])
		if blocks:
			check(gun.take_request() == 0, "Gun %s: native side still allowed to fire with the handle held" % name)
			# A shot fired just before the hand closed: the cycle stops, no case thrown later.
			gun.cycle = 0.0
			gun._update_cycle(0.01)
			check(gun.cycle < 0.0, "Gun %s: action kept cycling under the hand" % name)
		# Pulled back past a quarter: every gun is out of battery.
		gun._update_rack(gun.gun.global_transform * Vector3(0, 0, gun.settings.slide_travel * 0.5), 0.0)
		gun._update_cycle(0.01)
		check(gun._action_held(), "Gun %s: handle pulled back still let it fire" % name)
		# Let go without racking it fully: the round stays, the gun fires again.
		gun._update_rack(gun.gun.global_transform * Vector3.ZERO, 0.0)
		gun.racking = false
		gun._finish_rack()
		gun._update_cycle(0.01)
		check(not gun._action_held(), "Gun %s: still blocked after letting go of the handle" % name)
		gun.out_of_battery = false
		gun._sync()
		check(gun.chambered and gun._desired() == loaded, "Gun %s: rounds lost by holding the handle (%d of %d)" % [name, gun._desired(), loaded])
		if blocks: check(gun.take_request() == loaded, "Gun %s: native side not given its rounds back after letting go" % name)
		gun.rounds.clear()
		gun._drop_gun()
	gun.guns.very_easy = false

## Closed, outward-facing cartridge meshes of real length.
func _cartridges() -> void:
	var rounds = load("res://vr_rounds.gd")
	for calibre in rounds.CALIBRES:
		for spent in [false, true]:
			var mesh: ArrayMesh = rounds.mesh(calibre, spent)
			var wanted: float = rounds.CALIBRES[calibre]["case_length" if spent else "length"]
			check(absf(mesh.get_aabb().size.z - wanted) < 0.0004, "Cartridge %s length %f" % [calibre, mesh.get_aabb().size.z])
			var arrays := mesh.surface_get_arrays(0)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var wrong := 0
			for i in range(0, v.size(), 3):
				var face := (v[i + 2] - v[i]).cross(v[i + 1] - v[i])
				if face.length_squared() > 1e-16 and face.dot(n[i]) < 0.0: wrong += 1
			check(wrong == 0, "Cartridge %s has %d inside-out faces" % [calibre, wrong])

## SOCOM laser: from the module along the barrel, on with the finger on the trigger only.
func _laser(gun, right: XRController3D) -> void:
	var tracker := XRControllerTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.name = "right_hand"
	XRServer.add_tracker(tracker)
	right.tracker = &"right_hand"
	gun.set_native(-1, 0, 0, 0)
	gun.awaiting = gun.KEEP
	gun.set_native(0, 13, 13, 60)
	gun._build_gun()
	check(gun.laser != null and not gun.laser.visible, "SOCOM laser missing or on from the start")
	gun._update_laser(1.0)
	check(not gun.laser.visible, "Laser on without a finger on the trigger")
	tracker.set_input("trigger_touch", true)
	gun._update_laser(1.01)
	check(gun.laser.visible, "Touching the trigger did not turn the laser on")
	check(gun.laser.global_transform.basis.z.angle_to(gun.gun.global_transform.basis.z) < 0.001, "Laser not parallel to the barrel")
	tracker.set_input("trigger_touch", false)
	gun._update_laser(1.5)
	check(not gun.laser.visible, "Laser stayed on after letting go")
	tracker.set_input("trigger", 0.1)
	gun._update_laser(2.0)
	check(gun.laser.visible, "Pulling the trigger without a touch sensor did not turn the laser on")
	gun._drop_gun()
	gun.set_native(1, 26, 26, 60)
	gun._build_gun()
	check(gun.laser == null, "FA-MAS has a laser")
	gun._drop_gun()
	XRServer.remove_tracker(tracker)

## Two-handed aim: the barrel points at the support hand, the roll stays the gun hand's, and
## the filter smooths small motion without lagging a quick swing.
func _two_hands(gun) -> void:
	var held := Basis(Vector3.FORWARD, 0.3)
	gun.two_hand_rotation = null
	var aimed: Basis = gun._two_hand_basis(held, Vector3.FORWARD, 0.0)
	check((-aimed.z).dot(Vector3.FORWARD) > 0.9999, "Two hands: barrel not towards the support hand")
	check(aimed.y.dot(held.y) > 0.9999, "Two hands: roll not taken from the gun hand")
	# Barrel along the gun's own up: still a valid frame.
	gun.two_hand_rotation = null
	aimed = gun._two_hand_basis(Basis.IDENTITY, Vector3.UP, 0.0)
	check(aimed.is_finite() and (-aimed.z).dot(Vector3.UP) > 0.9999, "Two hands: barrel straight up broke the frame")
	# Small steady motion is smoothed; a fast swing mostly follows within one frame.
	var step := 1.0 / 90.0
	gun.two_hand_rotation = null
	gun._two_hand_basis(Basis.IDENTITY, Vector3.FORWARD, step)
	var small := Vector3.FORWARD.rotated(Vector3.UP, 0.002)
	var moved := acos(clampf((-(gun._two_hand_basis(Basis.IDENTITY, small, step) as Basis).z).dot(Vector3.FORWARD), -1.0, 1.0))
	check(moved > 0.0 and moved < 0.001, "Two hands: tracking noise not smoothed (%.5f rad)" % moved)
	gun.two_hand_rotation = null
	gun._two_hand_basis(Basis.IDENTITY, Vector3.FORWARD, step)
	var swing := Vector3.FORWARD.rotated(Vector3.UP, 0.5)
	moved = acos(clampf((-(gun._two_hand_basis(Basis.IDENTITY, swing, step) as Basis).z).dot(Vector3.FORWARD), -1.0, 1.0))
	check(moved > 0.2, "Two hands: a quick swing lags (%.3f of 0.5 rad)" % moved)
	# Letting go of the handguard drops the filter, so the next grab starts fresh.
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(1, 10, 25, 100)
	gun._build_gun()
	gun.support = false
	gun._place_gun(step)
	check(gun.two_hand_rotation == null, "Two hands: filter kept after letting go")
	gun._drop_gun()

## A magazine count still on its way when the weapon changes belonged to the old gun: it is
## never sent for the new one, and the new gun's first shots are counted.
func _weapon_switch(gun) -> void:
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(0, 13, 13, 40)
	gun._build_gun()
	gun.take_request()
	gun.native_magazine = -1
	gun._sync()
	check(gun.awaiting != gun.KEEP, "SOCOM request not pending before the switch")
	gun.set_native(1, 26, 26, 120)
	check(gun.awaiting == gun.KEEP and gun.request == gun.KEEP, "SOCOM request survived the switch to the FA-MAS")
	gun._build_gun()
	check(gun.take_request() != 13, "The FA-MAS was sent the SOCOM's magazine count")
	var before: int = gun.seated_rounds
	for shot in 3:
		gun.set_native(1, 25 - shot, 26, 119 - shot)
	check(gun.seated_rounds == before - 3 and gun.chambered, "First FA-MAS shots after the switch not counted: %d -> %d" % [before, gun.seated_rounds])

## Snake knocked down with a gun in the hand: the game puts the weapon away (GM_Weapon -1) and
## draws it again when he stands up, its weapon actor refilling the magazine. The gun comes
## back as the hand left it: a loaded launcher stays loaded, a part-used magazine is not refilled.
func _knocked_down(gun) -> void:
	for entry in [[0, 13], [1, 26], [9, 11]]:
		var id: int = entry[0]
		var full: int = entry[1]
		gun.set_native(-1, 0, 0, 0)
		gun.set_native(id, full, full, 100)
		gun._build_gun()
		gun.take_request()
		# Five shots: chamber + magazine down to full - 6.
		for shot in 5: gun.set_native(id, full - 1 - shot, full, 99 - shot)
		var left_in: int = gun.seated_rounds
		check(gun.chambered and left_in == full - 6, "Gun %d: shots before the fall not counted (%d)" % [id, left_in])
		gun.held = true
		gun.set_native(-1, 0, 0, 0)
		gun.held = false
		gun._drop_gun()
		# He stands up: the game re-creates the gun with a full magazine.
		gun.set_native(id, full, full, 95)
		check(gun.chambered and gun.seated_rounds == left_in, "Gun %d: magazine changed by the fall (%d -> %d)" % [id, left_in, gun.seated_rounds])
		gun._build_gun()
		check(gun.seated != null, "Gun %d: magazine gone after the fall" % id)
		check(gun.take_request() == left_in + 1, "Gun %d: native side not given the hand's count after the fall" % id)
		# The game's actor overwrote that request: once it is settled the count is asked again.
		for frame in 25: gun.set_native(id, full, full, 95)
		check(gun.take_request() == left_in + 1, "Gun %d: game's refilled magazine kept after the fall" % id)
		gun.set_native(id, left_in + 1, full, 95)
		gun.set_native(id, left_in, full, 94)
		check(gun.chambered and gun.seated_rounds == left_in - 1, "Gun %d: first shot after the fall not counted" % id)
		gun._drop_gun()
	for id in [3, 4]:
		gun.set_native(-1, 0, 0, 0)
		gun.set_native(id, 0, 0, 5)
		gun.take_request()
		gun._build_gun()
		gun.seated = gun.guns.magazine(gun.parts, 1)
		gun.gun.add_child(gun.seated)
		gun.seated_rounds = 0
		gun.chambered = true
		gun._sync()
		check(gun.take_request() == 1, "Launcher %d not loaded before the fall" % id)
		gun.held = true
		gun.set_native(-1, 0, 0, 0)
		gun.held = false
		gun._drop_gun()
		gun.set_native(id, 0, 0, 5)
		check(gun.chambered, "Launcher %d unloaded by the fall" % id)
		check(gun.take_request() != 0, "Launcher %d told the game its tube is empty after the fall" % id)
		gun._build_gun()
		check(gun.seated != null and gun._desired() == 1, "Launcher %d missile gone after the fall" % id)
		gun.set_native(id, 0, 0, 4)
		check(not gun.chambered, "Launcher %d did not fire after the fall" % id)
		gun._drop_gun()
	# Put away by the hand (not held any more): a fresh draw, as before.
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(4, 0, 0, 5)
	gun.take_request()
	gun.chambered = true
	gun.held = false
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(4, 0, 0, 5)
	check(not gun.chambered and gun.take_request() == 0, "Holstered launcher came back loaded")
	gun._drop_gun()
