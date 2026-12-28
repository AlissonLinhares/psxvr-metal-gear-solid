extends SceneTree
## Snake's VR body inside the rig (vr_rig.gd), without a headset: the launcher's switch, the floor
## for every stance and height adjustment, when it is hidden, the jeep and the cardboard box, the
## worn vest, and the option off: same gloves, no body, nothing of it called.

const VrRig = preload("res://vr_rig.gd")
const VrBody = preload("res://vr_body.gd")
const VrHand = preload("res://vr_hand.gd")
const VrInventory = preload("res://vr_inventory.gd")
const VrWatch = preload("res://vr_watch.gd")
const VrWeapon = preload("res://vr_firearm.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrGuns = preload("res://vr_guns.gd")
const STEP := 1.0 / 90.0
## Times its own length a bone of the arm may be drawn, holding a gun.
const LONGEST_ARM := 1.6
const Person = preload("res://tests/vr_body_limits_test.gd")

var failures := 0
## Tests that ran to their last line: a script error ends one early without a failure.
var finished := 0
## The two-handed guns' poses: hands seen, those with the wrist past its limits, and the worst.
var poses_held := 0
var worst_past := -INF
var longest_arm := 0.0
var worst_pose := ""

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

## The parts of the rig that the body reads, as initialize() builds them.
func build() -> VrRig:
	var rig := VrRig.new()
	root.add_child(rig)
	rig.set_process(false)
	rig.add_child(rig.origin)
	rig.origin.add_child(rig.head)
	rig.origin.add_child(rig.left)
	rig.origin.add_child(rig.right)
	rig.left_hand = VrHand.new()
	rig.right_hand = VrHand.new()
	for pair in [[rig.left, rig.left_hand, "left"], [rig.right, rig.right_hand, "right"]]:
		check((pair[1] as VrHand).load_hand(pair[2], VrRig.VR_LAYER).is_empty(), "%s glove did not load" % pair[2])
		pair[0].add_child(pair[1])
	rig.inventory = VrInventory.new()
	rig.inventory.head = rig.head
	rig.origin.add_child(rig.inventory)
	rig.build_body()
	rig.watch = VrWatch.new()
	check(rig.watch.setup(VrRig.VR_LAYER, rig.left_hand, rig.head).is_empty(), "The watch was not built")
	return rig

func pose(rig: VrRig, eyes: float, scale: float) -> void:
	rig.origin.world_scale = scale
	rig.head.transform = Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0) * scale)
	for pair in [[rig.left, rig.left_hand, -1.0], [rig.right, rig.right_hand, 1.0]]:
		(pair[0] as Node3D).transform = Transform3D(Basis.IDENTITY, Vector3(0.2 * float(pair[2]), eyes - 0.45, -0.40) * scale)
		(pair[1] as VrHand).set_world_scale(scale)

func run(rig: VrRig, shown := true, frames := 60) -> void:
	for i in frames: rig._update_body(shown, STEP)

## The corners of the left sleeve's skinned triangles (global), as the headset sees them.
func sleeve(body: VrBody) -> Array:
	var points: Array = []
	for mesh in body.meshes:
		var view := mesh as MeshInstance3D
		# Of the two cuffs, the one that is worn now.
		if not view.visible: continue
		var arrays := view.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var skin: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := skin.size() / vertices.size()
		var binds := {}
		for i in view.skin.get_bind_count():
			var bone := view.skin.get_bind_bone(i)
			if bone < 0: bone = body.skeleton.find_bone(view.skin.get_bind_name(i))
			binds[i] = [bone, body.skeleton.global_transform * body.skeleton.get_bone_global_pose(bone) * view.skin.get_bind_pose(i)]
		var skinned := PackedVector3Array()
		var near := {}
		for v in vertices.size():
			var at := Vector3.ZERO
			for k in per:
				var weight := weights[v * per + k]
				if weight <= 0.0: continue
				var bind: Array = binds[skin[v * per + k]]
				if bind[0] == body.index["foreL"] or (body.cuffs.L.bones as PackedInt32Array).slice(0, 9).has(bind[0]): near[v] = true
				at += (bind[1] as Transform3D) * vertices[v] * weight
			skinned.append(at)
		var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for c in corners.size():
			var first := c - c % 3
			if near.has(corners[first]) and near.has(corners[first + 1]) and near.has(corners[first + 2]): points.append(skinned[corners[c]])
	return points

