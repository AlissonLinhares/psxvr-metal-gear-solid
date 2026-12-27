extends SceneTree
## Snake's VR body (vr_body.gd): on and off, height and scale for short and tall players at several
## world scales and floors, gloves that never move and never cut through the sleeve, elbows that
## stay out of the chest and the floor, feet that stay planted, and every stance.

const VrBody = preload("res://vr_body.gd")
const VrHand = preload("res://vr_hand.gd")
const LAYER := 1 << 16
const STEP := 1.0 / 90.0

var failures := 0
## Tests that ran to their last line: a script error ends one early without a failure.
var finished := 0
var origin := Node3D.new()
var body: VrBody
var gloves := {}

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func turned(yaw: float, pitch := 0.0, roll := 0.0) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), deg_to_rad(roll)))

## Gloves in front of a player `eyes` tall (real metres), at `scale`; the wrists are palm-high.
func place_gloves(eyes: float, scale: float, right_turn := Basis.IDENTITY, left_turn := Basis.IDENTITY) -> void:
	for side in gloves:
		var sign := 1.0 if side == "right" else -1.0
		var turn: Basis = right_turn if side == "right" else left_turn
		gloves[side].transform = Transform3D(turn, Vector3(0.20 * sign, eyes - 0.42, -0.42) * scale).scaled_local(Vector3.ONE * scale)

func glove_frames() -> Dictionary:
	return {"right": gloves.right.transform, "left": gloves.left.transform}

## Another player puts the headset on: the learned height starts over.
func fresh() -> void:
	body.measured = false
	body.update(false, Transform3D.IDENTITY, Vector3.FORWARD, 0.0, 0, {}, 1.0, STEP)

## Holds one pose for a while, as the rig does every frame.
func hold(eyes: Transform3D, floor_y: float, stance: int, scale: float, frames := 60, forward := Vector3.FORWARD) -> void:
	for i in frames: body.update(true, eyes, forward, floor_y, stance, glove_frames(), scale, STEP)

## A joint of the solved pose in the origin's frame.
func joint(name: String) -> Vector3:
	return body.transform * (body.joints[name] as Vector3)

## The origin-frame positions of the skinned vertices that `keep` accepts, with their bones.
func skinned(side: String) -> Array:
	var points: Array = []
	var bones := [body.index["hand" + side], body.index["wrist" + side], body.index["fore" + side]]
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
			binds[i] = [bone, body.transform * body.skeleton.get_bone_global_pose(bone) * view.skin.get_bind_pose(i)]
		for v in vertices.size():
			var at := Vector3.ZERO
			var near := false
			for k in per:
				var weight := weights[v * per + k]
				if weight <= 0.0: continue
				var bind: Array = binds[skin[v * per + k]]
				if bones.has(bind[0]): near = true
				at += (bind[1] as Transform3D) * vertices[v] * weight
			if near: points.append(at)
	return points

