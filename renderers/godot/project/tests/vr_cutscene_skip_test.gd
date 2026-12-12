extends SceneTree
## Cutscene skip (vr_rig.gd skips_cutscene, CUTSCENE_SKIP_BUTTONS): in a native demo only the
## face buttons A, B (right) and X, Y (left) skip. The trigger and the grip never do: they hold
## the guns, and a squeeze as a scene started skipped it by accident (user's choice, 2026-12-12).

const VrRig = preload("res://vr_rig.gd")

## A stand-in controller: the buttons held and the analog trigger and grip.
class FakeController:
	var buttons := {}
	var floats := {}
	func is_button_pressed(action: StringName) -> bool: return buttons.get(action, false)
	func get_float(action: StringName) -> float: return floats.get(action, 0.0)

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func controller(buttons: Array, trigger := 0.0, grip := 0.0) -> FakeController:
	var c := FakeController.new()
	for action in buttons: c.buttons[action] = true
	c.floats[&"trigger"] = trigger
	c.floats[&"grip"] = grip
	# OpenXR also reports trigger/grip as buttons once squeezed; they must not count either.
	if trigger > 0.5: c.buttons[&"trigger_click"] = true
	if grip > 0.5: c.buttons[&"grip_click"] = true
	return c

func run() -> void:
	check(Array(VrRig.CUTSCENE_SKIP_BUTTONS) == [&"ax_button", &"by_button"],
		"The cutscene skip buttons are not exactly A/X and B/Y: %s" % str(VrRig.CUTSCENE_SKIP_BUTTONS))

	check(not VrRig.skips_cutscene(controller([])), "An idle controller skips the cutscene")
	check(VrRig.skips_cutscene(controller([&"ax_button"])), "A / X does not skip the cutscene")
	check(VrRig.skips_cutscene(controller([&"by_button"])), "B / Y does not skip the cutscene")

	# Trigger and grip, alone or together, fully squeezed: no skip.
	check(not VrRig.skips_cutscene(controller([], 1.0, 0.0)), "The trigger skips the cutscene")
	check(not VrRig.skips_cutscene(controller([], 0.0, 1.0)), "The grip skips the cutscene")
	check(not VrRig.skips_cutscene(controller([], 1.0, 1.0)), "Trigger and grip together skip the cutscene")

	# Other buttons that are not skips.
	for action in [&"primary_click", &"menu_button", &"ax_touch", &"by_touch", &"thumbrest_touch"]:
		check(not VrRig.skips_cutscene(controller([action])), "%s skips the cutscene" % action)

	# Holding a gun (trigger and grip squeezed) does not stop a face button from skipping.
	check(VrRig.skips_cutscene(controller([&"by_button"], 1.0, 1.0)), "B / Y does not skip while trigger and grip are held")

	# The rig's cutscene block goes through skips_cutscene and reads no trigger or grip there.
	var source := FileAccess.get_file_as_string("res://vr_rig.gd")
	var start := source.find("# Cutscenes (native demos)")
	check(start >= 0, "vr_rig.gd has no cutscene skip block")
	if start >= 0:
		var block := source.substr(start, source.find("var grip_closed", start) - start)
		check(block.contains("skips_cutscene(controller)"), "The cutscene block does not use skips_cutscene")
		check(not block.contains("trigger") and not block.contains("grip"), "The cutscene block still reads the trigger or the grip:\n" + block)

	if failures == 0: print("PASS: vr_cutscene_skip_test")
	quit(1 if failures > 0 else 0)