## A slice across the arm, `x` along the watch: every 15 degrees round the arm's middle (0 = the case),
## how far the triangles reach. outer: their outside, else their inside. `triangles`: global corners.
func slice(triangles: Array, into: Transform3D, x: float, outer: bool) -> Dictionary:
	var reach := {}
	for i in range(0, triangles.size(), 3):
		var ends: Array[Vector3] = []
		for k in 3:
			var a: Vector3 = into * (triangles[i + k] as Vector3)
			var b: Vector3 = into * (triangles[i + (k + 1) % 3] as Vector3)
			if (a.x - x) * (b.x - x) < 0.0: ends.append(a.lerp(b, (x - a.x) / (b.x - a.x)))
		if ends.size() < 2: continue
		for part in 11:
			var at := ends[0].lerp(ends[1], part / 10.0) + Vector3(0, 0.033, 0)
			var angle := posmod(roundi(rad_to_deg(atan2(at.z, at.y)) / 15.0) * 15, 360)
			var far := Vector2(at.y, at.z).length()
			reach[angle] = far if not reach.has(angle) else maxf(reach[angle], far) if outer else minf(reach[angle], far)
	return reach

## The watch's strap: [the least, the most] room between it and the sleeve, below the case's housings,
## at the places `along` the watch.
func strap_room(rig: VrRig, arm: Array, along: Array) -> Vector2:
	var strap: Array = []
	for part in ["StrapHoles", "StrapBuckle"]:
		var view := rig.watch.find_child(part, true, false) as MeshInstance3D
		var arrays := view.mesh.surface_get_arrays(0)
		for corner in arrays[Mesh.ARRAY_INDEX]: strap.append(view.global_transform * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)[corner])
	var into := rig.watch.global_transform.affine_inverse()
	var room := Vector2(1.0, -1.0)
	for x in along:
		var inside := slice(strap, into, x, false)
		var outside := slice(arm, into, x, true)
		for angle in range(75, 286, 15):
			check(inside.has(angle) and outside.has(angle), "The strap or the sleeve is open at %d degrees" % angle)
			var gap: float = inside.get(angle, 0.0) - outside.get(angle, 0.0)
			room = Vector2(minf(room.x, gap), maxf(room.y, gap))
	return room

## The empty hand's cuff bends one way only, from the sleeve to the glove, and what holds something has the
## model's own (it went the wrong way first, like a crooked pipe).
func empty_cuffs(rig: VrRig, scale: float) -> void:
	var body := rig.body
	for bend: float in [-1.0, -0.7, 0.0, 0.7, 1.0]:
		pose(rig, 1.70, scale)
		rig.left.transform.basis = Basis(Vector3.UP, bend)
		rig.right.transform.basis = Basis(Vector3.UP, -bend)
		run(rig)
		for side in ["R", "L"]:
			var cuff: Dictionary = body.cuffs[side]
			check((cuff.bare as Node3D).visible and not (cuff.held as Node3D).visible, "Empty hand %s: the wrong cuff" % side)
			var axis: Vector3 = (body._at("hand" + side) - body._at("fore" + side)).normalized()
			var hand := (body.skeleton.get_bone_global_pose(body.index["hand" + side]).basis * (body.rest["hand" + side] as Transform3D).basis.inverse() * axis).normalized()
			var left := INF
			var last := Vector3.INF
			for bone in cuff.bones:
				var ring := body.skeleton.get_bone_global_pose(bone)
				var to_go := (ring.basis * axis).normalized().angle_to(hand)
				check(to_go < left + 0.001, "Hand bent %.1f: the %s cuff turns back" % [bend, side])
				if last != Vector3.INF: check((ring.origin - last).normalized().angle_to((ring.basis * axis).normalized()) < 0.15, "Hand bent %.1f: the %s cuff is not a curve" % [bend, side])
				left = to_go
				last = ring.origin
			check(left < 0.01, "Hand bent %.1f: the %s cuff ends %.2f off the glove" % [bend, side, left])
	rig.left_hand.holding = true
	run(rig, true, 30)
	check((body.cuffs.L.held as Node3D).visible and not (body.cuffs.L.bare as Node3D).visible, "A holding hand must have the model's own cuff")
	rig.left_hand.holding = false
	pose(rig, 1.70, scale)
	run(rig)

## Frees the rig with every node that initialize() and setup() would have put in the tree.
func drop(rig: VrRig) -> void:
	rig.free()
	for id in Node.get_orphan_node_ids():
		if is_instance_id_valid(id): (instance_from_id(id) as Node).free()

func test_floor() -> void:
	check(is_zero_approx(VrRig.body_floor(0, 1480.0, 0.0)), "Standing, the tracking floor is Snake's floor")
	check(is_equal_approx(VrRig.body_floor(1, 1480.0, 0.0), 0.6216), "Crouched floor: %f" % VrRig.body_floor(1, 1480.0, 0.0))
	check(is_equal_approx(VrRig.body_floor(2, 1480.0, 0.0), 1.184), "Crawling floor: %f" % VrRig.body_floor(2, 1480.0, 0.0))
	check(is_equal_approx(VrRig.body_floor(0, 1480.0, 100.0), -0.1), "The height adjustment must lower the floor: %f" % VrRig.body_floor(0, 1480.0, 100.0))
	finished += 1

