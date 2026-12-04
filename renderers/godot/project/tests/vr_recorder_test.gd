extends SceneTree
## "Record gameplay" (vr_recorder.gd): records a shaking head for a few seconds with a
## stand-in for the native audio part and checks that an MP4 appears and the camera sits
## exactly on the eye. Needs a real renderer (not --headless) and MGS_VR_ENCODER
## (build/windows-x86-godot/mgs-vr-encoder.exe). Output: MGS_VR_RECORD_DIR or user://recorder_test.

const Recorder = preload("res://vr_recorder.gd")
const SECONDS := 3.0
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	OS.set_environment("MGS_VR_RECORD", "1")
	var folder := OS.get_environment("MGS_VR_RECORD_DIR")
	if folder.is_empty():
		folder = ProjectSettings.globalize_path("user://recorder_test")
		OS.set_environment("MGS_VR_RECORD_DIR", folder)
	DirAccess.make_dir_recursive_absolute(folder)
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	var scene := Node3D.new()
	root.add_child(scene)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.position = Vector3(0, 1.6, -3)
	scene.add_child(box)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	scene.add_child(light)
	var head := Camera3D.new()
	scene.add_child(head)
	head.current = true
	var recorder: Node = Recorder.new()
	root.add_child(recorder)
	recorder.setup(root.world_3d)
	check(not recorder.failed, "The recorder did not start (MGS_VR_ENCODER=%s)" % recorder.encoder)
	if recorder.failed:
		quit(1)
		return
	var began := Time.get_ticks_msec()
	var previous := began
	var audio: FileAccess
	while Time.get_ticks_msec() - began < SECONDS * 1000.0:
		await process_frame
		var now := Time.get_ticks_msec()
		var t := (now - began) / 1000.0
		head.rotation = Vector3(0.0, sin(t * 0.8) * 0.4, sin(t * 37.0) * 0.05)
		head.position = Vector3(0, 1.6 + sin(t * 37.0) * 0.02, 0)
		recorder.update((now - previous) / 1000.0, head, null, Vector3.UP)
		# The native side: audio part 1, written as the game plays.
		if audio == null and recorder.audio_part() == 1:
			audio = FileAccess.open(folder.path_join(".mgs-vr-audio-1.part"), FileAccess.WRITE)
			audio.store_buffer(_header())
		if audio != null:
			audio.store_buffer(_tone(now - previous))
			audio.flush()
		previous = now
		# No headset here: the recorder follows the head camera exactly.
		check(recorder.camera.global_transform.is_equal_approx(head.global_transform.orthonormalized()), "The recorder camera is not on the eye")
	recorder.finish(5.0)
	audio.close()
	DirAccess.rename_absolute(folder.path_join(".mgs-vr-audio-1.part"), folder.path_join(".mgs-vr-audio-1.wav"))
	var deadline := Time.get_ticks_msec() + 15000
	var outputs: Array = []
	while Time.get_ticks_msec() < deadline:
		outputs = Array(DirAccess.get_files_at(folder)).filter(func(name: String) -> bool: return name.ends_with(".mp4"))
		var leftovers := Array(DirAccess.get_files_at(folder)).filter(func(name: String) -> bool: return name.begins_with("."))
		if outputs.size() == 1 and leftovers.is_empty(): break
		await process_frame
	check(outputs.size() == 1, "Expected one MP4 in %s, found %s" % [folder, outputs])
	if outputs.size() == 1:
		var size := FileAccess.open(folder.path_join(outputs[0]), FileAccess.READ).get_length()
		check(size > 10000, "The MP4 is too small: %d bytes" % size)
		print("Recorded %s (%d bytes)" % [folder.path_join(outputs[0]), size])
	print("vr_recorder_test: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)

static func _header() -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(44)
	data.encode_u32(0, 0x46464952)
	data.encode_u32(8, 0x45564157)
	data.encode_u32(12, 0x20746d66)
	data.encode_u32(16, 16)
	data.encode_u16(20, 1)
	data.encode_u16(22, 2)
	data.encode_u32(24, 44100)
	data.encode_u32(28, 44100 * 4)
	data.encode_u16(32, 4)
	data.encode_u16(34, 16)
	data.encode_u32(36, 0x61746164)
	return data

static var phase := 0
static func _tone(milliseconds: int) -> PackedByteArray:
	var frames := milliseconds * 441 / 10
	var data := PackedByteArray()
	data.resize(frames * 4)
	for i in frames:
		var sample := int(sin(TAU * 440.0 * phase / 44100.0) * 8000.0)
		phase += 1
		data.encode_s16(i * 4, sample)
		data.encode_s16(i * 4 + 2, sample)
	return data
