extends SceneTree

const Vision = preload("res://vision_effects.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var vision := Vision.new()
	check(vision.initialize({}, func(message): check(false, message)).is_empty(), "Night vision compositor rejected")
	check(vision.world != vision.background, "The world and background views share one effect")
	check(not vision.world.enabled and not vision.background.enabled, "Night vision starts active")
	check(vision.update({"vision_mode": 1, "actor_loop_tick": 20}) and vision.world.enabled and vision.background.enabled, "Night vision did not activate both views")
	check(not vision.update({"vision_mode": 1, "actor_loop_tick": 20}), "Paused repeated context reset history")
	vision.update({"vision_mode": 2, "actor_loop_tick": 21})
	check(not vision.world.enabled and not vision.background.enabled, "Night vision leaked into thermal mode")
	vision.update({"vision_mode": 0, "actor_loop_tick": 22})
	check(not vision.world.enabled and not vision.background.enabled, "Night vision stayed active")
	var effect := Vision.NightVision.new()
	check(str(effect.call("validate")).is_empty(), "Default compositor parameters rejected")
	effect.set("gain", INF)
	check(not effect.call("validate").is_empty(), "Nonfinite compositor parameter accepted")
	RenderingServer.call_on_render_thread(vision.release)
	print("MGS_NIGHT_VISION_TEST failures=%d" % failures)
	quit(1 if failures else 0)
