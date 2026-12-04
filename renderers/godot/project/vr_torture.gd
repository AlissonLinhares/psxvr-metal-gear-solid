extends Node3D
## Ocelot's torture in the headset (native MGS_VR_VIEW_TORTURE, chara/torture/torture.c).
##
## The player sits in Snake's eyes on a fixed eye: free to look around, but he neither walks nor
## turns Snake (vr_rig.gd stops turning and room-scale while this is active). This node adds:
##  - a floating panel in the background, in front of Snake, with his life and the round's time,
##    and below them how to resist or give up;
##  - a soft limit on where the head looks (limit_view, applied by vr_rig.gd): the view follows
##    the head freely near Snake's front, slows down towards the limit and stops there, and comes
##    back with the head, so the table behind him is never seen and nothing goes dark;
##  - the current running over Snake's body: the game's own arcs (okajima/plasma.c) are drawn
##    for its flat window, so the headset draws its own around him, with a flickering light.

const MESSAGE := "Keep pushing to recover your life,\nor press L3 + R3 to give up."
const DISTANCE := 3.2           # metres in front of the eye (at world scale 1)
const HEIGHT := 0.25            # panel centre above the eye
const BAR_WIDTH := 1.3
const BAR_HEIGHT := 0.07
const LIFE_COLOR := Color(0.36, 0.86, 0.42)
const LIFE_LOW_COLOR := Color(0.95, 0.25, 0.2)
const TIME_COLOR := Color(0.12, 0.5, 1.0)
const TRACK_COLOR := Color(0.06, 0.1, 0.08, 0.85)
const TEXT_COLOR := Color(0.8, 0.95, 0.82)
## View limits (degrees from Snake's front): the view follows the head 1:1 up to *_SOFT, then
## slows down smoothly and never passes *_LIMIT, however far the head turns.
const YAW_SOFT := 55.0
const YAW_LIMIT := 90.0
const PITCH_UP_SOFT := 35.0
const PITCH_UP_LIMIT := 60.0
const PITCH_DOWN_SOFT := 45.0
const PITCH_DOWN_LIMIT := 75.0
## Electric arcs over Snake's body, relative to the eye: right, up, forward (game metres).
const ARCS := 7
const ARC_SEGMENTS := 9
const ARC_WIDTH := 0.012
const ARC_REFRESH := 0.06
const ARC_COLOR := Color(0.55, 0.8, 1.0)
const BODY_MIN := Vector3(-0.38, -1.45, -0.12)
const BODY_MAX := Vector3(0.38, -0.18, 0.1)

var panel := Node3D.new()
var life_fill := MeshInstance3D.new()
var time_fill := MeshInstance3D.new()
var life_value := Label3D.new()
var time_value := Label3D.new()
var life_material: StandardMaterial3D
var active := false
var life_ratio := 1.0
var time_ratio := 0.0
var time_shown := false
var arcs := MeshInstance3D.new()
var arc_mesh := ImmediateMesh.new()
var arc_light := OmniLight3D.new()
var arc_time := 0.0
var eye := Transform3D.IDENTITY
## The head's yaw from Snake's front (degrees), unwrapped: a full turn keeps counting, so turning
## past the back never flips the view to the other side.
var look_yaw := 0.0
var pitch_axis := Vector3.ZERO