func test_model() -> void:
	check(VrBody.enabled(), "The body must be on unless the launcher turns it off")
	OS.set_environment("MGS_VR_BODY", "0")
	check(not VrBody.enabled(), "MGS_VR_BODY=0 must turn the body off")
	OS.set_environment("MGS_VR_BODY", "1")
	check(VrBody.enabled(), "MGS_VR_BODY=1 must turn the body on")
	check(not body.visible, "The body must stay hidden until gameplay shows it")
	var triangles := 0
	for mesh in body.meshes:
		var view := mesh as MeshInstance3D
		check(view.layers == LAYER, "%s is not on the headset's layer only: the game's own cameras would see it" % view.name)
		check(view.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s casts a shadow into the game" % view.name)
		var paint := view.mesh.surface_get_material(0) as StandardMaterial3D
		var shade := VrBody.SUIT_SHADE if view.name.begins_with("Suit") else VrBody.GEAR_SHADE
		check(paint != null and paint.albedo_texture != null and paint.albedo_color.srgb_to_linear().is_equal_approx(shade), "%s has not its shade" % view.name)
		triangles += view.mesh.surface_get_array_index_len(0) / 3
	check(triangles > 15000 and triangles < 30000, "The body has %d triangles" % triangles)
	finished += 1

## Height and scale: players of 1.45 to 1.95 m (eyes), small and big worlds, a raised or lowered floor.
func test_height_and_scale() -> void:
	for scale in [1.0, 0.871, 0.6]:
		for eyes in [1.45, 1.60, 1.70, 1.85, 1.95]:
			for floor_y in [0.0, -0.10, 0.15]:
				fresh()
				# The height adjustment moves the floor; the player's eyes are above it by the sum.
				var above: float = eyes - floor_y
				place_gloves(eyes, scale)
				hold(Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0) * scale), floor_y * scale, 0, scale)
				var label := "eyes %.2f floor %.2f scale %.2f: " % [eyes, floor_y, scale]
				var fitted := clampf(above, VrBody.MIN_EYES, VrBody.MAX_EYES)
				check(absf(body.standing_eyes - fitted) < 0.005, label + "learned %.3f" % body.standing_eyes)
				var size := body.transform.basis.get_scale()
				check(size.is_equal_approx(Vector3.ONE * size.x) and absf(size.x - scale * fitted / VrBody.EYE_HEIGHT) < 0.005, label + "body scale %s" % size)
				if above > VrBody.MAX_EYES: continue
				for side in ["R", "L"]:
					var sole: float = (body.transform * Vector3(0, body.joints["sole" + side], 0)).y / scale - floor_y
					check(absf(sole) < 0.012, label + "sole %s is %.3f m from the floor" % [side, sole])
				# The neck keeps its place under the eyes, the hips stay half way up.
				var neck: float = (joint("neck").y / scale - floor_y) / above
				check(neck > 0.88 and neck < 0.94, label + "neck at %.2f of the eyes' height" % neck)
				var hips: float = (joint("hips").y / scale - floor_y) / above
				check(hips > 0.53 and hips < 0.62, label + "hips at %.2f of the eyes' height" % hips)
	finished += 1

## The fitted height follows a taller player quickly, and a look down or a squat changes nothing.
func test_height_learning() -> void:
	fresh()
	place_gloves(1.6, 1.0)
	hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.60, 0)), 0.0, 0, 1.0, 10)
	hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.82, 0)), 0.0, 0, 1.0, 180)
	check(absf(body.standing_eyes - 1.82) < 0.01, "The body did not grow with the player: %.3f" % body.standing_eyes)
	hold(Transform3D(turned(0, -60), Vector3(0, 1.10, -0.2)), 0.0, 0, 1.0, 90 * 10)
	check(absf(body.standing_eyes - 1.82) < 0.01, "A real squat changed the body's size: %.3f" % body.standing_eyes)
	# A menu hides the body; it comes back in the same size even if the player sits by then.
	body.update(false, Transform3D.IDENTITY, Vector3.FORWARD, 0.0, 0, {}, 1.0, STEP)
	hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.30, 0)), 0.0, 0, 1.0, 30)
	check(absf(body.standing_eyes - 1.82) < 0.01, "A menu changed the body's size: %.3f" % body.standing_eyes)
	for stance in [1, 2]: hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)), 0.0, stance, 1.0, 30)
	check(absf(body.standing_eyes - 1.82) < 0.01, "Snake's crouch or crawl changed the body's size: %.3f" % body.standing_eyes)
	finished += 1

