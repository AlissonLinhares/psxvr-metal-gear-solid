extends SceneTree

const Dithering = preload("res://dithering.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	var settings := Dithering.new()
	OS.unset_environment("MGS_GODOT_DITHERING")
	OS.unset_environment("MGS_GODOT_DITHER_SCALE")
	OS.unset_environment("MGS_GODOT_SMOOTH_COLOR")
	check(settings.configure_environment().is_empty() and settings.enabled and settings.pattern_scale == 1.0
		and settings.smooth_color, "Default environment must parse and always use full colour")
	var original := FileAccess.get_file_as_string("res://.generated/psx.frag.glsl")
	var smooth := settings.adapt_fragment(original)
	check(not smooth.is_empty() and smooth != original and smooth.contains("const bool smoothColor = true;")
		and smooth.contains("|| smoothCard || smoothColor) {"),
		"Default settings must route every primitive (untextured, textured, feedback) through the 8-bit path")
	check(smooth.contains("textureMode == 0u ? min(vertexColor.rgb * (255.0 / 248.0), vec3(1.0))")
		and smooth.contains("min(texColor.rgb * min(floor(vertexColor.rgb * 127.5 + 0.5), vec3(255.0)) / 128.0, vec3(1.0))"),
		"Full colour must keep the PS1 colour scale for untextured and textured primitives")
	check(smooth.contains("if (textureMode != 0u || (colorSemiTrans && isSemiTrans)) foreground = floor(foreground * 255.0 + 0.001) / 255.0;"),
		"Textured and blended 8-bit results must round down so fades and feedback copies settle at black")
	var smooth_branch := smooth.substr(smooth.find("|| smoothCard || smoothColor) {"))
	smooth_branch = smooth_branch.substr(0, smooth_branch.find("return;"))
	check(not smooth_branch.contains("modColor") and not smooth_branch.contains("31.0"),
		"The full colour branch must not use the 5-bit, dithered modColor")
	OS.set_environment("MGS_GODOT_SMOOTH_COLOR", "0")
	check(settings.configure_environment().is_empty() and not settings.smooth_color
		and settings.adapt_fragment(original) == original, "Test-only smooth opt-out must preserve the shader")
	check(settings.adapt_fragment("#version 450\nvoid main() {}\n").is_empty(),
		"Changed shader layout must fail explicitly")
	check(settings.adapt_fragment(original + original).is_empty(),
		"Ambiguous shader anchors must fail explicitly")
	for scale in ["0.25", "0.5", "1.0", "1.3", "1.4", "4.0"]:
		OS.set_environment("MGS_GODOT_DITHER_SCALE", scale)
		check(settings.configure_environment().is_empty() and settings.pattern_scale == float(scale),
			"Fractional scale rejected: " + scale)
	for scale in ["0", "-1", "0.24", "4.01", "NaN", "inf", "1e999", "1,3", "1.3x"]:
		OS.set_environment("MGS_GODOT_DITHER_SCALE", scale)
		check(not settings.configure_environment().is_empty(), "Invalid scale accepted: " + scale)
	OS.unset_environment("MGS_GODOT_DITHER_SCALE")
	OS.set_environment("MGS_GODOT_DITHERING", "0")
	check(settings.configure_environment().is_empty() and not settings.enabled, "Explicit dithering opt-out ignored")
	OS.set_environment("MGS_GODOT_DITHERING", "false")
	check(not settings.configure_environment().is_empty(), "Invalid toggle must fail explicitly")
	OS.unset_environment("MGS_GODOT_DITHERING")
	OS.set_environment("MGS_GODOT_SMOOTH_COLOR", "1")
	check(settings.configure_environment().is_empty() and settings.smooth_color, "Older launchers passing 1 must keep smooth colour")
	OS.set_environment("MGS_GODOT_SMOOTH_COLOR", "yes")
	check(not settings.configure_environment().is_empty(), "Invalid smooth colour override must fail explicitly")
	OS.unset_environment("MGS_GODOT_SMOOTH_COLOR")
	if failures == 0: print("PASS: dithering settings validation and strict shader adaptation")
	quit(0 if failures == 0 else 1)