func setup(render_layer: int, head: Node3D) -> void:
	name = "Torture"
	add_child(panel)
	panel.visible = false
	var rows := [["LIFE", 0.16, life_fill, life_value, LIFE_COLOR], ["TIME", 0.0, time_fill, time_value, TIME_COLOR]]
	for row in rows:
		var title := _label(row[0], 40, render_layer)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		title.position = Vector3(-BAR_WIDTH / 2 - 0.06, row[1], 0)
		panel.add_child(title)
		panel.add_child(_bar(BAR_WIDTH, TRACK_COLOR, Vector3(0, row[1], -0.001), render_layer))
		var fill: MeshInstance3D = row[2]
		var material := _flat(row[4], 111)
		var quad := QuadMesh.new()
		quad.size = Vector2(BAR_WIDTH, BAR_HEIGHT)
		quad.center_offset = Vector3(BAR_WIDTH / 2, 0, 0)
		quad.material = material
		fill.mesh = quad
		fill.layers = render_layer
		fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fill.position = Vector3(-BAR_WIDTH / 2, row[1], 0)
		panel.add_child(fill)
		if row[2] == life_fill: life_material = material
		var value: Label3D = row[3]
		value.font_size = 36
		value.modulate = TEXT_COLOR
		value.outline_size = 8
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		value.position = Vector3(BAR_WIDTH / 2 + 0.06, row[1], 0)
		_label_flags(value, render_layer)
		panel.add_child(value)
	var message := _label(MESSAGE, 34, render_layer)
	message.position = Vector3(0, -0.2, 0)
	message.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	panel.add_child(message)
	var arc_material := StandardMaterial3D.new()
	arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arc_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	arc_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	arc_material.vertex_color_use_as_albedo = true
	arc_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	arc_material.no_depth_test = true
	arc_material.render_priority = 100
	arcs.mesh = arc_mesh
	arcs.material_override = arc_material
	arcs.layers = render_layer
	arcs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arcs.visible = false
	add_child(arcs)
	arc_light.light_color = ARC_COLOR
	arc_light.omni_range = 2.5
	arc_light.shadow_enabled = false
	arc_light.visible = false
	add_child(arc_light)

## life, its maximum, time left and the round's length, as the native side sends them.
func set_values(life: int, life_max: int, time_now: int, time_max: int) -> void:
	life_ratio = clampf(float(life) / float(life_max), 0.0, 1.0) if life_max > 0 else 0.0
	time_shown = time_max > 0
	time_ratio = clampf(float(time_now) / float(time_max), 0.0, 1.0) if time_shown else 0.0

## head: the XR camera's global transform; facing: Snake's facing; up: the world's up axis.
func update(on: bool, head: Transform3D, facing: Vector3, up: Vector3, world_scale: float) -> void:
	var forward := facing - up * facing.dot(up)
	if not on or forward.length_squared() < 1e-6:
		active = false
		panel.visible = false
		arcs.visible = false
		arc_light.visible = false
		return
	forward = forward.normalized()
	if not active:
		# The eye never moves during the torture: the panel is placed once, ahead of Snake.
		active = true
		# Snake's frame at the eye: right, up, forward (straight out of the table).
		eye = Transform3D(Basis(forward.cross(up).normalized(), up, forward), head.origin)
		arc_time = 0.0
		look_yaw = 0.0
		pitch_axis = Vector3.ZERO
		var centre := head.origin + forward * DISTANCE * world_scale + up * HEIGHT * world_scale
		var back := -forward
		panel.global_transform = Transform3D(Basis(up.cross(back), up, back).scaled(Vector3.ONE * world_scale), centre)
	panel.visible = true
	_set_fill(life_fill, life_ratio)
	_set_fill(time_fill, time_ratio)
	life_material.albedo_color = LIFE_COLOR if life_ratio > 0.25 else LIFE_LOW_COLOR
	life_value.text = "%d%%" % roundi(life_ratio * 100.0)
	time_value.text = "%d%%" % roundi(time_ratio * 100.0) if time_shown else ""
	time_fill.visible = time_shown
	_update_arcs(head.origin)

## The current over Snake's body: jagged arcs between random points of his body, redrawn a few
## times a second as camera-facing ribbons, and a blue light flickering with them.
func _update_arcs(viewer: Vector3) -> void:
	arcs.visible = true
	arc_light.visible = true
	var now := Time.get_ticks_msec() / 1000.0
	if now < arc_time: return
	arc_time = now + ARC_REFRESH
	arc_mesh.clear_surfaces()
	arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in ARCS:
		var from := _body_point()
		var to := from + Vector3(randf_range(-0.35, 0.35), randf_range(-0.45, 0.45), randf_range(-0.05, 0.05))
		var points: Array[Vector3] = []
		for step in ARC_SEGMENTS + 1:
			var t := float(step) / ARC_SEGMENTS
			var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-0.4, 0.4)) * 0.05 * sin(t * PI)
			points.append(eye * (from.lerp(to, t) + jitter))
		var brightness := randf_range(0.5, 1.0)
		for step in ARC_SEGMENTS:
			_ribbon(points[step], points[step + 1], viewer, Color(ARC_COLOR, brightness))
	arc_mesh.surface_end()
	arc_light.global_position = eye * Vector3(0, -0.6, 0.25)
	arc_light.light_energy = randf_range(0.6, 2.4)