## The cinema screen: the whole body on the player's own floor, whatever Snake does in the scene.
func cinema(rig: VrRig) -> void:
	rig.inventory.stance = 2
	rig.height_offset = 80.0
	rig.native_flags = VrRig.VIEW_M60_GUNNER
	rig.inventory.armor_worn = true
	rig.build_theater()
	check(rig.theater_environment.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR and rig.theater_environment.ambient_light_energy > 0.0, "The body is a black shape on the cinema screen")
	for i in 3: rig._update_body(true, STEP, true)
	check(rig.body.visible, "No body on the cinema screen")
	check(rig.body.meshes.any(func(mesh: Node) -> bool: return mesh.name.contains("Lower") and (mesh as Node3D).visible), "No legs on the cinema screen")
	check(rig.body.harness.visible, "The harness is hidden on the cinema screen, where the vest is too")
	check(is_zero_approx(rig.body.transform.origin.y) and is_zero_approx(rig.body.prone), "Snake's stance and height reached the cinema screen")
	for side in ["R", "L"]: check(absf(rig.body.joints["sole" + side]) < 0.012, "Sole %s is %.3f m off the cinema's floor" % [side, rig.body.joints["sole" + side]])
	# The player sits down for a long scene: still the same size afterwards.
	var tall: float = rig.body.standing_eyes
	rig.head.position.y = 1.25 * rig.origin.world_scale
	for i in 90 * 30: rig._update_body(true, STEP, true)
	check(is_equal_approx(rig.body.standing_eyes, tall), "Sitting in the cinema changed the body's size")
	rig.head.position.y = 1.70 * rig.origin.world_scale
	rig.native_flags = 0
	rig._update_body(true, STEP)
	check(is_equal_approx(rig.body.prone, 1.0), "Back in the game Snake must be crawling at once")
	rig.inventory.stance = 0
	rig.height_offset = 0.0
	rig.inventory.armor_worn = false
	run(rig)

## Both gloves on a two-handed gun, at its own poses (vr_grips.json).
func hold(rig: VrRig, key: String, gun: Transform3D) -> void:
	for pair in [[rig.right_hand, "primary", "right"], [rig.left_hand, "secondary", "left"]]:
		var grip := VrGrips.pose_for("weapon/" + key, pair[1], pair[2])
		check(not grip.is_empty(), "%s has no %s pose" % [key, pair[1]])
		(pair[0] as VrHand).hold_fingers(rig.origin.global_transform * gun * VrGrips.hand(grip), VrGrips.fingers(grip, pair[2]))

func outward(body: VrBody, side: String) -> Vector3:
	return Vector3(body.torso.basis.x.x, 0, body.torso.basis.x.z).normalized() * (1.0 if side == "R" else -1.0)

func off_line(elbow: Vector3, shoulder: Vector3, wrist: Vector3, out: Vector3) -> float:
	var along := (wrist - shoulder).normalized()
	var aside := (elbow - shoulder).slide(along)
	return maxf(maxf(aside.y, -aside.dot(out)), 0.0)

## A gun's poses turn the glove's wrist bone. In every hold no joint of either arm passes a person's range,
## and the arm is drawn no longer than people believe.
func rifles(rig: VrRig, scale: float) -> void:
	pose(rig, 1.70, scale)
	for key in ["famas", "mp5sd", "psg1", "m60", "nikita", "stinger"]:
		for aim in [Vector3.ZERO, Vector3(-0.3, 0.6, 0), Vector3(0.4, -0.4, 0), Vector3(-1, 0, 0)]:
			for low in [0.20, 0.50]:
				hold(rig, key, Transform3D(Basis.from_euler(aim), Vector3(0.10, 1.70 - low, -0.28) * scale).scaled_local(Vector3.ONE * scale))
				run(rig, true, 40)
				for side in ["R", "L"]:
					var glove: VrHand = rig.right_hand if side == "R" else rig.left_hand
					var where := "%s aim %s low %.2f: %s" % [key, aim, low, side]
					poses_held += 1
					var angles := Person.past(rig.body, side, (rig.body.global_transform.affine_inverse() * glove.visible_frame()).basis)
					for joint in angles:
						if angles[joint] > worst_past:
							worst_past = angles[joint]
							worst_pose = "%s %s" % [where, joint]
					if Person.most(angles) > 0.5:
						var least := Person.least(rig.body, side, (rig.body.global_transform.affine_inverse() * glove.visible_frame()).basis)
						check(least > -1.5 or Person.most(angles) < 3.0, "%s: the joints go past a person's range (%s), and an arm that fits is there" % [where, angles])
						print("no arm can: %s, drawn %.1f past, the least %.1f" % [where, Person.most(angles), least])
					longest_arm = maxf(longest_arm, float(rig.body.joints["stretch" + side]))
					check(float(rig.body.joints["stretch" + side]) < (LONGEST_ARM if Person.most(angles) < 0.5 else 1.9), "%s arm is drawn %.2f times its length" % [where, rig.body.joints["stretch" + side]])
	rig.left_hand.release_pose()
	rig.right_hand.release_pose()