## The gloves are the player's hands: never moved, the wrist always in them, no cut through the sleeve.
func test_gloves() -> void:
	var worst := 0.0
	for scale in [1.0, 0.871]:
		for eyes in [1.50, 1.70, 1.90]:
			fresh()
			for turn in [[0, 0, 0], [30, 0, 0], [-30, 0, 0], [0, 45, 0], [0, -45, 0], [0, 0, 80], [0, 0, -80], [40, 40, 60], [-35, -40, -70]]:
				place_gloves(eyes, scale, turned(turn[0], turn[1], turn[2]), turned(-turn[0], turn[1], -turn[2]))
				var before := glove_frames()
				hold(Transform3D(turned(0, -30), Vector3(0, eyes, 0) * scale), 0.0, 0, scale, 40)
				var label := "eyes %.2f scale %.2f hand %s: " % [eyes, scale, turn]
				check(before.right == gloves.right.transform and before.left == gloves.left.transform, label + "the body moved a glove")
				for side in ["R", "L"]:
					var glove: Transform3D = gloves["right" if side == "R" else "left"].transform
					var wrist := glove * VrBody.GLOVE_WRIST
					check(joint("wrist" + side).distance_to(wrist) / scale < 0.004, label + "sleeve %s ends %.3f m from the glove" % [side, joint("wrist" + side).distance_to(wrist) / scale])
					var bone := body.transform * body.skeleton.get_bone_global_pose(body.index["hand" + side])
					check(bone.origin.distance_to(wrist) / scale < 0.001, label + "the cuff %s left the glove" % side)
					check(absf(bone.basis.get_scale().x - scale) < 0.002, label + "the cuff %s has another size than the glove: %s" % [side, bone.basis.get_scale()])
				# Every vertex of the sleeve near the hand, in the glove's own frame: in front of the
				# cuff's lip (z = 0.173) none may be inside the hand.
				for side in ["R", "L"]:
					var into: Transform3D = (gloves["right" if side == "R" else "left"].transform as Transform3D).affine_inverse()
					var lip := 1.0
					for point in skinned(side):
						var at: Vector3 = into * (point as Vector3)
						if at.z < 0.02 or Vector2(at.x / 0.024, at.y / 0.036).length() > 1.0: continue
						lip = minf(lip, at.z)
					worst = maxf(worst, 0.1729 - lip)
	check(worst < 0.004, "The sleeve reaches %.1f mm past the cuff into the glove" % (worst * 1000.0))
	print("sleeve past the cuff's lip: %.1f mm" % (worst * 1000.0))
	finished += 1

## The side the solved elbow is on (metres above the arm or towards the chest; 0 = below or outside).
func elbow_wrong(side: String) -> float:
	var shoulder: Vector3 = body.joints["shoulder" + side]
	return VrBody.elbow_wrong((body.joints["elbow" + side] as Vector3) - shoulder, (body.joints["wrist" + side] as Vector3) - shoulder, Vector3.RIGHT if side == "R" else Vector3.LEFT, 0.0)

