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
const STEP := 1.0 / 90.0
## How far (metres) an elbow may be up or in, and how much more than the least a wrist may bend.
const ELBOW_TOLERANCE := 0.006
const STRAIN_MARGIN := 0.10
## The longest an upper arm may be drawn, of its length in an arm that reaches this far.
const LONGEST_UPPER_ARM := 1.25

var failures := 0
## Tests that ran to their last line: a script error ends one early without a failure.
var finished := 0
## The two-handed guns' poses: hands seen, those with the wrist past its limits, and the worst.
var poses_held := 0
var past_limit := 0
var worst_strain := 0.0
var worst_gap := 0.0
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
				if bind[0] == body.index["foreL"]: near[v] = true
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

## How far (metres) the drawn elbow is above the arm's line, or on its inner side.
func elbow_off(body: VrBody, side: String) -> float:
	return off_line(body.joints["elbow" + side], body.joints["shoulder" + side], body.joints["wrist" + side], outward(body, side))

## The drawn upper arm, of its own length in this reach.
func upper_arm(body: VrBody, side: String) -> float:
	return (body.joints["elbow" + side] as Vector3).distance_to(body.joints["shoulder" + side]) / (body._at("arm" + side).distance_to(body._at("fore" + side)) * float(body.joints["stretch" + side]))

func outward(body: VrBody, side: String) -> Vector3:
	return Vector3(body.torso.basis.x.x, 0, body.torso.basis.x.z).normalized() * (1.0 if side == "R" else -1.0)

func off_line(elbow: Vector3, shoulder: Vector3, wrist: Vector3, out: Vector3) -> float:
	var along := (wrist - shoulder).normalized()
	var aside := (elbow - shoulder).slide(along)
	return maxf(maxf(aside.y, -aside.dot(out)), 0.0)

## The least a wrist can bend (1 = its limits) with an elbow below or outside the arm, clear of the
## chest, and an upper arm no longer than the drawn one: every forearm direction, 2 degrees apart. Nothing of the body's own search is used.
func least_strain(body: VrBody, side: String, glove: Transform3D) -> float:
	var hand := glove.basis.orthonormalized()
	var wrist := glove * VrBody.GLOVE_WRIST
	var out := outward(body, side)
	var sign := 1.0 if side == "R" else -1.0
	var stretch: float = body.joints["stretch" + side]
	var upper := body._at("arm" + side).distance_to(body._at("fore" + side))
	var lower := body._at("fore" + side).distance_to(body._at("hand" + side))
	# The shoulder before it gives way to the elbow.
	var shoulder := body.torso * body._at("arm" + side)
	var way := wrist - shoulder
	shoulder += way.normalized() * 0.045 * smoothstep(0.80, 1.05, way.length() / (upper + lower)) + body.torso.basis.y * 0.035 * smoothstep(0.0, 0.35, wrist.y - shoulder.y)
	upper *= stretch
	lower *= stretch
	var chest := body.torso.affine_inverse()
	var longest := upper * maxf(upper_arm(body, side), VrBody.MAX_UPPER_ARM) + 0.0005
	var least := INF
	for i in range(-90, 90):
		for k in range(-44, 45):
			var flex := deg_to_rad(i * 2.0)
			var aside := deg_to_rad(k * 2.0)
			var strain := Vector2(flex / VrBody.WRIST_FLEX, aside / VrBody.WRIST_SIDE).length()
			if strain >= least: continue
			var elbow := wrist + hand * Vector3(sin(flex) * cos(aside), sin(aside), cos(flex) * cos(aside)) * lower
			var local := chest * elbow
			if local.y < 1.44 and absf(local.z) < 0.12 and local.x * sign < 0.18: continue
			var from := shoulder.move_toward(elbow, clampf(shoulder.distance_to(elbow) - upper, -VrBody.SHOULDER_GIVE, VrBody.SHOULDER_GIVE))
			if from.distance_to(elbow) <= upper * VrBody.MIN_UPPER_ARM or from.distance_to(elbow) > longest or off_line(elbow, from, wrist, out) > VrBody.ELBOW_SLACK: continue
			least = strain
	return least

