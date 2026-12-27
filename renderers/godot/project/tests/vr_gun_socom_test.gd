extends SceneTree
## SOCOM VR model (vr_gun_socom.glb from assets/vr_models/blender/weapons/socom_mk23.py): the parts the
## firearm needs are found, sizes are real-world, and the pistol cycle works with it
## (12 + 1 chambered, slide locks back on the last shot, rack chambers again).

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const PARTS := ["Frame", "Barrel", "Slide", "Trigger", "Hammer", "SlideStop", "Safety", "Decocker", "MagRelease", "LAM", "Suppressor"]

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func bounds(node: Node3D, top: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for mesh in node.find_children("*", "MeshInstance3D", true, false) + ([node] if node is MeshInstance3D else []):
		var box: AABB = VrGuns._relative(mesh, top) * (mesh as MeshInstance3D).get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result

func run() -> void:
	var guns := VrGuns.new()
	var parts := guns.build(0, 1)
	check(not parts.is_empty(), "SOCOM model did not load")
	if parts.is_empty():
		quit(1)
		return
	var model: Node3D = parts.model
	root.add_child(model)
	for name in PARTS:
		check(model.find_child(name, true, false) != null, "SOCOM part missing: " + name)
	check(parts.slide != null and parts.slide.name == "Slide", "Slide not found")
	check(parts.magazine_mesh != null, "Magazine mesh not split off")
	check(model.find_child("Magazine", true, false) == null, "Magazine left inside the gun body")
	var suppressor := model.find_child("Suppressor", true, false) as Node3D
	check(suppressor != null and not suppressor.visible, "Suppressor should start hidden")
	check(parts.slide_axis.is_equal_approx(Vector3(0, 0, 1)), "Slide should move straight back (+Z)")
	# Real-world size (H&K Mk23: ~245 mm long, ~150 mm tall, ~39 mm wide), without suppressor.
	var size := Vector3.ZERO
	var whole := AABB()
	var first := true
	for name in ["Frame", "Barrel", "Slide", "Hammer"]:
		var box := bounds(model.find_child(name, true, false) as Node3D, model)
		whole = box if first else whole.merge(box)
		first = false
	size = whole.size
	print("SOCOM size m: ", size)
	check(size.z > 0.22 and size.z < 0.27, "SOCOM length not real-world: %f" % size.z)
	check(size.y > 0.13 and size.y < 0.17, "SOCOM height not real-world: %f" % size.y)
	check(size.x > 0.028 and size.x < 0.045, "SOCOM width not real-world: %f" % size.x)
	var muzzle: Vector3 = VrGuns.config(0).muzzle
	check(absf(muzzle.z - whole.position.z) < 0.01, "Muzzle point not at the barrel tip")
	model.queue_free()

	# Pistol cycle with the SOCOM model.
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right)
	gun.set_native(0, 13, 13, 40)
	gun._build_gun()
	check(gun.gun != null, "SOCOM firearm not built")
	check(gun.chambered and gun.seated_rounds == 12, "SOCOM not drawn as 12 + 1 chambered")
	for shot in range(13):
		gun.set_native(0, 12 - shot, 13, 39 - shot)
	check(not gun.chambered and gun.slide_locked, "Slide did not lock back after the last round")
	check(is_equal_approx(gun.slide_back, 0.05), "Locked slide not held fully back")
	check(not gun.fires(), "Empty, locked gun can still fire")
	gun._drop_gun()

	# Suppressor: a yellow guide in front of the barrel while the other hand offers it, the
	# model's own part once the game fitted it, and shots leave from its end.
	gun.set_native(-1, 0, 0, 0)
	gun.set_native(0, 13, 13, 40)
	gun._build_gun()
	gun.held = true
	check(gun.suppressor_ghost != null and not gun.suppressor_ghost.visible, "Suppressor guide missing or shown without a suppressor offered")
	var fit = gun.suppressor_fit()
	check(fit is Transform3D, "A bare SOCOM offers no suppressor fit")
	if fit is Transform3D:
		var along: Vector3 = gun.gun.global_transform.affine_inverse() * (fit as Transform3D).origin
		check(along.z < (VrGuns.config(0).muzzle as Vector3).z and absf(along.x) < 0.01, "Suppressor guide not in front of the barrel: %s" % along)
	gun.show_suppressor_fit(2)
	check(gun.suppressor_ghost.visible and gun.suppressor_material.albedo_color.a > 0.5, "Touching guide not shown brighter")
	gun.show_suppressor_fit(0)
	check(not gun.suppressor_ghost.visible, "Guide did not hide")
	gun.take_request()
	gun.set_suppressed(true)
	check(gun.suppressor_part.visible and not gun.suppressor_ghost.visible and gun.suppressor_fit() == null, "Fitted suppressor not shown, or still offered")
	check(gun.take_request() == 13, "Fitting (native SOCOM rebuilt, magazine refilled) did not set the magazine again")
	var muzzle_at: Vector3 = gun.gun.global_transform.affine_inverse() * gun.muzzle().origin
	check(muzzle_at.is_equal_approx(VrGuns.config(0).muzzle_suppressed), "Shots do not leave from the suppressor's end")
	gun.set_suppressed(false)
	gun.set_native(0, 13, 13, 40) # the native side confirms the count it was sent
	gun._drop_gun()
	VrGuns.suppressed = true
	var fitted := guns.build(0, 1)
	check((fitted.model.find_child("Suppressor", true, false) as Node3D).visible, "Copies of a suppressed SOCOM (hip, backpack) hide the suppressor")
	check(VrGuns.view_key(1, 0) != "1:0", "Cached SOCOM views are not rebuilt when the suppressor goes on")
	fitted.model.free()
	VrGuns.suppressed = false

	# Rifles from the same scripts: FA-MAS and PSG1 load with their parts and real lengths,
	# and their bolts close on an empty chamber instead of locking open.
	for weapon in [1, 9]:
		var rifle := guns.build(weapon, 1)
		check(not rifle.is_empty() and rifle.slide != null and rifle.magazine_mesh != null, "Rifle %d parts missing" % weapon)
		if rifle.is_empty(): continue
		var length := bounds(rifle.model, rifle.model).size.z
		print("rifle %d length m: %f" % [weapon, length])
		check(length > (0.70 if weapon == 1 else 1.10) and length < (0.82 if weapon == 1 else 1.30), "Rifle %d length not real-world" % weapon)
		rifle.model.free()
	# Launchers: no slide, the missile is the removable part.
	for weapon in [3, 4]:
		var launcher := guns.build(weapon, 1)
		check(not launcher.is_empty() and launcher.slide == null and launcher.magazine_mesh != null, "Launcher %d parts wrong" % weapon)
		if launcher.is_empty(): continue
		var length := bounds(launcher.model, launcher.model).size.z
		# The missile fits inside the tube.
		var missile: Vector3 = (launcher.magazine_transform * (launcher.magazine_mesh as Mesh).get_aabb()).size
		check(missile.z < length and maxf(missile.x, missile.y) < 0.11, "Launcher %d missile size wrong" % weapon)
		print("launcher %d length m: %f" % [weapon, length])
		check(length > (0.85 if weapon == 3 else 1.45) and length < (1.0 if weapon == 3 else 1.6), "Launcher %d length not real-world" % weapon)
		launcher.model.free()
	# VERY EASY: the FA-MAS slot loads the MP5 SD (real ~0.78 m with the fixed stock).
	VrGuns.very_easy = true
	var mp5 := guns.build(1, 1)
	check(not mp5.is_empty() and mp5.slide != null and mp5.magazine_mesh != null, "MP5 SD parts missing")
	if not mp5.is_empty():
		var mp5_length := bounds(mp5.model, mp5.model).size.z
		print("mp5 length m: %f" % mp5_length)
		check(mp5_length > 0.72 and mp5_length < 0.86, "MP5 SD length not real-world")
		check(VrGuns.config(1).file.ends_with("mp5sd.glb"), "VERY EASY did not pick the MP5 SD")
		mp5.model.free()
	VrGuns.very_easy = false
	check(VrGuns.config(1).file.ends_with("famas.glb"), "Normal difficulty did not pick the FA-MAS")
	gun.set_native(1, 26, 26, 120)
	gun._build_gun()
	for shot in range(26):
		gun.set_native(1, 25 - shot, 26, 119 - shot)
	check(not gun.chambered and not gun.slide_locked, "FA-MAS bolt should close on an empty chamber")
	gun._drop_gun()
	print("PASS: vr_gun_socom_test" if failures == 0 else "TEST failures=%d" % failures)
	Cleanup.release(self)
	quit(1 if failures > 0 else 0)
