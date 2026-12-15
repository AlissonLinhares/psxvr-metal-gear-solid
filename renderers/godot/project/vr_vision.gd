extends Node3D
## What the worn goggles and gas mask do to the headset view: night vision and thermal colours on
## both eyes (the flat camera's effects never reached the headset camera) and the rim of the
## eyepieces / visor around each eye; the cardboard boxes put their inside around the head. Child of the headset camera.

const NightVision = preload("res://night_vision_effect.gd")
const VrThermal = preload("res://vr_thermal_effect.gd")
const ThermalSources = preload("res://thermal_sources.gd")
const VrBoxView = preload("res://vr_box_view.gd")
const GAS_MASK := 7
const BOXES := [2, 3, 4]
const COPIED := ["tint", "gain", "black_lift", "contrast", "grain_strength", "hot_tint", "heat_curve"]
## Edge of the view per eye, as tangents from straight ahead: x, y half sizes.
const RIMS := {"goggles": Vector2(0.80, 0.80), "mask": Vector2(0.88, 0.74)}

var night: CompositorEffect
var thermal: CompositorEffect
var compositor := Compositor.new()
var rim := MeshInstance3D.new()
var rim_material := ShaderMaterial.new()
var box := VrBoxView.new()
var mode := 0
var shown := ""

## `flat_night` / `flat_thermal`: the flat view's effects (authored by mods), copied.
func setup(camera: Camera3D, layer: int, flat_night: CompositorEffect = null, flat_thermal: CompositorEffect = null, on_error: Callable = Callable()) -> void:
	night = flat_night.duplicate(true) if flat_night != null else NightVision.new()
	thermal = VrThermal.new()
	if flat_thermal != null:
		for field in COPIED:
			if flat_thermal.get(field) != null: thermal.set(field, flat_thermal.get(field))
	for effect in [night, thermal]:
		# Screen-wide scanlines land on different places in the two eyes: none in the headset.
		if effect.get("scanline_strength") != null: effect.set("scanline_strength", 0.0)
		if on_error.is_valid(): effect.connect("failed", on_error)
		effect.call("set_native_state", 0, 0)
		RenderingServer.call_on_render_thread(Callable(effect, "prepare"))
	var effects: Array[CompositorEffect] = [night, thermal]
	compositor.compositor_effects = effects
	camera.compositor = compositor
	var quad := QuadMesh.new()
	quad.size = Vector2(4, 4)
	var shader := Shader.new()
	# Around the direction each eye looks in, so both eyes see their own eyepiece.
	shader.code = "shader_type spatial; render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled; " + \
		"uniform vec2 half_size = vec2(0.8); " + \
		"void fragment() { float r = length(VERTEX.xy / -VERTEX.z / half_size); ALBEDO = vec3(0.0); ALPHA = smoothstep(0.9, 1.02, r); }"
	rim_material.shader = shader
	rim_material.render_priority = 90
	quad.material = rim_material
	rim.mesh = quad
	rim.position = Vector3(0, 0, -0.5)
	rim.layers = layer
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rim)
	rim.visible = false
	box.setup(layer)
	add_child(box)

## active: the headset shows the game world (not the cinema screen). native_mode: 1 night vision,
## 2 thermal. item: the item the game has equipped.
## worn: the items on beside it (vr_inventory.gd worn_mask, one bit per item id).
func update(active: bool, native_mode: int, item: int, tick: int, world_scale: float = 1.0, worn: int = 0) -> void:
	mode = native_mode if active else 0
	for effect in [night, thermal]:
		if effect != null: effect.call("set_native_state", mode, tick)
	shown = "" if not active else "goggles" if mode != 0 else "mask" if item == GAS_MASK or (worn & (1 << GAS_MASK)) != 0 else ""
	rim.visible = not shown.is_empty()
	box.visible = active and (BOXES.has(item) or (worn & ((1 << 2) | (1 << 3) | (1 << 4))) != 0)
	if box.visible:
		scale = Vector3.ONE * world_scale
		box.follow((get_parent() as Node3D).transform)
	if rim.visible:
		rim_material.set_shader_parameter("half_size", RIMS[shown])
		scale = Vector3.ONE * world_scale

## Layers the headset camera must draw besides the world: the heat copies under thermal goggles.
func extra_layers() -> int:
	return ThermalSources.LAYER if mode == 2 else 0

func release() -> void:
	for effect in [night, thermal]:
		if effect != null: effect.call("release")