## A gun's poses turn the glove's wrist bone. The elbow is never up or in; the wrist that is seen keeps
## to a hand's limits, and passes them only where no such elbow would let it, by about the least there is.
func rifles(rig: VrRig, scale: float) -> void:
	pose(rig, 1.70, scale)
	for key in ["famas", "mp5sd", "psg1", "m60", "nikita", "stinger"]:
		for aim in [Vector3.ZERO, Vector3(-0.3, 0.6, 0), Vector3(0.4, -0.4, 0), Vector3(-1, 0, 0)]:
			for low in [0.20, 0.50]:
				hold(rig, key, Transform3D(Basis.from_euler(aim), Vector3(0.10, 1.70 - low, -0.28) * scale).scaled_local(Vector3.ONE * scale))
				run(rig, true, 40)
				for side in ["R", "L"]:
					var glove: VrHand = rig.right_hand if side == "R" else rig.left_hand
					var space := rig.body.skeleton.global_transform
					var wrist := space * rig.body.skeleton.get_bone_global_pose(rig.body.index["hand" + side]).origin
					var elbow := space * rig.body.skeleton.get_bone_global_pose(rig.body.index["fore" + side]).origin
					var bent := VrBody.wrist_bend(glove.visible_frame().basis.orthonormalized().inverse() * (elbow - wrist).normalized())
					var where := "%s aim %s low %.2f: %s" % [key, aim, low, side]
					var strain := Vector2(bent.x / VrBody.WRIST_FLEX, bent.y / VrBody.WRIST_SIDE).length()
					var wrong := elbow_off(rig.body, side)
					check(wrong < ELBOW_TOLERANCE, "%s elbow is %.3f m up or in" % [where, wrong])
					poses_held += 1
					var long := upper_arm(rig.body, side)
					longest_arm = maxf(longest_arm, long)
					check(long < LONGEST_UPPER_ARM, "%s upper arm is drawn %.2f times its length" % [where, long])
					if strain < 1.01: continue
					var least := least_strain(rig.body, side, rig.body.global_transform.affine_inverse() * glove.visible_frame())
					past_limit += 1
					if strain > worst_strain:
						worst_strain = strain
						worst_pose = "%s wrist %.0f and %.0f degrees" % [where, rad_to_deg(bent.x), rad_to_deg(bent.y)]
					worst_gap = maxf(worst_gap, strain - maxf(least, 1.0))
					check(strain - maxf(least, 1.0) < STRAIN_MARGIN, "%s wrist bends %.0f and %.0f degrees (%.2f of its limits), an elbow that fits needs only %.2f" % [where, rad_to_deg(bent.x), rad_to_deg(bent.y), strain, least])
	# The supporting glove turns about its palm, towards its arm.
	hold(rig, "famas", Transform3D(Basis.IDENTITY, Vector3(0.10, 1.50, -0.28) * scale).scaled_local(Vector3.ONE * scale))
	run(rig, true, 1)
	var glove := rig.left_hand
	var to_origin := rig.origin.global_transform.affine_inverse()
	var turn := rig.body.grip_turn("L", to_origin * glove.visible_frame())
	check(is_equal_approx(absf(turn), VrBody.GRIP_TURN), "The supporting glove turns %.0f degrees" % rad_to_deg(turn))
	var palm := func() -> Vector3: return glove.visible_frame() * (glove.rest.affine_inverse() * glove.palm_in_controller)
	var shoulder: Vector3 = rig.origin.global_transform * rig.body.transform * (rig.body.joints.shoulderL as Vector3)
	var away := func() -> float: return glove.visible_frame().basis.z.angle_to(shoulder - glove.visible_frame() * VrBody.GLOVE_WRIST)
	var palm_before: Vector3 = palm.call()
	var away_before: float = away.call()
	glove.turn_on_grip(turn)
	check((palm.call() as Vector3).distance_to(palm_before) < 1e-4, "The palm left the handguard")
	check(away_before - float(away.call()) > 0.2, "The glove turned %.2f rad towards its shoulder" % (away_before - float(away.call())))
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
			check(room.x > 0.0 and room.y < 0.010, "%s: the turned strap's edges are %.4f to %.4f m off the sleeve" % [key, room.x, room.y])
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
					check(glove.transform.is_equal_approx(glove.rest_local()), label + "the %s glove moved off the controller" % side)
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
		check(wrist.x > 0.035 and wrist.x < 0.055, "The watch is %.3f m behind the wrist, hand %s" % [wrist.x, turn])
		var top := -1.0
		var arm := sleeve(rig.body)
		for point in arm:
			var at: Vector3 = into * (point as Vector3)
			if absf(at.x) < 0.030 and absf(at.z) < 0.020: top = maxf(top, at.y)
		check(top > -0.012 and top < 0.002, "The sleeve is at %.4f m from the watch's case, hand %s" % [top, turn])
		# Snug on the cuff; the strap is wider than the cuff, whose edges step down to the sleeve.
		var room := strap_room(rig, arm, [-0.006, -0.0035, 0.0035])
		check(room.x > -0.0002 and room.y < 0.003, "The strap is %.4f to %.4f m off the cuff, hand %s" % [room.x, room.y, turn])
		room = strap_room(rig, arm, [-0.010, 0.010])
		check(room.x > 0.0 and room.y < 0.008, "The strap's edges are %.4f to %.4f m off the sleeve, hand %s" % [room.x, room.y, turn])
		check((rig.watch.find_child("Buckle", true, false) as Node3D).scale.is_equal_approx(Vector3.ONE), "The buckle lost its shape")
	check(rig.watch.top_level, "The glove's wrist bone would still move the watch off the sleeve")
	run(rig, false, 1)
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place) and not rig.watch.top_level, "With the body hidden the watch must be on the glove")
	pose(rig, 1.70, scale)
	run(rig)
	cinema(rig)
	rifles(rig, scale)
	pose(rig, 1.70, scale)
	run(rig)
	watch_places(rig, scale)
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
		check((glove as VrHand).visible and (glove as VrHand).transform.is_equal_approx((glove as VrHand).rest_local()), "The gloves changed with the body off")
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
	print("wrists past their limits: %d of %d, worst %.2f (%s), at most %.2f over the least possible; upper arm at most %.2f of its length" % [past_limit, poses_held, worst_strain, worst_pose, worst_gap, longest_arm])
	if failures == 0: print("PASS: vr_body_rig_test")
	quit(1 if failures > 0 else 0)
