extends SceneTree
## Headset fire (vr_effects.gd): every effect starts, ends and leaves nothing behind.

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var effects = load("res://vr_effects.gd").new()
	root.add_child(effects)
	effects.setup(1)
	for kind in [effects.BLAST, effects.BLAST_MINI, effects.BLAST_TINY, effects.BLAST_HIGH, effects.IMPACT]:
		var before: int = effects.particles.size()
		effects.start(kind, Vector3(1, 2, 3), Vector3.ZERO if kind != effects.IMPACT else Vector3.BACK, Vector3.UP)
		check(effects.particles.size() > before, "Effect %d drew nothing" % kind)
	effects.start(99, Vector3.ZERO, Vector3.ZERO, Vector3.UP)
	effects.flash(Transform3D.IDENTITY, 1.0)
	effects.flash(Transform3D.IDENTITY, 1.0, 0.15)
	for shot in 60: effects.flash(Transform3D.IDENTITY, 1.0)
	check(effects.particles.size() <= effects.LIMIT and effects.lights.size() <= effects.LIGHTS, "Effects are not limited")
	for frame in 400: effects.update(1.0 / 90.0)
	check(effects.particles.is_empty() and effects.lights.is_empty(), "Effects did not end")
	await process_frame
	check(effects.get_child_count() == 0, "Effect nodes left behind")
	effects.free()
	print("PASS: vr_effects_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(failures)
