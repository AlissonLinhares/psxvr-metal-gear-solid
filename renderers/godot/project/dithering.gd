extends RefCounted

var enabled := true
var pattern_scale := 1.0
## Full colour: every native primitive (untextured, textured, blended, frame-feedback copies) and
## the composed Godot world keep 8 bits per channel instead of the PS1 5-bit output, with no
## ordered dither, so gradients, vignettes and textured effects no longer show bands or rings.
## The PS1 colour scale is kept: untextured 8-bit colour c is shown as c / 248 (PS1: (c >> 3) / 31)
## and textures are modulated as tex * col8 / 128 (PS1: (tex5 * col8) >> 7), so white stays 255 and
## black stays 0. Textured and blended results are rounded down to 8 bits, like the PS1 shifts, so
## repeated fades and feedback copies (blur, ghost, focus) still decay to exact black.
## Always on (user decisions 2026-12-11: VR cinematics band badly with 5 bits; textured effects too).
## There is no setting; MGS_GODOT_SMOOTH_COLOR=0 exists only so the tests can check the original
## 5-bit path ("1" is accepted for launchers built while it was an option).
var smooth_color := true

const SMOOTH_REPLACEMENTS := {
	"bool smoothCard = (samplingFlags & 128u) != 0u && textureMode != 0u;":
		"bool smoothCard = (samplingFlags & 128u) != 0u && textureMode != 0u;\n    const bool smoothColor = true;",
	"if ((samplingFlags & 32u) != 0u || smoothCard) {":
		"if ((samplingFlags & 32u) != 0u || smoothCard || smoothColor) {",
	"vec3 foreground = smoothCard ? texColor.rgb * floor(vertexColor.rgb * 127.5 + 0.5) / 128.0 : modColor;":
		"vec3 foreground = smoothCard ? texColor.rgb * floor(vertexColor.rgb * 127.5 + 0.5) / 128.0\n"
		+ "            : textureMode == 0u ? min(vertexColor.rgb * (255.0 / 248.0), vec3(1.0))\n"
		+ "            : min(texColor.rgb * min(floor(vertexColor.rgb * 127.5 + 0.5), vec3(255.0)) / 128.0, vec3(1.0));",
	# Round modulated and blended 8-bit results down (PS1 shifts truncate) so fades and feedback
	# copies reach black; a plain untextured colour keeps the nearest 8-bit level (128 -> 132).
	"FragColor = vec4(clamp(foreground, 0.0, 1.0), mask);":
		"foreground = clamp(foreground, 0.0, 1.0);\n"
		+ "        if (textureMode != 0u || (colorSemiTrans && isSemiTrans)) foreground = floor(foreground * 255.0 + 0.001) / 255.0;\n"
		+ "        FragColor = vec4(foreground, mask);",
}

func configure_environment() -> String:
	var mode := OS.get_environment("MGS_GODOT_DITHERING")
	if mode not in ["", "0", "1"]:
		return "MGS_GODOT_DITHERING must be 0 or 1"
	var smooth := OS.get_environment("MGS_GODOT_SMOOTH_COLOR")
	if smooth not in ["", "0", "1"]:
		return "MGS_GODOT_SMOOTH_COLOR must be 0 or 1"
	var scale := OS.get_environment("MGS_GODOT_DITHER_SCALE")
	if not scale.is_empty() and not scale.is_valid_float():
		return "MGS_GODOT_DITHER_SCALE must be a number between 0.25 and 4.0"
	pattern_scale = 1.0 if scale.is_empty() else float(scale)
	if not is_finite(pattern_scale) or pattern_scale < 0.25 or pattern_scale > 4.0:
		return "MGS_GODOT_DITHER_SCALE must be between 0.25 and 4.0"
	enabled = mode != "0"
	smooth_color = smooth != "0"
	return ""

func adapt_fragment(source: String) -> String:
	var replacements := {
		"int(gl_FragCoord.x)": "int(gl_FragCoord.x / %.8f)" % pattern_scale,
		"int(gl_FragCoord.y)": "int(gl_FragCoord.y / %.8f)" % pattern_scale,
		"float off = ditherMatrix[dy][dx];": "float off = 0.0;",
	}
	for anchor in replacements:
		if source.count(anchor) != 1: return ""
	for anchor in SMOOTH_REPLACEMENTS:
		if source.count(anchor) != 1: return ""
	if pattern_scale != 1.0:
		for anchor in ["int(gl_FragCoord.x)", "int(gl_FragCoord.y)"]:
			source = source.replace(anchor, replacements[anchor])
	if not enabled:
		var anchor := "float off = ditherMatrix[dy][dx];"
		source = source.replace(anchor, replacements[anchor])
	if smooth_color:
		for anchor in SMOOTH_REPLACEMENTS:
			source = source.replace(anchor, SMOOTH_REPLACEMENTS[anchor])
	return source