func _body_point() -> Vector3:
	return Vector3(randf_range(BODY_MIN.x, BODY_MAX.x), randf_range(BODY_MIN.y, BODY_MAX.y), randf_range(BODY_MIN.z, BODY_MAX.z))

func _ribbon(a: Vector3, b: Vector3, viewer: Vector3, color: Color) -> void:
	var side := (b - a).cross(viewer - a).normalized() * ARC_WIDTH * 0.5
	if not side.is_finite(): return
	var corners := [a - side, a + side, b + side, b - side]
	for corner in [0, 1, 2, 0, 2, 3]:
		arc_mesh.surface_set_color(color)
		arc_mesh.surface_add_vertex(corners[corner])

## The turn to put on the whole rig, about the head, so the view stays inside the limits: head is
## the XR camera's global transform before it. Identity while the torture view is off.
func limit_view(head: Transform3D, up: Vector3) -> Transform3D:
	if not active: return Transform3D.IDENTITY
	var forward := eye.basis.z
	var side := up.cross(forward).normalized()
	var look := -head.basis.z.normalized()
	# Yaw: about the world's up axis, from Snake's front.
	var raw := rad_to_deg(atan2(look.dot(side), look.dot(forward)))
	look_yaw += wrapf(raw - look_yaw, -180.0, 180.0)
	var yaw_turn := deg_to_rad(soft_limit(look_yaw, YAW_SOFT, YAW_LIMIT) - look_yaw)
	var turn := Basis(up, yaw_turn)
	look = turn * look
	# Pitch: about the horizontal axis across the (limited) look.
	var level := look - up * look.dot(up)
	if level.length_squared() > 1e-4: pitch_axis = level.normalized().cross(up).normalized()
	if pitch_axis != Vector3.ZERO:
		var pitch := rad_to_deg(asin(clampf(look.dot(up), -1.0, 1.0)))
		var limited := soft_limit(pitch, PITCH_UP_SOFT, PITCH_UP_LIMIT) if pitch > 0.0 else soft_limit(pitch, PITCH_DOWN_SOFT, PITCH_DOWN_LIMIT)
		turn = Basis(pitch_axis, deg_to_rad(limited - pitch)) * turn
	var pivot := head.origin
	return Transform3D(turn, pivot - turn * pivot)

## value unchanged up to soft, then eased towards limit (never reached), symmetric around 0.
static func soft_limit(value: float, soft: float, limit: float) -> float:
	var excess := absf(value) - soft
	if excess <= 0.0: return value
	var room := limit - soft
	return signf(value) * (soft + room * tanh(excess / room))

func _set_fill(fill: MeshInstance3D, ratio: float) -> void:
	fill.scale = Vector3(maxf(ratio, 0.0001), 1, 1)

func _label(text: String, size: int, render_layer: int) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.modulate = TEXT_COLOR
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.9)
	_label_flags(label, render_layer)
	return label

## Drawn over the world (no depth test), unshaded, in the VR layer only.
func _label_flags(label: Label3D, render_layer: int) -> void:
	label.pixel_size = 0.0025
	label.no_depth_test = true
	label.shaded = false
	label.double_sided = false
	label.render_priority = 120
	label.outline_render_priority = 119
	label.layers = render_layer
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _bar(width: float, color: Color, at: Vector3, render_layer: int) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(width + 0.02, BAR_HEIGHT + 0.02)
	quad.material = _flat(color, 110)
	var bar := MeshInstance3D.new()
	bar.mesh = quad
	bar.layers = render_layer
	bar.position = at
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return bar

static func _flat(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if color.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	material.no_depth_test = true
	material.render_priority = priority
	material.disable_receive_shadows = true
	return material
