extends SceneTree

## The renderer plus a player for tests/test_completed_save_load.py. With the 3D scene on, the
## title, save and Codec menus belong to Godot and the game's own pad is held back while they are
## open, so the native probe cannot press their buttons: this presses them, as the player does.

const INTERVAL := 500

var runtime: Node
var next_press := 0

func _initialize() -> void:
	runtime = load("res://main.tscn").instantiate()
	root.add_child(runtime)

func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() < next_press: return false
	for menu: String in ["title_actions", "save_actions", "codec_actions"]:
		if not runtime.get(menu).captures_input(): continue
		next_press = Time.get_ticks_msec() + INTERVAL
		var state: Dictionary = runtime.get(menu).get_snapshot()
		var action := "ui_cancel" if menu == "codec_actions" else "ui_accept"
		# "Press start" and the main menu.
		if menu == "title_actions" and state.mode in [0, 1, 4, 5, 6, 7]: action = "mgs_start"
		print("MGS_TEST_PRESS %s %s mode=%s" % [menu, action, state.get("mode", 0)])
		for pressed: bool in [true, false]:
			var event := InputEventAction.new()
			event.action = action
			event.pressed = pressed
			Input.parse_input_event(event)
		break
	return false
