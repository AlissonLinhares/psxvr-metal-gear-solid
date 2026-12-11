extends RefCounted

var enabled := true
var pattern_scale := 1.0
## Smooth colour gradients: untextured native primitives (vignettes, fades, flashes) and the
## composed Godot world keep 8 bits per channel instead of the PS1 5-bit output, so gouraud
## gradients no longer show as bands or rings. Textured primitives keep the 5-bit path: frame
## feedback effects (blur, ghost, focus) sample the previous frame as a texture and rely on it.
var smooth_color := false

const SMOOTH_REPLACEMENTS := {
	"bool smoothCard = (samplingFlags & 128u) != 0u && textureMode != 0u;":
		"bool smoothCard = (samplingFlags & 128u) != 0u && textureMode != 0u;\n    bool smoothUntextured = textureMode == 0u;",
	"if ((samplingFlags & 32u) != 0u || smoothCard) {":
		"if ((samplingFlags & 32u) != 0u || smoothCard || smoothUntextured) {",
	"vec3 foreground = smoothCard ? texColor.rgb * floor(vertexColor.rgb * 127.5 + 0.5) / 128.0 : modColor;":
		"vec3 foreground = smoothCard ? texColor.rgb * floor(vertexColor.rgb * 127.5 + 0.5) / 128.0 : (smoothUntextured ? vertexColor.rgb : modColor);",
	# Repeated half/subtractive blends must still settle at exact black: round 8-bit results down.
	"FragColor = vec4(clamp(foreground, 0.0, 1.0), mask);":
		"if (smoothUntextured && colorSemiTrans && isSemiTrans) foreground = floor(foreground * 255.0 + 0.001) / 255.0;\n        FragColor = vec4(clamp(foreground, 0.0, 1.0), mask);",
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
	smooth_color = smooth == "1"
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
