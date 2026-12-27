extends SceneTree
## The startup screen in the headset (vr_loading.gd) stays in front of the player.

const VrLoading = preload("res://vr_loading.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	failures += 1
	push_error(message)

func _initialize() -> void:
	run.call_deferred()

func in_front(view: SubViewport) -> bool:
	var head: Node3D = view.head
	var forward := -head.transform.basis.z
	forward.y = 0
	return view.screen.position.is_equal_approx(head.position + forward.normalized() * view.SCREEN_DISTANCE)

func run() -> void:
	await process_frame
	var texture := root.get_texture()
	check(VrLoading.open(texture) == null, "A loading view opened without a headset")
	var view := VrLoading.new()
	view.setup(texture)
	root.add_child(view)
	view.set_process(false)
	view._process(0.0)
	check(view.screen.mesh.material.get_shader_parameter("screen_texture") == texture, "The screen does not show the desktop window")
	check(in_front(view), "The screen is not in front before tracking starts")
	view.head.transform = Transform3D(Basis(Vector3.UP, 2.5), Vector3(0.4, 1.7, -0.3))
	view._process(0.0)
	check(in_front(view), "The screen did not come to the tracked headset")
	var placed: Transform3D = view.screen.transform
	view.head.transform = Transform3D(Basis(Vector3.UP, 2.9), Vector3(0.5, 1.65, -0.3))
	view._process(0.0)
	check(view.screen.transform == placed, "The screen moves with small head movements")
	view.head.transform = Transform3D(Basis(Vector3.UP, -2.5) * Basis(Vector3.RIGHT, 0.4), Vector3(0.5, 1.65, -0.3))
	view._process(0.0)
	check(in_front(view), "The screen stayed behind a player who turned around")
	check(is_equal_approx(view.screen.transform.basis.y.y, 1.0), "The screen tilts with the head")
	view.free()
	print("MGS_VR_LOADING_TEST failures=%d" % failures)
	quit(1 if failures else 0)