## Degrees between a hand and its forearm, 0 = straight.
func bend_of(rig: VrRig, side: String) -> float:
	var glove: VrHand = rig.right_hand if side == "R" else rig.left_hand
	var hand := (rig.body.global_transform.affine_inverse() * glove.visible_frame()).basis.orthonormalized()
	return rad_to_deg((hand.inverse() * ((rig.body.joints["elbow" + side] as Vector3) - (rig.body.joints["wrist" + side] as Vector3)).normalized()).angle_to(Vector3.BACK))

## A long gun in both hands turns the chest for it (vr_body.gd _turn_chest): the wrist at the trigger is
## at ease aiming at the eye and at the chest, in either hand. A gun in one hand or none leaves the body
## as it was, and the elbows get there and back without a leap. (The Nikita's sight is left of its tube.)
func long_guns(rig: VrRig, scale: float) -> void:
	pose(rig, 1.70, scale)
	var handler := rig.weapon_handler
	var gun := VrWeapon.new()
	rig.weapon_handler = gun
	for key in ["famas", "mp5sd", "psg1", "m60", "nikita", "stinger"]:
		gun.settings = {"grips": "weapon/" + key, "two_handed": true}
		for main in ["right", "left"]:
			var sign := 1.0 if main == "right" else -1.0
			gun.main_side = main
			for place in [["at the eye", Vector3(0.032, 1.60, -0.20) if key != "nikita" else Vector3(0.122, 1.555, -0.25), 75.0], ["at the chest", Vector3(0.10, 1.50, -0.28), 55.0]]:
				var spot: Vector3 = place[1]
				var frame := Transform3D(Basis.IDENTITY, Vector3(spot.x * sign, spot.y, spot.z) * scale).scaled_local(Vector3.ONE * scale)
				for hands in [[rig.right_hand, "right"], [rig.left_hand, "left"]]:
					var grip := VrGrips.pose_for("weapon/" + key, "primary" if hands[1] == main else "secondary", hands[1])
					(hands[0] as VrHand).hold_fingers(rig.origin.global_transform * frame * VrGrips.hand(grip), VrGrips.fingers(grip, hands[1]))
				var side := "R" if main == "right" else "L"
				var where := "%s %s, %s hand" % [key, place[0], main]
				gun.support = false
				run(rig, true, 150)
				var chest := rig.body.torso
				check(absf(rig.body.blade) < 0.001 and rig.body.braced == 0.0, "%s: the chest turns without a supporting hand" % where)
				var last := {}
				var leap := 0.0
				for held in [true, false]:
					gun.support = held
					for i in 150:
						for arm in ["R", "L"]: last[arm] = rig.body.joints["elbow" + arm]
						run(rig, true, 1)
						for arm in ["R", "L"]: leap = maxf(leap, (last[arm] as Vector3).distance_to(rig.body.joints["elbow" + arm]))
					if held: check(bend_of(rig, side) < float(place[2]), "%s: the wrist at the trigger bends %.0f degrees" % [where, bend_of(rig, side)])
				check(leap < 0.05, "%s: an elbow leaps %.3f m" % [where, leap])
				check(rig.body.torso.is_equal_approx(chest) or rig.body.torso.basis.x.angle_to(chest.basis.x) < deg_to_rad(20.0), "%s: the chest does not come back: %.1f degrees" % [where, rad_to_deg(rig.body.torso.basis.x.angle_to(chest.basis.x))])
	rig.weapon_handler = handler
	rig.left_hand.release_pose()
	rig.right_hand.release_pose()
	run(rig)

