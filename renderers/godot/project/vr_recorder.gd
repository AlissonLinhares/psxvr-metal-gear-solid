extends Node
## Launcher option "Record gameplay" (MGS_VR_RECORD=1): the whole VR session is recorded
## with the game audio, in 5-minute MP4 files ("<MGS_VR_RECORD_DIR>/MGS VR <date time>.mp4",
## default Videos\RE-INTEGRAL). Nothing to press: it starts with the game and stops when the
## game closes.
##
## A camera on the left eye renders what the headset shows (world, hands, guns, the cinema
## screen in menus and cutscenes) into its own 1920x1080 SubViewport, only at the video
## rate (30 fps). Its position and rotation are smoothed and the horizon is kept level, so
## head shakes do not reach the video. Frames are read back from the GPU asynchronously and
## piped as raw RGBA to mgs-vr-encoder.exe (src/mgs_vr_encoder.c, Windows Media Foundation:
## H.264 + AAC, nothing to install); missing frames repeat the last one, so the video keeps
## wall-clock time.
##
## The game audio is written by the native side while the reply carries MGS_VR_RECORD with
## the part number in the upper 16 bits (src/mgs_vr_record.c); the encoder of that part reads
## it as it grows and puts it in the same MP4.
## MGS_VR_ENCODER: mgs-vr-encoder.exe (set by the launcher).

const PART_SECONDS := 300.0
const SIZE := Vector2i(1920, 1080)
const FPS := 30
# Horizontal field of view of the video (the eye's own view is wider and nearly square).
const FOV := 90.0
const SMOOTH_ROTATION := 0.12
const SMOOTH_POSITION := 0.05
const AUDIO_PREFIX := ".mgs-vr-audio-"
# Raw frames waiting for the encoder; beyond this new frames are dropped (repeated later).
const MAX_QUEUE := 6

var enabled := OS.get_environment("MGS_VR_RECORD") == "1"
var viewport := SubViewport.new()
var camera := Camera3D.new()
var directory := OS.get_environment("MGS_VR_RECORD_DIR")
var encoder := OS.get_environment("MGS_VR_ENCODER")
var part: Part
var part_number := 0
var finishing: Array[Part] = []
var pending_index := -1
var pending_part: Part
var failed := false
var have_pose := false
var smoothed := Transform3D.IDENTITY

## One 5-minute video part: its encoder process, writer thread and frame queue.
class Part extends RefCounted:
	var number := 0
	var stamp := ""
	var video := ""
	var started_at := 0.0
	var stopped_at := 0.0
	var next_index := 0
	var pid := -1
	var pipe: FileAccess
	var writer := Thread.new()
	var mutex := Mutex.new()
	var semaphore := Semaphore.new()
	var queue: Array = []
	var stopping := false
	var frames_written := 0

	func push(index: int, data: PackedByteArray) -> void:
		mutex.lock()
		var accepted := not stopping and queue.size() < MAX_QUEUE
		if accepted: queue.append([index, data])
		mutex.unlock()
		if accepted: semaphore.post()

	func stop() -> void:
		stopped_at = Time.get_ticks_usec() / 1000000.0
		mutex.lock()
		stopping = true
		mutex.unlock()
		semaphore.post()

	## Writer thread: frames to the encoder's stdin; gaps repeat the previous frame.
	func write_frames() -> void:
		var last_index := -1
		var last_data := PackedByteArray()
		while true:
			semaphore.wait()
			mutex.lock()
			var item = queue.pop_front() if not queue.is_empty() else null
			var done := stopping and queue.is_empty() and item == null
			mutex.unlock()
			if item != null:
				var index: int = item[0]
				if index > last_index:
					if last_index >= 0:
						for repeat in mini(index - last_index - 1, FPS * 2): pipe.store_buffer(last_data)
					last_data = item[1]
					pipe.store_buffer(last_data)
					frames_written += 1
					last_index = index
				if pipe.get_error() != OK: break
				continue
			if done: break
		# Closing stdin lets the encoder finish the file.
		pipe.close()

func setup(world: World3D) -> void:
	name = "Recorder"
	if not enabled: return
	if directory.is_empty(): directory = OS.get_system_dir(OS.SYSTEM_DIR_MOVIES).path_join("RE-INTEGRAL")
	DirAccess.make_dir_recursive_absolute(directory)
	viewport.name = "RecorderViewport"
	viewport.size = SIZE
	viewport.world_3d = world
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	camera.near = 0.02
	camera.far = 250.0
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = FOV
	camera.current = true
	viewport.add_child(camera)
	if encoder.is_empty() or not FileAccess.file_exists(encoder):
		failed = true
		push_error("MGS_VR recorder: mgs-vr-encoder.exe was not found (%s): gameplay is not recorded" % encoder)
		return
	print("MGS_VR recording gameplay (%dx%d %d fps, 5-minute files) -> %s" % [SIZE.x, SIZE.y, FPS, directory])