## Hands as real arms hold them (elbow down or out, wrist and forearm within their reach): the elbow is
## never above the arm or on its inner side, and the wrist keeps its limits.
func test_natural_arms() -> void:
	check(VrBody.elbow_wrong(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT, 0.0) == 0.0 and VrBody.elbow_wrong(Vector3.RIGHT, Vector3.FORWARD, Vector3.RIGHT, 0.0) == 0.0, "Down and out must be free for the elbow")
	check(VrBody.elbow_wrong(Vector3.UP, Vector3.FORWARD, Vector3.RIGHT, 0.0) > 0.9 and VrBody.elbow_wrong(Vector3.LEFT, Vector3.FORWARD, Vector3.RIGHT, 0.0) > 0.9, "Up and in must be closed to the elbow")
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var pushed := 0
	var over := 0
	fresh()
	for i in 400:
		for side in gloves:
			var sign := 1.0 if side == "right" else -1.0
			var shoulder := Vector3(sign * 0.20, 1.47, 0.06)
			var at := shoulder
			var pole := Vector3.ZERO
			for attempt in 200:
				at = shoulder + (Vector3(sign * random.randf_range(-0.10, 0.65), random.randf_range(0.9, 1.95), random.randf_range(-0.6, 0.1)) - shoulder).limit_length(0.56)
				var along := (at - shoulder).normalized()
				pole = Vector3(sign * random.randf_range(0.1, 0.8), -random.randf_range(0.3, 1.0), 0.3)
				pole = (pole - along * along.dot(pole)).normalized()
				if pole.y <= 0.0 and pole.x * sign >= 0.0 and (pole.z > -0.1 or along.y > 0.0): break
			var elbow: Vector3 = VrBody.bend(shoulder, at, 0.29, 0.28, pole)[0]
			var back := (elbow - at).normalized()
			var thumb := (-pole + back * pole.dot(back)).normalized().rotated(back, deg_to_rad(random.randf_range(-65, 65)))
			var turn := Basis(thumb.cross(back), thumb, back) * Basis(Vector3.UP, deg_to_rad(random.randf_range(-40, 40))) * Basis(Vector3.RIGHT, deg_to_rad(random.randf_range(-18, 18)))
			gloves[side].transform = Transform3D(turn, at - turn * VrBody.GLOVE_WRIST)
		hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0)), 0.0, 0, 1.0, 30)
		for side in ["R", "L"]:
			# A joint at its limit may push an elbow a little up or in: seldom, and never far.
			if elbow_wrong(side) > 0.025: pushed += 1
			check(elbow_wrong(side) < 0.10, "Elbow %s is %.3f m up or in" % [side, elbow_wrong(side)])
			var wrist: Vector3 = gloves["right" if side == "R" else "left"].transform * VrBody.GLOVE_WRIST
			var into := (gloves["right" if side == "R" else "left"].transform as Transform3D).basis.orthonormalized().inverse()
			var bent := VrBody.wrist_bend(into * (joint("elbow" + side) - wrist).normalized())
			if past_wrist(bent, side): over += 1
	check(pushed <= 16, "%d of 800 elbows are more than 25 mm up or in" % pushed)
	check(over <= 8, "%d of 800 natural hands bend the wrist past its limits" % over)
	print("natural hands past the wrist's limits: %d of 800" % over)
	finished += 1

## Past the 80 degrees to the palm, 70 back, 20 to the thumb and 30 away of a person's wrist.
func past_wrist(bent: Vector2, side: String) -> bool:
	var palm := rad_to_deg(bent.x) * (-1.0 if side == "R" else 1.0)
	return palm > 80.5 or palm < -70.5 or rad_to_deg(bent.y) > 20.5 or rad_to_deg(bent.y) < -30.5

## Any reach: the elbow keeps out of the chest and the floor, and the arm still ends in the glove.
## Many of these hands are impossible: there the elbow stays right and the wrist takes the rest.
func test_elbows() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var pushed := 0
	var inside := 0
	var reaches := 0
	var over := 0
	fresh()
	for i in 400:
		var eyes := 1.70
		for side in gloves:
			var sign := 1.0 if side == "right" else -1.0
			var at := Vector3(sign * random.randf_range(-0.10, 0.65), eyes - random.randf_range(-0.25, 0.95), random.randf_range(-0.72, -0.12))
			# Within the reach of real arms (0.62 m from the shoulder to the wrist).
			var shoulder := Vector3(sign * 0.20, eyes - 0.23, 0.10)
			at = shoulder + (at - shoulder).limit_length(0.62)
			gloves[side].transform = Transform3D(turned(random.randf_range(-35, 35), random.randf_range(-50, 50), random.randf_range(-70, 70)), at)
			gloves[side].transform.origin = at - gloves[side].transform.basis * VrBody.GLOVE_WRIST
		hold(Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0)), 0.0, 0, 1.0, 25)
		for side in ["R", "L"]:
			var sign := 1.0 if side == "R" else -1.0
			var elbow: Vector3 = body.torso.affine_inverse() * (body.joints["elbow" + side] as Vector3)
			if elbow.y < 1.42 and elbow.y > 0.95 and elbow.x * sign < 0.17 and absf(elbow.z) < 0.11:
				inside += 1
			var wrist: Vector3 = gloves["right" if side == "R" else "left"].transform * VrBody.GLOVE_WRIST
			if joint("wrist" + side).distance_to(wrist) < 0.005: reaches += 1
			var back := (gloves["right" if side == "R" else "left"].transform as Transform3D).basis.orthonormalized().inverse() * (joint("elbow" + side) - wrist).normalized()
			var bent := VrBody.wrist_bend(back)
			if past_wrist(bent, side): over += 1
			if elbow_wrong(side) > 0.045: pushed += 1
			check(elbow_wrong(side) < 0.10, "Elbow %s is %.3f m up or in" % [side, elbow_wrong(side)])
			check(joint("elbow" + side).y > 0.03, "Elbow %s in the floor" % side)
	check(pushed <= 16, "%d of 800 elbows are more than 45 mm up or in" % pushed)
	check(inside <= 1, "%d of 800 elbows went into the chest" % inside)
	check(over < 200, "%d of 800 wrists bend past their limits" % over)
	check(reaches == 800, "Only %d of 800 arms reached their glove" % reaches)
	finished += 1