## A long gun is held however the player likes: smooth random ways (fixed seed) between holds from the waist
## to over the head, near and far, aimed anywhere, canted, one hand letting go, standing or squatting. The
## chest swings at a body's pace and the shoulders never jump on it.
## The Nikita turns it only as its tube comes to the shoulder, little by little.
func free_holds(rig: VrRig, scale: float) -> void:
	var handler := rig.weapon_handler
	var gun := VrWeapon.new()
	rig.weapon_handler = gun
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for entry in [[1, "famas"], [1, "mp5sd"], [9, "psg1"], [VrGuns.M60, "m60"], [4, "stinger"], [3, "nikita"]]:
		var key: String = entry[1]
		VrGuns.very_easy = key == "mp5sd"
		gun.settings = VrGuns.config(entry[0])
		VrGuns.very_easy = false
		for main in ["right", "left"]:
			var sign := 1.0 if main == "right" else -1.0
			gun.main_side = main
			pose(rig, 1.70, scale)
			var from := {}
			var chest := 0.0
			var pop := 0.0
			var swing := 0.0
			for leg in 9:
				var to := {}
				while to.is_empty():
					to = {"spot": Vector3(rng.randf_range(-0.25, 0.40) * sign, rng.randf_range(-0.85, 0.25), rng.randf_range(-0.55, 0.05)),
						"turn": Basis.from_euler(Vector3(rng.randf_range(-1.3, 1.1), rng.randf_range(-1.2, 1.2), 0.0 if leg % 3 else 1.5 * sign)).get_rotation_quaternion(), "low": 0.5 if leg % 4 == 3 else 0.0}
					for hands in [["primary", main, sign], ["secondary", "left" if main == "right" else "right", -sign]]:
						var wrist: Vector3 = to.spot + (to.turn as Quaternion) * (VrGrips.hand(VrGrips.pose_for("weapon/" + key, hands[0], hands[1])) * VrBody.GLOVE_WRIST)
						var far := wrist.distance_to(Vector3(0.18 * float(hands[2]), -0.27, 0.08))
						if far > 0.60 or far < 0.16 or (Vector3(wrist.x, 0, wrist.z - 0.08).length() < 0.15 and wrist.y < 0.12):
							to = {}
							break
				if from.is_empty(): from = to
				for i in 60:
					var part := smoothstep(0.0, 1.0, i / 59.0)
					var eye := Vector3(0, 1.70 - lerpf(from.low, to.low, part), 0)
					rig.head.transform = Transform3D(Basis.IDENTITY, eye * scale)
					gun.support = leg % 3 != 2 or i < 15 or i > 45
					var frame := Transform3D(Basis((from.turn as Quaternion).slerp(to.turn, part)), (eye + (from.spot as Vector3).lerp(to.spot, part)) * scale).scaled_local(Vector3.ONE * scale)
					hold_long(rig, key, main, frame)
					var before := {"blade": rig.body.blade}
					for arm in ["R", "L"]: before[arm] = rig.body.torso.affine_inverse() * (rig.body.joints["shoulder" + arm] as Vector3)
					run(rig, true, 1)
					if leg == 0: continue
					swing = maxf(swing, absf(rig.body.blade - float(before.blade)))
					chest += absf(rig.body.blade - float(before.blade))
					for arm in ["R", "L"]: pop = maxf(pop, (before[arm] as Vector3).distance_to(rig.body.torso.affine_inverse() * (rig.body.joints["shoulder" + arm] as Vector3)))
				from = to
			var where := "%s, %s hand, moving freely: " % [key, main]
			check(pop < 0.022, where + "a shoulder jumps %.0f mm on the chest" % (pop * 1000.0))
			check(rad_to_deg(chest) / 8.0 < 45.0, where + "the chest swings %.0f degrees from one hold to the next" % (rad_to_deg(chest) / 8.0))
			if key != "nikita": continue
			# From the waist, the eyes on its monitor, to the shoulder.
			pose(rig, 1.70, scale)
			gun.support = true
			var last := 0.0
			for step in 21:
				hold_long(rig, key, main, Transform3D(Basis.IDENTITY, Vector3(0.12 * sign, lerpf(1.08, 1.55, step / 20.0), -0.28) * scale).scaled_local(Vector3.ONE * scale))
				run(rig, true, 150)
				if step == 0: check(absf(rig.body.blade) < 0.02 and rig.body.braced < 0.02, "nikita at the waist, %s hand: the chest is turned %.0f degrees" % [main, rad_to_deg(rig.body.blade)])
				else: check(absf(rig.body.blade - last) < 0.10, "nikita going up, %s hand: the chest turns %.0f degrees in 23 mm" % [main, rad_to_deg(rig.body.blade - last)])
				last = rig.body.blade
			check(absf(last) > 0.35, "nikita on the shoulder, %s hand: the chest is turned only %.0f degrees" % [main, rad_to_deg(last)])
	rig.weapon_handler = handler
	pose(rig, 1.70, scale)
	rig.left_hand.release_pose()
	rig.right_hand.release_pose()
	run(rig)