## The native audio part to write: 0 when not recording (vr_rig.gd puts it in the reply).
func audio_part() -> int:
	return part.number if part != null else 0

## Every headset frame from vr_rig.gd: head is the XR camera (its cull mask and environment
## are the eye's); up is the world's up axis.
func update(delta: float, head: Camera3D, interface: XRInterface, up: Vector3) -> void:
	if not enabled or failed: return
	_poll_finishing()
	var now := Time.get_ticks_usec() / 1000000.0
	if part == null or now - part.started_at >= PART_SECONDS:
		_start_part()
		if part == null: return
	_place_camera(delta, _left_eye(head, interface), up)
	camera.cull_mask = head.cull_mask
	camera.environment = head.environment
	camera.compositor = head.compositor
	# Rendered once at the video rate, read back on the next headset frame.
	if pending_index >= 0:
		RenderingServer.call_on_render_thread(_request_frame.bind(pending_part, pending_index))
		pending_index = -1
	var index := int((now - part.started_at) * FPS)
	if index >= part.next_index:
		part.next_index = index + 1
		pending_index = index
		pending_part = part
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

static func _left_eye(head: Camera3D, interface: XRInterface) -> Transform3D:
	if interface != null and interface.is_initialized() and interface.get_view_count() >= 1:
		var eye := interface.get_transform_for_view(0, XRServer.world_origin)
		if eye.origin.is_finite(): return eye.orthonormalized()
	return head.global_transform.orthonormalized()

func _place_camera(delta: float, target: Transform3D, up: Vector3) -> void:
	var forward := -target.basis.z
	# Level horizon: keep the view's yaw and pitch, drop the roll.
	if absf(forward.normalized().dot(up)) < 0.98: target.basis = Basis.looking_at(forward, up)
	if not have_pose or smoothed.origin.distance_to(target.origin) > 1.0:
		smoothed = target
		have_pose = true
	else:
		var turn := smoothed.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), 1.0 - exp(-delta / SMOOTH_ROTATION))
		smoothed = Transform3D(Basis(turn), smoothed.origin.lerp(target.origin, 1.0 - exp(-delta / SMOOTH_POSITION)))
	camera.global_transform = smoothed

func _start_part() -> void:
	var previous := part
	part = null
	part_number = part_number % 65535 + 1
	var next := Part.new()
	next.number = part_number
	next.stamp = Time.get_datetime_string_from_system(false, true).replace(":", "-")
	next.video = directory.path_join("MGS VR %s.mp4" % next.stamp)
	var audio := directory.path_join("%s%d.part" % [AUDIO_PREFIX, next.number])
	DirAccess.remove_absolute(audio)
	DirAccess.remove_absolute(audio.get_basename() + ".wav")
	var arguments := PackedStringArray([str(SIZE.x), str(SIZE.y), str(FPS), audio, next.video])
	var process := OS.execute_with_pipe(encoder, arguments, true)
	if previous != null:
		previous.stop()
		finishing.append(previous)
	if process.is_empty():
		failed = true
		push_error("MGS_VR recorder: cannot start %s: recording stopped" % encoder)
		return
	next.pipe = process.stdio
	next.pid = int(process.pid)
	next.writer.start(next.write_frames)
	next.started_at = Time.get_ticks_usec() / 1000000.0
	part = next
	pending_index = -1
	print("MGS_VR recording part %d -> %s" % [next.number, next.video])

## Finished parts: the writer has closed the encoder's stdin; the encoder adds the rest of
## the audio and closes the MP4 by itself.
func _poll_finishing() -> void:
	for done in finishing.duplicate():
		if done.writer.is_alive(): continue
		done.writer.wait_to_finish()
		finishing.erase(done)
		print("MGS_VR recording part %d done (%d frames): %s" % [done.number, done.frames_written, done.video])

## Render thread: read the recorder's last frame back without stalling the GPU.
func _request_frame(target: Part, index: int) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null: return
	var texture := RenderingServer.texture_get_rd_texture(viewport.get_texture().get_rid())
	if not texture.is_valid(): return
	rd.texture_get_data_async(texture, 0, func(data: PackedByteArray) -> void:
		if data.size() == SIZE.x * SIZE.y * 4: target.push(index, data))

## Stops the current part; waits up to wait_seconds for its frames to reach the encoder.
func finish(wait_seconds: float = 0.0) -> void:
	if part != null:
		part.stop()
		finishing.append(part)
		part = null
	var deadline := Time.get_ticks_msec() + int(wait_seconds * 1000.0)
	while not finishing.is_empty() and Time.get_ticks_msec() < deadline:
		_poll_finishing()
		OS.delay_msec(50)

func _exit_tree() -> void:
	# The game is closing: close the last part; its encoder finishes the MP4 on its own once
	# the native audio part is closed.
	finish(0.0)
	for done in finishing:
		if done.writer.is_started(): done.writer.wait_to_finish()
