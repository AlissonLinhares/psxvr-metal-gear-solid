extends SceneTree
## The tablet radar's white dot is the tablet: the map and contacts move by the tablet's
## offset from Snake, his own dot and first-person cone stay in the centre.

const Runtime = preload("res://runtime.gd")
const Rig = preload("res://vr_rig.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	# scale 13: 4096 native units = 13 radar pixels.
	var snapshot := {"active": 1, "scale": 13,
		"walls": [{"from": Vector2(-25, -20), "to": Vector2(25, -20), "kind": 0}],
		"sights": [{"points": PackedVector2Array([Vector2(-3, 5), Vector2.ZERO, Vector2(0, 9), Vector2(3, 5)])},
			{"points": PackedVector2Array([Vector2(4, -16), Vector2(12, 0), Vector2(12, -23), Vector2(20, -16)])}],
		"contacts": [{"position": Vector2.ZERO, "kind": 0, "noise": []},
			{"position": Vector2(12, 0), "kind": 1, "noise": []},
			{"position": Vector2(5, 5), "kind": 3, "noise": [Vector2(6, 6)]}]}
	# Tablet 4096 units east (+x) and 8192 units south (+z) of Snake.
	Runtime._center_radar_on_tablet(snapshot, Vector2(4096, 8192))
	var shift := Vector2(-13, -26)
	check(snapshot.walls[0].from == Vector2(-25, -20) + shift and snapshot.walls[0].to == Vector2(25, -20) + shift, "walls move against the tablet offset")
	check(snapshot.sights[0].points[1] == Vector2.ZERO and snapshot.sights[0].points[2] == Vector2(0, 9), "Snake's own cone stays on his dot")
	check(snapshot.sights[1].points[1] == Vector2(12, 0) + shift, "guard cones move")
	check(snapshot.contacts[0].position == Vector2.ZERO, "the white dot stays centred")
	check(snapshot.contacts[1].position == Vector2(12, 0) + shift, "contacts move")
	check(snapshot.contacts[2].noise[0] == Vector2(6, 6) + shift, "noise samples move")

	# The rig's offset: tablet world position minus Snake's anchor, horizontal, in native units.
	var offset := Rig.horizontal_native_offset(Vector3(1.3, -1.2, -2.5), Vector3(1.0, -1.7, -2.0), Vector3.DOWN)
	# Godot x = native x * 0.001, Godot z = native z * -0.001.
	check(offset.distance_to(Vector2(300, 500)) < 0.01, "offset maps world to native x/z, got %s" % offset)
	print("vr_radar_tablet_test: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(failures)
