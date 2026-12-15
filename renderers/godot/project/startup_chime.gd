extends AudioStreamPlayer
## Optional sound for the Konami logo at cold startup (title mode 0).
## The project ships no audio: the player supplies a file named startup_chime.ogg, .mp3 or .wav
## in Godot's user data folder for this project (user://). Without it the logo stays silent, as on
## the Integral disc.

const NAMES := ["startup_chime.ogg", "startup_chime.mp3", "startup_chime.wav"]
const FADE_SECONDS := 0.6

var _generation := -1
var _fading := false

static func find_file(folder: String = "user://") -> String:
	for name in NAMES:
		var path := folder.path_join(name)
		if FileAccess.file_exists(path): return path
	return ""

static func load_file(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"ogg": return AudioStreamOggVorbis.load_from_file(path)
		"mp3": return AudioStreamMP3.load_from_file(path)
		"wav": return AudioStreamWAV.load_from_file(path)
	return null

## Fed with every native title state. Starts once per title generation when the Konami logo
## (mode 0) is live, and fades out once the title presentation itself (mode 4 and later) begins.
func observe(state: Dictionary) -> void:
	var mode: int = state.get("mode", 0)
	var live: bool = state.get("revision", 0) != 0
	var generation: int = state.get("generation", 0)
	if live and mode == 0 and generation != _generation:
		_generation = generation
		start()
	elif playing and live and mode >= 4:
		fade_out()

func start(folder: String = "user://") -> bool:
	var path := find_file(folder)
	if path.is_empty(): return false
	var sound := load_file(path)
	if sound == null:
		push_warning("Startup chime could not be read: %s" % path)
		return false
	stream = sound
	volume_db = 0.0
	_fading = false
	play()
	return true

func fade_out() -> void:
	if _fading or not playing: return
	_fading = true
	var tween := create_tween()
	tween.tween_property(self, "volume_db", -60.0, FADE_SECONDS)
	tween.tween_callback(stop)
