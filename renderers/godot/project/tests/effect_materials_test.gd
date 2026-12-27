extends SceneTree

const Registry = preload("res://mod_registry.gd")
const Effects = preload("res://effect_materials.gd")
const WorldEffects = preload("res://world_effects.gd")
const TEXTURE = "mgs/integral-j/disc1/stage/s00a/1234.p"
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	# The game's own effects: no overrides, so every effect keeps its shaders.
	var original := Effects.new()
	check(original.initialize({}).is_empty() and original.definitions.is_empty(), "The original effects need an override")
	for shaders in [[WorldEffects.SHADER, WorldEffects.DEPTH_SHADER], [WorldEffects.FOOTPRINT_SHADER, WorldEffects.DEPTH_SHADER]]:
		var pair := original.pair(TEXTURE, shaders[0], shaders[1])
		check(pair.size() == 2 and pair[0].shader == shaders[0] and pair[1].shader == shaders[1], "An original effect lost its shaders")
		for shader in shaders: check(Effects.validate_shader(shader).is_empty(), "An original effect shader breaks the native geometry contract")
	check("blend_sub" in WorldEffects.FOOTPRINT_SHADER.code, "Footprints lost their subtractive shader")
	check_override()
	check_errors()
	print("MGS_EFFECT_MATERIALS_TEST failures=%d" % failures)
	quit(1 if failures else 0)

func check_override() -> void:
	var directory := "user://effect-materials-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(directory)
	var material := ShaderMaterial.new()
	material.shader = WorldEffects.SHADER
	material.set_shader_parameter("quad_count", 3)
	var path := directory.path_join("effect.tres")
	check(ResourceSaver.save(material, path) == OK, "Cannot save the effect fixture")
	var loaded := Effects.new()
	check(loaded.initialize({Effects.SNOW: {"material": path, "depth_shader": WorldEffects.DEPTH_SHADER.resource_path}}).is_empty(), "Valid effect material rejected")
	var pair := loaded.pair(Effects.SNOW, WorldEffects.FOOTPRINT_SHADER, WorldEffects.SHADER)
	check(pair[0] != loaded.definitions[Effects.SNOW].material and pair[0].shader == WorldEffects.SHADER, "Runtime shared or ignored the source material")
	check(pair[1].shader == WorldEffects.DEPTH_SHADER and pair[1].get_shader_parameter("quad_count") == 3, "Depth lost the material's parameters")
	material.next_pass = ShaderMaterial.new()
	var unsupported := directory.path_join("next-pass.tres")
	ResourceSaver.save(material, unsupported)
	check("next_pass" in Effects.new().initialize({Effects.SNOW: {"material": unsupported, "depth_shader": WorldEffects.DEPTH_SHADER.resource_path}}), "Unsupported next_pass accepted")

func check_errors() -> void:
	var manifest := {"schema": 1, "id": "test.effects", "root": "user://", "effects": {"unknown": {}}}
	check("Unknown world-effect" in Registry.new().register_manifest({}, manifest), "Unknown effect identity accepted")
	var shader := Shader.new()
	shader.code = "shader_type spatial; void fragment() { ALBEDO = vec3(1.0); }"
	check("native input" in Effects.validate_shader(shader), "Shader without native geometry contract accepted")
