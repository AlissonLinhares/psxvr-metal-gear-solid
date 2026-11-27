extends Node

# Live regression for title LOAD GAME. The original file mode opens the Codec with
# its load request code (1) as the frequency; the renderer used to reject that view
# and exit. This probe rides on a Save/Load UI mod, drives the title to LOAD GAME,
# loads the first save from the PC Save/Load list and waits for the restored stage.

var failures := 0
var title: Node
var save: Node
var runtime: Node
var acknowledgements := 0
var finished_id := 0
var result := ""

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func _ready() -> void: run.call_deferred()

func wait_for(predicate: Callable, description: String, seconds: int = 45) -> bool:
	var deadline := Time.get_ticks_msec()+seconds*1000
	while not predicate.call() and Time.get_ticks_msec()<deadline and not runtime.shutting_down:
		await get_tree().process_frame
	var ok: bool = predicate.call()
	check(ok,description)
	return ok

func press(actions: Node, ui: Control, path: String) -> bool:
	var button: Button = ui.get_node(path)
	check(button.is_visible_in_tree() and not button.disabled,"Button unavailable: "+path)
	if failures: return false
	var before := acknowledgements
	button.pressed.emit()
	if not await wait_for(func():return acknowledgements>before,"No native acknowledgement for "+path):
		print("MGS_TITLE_LOAD_STATE error=%s snapshot=%s"%[actions.last_error,JSON.stringify(actions.get_snapshot())])
		return false
	check(result.is_empty(),"Native rejected "+path+": "+result)
	print("MGS_TITLE_LOAD_CLICK "+path)
	return result.is_empty()

func title_ready(mode: int) -> bool:
	var snapshot: Dictionary = title.get_snapshot()
	return snapshot.get("active",false) and snapshot.get("mode",-1)==mode and snapshot.get("revision",0)>0 and not title.is_pending()

func save_ready(state: int) -> bool:
	var snapshot: Dictionary = save.get_snapshot()
	return snapshot.get("active",false) and snapshot.get("state",-1)==state and not save.is_pending()

func run() -> void:
	var api := get_tree().get_first_node_in_group("mgs_visual_api_v1")
	while api == null or api.get_title_actions() == null:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("mgs_visual_api_v1")
	if api.has_meta("title_load_probe_started"): return
	api.set_meta("title_load_probe_started",true)
	reparent(get_tree().root)
	title=api.get_title_actions()
	save=api.get_save_actions()
	runtime=title.get_parent()
	for provider in [title,save]: provider.action_finished.connect(func(id,error):finished_id=id;result=error;acknowledgements+=1)
	await flow()
	print("MGS_TITLE_LOAD_LIVE failures=%d stage=%s frames=%d"%[failures,runtime.native_context.current.get("stage",""),runtime.frame_number])
	runtime.request_close()

func flow() -> void:
	if not await wait_for(func():return title.get_snapshot().get("active",false) and title.get_snapshot().get("revision",0)>0,"Title did not accept input"): return
	if title.get_snapshot().get("mode",0) in [0,1] and not await press(title,runtime.title.ui,"Title/SkipIntro/Interact"): return
	if not await wait_for(func():return title_ready(6),"Press Start did not finish opening"): return
	if not await press(title,runtime.title.ui,"Title/PressStart/Interact"): return
	if not await wait_for(func():return title_ready(7),"Main menu not ready"): return
	var id: int = title.request("select",1)
	check(id>0,"LOAD GAME selection rejected")
	if not id or not await wait_for(func():return finished_id==id and title.get_snapshot().get("selection",-1)==1,"LOAD GAME not selected"): return
	if not await press(title,runtime.title.ui,"Menu/LoadGame/Interact"): return
	# Native now enters abst with the Codec in file mode; the renderer used to abort here.
	if not await wait_for(func():return save_ready(0),"PC Save/Load list did not open"): return
	var codec: Dictionary = runtime.codec_actions.pending
	print("MGS_TITLE_LOAD_CODEC mode=%s frequency=%s stage=%s"%[codec.get("mode",-1),codec.get("frequency",-1),runtime.native_context.current.get("stage","")])
	if not await wait_for(func():return not runtime.save_load.ui._state.get("entries",[]).is_empty(),"PC Save/Load list has no saves"): return
	runtime.save_load.ui._move_cursor(-30)
	if not await press(save,runtime.save_load.ui,"SaveList/Save0/Activate"): return
	if not await wait_for(func():return save_ready(4),"Load did not finish"): return
	check(save.get_snapshot().message in [1,6],"Native load failed")
	if not await press(save,runtime.save_load.ui,"Dialog/Continue"): return
	await wait_for(func():
		var stage: String = runtime.native_context.current.get("stage","")
		return not stage in ["","init","title","abst"] and runtime.scene_view.scene_stage==stage and runtime.scene_view.current_instances>0,"Loaded save did not restore a gameplay stage",90)
	if failures: return
	var loaded_tick: int = runtime.native_context.current.actor_loop_tick
	await wait_for(func():return runtime.native_context.current.actor_loop_tick>=loaded_tick+120,"Native clock stopped after load")