## Crouched, crawling and back: body above the floor, knees bent, chest down.
func test_stances() -> void:
	for eyes in [1.55, 1.70, 1.85]:
		fresh()
		place_gloves(eyes, 1.0)
		hold(Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0)), 0.0, 0, 1.0)
		var tall := joint("hips").y
		# The game lowers its floor under a standing player: crouched 42 %, crawling 80 % of the eyes.
		for state in [[1, 0.42 * 1.70], [2, 0.80 * 1.70], [1, 0.42 * 1.70], [0, 0.0]]:
			hold(Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0)), state[1], state[0], 1.0, 90)
			var label := "eyes %.2f stance %d: " % [eyes, state[0]]
			var hips: float = joint("hips").y - state[1]
			if state[0] == 0: check(absf(hips - tall) < 0.01, label + "did not stand up again: %.2f" % hips)
			if state[0] == 1: check(hips < 0.75 and hips > 0.2, label + "hips at %.2f" % hips)
			if state[0] == 2: check(hips < 0.30 and hips > 0.05, label + "hips at %.2f" % hips)
			for side in ["R", "L"]:
				for part in ["knee", "ankle", "sole"]:
					var height: float = (body.joints[part + side] if part == "sole" else (body.joints[part + side] as Vector3).y)
					check(height > -0.012, label + "%s %s is %.3f m under the floor" % [part, side, height])
				for bone in [["thigh", "shin", 0.449], ["shin", "foot", 0.460]]:
					var length := body.skeleton.get_bone_global_pose(body.index[bone[0] + side]).origin.distance_to(body.skeleton.get_bone_global_pose(body.index[bone[1] + side]).origin)
					var wanted: float = (body.rest[bone[0] + side] as Transform3D).origin.distance_to((body.rest[bone[1] + side] as Transform3D).origin)
					check(absf(length - wanted) < 0.003, label + "%s %s changed its length: %.3f, not %.3f" % [bone[0], side, length, wanted])
	finished += 1

## Walking: planted feet do not slide, both step, and the stride follows the speed. Also upside down
## (the renderer's world has its up axis pointing down) and side steps along a wall.
func test_walk() -> void:
	for flip in [Basis.IDENTITY, Basis(Vector3.RIGHT, PI)]:
		for way in [[Vector3.FORWARD, 1.2], [Vector3.FORWARD, 3.0], [Vector3.RIGHT, 0.8]]:
			fresh()
			place_gloves(1.7, 1.0)
			origin.transform = Transform3D(flip, Vector3(3, 1, -2))
			hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0)), 0.0, 0, 1.0, 20)
			var steps := {"R": 0, "L": 0}
			var slide := 0.0
			var farthest := 0.0
			var last := {}
			for i in 360:
				origin.position += flip * (way[0] as Vector3) * float(way[1]) * STEP
				hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0)), 0.0, 0, 1.0, 1)
				for side in ["R", "L"]:
					var foot: Dictionary = body.feet[side]
					var at: Vector3 = foot.at
					if last.has(side):
						if float(foot.time) >= 1.0 and float(last[side][1]) >= 1.0: slide = maxf(slide, at.distance_to(last[side][0]))
						if float(foot.time) < 1.0 and float(last[side][1]) >= 1.0: steps[side] += 1
					last[side] = [at, foot.time]
					if i > 60:
						var ankle := joint("ankle" + side)
						farthest = maxf(farthest, Vector2(ankle.x - joint("hips").x, ankle.z - joint("hips").z).length())
			var label := "walking %s at %.1f m/s: " % [way[0], way[1]]
			check(slide < 0.0005, label + "a planted foot slid %.4f m in a frame" % slide)
			check(steps.R >= 4 and steps.L >= 4 and absi(steps.R - steps.L) <= 2, label + "steps %s" % steps)
			check(farthest < 0.75, label + "a foot trails %.2f m behind the hips" % farthest)
	origin.transform = Transform3D.IDENTITY
	# Standing still after it: the feet come home and rest.
	hold(Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0)), 0.0, 0, 1.0, 120)
	var rest: Vector3 = body.feet.R.at
	hold(Transform3D(Basis.IDENTITY, Vector3(0.01, 1.7, 0)), 0.0, 0, 1.0, 60)
	check((body.feet.R.at as Vector3) == rest, "The feet fidget under a player who stands still")
	finished += 1

