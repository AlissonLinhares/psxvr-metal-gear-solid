extends SceneTree
## VR firearm ammunition model (vr_firearm.gd): chamber + magazine, magazine-count requests,
## no phantom shots while a request is in flight, slide lock on the last round.

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right)
	# FA-MAS drawn as the game loads it: 25 + 1 chambered.
	gun.set_native(1, 26, 26, 120)
	gun._build_gun()
	check(gun.chambered and gun.seated_rounds == 25, "Drawn gun not chambered with a full magazine")
	check(gun.take_request() == gun.KEEP, "A freshly drawn gun asked to change the magazine")
	gun.set_native(1, 23, 26, 117)
	check(gun.seated_rounds == 22 and gun.chambered, "Three shots not taken from the magazine")
	# Drop the magazine: only the chambered round can still fire.
	gun._eject(0.0)
	check(gun.take_request() == 1, "Dropping the magazine did not leave one chambered round")
	# The native side still reports the old count for a frame: no phantom shots.
	gun.set_native(1, 23, 26, 117)
	check(gun.chambered and gun.floor_magazines.size() == 1, "Stale magazine count was read as shots")
	gun.set_native(1, 1, 26, 117)
	check(gun.chambered and gun.awaiting == gun.KEEP, "Confirmed magazine count not accepted")
	# New magazine, no rack needed (a round is chambered).
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = mini(gun._capacity(), gun._reserve())
	gun._sync()
	var wanted: int = gun.take_request()
	check(wanted == gun.seated_rounds + 1, "Inserted magazine count wrong: %d" % wanted)
	gun.set_native(1, 1, 26, 117)
	check(gun.seated_rounds > 0 and gun.chambered, "Stale count after inserting fired phantom rounds")
	gun.set_native(1, wanted, 26, 117)
	# Empty it: the slide locks back and nothing more can fire.
	var count: int = wanted
	while count > 0:
		count -= 1
		gun.set_native(1, count, 26, 117 - (wanted - count))
	check(not gun.chambered and gun.slide_locked == bool(gun.settings.get("locks_open", true)), "Empty gun slide hold-open wrong for its locks_open setting")
	check(gun._desired() == 0, "Empty gun still allowed to fire")
	# Unchambered with a magazine: cannot fire until racked.
	gun.chambered = false
	gun.seated_rounds = 10
	check(gun._desired() == 0, "Magazine without a chambered round allowed firing")
	gun.rack_armed = true
	gun._finish_rack()
	check(gun.chambered and gun.seated_rounds == 9 and gun._desired() == 10, "Racking did not chamber a round")
	# Nikita: no native magazine. Drawn with an empty tube, the native side is told so.
	gun.set_native(3, 0, 0, 5)
	check(gun.take_request() == 0 and not gun.chambered, "Drawn launcher not empty")
	gun._build_gun()
	gun.seated = gun.guns.magazine(gun.parts, 1)
	gun.gun.add_child(gun.seated)
	gun.seated_rounds = 1
	if gun.settings.get("chambers_on_seat", false):
		gun.seated_rounds = 0
		gun.chambered = true
		gun.slide_locked = false
	gun._sync()
	check(gun.take_request() == 1, "Loaded tube not reported to the native side")
	gun.set_native(3, 0, 0, 5)
	check(gun.chambered, "Launcher fired with no drop in the total")
	gun.set_native(3, 0, 0, 4)
	check(not gun.chambered and gun.take_request() == 0, "Launch did not empty the tube")
	origin.free()
	print("MGS_VR_FIREARM_TEST failures=%d" % failures)
	quit(1 if failures else 0)
