extends SceneTree
## The original map lights (map_lights.gd), created by scene_view.gd from the prepared map data.

const MapLights = preload("res://map_lights.gd")
const LAYOUT = {"lights": [{"id": "1234.l/000", "position": [1000, 2000, 3000], "radius": 2000, "extent": 3000, "color": [80, 180, 130]},
	{"id": "1234.l/001", "position": [-500, 0, 250], "radius": 1000, "extent": 9000, "color": [255, 0, 0]}]}
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	var lights := MapLights.create(LAYOUT)
	check(lights.get_child_count() == 2, "An original light is missing")
	var light: OmniLight3D = lights.get_node("1234_l_000")
	check(light.position == Vector3(1, 2, 3), "The light moved")
	check(light.light_color.is_equal_approx(Color8(80, 180, 130)), "The light colour changed")
	check(light.omni_range == 3.0 and lights.get_node("1234_l_001").omni_range == 2.0, "The range ignores the native radius or extent")
	check(light.omni_attenuation == 1.0 and light.shadow_enabled, "The original falloff or shadows are missing")
	lights.free()
	var empty := MapLights.create({})
	check(empty.get_child_count() == 0, "A map without lights has lights")
	empty.free()
	check(MapLights.validate(LAYOUT, {}).is_empty(), "A map without changes was rejected")
	check(MapLights.validate(LAYOUT, {"1234.l/000": {"light_energy": 2.25}}).is_empty(), "A valid change was rejected")
	for wrong in [{"missing": {"visible": false}}, {"1234.l/000": {"omni_range": 0}}, {"1234.l/000": {"light_energy": NAN}}, {"1234.l/000": {"unknown": 1}}, {"1234.l/000": 3}, []]:
		check(not MapLights.validate(LAYOUT, wrong).is_empty(), "Invalid light change accepted: " + str(wrong))
	print("MGS_MAP_LIGHTS_TEST failures=%d" % failures)
	quit(1 if failures else 0)
