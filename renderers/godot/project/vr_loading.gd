extends SubViewport
## The startup screen in the headset. The VR rig needs the prepared scene, so it only exists once
## everything is loaded; until then this shows the desktop window (status and loading animation) on
## a screen like the rig's cinema screen. runtime.gd frees it when the rig takes over.

const VrRig = preload("res://vr_rig.gd")
const SCREEN_WIDTH := 2.4
const SCREEN_DISTANCE := 2.2
## Looking or moving further than this away brings the screen back in front of the player, who may
## only put the headset on, or turn around, during a long load.
const LOST_ANGLE := deg_to_rad(50.0)
const LOST_DISTANCE := 0.6

var head := XRCamera3D.new()
var screen := MeshInstance3D.new()
var seen_from := Vector3.INF
var yaw := 0.0

## Null without a running OpenXR session: the rig reports that error itself.
static func open(flat_texture: Texture2D) -> SubViewport:
	var interface := XRServer.find_interface("OpenXR")
	if interface == null or not interface.is_initialized(): return null
	var view := new()
	view.setup(flat_texture)
	view.use_xr = true
	return view

func setup(flat_texture: Texture2D) -> void:
	name = "VRLoading"
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.02, 0.02, 0.025)
	head.environment = environment
	head.near = 0.02
	head.current = true
	var origin := XROrigin3D.new()
	add_child(origin)
	origin.add_child(head)
	VrRig.build_screen(screen, flat_texture, SCREEN_WIDTH)
	origin.add_child(screen)

func _process(_delta: float) -> void:
	var forward := -head.transform.basis.z
	var looking := atan2(-forward.x, -forward.z)
	if head.position.distance_to(seen_from) < LOST_DISTANCE and absf(angle_difference(yaw, looking)) < LOST_ANGLE: return
	seen_from = head.position
	yaw = looking
	var facing := Basis(Vector3.UP, yaw)
	screen.transform = Transform3D(facing, seen_from + facing * Vector3(0, 0, -SCREEN_DISTANCE))