## Hidden and shown again, without gloves, worn vest, stealth, legs hidden.
func test_states() -> void:
	fresh()
	check(not body.visible, "Off gameplay the body must be hidden")
	body.update(true, Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0)), Vector3.FORWARD, 0.0, 0, {}, 1.0, STEP)
	check(body.visible and joint("wristR").y < 1.2, "Without gloves the arms must hang")
	body.wear_vest(true)
	check(not body.harness.visible, "The harness shows through the vest")
	var vest := body.vest_frame()
	check(vest.origin.y > 0.85 and vest.origin.y < 1.1, "The vest is off the chest: %s" % vest.origin)
	body.wear_vest(false)
	check(body.harness.visible, "The harness did not come back")
	body.set_cloak(true, 1.0)
	for mesh in body.meshes: check((mesh as MeshInstance3D).material_override != null, "Stealth left a part of the body visible")
	body.set_cloak(false, 1.0)
	for mesh in body.meshes: check((mesh as MeshInstance3D).material_override == null, "Stealth stayed on the body")
	body.show_legs(false)
	var hidden := 0
	for mesh in body.meshes: hidden += 0 if (mesh as MeshInstance3D).visible else 1
	check(hidden == 2, "Hiding the legs hid %d parts" % hidden)
	body.show_legs(true)
	# Nothing in the pose may become infinite, wherever the hands are.
	for at in [Vector3.ZERO, Vector3(0, 1.7, 0), Vector3(0, 1.46, 0), Vector3(9, 9, 9)]:
		for side in gloves: gloves[side].transform = Transform3D(Basis.IDENTITY, at)
		hold(Transform3D(turned(0, -90), Vector3(0, 1.7, 0)), 0.0, 0, 1.0, 3)
		for bone in body.skeleton.get_bone_count():
			check(body.skeleton.get_bone_global_pose(bone).is_finite(), "%s broke with the hands at %s" % [body.skeleton.get_bone_name(bone), at])
	finished += 1

func _initialize() -> void:
	root.add_child(origin)
	await process_frame
	body = VrBody.new()
	var error := body.setup(LAYER)
	check(error.is_empty(), error)
	origin.add_child(body)
	for side in ["left", "right"]:
		var hand := VrHand.new()
		origin.add_child(hand)
		check(hand.load_hand(side, LAYER).is_empty(), "%s glove did not load" % side)
		gloves[side] = hand
	if error.is_empty():
		for test in [test_model, test_height_and_scale, test_height_learning, test_gloves, test_natural_arms, test_elbows, test_stances, test_walk, test_states]:
			var before := failures
			var done := finished
			var started := Time.get_ticks_msec()
			(test as Callable).call()
			check(finished == done + 1, "%s stopped at a script error" % (test as Callable).get_method())
			print("  %s: %s (%d ms)" % [(test as Callable).get_method(), "ok" if failures == before else "%d failures" % (failures - before), Time.get_ticks_msec() - started])
	if failures == 0: print("PASS: vr_body_test")
	quit(1 if failures > 0 else 0)