func hold_long(rig: VrRig, key: String, main: String, frame: Transform3D) -> void:
	for hands in [[rig.right_hand, "right"], [rig.left_hand, "left"]]:
		var grip := VrGrips.pose_for("weapon/" + key, "primary" if hands[1] == main else "secondary", hands[1])
		(hands[0] as VrHand).hold_fingers(rig.origin.global_transform * frame * VrGrips.hand(grip), VrGrips.fingers(grip, hands[1]))

## The supporting glove keeps one place on the gun wherever it points: exactly its vr_grips.json pose,
## never turned by the body. The same for either hand.
func support_turns(rig: VrRig, scale: float) -> void:
	pose(rig, 1.70, scale)
	var gun := VrWeapon.new()
	gun.support = true
	rig.weapon_handler = gun
	for entry in [[1, "famas"], [1, "mp5sd"], [9, "psg1"], [VrGuns.M60, "m60"], [4, "stinger"], [3, "nikita"], [0, "socom"]]:
		var key: String = entry[1]
		VrGuns.very_easy = key == "mp5sd"
		gun.settings = VrGuns.config(entry[0])
		check(gun.settings.grips == "weapon/" + key, "Weapon %d is not the %s" % [entry[0], key])
		for off in ["left", "right"]:
			gun.main_side = "right" if off == "left" else "left"
			var glove: VrHand = rig.left_hand if off == "left" else rig.right_hand
			var main: VrHand = rig.right_hand if off == "left" else rig.left_hand
			for aim in [Vector3.ZERO, Vector3(0, 0.7, 0), Vector3(0, -0.7, 0), Vector3(-0.7, 0, 0), Vector3(0.7, 0, 0), Vector3(0.3, 0.4, 0.5)]:
				var at := rig.origin.global_transform * Transform3D(Basis.from_euler(aim), Vector3(0.10 if off == "left" else -0.10, 1.40, -0.28) * scale).scaled_local(Vector3.ONE * scale)
				var where := "%s, %s hand supporting, aim %s: " % [key, off, aim]
				var grip := VrGrips.pose_for("weapon/" + key, "secondary", off)
				for i in 3:
					var primary := VrGrips.pose_for("weapon/" + key, "primary", gun.main_side)
					main.hold_fingers(at * VrGrips.hand(primary), VrGrips.fingers(primary, gun.main_side))
					glove.hold_fingers(at * VrGrips.hand(grip), VrGrips.fingers(grip, off))
					var square := glove.visible_frame()
					var in_palm := glove.rest.affine_inverse() * glove.palm_in_controller
					rig._update_body(true, STEP)
					var turned := square.basis.orthonormalized().inverse() * glove.visible_frame().basis.orthonormalized()
					check(turned.is_equal_approx(Basis.IDENTITY), where + "the glove is turned %.1f degrees on the gun" % rad_to_deg(turned.get_rotation_quaternion().get_angle()))
					check((glove.visible_frame() * in_palm).distance_to(square * in_palm) < 1e-4, where + "the palm left the handguard")
			main.release_pose()
			glove.release_pose()
	VrGuns.very_easy = false
	rig.weapon_handler = null
	gun.free()
	rig.left_hand.release_pose()
	rig.right_hand.release_pose()

## The watch slides round the wrist for the guns whose support pose shows it edge-on, and only then.
func watch_places(rig: VrRig, scale: float) -> void:
	var gun := VrWeapon.new()
	rig.weapon_handler = gun
	var off := func() -> float: return rad_to_deg((rig.origin.global_transform * rig.body.watch_frame()).basis.y.angle_to(rig.watch.global_basis.y))
	for key in ["famas", "mp5sd", "psg1", "m60", "stinger", "nikita", "socom"]:
		var turned: bool = key in ["nikita", "socom"]
		gun.settings = {"grips": "weapon/" + key}
		gun.support = true
		hold(rig, key, Transform3D(Basis.IDENTITY, Vector3(0.10, 1.40, -0.28) * scale).scaled_local(Vector3.ONE * scale))
		run(rig, true, 5)
		if turned: check(off.call() > 1.0 and off.call() < 59.0, "%s: the watch jumps to its second place" % key)
		run(rig, true, 60)
		check(rig.watch.supported_gun == "weapon/" + key, "The watch does not know the %s" % key)
		check(absf(float(off.call()) - (60.0 if turned else 0.0)) < 0.1, "%s: the watch is turned %.0f degrees round the wrist" % [key, off.call()])
		if turned:
			var room := strap_room(rig, sleeve(rig.body), [-0.006, -0.0035, 0.0035])
			check(room.x > -0.0005 and room.y < 0.003, "%s: the turned strap is %.4f to %.4f m off the cuff" % [key, room.x, room.y])
			room = strap_room(rig, sleeve(rig.body), [-0.010, 0.010])
			# The sleeve past the cuff gives with the bent hand, away from the strap's edge.
			check(room.x > -0.0005 and room.y < 0.010, "%s: the turned strap's edges are %.4f to %.4f m off the sleeve" % [key, room.x, room.y])
			VrWatch.turn_on_wrist = false
			run(rig)
			check(is_zero_approx(off.call()), "The watch turns with its switch off")
			VrWatch.turn_on_wrist = true
			run(rig)
		# The left hand is the gun hand: its watch stays.
		gun.main_side = "left"
		run(rig)
		check(is_zero_approx(off.call()) and rig.watch.supported_gun.is_empty(), "%s in the left hand moves its watch" % key)
		gun.main_side = "right"
		run(rig)
		gun.support = false
		run(rig)
		check(is_zero_approx(off.call()) and rig.watch.supported_gun.is_empty(), "%s let go: the watch did not come back" % key)
	# The body off: on the glove as ever, gun or not.
	gun.support = true
	run(rig)
	run(rig, false, 1)
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place) and rig.watch.supported_gun.is_empty() and rig.watch.strap_shape == VrWatch.OWN, "Without the body the gun moves the watch")
	rig.weapon_handler = null
	gun.free()
	rig.left_hand.release_pose()
	rig.right_hand.release_pose()
	pose(rig, 1.70, scale)
	run(rig)

