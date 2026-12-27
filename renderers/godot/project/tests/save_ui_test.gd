extends SceneTree

var failures := 0
func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func packet() -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(164)
	for pair in [[0,1],[4,3],[24,1],[28,1],[32,1],[36,0],[40,0],[48,1],[52,7],[56,1],[60,0],[64,1],
		[68,7],[72,1],[76,24],[80,2],[84,2],[88,0],[92,1],[96,1]]: data.encode_u32(pair[0],pair[1])
	for index in 16: data[8+index]=7
	for index in 4: data[100+index]="Dock".to_ascii_buffer()[index]
	return data

func state_checks() -> void:
	var state := preload("res://save_state.gd").new()
	state.session_id.resize(16)
	state.session_id.fill(7)
	check(state.apply(packet(),{"epoch":3}).is_empty(),"Valid save rejected")
	check(state.current.is_empty(),"Save committed before FRAME")
	check(state.present(3).entries[0].location=="Dock","Location absent")
	for pair in [[0,2],[4,4],[8,0],[24,2],[28,0],[36,2],[40,5],[44,12],[48,31],[52,8],[56,2],[60,2],[64,2],[68,0],[72,100],[76,60],[80,3],[84,5],[88,2],[92,64],[96,2],[100,255]]:
		var invalid := packet()
		invalid.encode_u32(pair[0],pair[1])
		check(not state.apply(invalid,{"epoch":3}).is_empty(),"Invalid save accepted: "+str(pair))
	check(not state.apply(packet().slice(0,-1),{"epoch":3}).is_empty(),"Truncated save accepted")
	check(state.pending.entries[0].location=="Dock","Rejected save mutated state")
	check(state.present(4).is_empty(),"Save survived epoch change")
	var hello := PackedByteArray()
	hello.resize(40)
	for pair in [[0,0x3152474d],[4,15],[8,22],[12,20],[16,16777215],[20,16777215]]: hello.encode_u32(pair[0],pair[1])
	var gate := preload("res://session_gate.gd").new()
	gate.capabilities=16777215
	gate.configure_token("00".repeat(16))
	check(gate.accept(1,hello).is_empty() and gate.accept(24,PackedByteArray()).is_empty(),"Save negotiation failed")
	gate=preload("res://session_gate.gd").new()
	gate.capabilities=16777215
	gate.configure_token("00".repeat(16))
	hello.encode_u32(8,21)
	check(not gate.accept(1,hello).is_empty(),"Old minor accepted save UI")

func run() -> void:
	state_checks()
	var directory := ProjectSettings.globalize_path("res://../../../.local/godot-content")
	var catalog = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("catalog.json")))
	var viewport := SubViewport.new()
	viewport.size=Vector2i(960,672)
	root.add_child(viewport)
	var presenter := preload("res://save_presenter.gd").new()
	viewport.add_child(presenter)
	check(presenter.initialize({},directory,catalog.assets,1).is_empty(),"Cannot initialize the saves")
	presenter.ui.get_node("Title").position+=Vector2(3,2)
	presenter.ui.get_node("Dialog/Cancel").position.x-=4
	presenter.fit_screen(Rect2(0,0,960,672))
	presenter.state.session_id.resize(16)
	presenter.state.session_id.fill(7)
	check(presenter.state.apply(packet(),{"epoch":3}).is_empty(),"Cannot apply save packet")
	presenter.present(3,true)
	check(presenter.ui.get_node("Title").position==Vector2(29,26),"Title placement lost")
	check(presenter.ui.get_node("Dialog/Cancel").position.x==126,"Button placement lost")
	for name in ["Confirm","Cancel","Continue"]:
		var button: Button = presenter.ui.get_node("Dialog/"+name)
		check(button.position.y+button.size.y<58,"Button taller than its row")
	check(presenter.ui.get_node("SaveList/Save0/Details").text=="01:24   /   Normal","Wrong save details")
	var state: Dictionary = presenter.state.current.duplicate(true)
	state.state=2
	presenter.ui.apply_native_state(state)
	check(presenter.ui.get_node("Dialog/Choices").text.contains("[ CANCEL ]"),"Overwrite defaults to destructive choice")
	state.state=0
	state.loading=1
	state.can_create=0
	presenter.ui.apply_native_state(state)
	check(not presenter.ui.get_node("NewSave").visible,"Load screen offers New Save")
	if DisplayServer.get_name() != "headless":
		for tick in 3:
			viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		DirAccess.make_dir_recursive_absolute("res://.generated/save-ui")
		check(image.save_png("res://.generated/save-ui/dialog.png")==OK,"Cannot save rendered dialog")
		check(image.get_pixel(170,160).get_luminance()>0.05,"Save row highlight missing")
	presenter.present(4,true)
	check(not presenter.visible,"Stale save dialog visible")
	viewport.free()
	print("MGS_SAVE_UI_TEST failures=%d"%failures)
	quit(1 if failures else 0)
