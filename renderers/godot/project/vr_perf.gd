extends RefCounted
## VR frame profiler: CPU time of each VR part per frame, summed until runtime.gd prints the
## MGS_VR_PERF line (always on in VR, every VR_PERF_FRAMES frames) and calls report().
##   var t := Time.get_ticks_usec(); ...work...; VrPerf.add("weapon", t)

static var _sum := {}
static var _max := {}
static var _frame := {}

## Adds the time since started (Time.get_ticks_usec()) to this frame's part.
static func add(part: String, started: int) -> void:
	_frame[part] = _frame.get(part, 0) + (Time.get_ticks_usec() - started)

## Closes a frame: its parts go into the sums and maxima.
static func end_frame() -> void:
	for part in _frame:
		var usec: int = _frame[part]
		_sum[part] = _sum.get(part, 0) + usec
		_max[part] = maxi(_max.get(part, 0), usec)
	_frame.clear()

## "part avg/max ms" for every part over frames, costliest first; then starts over.
static func report(frames: int) -> String:
	var parts := _sum.keys()
	parts.sort_custom(func(a, b) -> bool: return _sum[a] > _sum[b])
	var out: Array[String] = []
	for part in parts:
		out.append("%s %.2f/%.2f" % [part, _sum[part] / 1000.0 / maxi(frames, 1), _max[part] / 1000.0])
	_sum.clear()
	_max.clear()
	return " ".join(out)