func test_on() -> void:
	OS.set_environment("MGS_VR_BODY", "1")
	var rig := build()
	check(rig.body != null and rig.body.get_parent() == rig.origin, "The option on must put the body in the player's space")
	if rig.body == null: return
	var scale := 1480.0 / 1000.0 / 1.70
	var tall := 0.0
	for turn in [Basis.IDENTITY, Basis(Vector3.RIGHT, PI) * Basis(Vector3.UP, 0.7)]:
		rig.origin.global_transform = Transform3D(turn, Vector3(4, -2, 7))
		for offset in [0.0, 80.0, -80.0]:
			rig.height_offset = offset
			for stance in [0, 1, 2]:
				pose(rig, 1.70, scale)
				rig.inventory.stance = stance
				run(rig, true, 120)
				var floor_y := VrRig.body_floor(stance, rig.standing_height, offset)
				var label := "stance %d, height %+.0f cm: " % [stance, offset / 10.0]
				check(rig.body.visible, label + "hidden in gameplay")
				check(absf(rig.body.transform.origin.y - floor_y) < 1e-4, label + "not on Snake's floor")
				var sizes := rig.body.transform.basis.get_scale().x
				if stance == 0: tall = sizes
				check(is_equal_approx(sizes, tall), label + "the stance changed the body's size")
				for side in ["left", "right"]:
					var glove: VrHand = rig.left_hand if side == "left" else rig.right_hand
					check(glove.transform.is_equal_approx(glove.empty_rest_local()), label + "the %s glove moved off the controller" % side)
					var bone: int = rig.body.index["hand" + ("L" if side == "left" else "R")]
					var cuff := (rig.body.skeleton.global_transform * rig.body.skeleton.get_bone_global_pose(bone)).origin
					var wrist := glove.global_transform * VrBody.GLOVE_WRIST
					check(cuff.distance_to(wrist) < 0.001, label + "the %s sleeve is %.4f from the glove" % [side, cuff.distance_to(wrist)])
	rig.height_offset = 0.0
	rig.inventory.stance = 0
	# Not in gameplay, in a menu or in the torture (the rig passes false).
	run(rig, false, 1)
	check(not rig.body.visible, "The body stays in menus and scenes")
	run(rig)
	# At the jeep's gun and in a cardboard box: no legs.
	var legs := func() -> bool: return rig.body.meshes.any(func(mesh: Node) -> bool: return mesh.name.contains("Lower") and (mesh as Node3D).visible)
	check(legs.call(), "The legs are missing")
	rig.native_flags = VrRig.VIEW_M60_GUNNER
	run(rig, true, 1)
	check(not legs.call(), "Legs through the jeep")
	rig.native_flags = 0
	rig.inventory.worn[VrInventory.BOXES[0]] = true
	run(rig, true, 1)
	check(not legs.call(), "Legs through the cardboard box")
	rig.inventory.worn.clear()
	run(rig, true, 1)
	check(legs.call(), "The legs did not come back")
	# The vest sits on the body, in its size, and the harness gives way.
	rig.inventory.armor_worn = true
	rig.inventory.armor_view = Node3D.new()
	rig.inventory.add_child(rig.inventory.armor_view)
	run(rig, true, 1)
	check(rig.inventory.armor_view.global_transform.is_equal_approx(rig.origin.global_transform * rig.body.vest_frame()), "The vest is not on the body")
	check(not rig.body.harness.visible, "The harness shows through the vest")
	rig.inventory.armor_worn = false
	run(rig, true, 1)
	check(rig.body.harness.visible, "The harness did not come back")
	# The watch: over the sleeve's cuff, close to the hand, its case resting on it, however the hand turns.
	for turn in [Basis.IDENTITY, Basis(Vector3.RIGHT, 0.8), Basis(Vector3.UP, -0.7), Basis(Vector3.BACK, 1.2)]:
		pose(rig, 1.70, scale)
		rig.left.transform.basis = turn
		run(rig)
		var into := rig.watch.global_transform.affine_inverse()
		var wrist := into * (rig.left_hand.global_transform * VrBody.GLOVE_WRIST)
		check(wrist.x > 0.035 and wrist.x < 0.060, "The watch is %.3f m behind the wrist, hand %s" % [wrist.x, turn])
		var top := -1.0
		var arm := sleeve(rig.body)
		for point in arm:
			var at: Vector3 = into * (point as Vector3)
			if absf(at.x) < 0.030 and absf(at.z) < 0.020: top = maxf(top, at.y)
		check(top > -0.012 and top < 0.003, "The sleeve is at %.4f m from the watch's case, hand %s" % [top, turn])
		# Snug on the cuff; the strap is wider than the cuff, whose edges step down to the sleeve.
		var room := strap_room(rig, arm, [-0.006, -0.0035, 0.0035])
		check(room.x > -0.0002 and room.y < 0.008, "The strap is %.4f to %.4f m off the cuff, hand %s" % [room.x, room.y, turn])
		room = strap_room(rig, arm, [-0.010, 0.010])
		check(room.x > -0.0005 and room.y < 0.008, "The strap's edges are %.4f to %.4f m off the sleeve, hand %s" % [room.x, room.y, turn])
		check((rig.watch.find_child("Buckle", true, false) as Node3D).scale.is_equal_approx(Vector3.ONE), "The buckle lost its shape")
	check(rig.watch.top_level, "The glove's wrist bone would still move the watch off the sleeve")
	run(rig, false, 1)
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place) and not rig.watch.top_level, "With the body hidden the watch must be on the glove")
	pose(rig, 1.70, scale)
	run(rig)
	cinema(rig)
	rifles(rig, scale)
	support_turns(rig, scale)
	long_guns(rig, scale)
	free_holds(rig, scale)
	pose(rig, 1.70, scale)
	run(rig)
	watch_places(rig, scale)
	empty_cuffs(rig, scale)
	# A hidden glove (torture, tracking off) leaves no sleeve pointing at it.
	rig.left_hand.visible = false
	run(rig)
	check((rig.body.joints.wristL as Vector3).y < 1.2, "The arm of a hidden glove must hang")
	drop(rig)
	finished += 1

