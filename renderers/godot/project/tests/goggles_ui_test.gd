extends SceneTree

const State = preload("res://goggles_state.gd")
const Assets = preload("res://original_ui_assets.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func packet(mode: int = 1, flags: int = 7) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(68)
	for entry in [[0, 1], [4, 3], [8, mode], [12, flags], [16, 4095], [20, 12], [24, 7]]: bytes.encode_u32(entry[0], entry[1])
	bytes.encode_s32(36, -12)
	bytes.encode_s32(40, 20)
	for index in range(52, 68): bytes[index] = 1
	return bytes

func state_checks() -> void:
	var state := State.new()
	state.session_id = PackedByteArray()
	state.session_id.resize(16)
	state.session_id.fill(1)
	var bytes := packet()
	check(state.apply(bytes, {"epoch": 3}).is_empty(), "Valid goggles state rejected")
	check(state.current.is_empty(), "UI changed before native FRAME")
	check(state.present(3).heading == 4095 and state.current.offsets[1] == Vector2(-12, 20), "UI fields changed on presentation")
	check(state.present(4).is_empty(), "UI leaked across native epoch")
	for change in [[0, 2], [4, 2], [8, 3], [12, 8], [16, 4096], [24, 8], [36, 21], [52, 0]]:
		var malformed := bytes.duplicate()
		malformed.encode_u32(change[0], change[1])
		check(not state.apply(malformed, {"epoch": 3}).is_empty(), "Malformed UI accepted at offset %d" % change[0])
	check(not state.apply(bytes.slice(0, 67), {"epoch": 3}).is_empty(), "Short UI packet accepted")
	check(not state.apply(packet(0, 0), {"epoch": 3}).is_empty(), "Inactive UI with heading accepted")

func load_assets() -> Dictionary:
	var arguments := Array(OS.get_cmdline_user_args()).filter(func(argument): return not argument.begins_with("--"))
	if not arguments.is_empty():
		var directory: String = arguments[0]
		var catalog = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("catalog.json")))
		return {"root": directory, "assets": catalog.assets, "disc": int(catalog.disc)}
	var fixture := preload("res://tests/original_ui_test.gd").new()
	var source: Dictionary = fixture.fixture()
	check(fixture.failures == 0, "Cannot create original UI fixture")
	var catalog := {}
	for filename in Assets.SHARED.values():
		var identity: String = "mgs/integral-j/disc1/stage/init/" + filename
		catalog[identity] = source[fixture.FONT if filename.ends_with(".r") else fixture.LAYOUT].duplicate(true)
		catalog[identity].contentId = "sha256:" + (identity + "\n" + "a".repeat(64)).sha256_text()
	var directory: String = fixture.ROOT
	fixture.free()
	return {"root": directory, "assets": catalog, "disc": 1}

func run() -> void:
	state_checks()
	var originals := load_assets()
	var presenter := preload("res://goggles_presenter.gd").new()
	root.add_child(presenter)
	check(presenter.initialize({}, originals.root, originals.assets, originals.disc).is_empty(), "Cannot initialize the goggles UI")
	var scene: Control = presenter.ui
	var scan := scene.get_node("NightVision/Indicators/Scan") as Label
	var vector := scene.get_node("NightVision/Indicators/Vector0") as Label
	check(scan.get_theme_font("font").get_meta("mgs_retail_derived", false), "Original font missing")
	check(scan.position == Vector2(41, 42), "Original SCAN layout changed")
	check(scene.get_node("NightVision/Indicators/Mode").position == Vector2(137, 42), "Original MODE layout changed")
	presenter.state.session_id.resize(16)
	presenter.state.session_id.fill(1)
	check(presenter.state.apply(packet(), {"epoch": 3}).is_empty(), "Cannot parse active UI")
	presenter.present(3, true)
	check(presenter.visible and vector.text == "16376", "Native heading vector differs")
	check(scene.get_node("NightVision/SightLayer1").position == Vector2(-12, 20), "Native sight movement lost")
	check(scene.get_node("NightVision").visible and not scene.get_node("ThermalVision").visible, "Wrong goggles mode")
	presenter.ui.call("detach_originals")
	check(not scan.has_theme_font_override("font"), "Detaching kept the original font of the previous disc")
	var custom_theme := Theme.new()
	var custom_font := SystemFont.new()
	custom_theme.set_font("font", "Label", custom_font)
	presenter.ui.theme = custom_theme
	check(presenter.bind_originals().is_empty(), "Cannot bind UI with a custom theme")
	check(presenter.ui.get_node("NightVision/Indicators/Scan").get_theme_font("font") == custom_font, "Original font replaced the custom Godot theme")
	presenter.state.apply(packet(2), {"epoch": 3})
	presenter.present(3, true)
	check(presenter.visible and scene.get_node("ThermalVision").visible and not scene.get_node("NightVision").visible, "The UI cannot render the thermal state")
	presenter.present(3, false)
	check(not presenter.visible, "Disabled native display left goggles visible")
	presenter.free()
	print("MGS_GOGGLES_UI_TEST failures=%d" % failures)
	quit(1 if failures else 0)
