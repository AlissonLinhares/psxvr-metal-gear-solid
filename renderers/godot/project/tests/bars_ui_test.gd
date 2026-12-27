extends SceneTree

const State = preload("res://bars_state.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func packet(count: int = 3) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(32 + count * 72)
	for pair in [[0, 1], [4, 3], [8, count], [12, 72]]: data.encode_u32(pair[0], pair[1])
	for index in range(16, 32): data[index] = 7
	for index in count:
		var offset := 32 + index * 72
		var fields := [16, 16 + 12 * index, 896, 640, 1024, 5, 1, 0, 0x7f8f10, 0x3fdf1f]
		var title := "LIFE"
		if index == 1:
			fields = [16, 28, 768, 768, 1024, 4, 2, 0, 0xc03f1f, 0xff7f1f]
			title = "O2"
		elif index == 2:
			fields = [16, 40, 1400, 1200, 1500, 5, 0, 0, 0x9f6f10, 0x7fdf1f]
			title = "MG-REX"
		for word in fields.size(): data.encode_s32(offset + word * 4, fields[word])
		for character in title.length(): data[offset + 40 + character] = title.unicode_at(character)
	return data

func state_checks() -> State:
	var state := State.new()
	state.session_id.resize(16)
	state.session_id.fill(7)
	var bytes := packet()
	check(state.apply(bytes, {"epoch": 3}).is_empty(), "Valid bars rejected")
	check(state.current.is_empty(), "Bars displayed before frame presentation")
	check(state.present(3).bars.size() == 3, "Multi-bar state lost")
	for change in [[0, 2], [4, 4], [8, 17], [12, 71], [16, 0], [48, -1], [52, 6], [56, 3], [60, 2], [64, 0x1000000]]:
		var malformed := bytes.duplicate()
		malformed.encode_s32(change[0], change[1])
		check(not state.apply(malformed, {"epoch": 3}).is_empty(), "Invalid bar accepted: " + str(change))
	check(not state.apply(bytes.slice(0, bytes.size() - 1), {"epoch": 3}).is_empty(), "Truncated bars accepted")
	check(state.present(4).is_empty(), "Old epoch bars survived")
	state.present(3)
	return state

func run() -> void:
	var state := state_checks()
	var fixture := preload("res://tests/goggles_ui_test.gd").new()
	var originals: Dictionary = fixture.load_assets()
	var presenter := preload("res://bars_presenter.gd").new()
	root.add_child(presenter)
	check(presenter.initialize({}, originals.root, originals.assets, originals.disc).is_empty(), "Cannot initialize the bars")
	var template := presenter.ui.get_node("Life") as Control
	template.position += Vector2(10, 2)
	(template.get_node("Name") as Label).add_theme_color_override("font_color", Color.BLUE)
	presenter.state.session_id = state.session_id
	check(presenter.state.apply(packet(), {"epoch": 3}).is_empty(), "Cannot apply native bars")
	presenter.present(3, true)
	var instances: Dictionary = presenter.ui.get("_instances")
	check(instances.size() == 3 and presenter.visible, "Native bars not instantiated")
	var player: Control = instances["1:LIFE:0"]
	check(player.position == Vector2(26, 18), "Native movement lost the layout offset")
	check(player.get_node("Fill").size.x == 80, "The bar does not show the actual health")
	check(player.get_node("Damage").position.x == 80 and player.get_node("Damage").size.x == 32, "Delayed health segment differs")
	check(player.get_node("Name").get_theme_font("font").get_meta("mgs_retail_derived", false), "Original label font missing")
	check(player.get_node("Name").get_theme_color("font_color") == Color.BLUE, "The bar lost its template text color")
	check(instances["0:MG-REX:0"].get_node("Background").size.x == 187, "Boss maximum ignored")
	check(instances["0:MG-REX:0"].get_node("Fill/Gradient").size.x == 150, "Boss fill stops at player maximum")
	var moved := packet()
	moved.encode_s32(36, -24)
	presenter.state.apply(moved, {"epoch": 3})
	presenter.present(3, true)
	check(player.position == Vector2(26, -22), "Native slide offset did not follow the layout")
	presenter.ui.call("detach_originals")
	template.visible = false
	check(presenter.bind_originals().is_empty(), "Cannot bind hidden template")
	presenter.ui.call("apply_native_state", state.current)
	check(not instances.has("1:LIFE:0"), "Hidden bar became visible")
	presenter.present(3, false)
	check(not presenter.visible, "Disabled display left bars visible")
	presenter.state.apply(packet(0), {"epoch": 3})
	presenter.present(3, true)
	check(not presenter.visible and instances.is_empty(), "Frame reset left stale bars")
	presenter.free()
	fixture.free()
	print("MGS_BARS_UI_TEST failures=%d" % failures)
	quit(1 if failures else 0)