func test_off() -> void:
	OS.set_environment("MGS_VR_BODY", "0")
	var rig := build()
	check(rig.body == null, "The option off must not build a body")
	var vest := Node3D.new()
	rig.inventory.armor_worn = true
	rig.inventory.armor_view = vest
	rig.inventory.add_child(vest)
	vest.position = Vector3(1, 2, 3)
	for stance in [0, 1, 2]:
		rig.inventory.stance = stance
		pose(rig, 1.70, 0.871)
		run(rig, true, 3)
		run(rig, false, 3)
	check(vest.position == Vector3(1, 2, 3), "Without a body the vest must keep its own place")
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place), "With the body off the watch must be on the glove")
	for glove in [rig.left_hand, rig.right_hand]:
		check((glove as VrHand).visible and (glove as VrHand).transform.is_equal_approx((glove as VrHand).empty_rest_local()), "The gloves changed with the body off")
	check(rig.origin.find_children("Body", "", true, false).is_empty(), "Something of the body is in the player's space with the option off")
	for part: MeshInstance3D in rig.watch.strap_shapes: check(part.mesh == rig.watch.strap_shapes[part][0], "%s must keep its own shape on the bare glove" % part.name)
	drop(rig)
	OS.set_environment("MGS_VR_BODY", "1")
	finished += 1

func _initialize() -> void:
	await process_frame
	for test in [test_floor, test_on, test_off]:
		var before := failures
		var done := finished
		(test as Callable).call()
		check(finished == done + 1, "%s stopped at a script error" % (test as Callable).get_method())
		print("  %s: %s" % [(test as Callable).get_method(), "ok" if failures == before else "%d failures" % (failures - before)])
	print("arms of %d holds: the nearest to a limit %.1f degrees (%s); longest bone %.2f of its length" % [poses_held, worst_past, worst_pose, longest_arm])
	if failures == 0: print("PASS: vr_body_rig_test")
	quit(1 if failures > 0 else 0)
