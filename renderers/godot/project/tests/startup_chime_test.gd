extends SceneTree
## Optional startup chime (startup_chime.gd): silent without a player file, starts once per title
## generation on the Konami logo (mode 0) when a file is present, ignores the idle title state
## (revision 0) and fades out when the title presentation (mode 4+) begins.

const StartupChime = preload("res://startup_chime.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func write_tone(path: String) -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(22050 * 2)
	for i in 22050: data.encode_s16(i * 2, int(sin(i * 0.1) * 8000.0))
	wav.data = data
	wav.save_to_wav(path)

func run() -> void:
	var empty := "user://startup_chime_test_empty"
	var folder := "user://startup_chime_test"
	DirAccess.make_dir_recursive_absolute(empty)
	DirAccess.make_dir_recursive_absolute(folder)
	check(StartupChime.find_file(empty).is_empty(), "A chime was found in an empty folder")
	write_tone(folder.path_join("startup_chime.wav"))
	check(StartupChime.find_file(folder).ends_with("startup_chime.wav"), "The player's wav was not found")
	check(StartupChime.load_file(StartupChime.find_file(folder)) != null, "The player's wav did not load")

	var chime := StartupChime.new()
	root.add_child(chime)
	await process_frame
	check(not chime.start(empty), "Started without a file")
	check(chime.start(folder), "Did not start with a file")
	check(chime.playing, "Not playing after start")
	chime.fade_out()
	await create_timer(StartupChime.FADE_SECONDS + 0.3).timeout
	check(not chime.playing, "Still playing after the fade")

	# observe(): idle state (revision 0) never starts; the live logo starts once per generation.
	chime.observe({"mode": 0, "revision": 0, "generation": 1})
	check(not chime.playing, "Idle title state started the chime")
	chime._generation = 1
	chime.observe({"mode": 0, "revision": 3, "generation": 1})
	check(not chime.playing, "Same generation restarted the chime")

	DirAccess.remove_absolute(folder.path_join("startup_chime.wav"))
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(empty)
	chime.queue_free()
	await process_frame
	if failures == 0: print("PASS: startup chime")
	else: print("TEST failures=%d" % failures)
	quit(1 if failures else 0)
