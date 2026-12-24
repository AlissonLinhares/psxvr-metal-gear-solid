extends Node3D
## Tactical wrist watch on the left glove (original octagonal design, no brand; Blender model
## vr_models/items/vr_item_watch.glb from assets/vr_models/blender/items/items.py).
## The display shows Snake's LIFE, O2, boss/other bars, the headset FPS and the local time. With a
## gun in a hand its rounds (6/6) take the place of the time; with two, one line for each.
##
## Growing life: the bar never grows on the watch. It is drawn at a fixed width as a fraction
## of the *current* maximum, split in cells of a fixed amount of life (CELL_LIFE): each boss
## beaten adds cells (and lights one more capacity pip), so the extra capacity shows without
## the bar ever leaving the display. O2 stays dimmed until the game sends its bar; the lower
## zone shows a pulse line out of combat and turns into the boss bars when they appear.
##
## Placement: Wrist_L bone of the glove (vr_hand.gd), so the watch follows the visible hand,
## also when it snaps onto a rifle grip. Worn military style: on the inside of the wrist, face
## on the palm side, read with the palm turned up; 3 o'clock points to the fingers. Tune with
## MGS_VR_WATCH_OFFSET="x,y,z" (cm, watch frame: x towards the fingers, y out of the palm,
## z away from the thumb) and MGS_VR_WATCH_TILT (degrees about the forearm).
## MGS_VR_WATCH=0 turns it off.

## While the watch's hand supports a gun (body on only), two adjustments, each with its own switch:
## the display's content turns towards the player's own up...
static var turn_content := true
## ...and with TURNED_GUNS, whose support pose shows the watch edge-on, the watch slides round the wrist.
static var turn_on_wrist := true

const VrItems = preload("res://vr_items.gd")
const VrPerf = preload("res://vr_perf.gd")
const MODEL := "watch"
const DISPLAY_SIZE := Vector2i(460, 360)   # 10 px per mm of the 46 x 36 mm glass
# Watch frame in the Wrist_L bone frame: bone +Y runs to the fingers, +Z to the thumb and
# +X out of the palm (see vr_hand_left.gltf), so the face looks out of the palm side (+X),
# 3 o'clock points to the fingers and 12 o'clock to the thumb (determinant +1).
const BONE_BASIS := Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
# Model frame (items.py watch()): case bottom at y = 0, face +Y, 12 o'clock -Z, 3 o'clock +X,
# 60 x 50 mm octagonal case (wide along the forearm). Its "Screen" mesh is the display surface: an octagon of
# SCREEN (x, z) with SCREEN_CHAMFER corner cuts at y = SCREEN_HEIGHT, UV 0..1 over it.
const SCREEN := Vector2(0.046, 0.036)
const SCREEN_CHAMFER := 0.0074
const SCREEN_HEIGHT := 0.0118
const WRIST_HALF := 0.024  # wrist half thickness under the case: the strap's wrist centre
# Default placement (watch frame): the case's finger-side edge sits a few mm short of the
# glove cuff (Wrist_L origin, the glove has no forearm), strap centred on the glove's wrist.
const DEFAULT_OFFSET := Vector3(-0.035, 0.0, 0.0025)
# The strap closed round the sleeve's cuff (vr_body.glb), which is thicker than the bare wrist and
# not round: millimetres that it moves out from its own middle (STRAP_MIDDLE, y and z), every 15
# degrees round the arm from the case towards 6 o'clock, to lie about 1 mm off the cuff, whose
# middle is CUFF_MIDDLE. Its ends stay in the case (STRAP_HINGE to STRAP_FREE, degrees); from there it
# turns in under the case (STRAP_TUCK) and is straight again at 3 and 9 o'clock.
const STRAP_MIDDLE := Vector2(-0.024, 0.0)
const CUFF_MIDDLE := Vector2(-0.033, 0.0)
const CUFF_ROOM: Array[float] = [0.0, 0.0, 0.0, -3.4, -3.6, -0.5, 0.3, 1.1, 3.0, 5.2, 6.3, 7.0,
	2.2, 2.5, 3.7, 3.3, 2.0, 0.2, -0.7, -1.6, -5.4, -5.4, 0.0, 0.0]
## The second place round the cuff: degrees about the forearm (negative: towards the thumb), how much
## further out the case sits there, the strap for it, and how long the slide takes (seconds).
const TURNED_GUNS := ["weapon/nikita", "weapon/socom"]
const TURNED_ANGLE := -60.0
const TURNED_LIFT := 0.0015
const TURNED_ROOM: Array[float] = [0.0, 0.0, 0.0, -6.9, -7.6, -4.9, -1.5, 0.9, 4.6, 7.6, 9.6, 10.8,
	5.9, 5.6, 5.4, 2.8, -0.9, -3.7, -4.5, -3.9, -4.4, -3.8, 0.0, 0.0]
const SLIDE_TIME := 0.25
## The most that the display's content turns, the change that it ignores (degrees) and its smoothing.
const CONTENT_TURN := 30.0
const CONTENT_DEAD_ZONE := 5.0
const CONTENT_SPEED := 8.0
const STRAP_HINGE := 50.0
const STRAP_FREE := 62.0
const STRAP_TUCK := 12.0

var layer := 1
var display := Display.new()
var display_viewport := SubViewport.new()
var screen_material := ShaderMaterial.new()
var attachment: BoneAttachment3D
var head: Node3D
var refresh_rate := 90.0
var brightness := 0.0
var _redraw_wait := 0.0
## Its place on the bare glove (no body): the transform setup() gave it.
var glove_place := Transform3D.IDENTITY
## The strap's shape now: OWN (bare glove), CUFF or TURNED (round the cuff, in the second place).
enum {OWN, CUFF, TURNED}
var strap_shape := OWN
## Strap part -> its mesh in each shape; the buckle's place with each.
var strap_shapes := {}
var buckle: MeshInstance3D
var buckle_places: Array[Transform3D] = []
## The gun that the watch's hand supports (vr_grips.json key), "" when none.
var supported_gun := ""
## 0 in the first place on the sleeve, 1 in the second.
var slide := 0.0
var _content_goal := 0.0

static func enabled() -> bool:
	return OS.get_environment("MGS_VR_WATCH") != "0"

static func offset_from_environment() -> Vector3:
	var parts := OS.get_environment("MGS_VR_WATCH_OFFSET").split(",")
	if parts.size() != 3: return DEFAULT_OFFSET
	return Vector3(parts[0].to_float(), parts[1].to_float(), parts[2].to_float()) * 0.01

## Builds the watch under the glove skeleton of `hand` (a vr_hand.gd node).
func setup(render_layer: int, hand: Node3D, viewer: Node3D) -> String:
	layer = render_layer
	head = viewer
	name = "Watch"
	var skeleton: Skeleton3D = hand.get("skeleton")
	var tilt := deg_to_rad(OS.get_environment("MGS_VR_WATCH_TILT").to_float())
	var local := Transform3D(BONE_BASIS * Basis(Vector3.RIGHT, tilt), BONE_BASIS * (offset_from_environment() + Vector3(0, WRIST_HALF, 0)))
	if skeleton != null and skeleton.find_bone("Wrist_L") >= 0:
		attachment = BoneAttachment3D.new()
		attachment.name = "WatchWrist"
		attachment.bone_name = "Wrist_L"
		skeleton.add_child(attachment)
		attachment.add_child(self)
		transform = local
	else:
		# No glove skeleton: sit behind the controller grip instead.
		hand.add_child(self)
		transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0.0, -0.02, 0.12))
	glove_place = transform
	_build_display()
	_build_model()
	return ""

## With Snake's body (vr_body.gd) the watch is worn over the left sleeve's cuff, which covers the
## glove's wrist. `place`: the case's global transform there; the owner's own offset and tilt still apply.
## `gun`: the one that this hand supports (vr_grips.json key).
func wear_on_sleeve(place: Transform3D, gun := "", delta := 0.0) -> void:
	supported_gun = gun
	slide = move_toward(slide, 1.0 if turn_on_wrist and gun in TURNED_GUNS else 0.0, delta / SLIDE_TIME)
	# The glove's wrist bone moves its attachment later in the frame: the watch must not go with it.
	top_level = true
	var tilt := deg_to_rad(OS.get_environment("MGS_VR_WATCH_TILT").to_float())
	global_transform = place * round_wrist(smoothstep(0.0, 1.0, slide)) * Transform3D(Basis(Vector3.RIGHT, tilt), offset_from_environment() - DEFAULT_OFFSET)
	_fit_strap(TURNED if slide > 0.5 else CUFF)

## The way to the second place (watch frame), `part` 0 to 1: about the cuff's middle.
static func round_wrist(part: float) -> Transform3D:
	var middle := Vector3(0, CUFF_MIDDLE.x, CUFF_MIDDLE.y)
	var turn := Basis(Vector3.RIGHT, deg_to_rad(TURNED_ANGLE) * part)
	return Transform3D(turn, middle + turn * (Vector3(0, TURNED_LIFT * part, 0) - middle))

func wear_on_glove() -> void:
	supported_gun = ""
	slide = 0.0
	top_level = false
	transform = glove_place
	_fit_strap(OWN)

## The strap's shapes are made at load: this only swaps them.
func _fit_strap(shape: int) -> void:
	if strap_shape == shape: return
	strap_shape = shape
	for part: MeshInstance3D in strap_shapes: part.mesh = strap_shapes[part][shape]
	if buckle != null: buckle.transform = buckle_places[shape]

## A point of the strap's own shape (model frame), with the strap closed round the cuff, in either place.
static func on_cuff(point: Vector3, turned := false) -> Vector3:
	var rooms := TURNED_ROOM if turned else CUFF_ROOM
	var middle := CUFF_MIDDLE - Vector2(TURNED_LIFT if turned else 0.0, 0.0)
	var from := Vector2(point.y, point.z) - STRAP_MIDDLE
	var angle := rad_to_deg(from.angle())
	var step := fposmod(angle, 360.0) / 15.0
	var at := floori(step)
	var room := cubic_interpolate(rooms[at % 24], rooms[(at + 1) % 24], rooms[(at + 23) % 24], rooms[(at + 2) % 24], step - at)
	var tuck := -signf(angle) * STRAP_TUCK * (1.0 - smoothstep(57.0, 90.0, absf(angle)))
	var to := middle + from.normalized().rotated(deg_to_rad(tuck)) * (from.length() + room * 0.001)
	var free := smoothstep(STRAP_HINGE, STRAP_FREE, absf(angle))
	return point.lerp(Vector3(point.x, to.x, to.y), free)

func _shape_strap(model: Node3D) -> void:
	for part in ["StrapHoles", "StrapBuckle", "Keepers"]:
		var view := model.find_child(part, true, false) as MeshInstance3D
		if view == null: continue
		strap_shapes[view] = [view.mesh, _shaped(view.mesh, false), _shaped(view.mesh, true)]
	# The steel buckle keeps its shape and lies on the strap where that went.
	buckle = model.find_child("Buckle", true, false) as MeshInstance3D
	if buckle == null: return
	var middle := buckle.transform * buckle.mesh.get_aabb().get_center()
	buckle_places = [buckle.transform]
	for turned in [false, true]:
		var side := on_cuff(middle + Vector3(0, 0, 0.004), turned) - on_cuff(middle - Vector3(0, 0, 0.004), turned)
		var turn := Basis(Vector3.RIGHT, Vector3.BACK.signed_angle_to(side, Vector3.RIGHT))
		buckle_places.append(Transform3D(turn, on_cuff(middle, turned) - turn * middle) * buckle_places[OWN])

## A strap part's mesh closed round the cuff.
static func _shaped(mesh: Mesh, turned: bool) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in points.size():
		var across := normals[i].cross(Vector3.RIGHT if absf(normals[i].x) < 0.9 else Vector3.UP).normalized() * 0.0002
		var along := normals[i].cross(across)
		var point := on_cuff(points[i], turned)
		var normal := (on_cuff(points[i] + across, turned) - point).cross(on_cuff(points[i] + along, turned) - point).normalized()
		normals[i] = normal if normal.dot(normals[i]) > 0.0 else -normal
		points[i] = point
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var shaped := ArrayMesh.new()
	shaped.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	shaped.surface_set_material(0, mesh.surface_get_material(0))
	return shaped

## How far (radians, clockwise on the display) the content turns to stand upright for the player.
## Seen at a slant the display is sheared: halfway between its upright and its level lines.
func upright_turn() -> float:
	if head == null: return 0.0
	var into := global_transform.basis.orthonormalized().inverse()
	var sight := into * (head.global_position - global_position).normalized()
	var up := into * head.global_basis.y.normalized()
	var right := up.cross(sight).normalized()
	up = sight.cross(right)
	# On the display: x to 3 o'clock, y (the watch's z) to 6 o'clock.
	var upright := Vector2(-right.z, right.x)
	if upright.dot(Vector2(up.x, up.z)) < 0.0: upright = -upright
	var level := Vector2(-up.z, up.x)
	if level.dot(Vector2(right.x, right.z)) < 0.0: level = -level
	return Vector2.UP.angle_to((upright.normalized() + level.normalized().rotated(-PI * 0.5)).normalized())

func _turn_content(delta: float) -> void:
	if not turn_content or supported_gun.is_empty(): _content_goal = 0.0
	else:
		var limit := deg_to_rad(CONTENT_TURN)
		var turn := clampf(upright_turn(), -limit, limit)
		if absf(turn - _content_goal) > deg_to_rad(CONTENT_DEAD_ZONE): _content_goal = turn
	display.turn = lerpf(display.turn, _content_goal, 1.0 - exp(-CONTENT_SPEED * delta))
	if absf(display.turn - _content_goal) < 0.002: display.turn = _content_goal

func set_refresh_rate(rate: float) -> void:
	if rate > 1.0: refresh_rate = rate

## state: bars_state.gd current snapshot; hud: false while menus/codec/cutscenes own the screen.
func set_status(state: Dictionary, hud: bool) -> void:
	display.set_bars(state.get("bars", []) if hud and state.get("active", false) else [], hud)

## The guns in the hands (vr_rig.gd _guns_in_hands()), [] to show the time.
func set_guns(guns: Array) -> void:
	if display.guns == guns: return
	display.guns = guns
	_redraw_wait = 0.0

func _process(delta: float) -> void:
	var started := Time.get_ticks_usec()
	_process_watch(delta)
	VrPerf.add("watch", started)

func _process_watch(delta: float) -> void:
	var look := 0.0
	if head != null and is_inside_tree():
		var face := global_transform.basis.y.normalized()
		var to_head := head.global_transform.origin - global_transform.origin
		if to_head.length_squared() > 0.000001: look = face.dot(to_head.normalized())
	# Wake on look: dimmed at the side of the body, lit when the wrist turns to the face.
	var target := lerpf(0.18, 1.0, smoothstep(0.35, 0.8, look))
	brightness = move_toward(brightness, target, delta * (6.0 if target > brightness else 2.0))
	screen_material.set_shader_parameter("brightness", brightness)
	display.fps = Engine.get_frames_per_second()
	display.target_fps = refresh_rate
	display.advance(delta)
	_turn_content(delta)
	# The panel redraws at 30 Hz while looked at and 4 Hz otherwise.
	_redraw_wait -= delta
	if _redraw_wait <= 0.0:
		_redraw_wait = 1.0 / 30.0 if look > 0.3 else 0.25
		display.queue_redraw()
		display_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _build_display() -> void:
	display_viewport.name = "WatchDisplay"
	display_viewport.size = DISPLAY_SIZE
	display_viewport.disable_3d = true
	display_viewport.transparent_bg = false
	display_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(display_viewport)
	display.size = Vector2(DISPLAY_SIZE)
	display_viewport.add_child(display)
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;
uniform sampler2D panel : source_color, filter_linear;
uniform float brightness = 1.0;
uniform vec2 texel = vec2(0.0039, 0.0033);
uniform vec2 extent = vec2(0.046, 0.036);
uniform float chamfer = 0.0074;
// Signed distance (metres) to the octagonal glass outline.
float octagon(vec2 uv) {
	vec2 p = abs(uv - 0.5) * extent;
	vec2 h = extent * 0.5;
	return max(max(p.x - h.x, p.y - h.y), (p.x + p.y - (h.x + h.y - chamfer)) * 0.7071);
}
void fragment() {
	// 4 taps: the panel texture is larger than its size in the headset.
	vec3 c = texture(panel, UV + texel * vec2(-0.25, -0.25)).rgb + texture(panel, UV + texel * vec2(0.25, -0.25)).rgb
		+ texture(panel, UV + texel * vec2(-0.25, 0.25)).rgb + texture(panel, UV + texel * vec2(0.25, 0.25)).rgb;
	// Octagonal edge, antialiased (the model's screen mesh is this same octagon; the fallback
	// quad gets its corners cut away).
	float edge = octagon(UV);
	if (edge > 0.0) discard;
	ALBEDO = c * 0.25 * brightness * smoothstep(0.0, -0.0004, edge);
}
"""
	screen_material.shader = shader
	screen_material.set_shader_parameter("panel", display_viewport.get_texture())
	screen_material.set_shader_parameter("texel", Vector2(1.0 / DISPLAY_SIZE.x, 1.0 / DISPLAY_SIZE.y))
	screen_material.set_shader_parameter("extent", SCREEN)
	screen_material.set_shader_parameter("chamfer", SCREEN_CHAMFER)

func _build_model() -> void:
	# The case, strap and glass are the Blender model (assets/vr_models/blender/items/items.py,
	# watch()), loaded like the other VR items: palette material, VR layer, no shadows.
	var model := VrItems.new().load_model(MODEL, layer)
	if model == null:
		push_warning("VR watch: vr_item_%s.glb missing, showing the display only" % MODEL)
		model = Node3D.new()
	model.name = "Model"
	add_child(model)
	_shape_strap(model)
	var screen := model.find_child("Screen", true, false) as MeshInstance3D
	if screen == null:
		# Fallback: a bare quad where the model's display would be.
		var quad := PlaneMesh.new()
		quad.size = SCREEN
		screen = MeshInstance3D.new()
		screen.name = "Screen"
		screen.mesh = quad
		screen.layers = layer
		screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		screen.position = Vector3(0, SCREEN_HEIGHT, 0)
		model.add_child(screen)
	screen.material_override = screen_material
	var glass := model.find_child("Glass", true, false) as MeshInstance3D
	if glass != null:
		# Almost clear cover glass, only for the highlights.
		var clear := StandardMaterial3D.new()
		clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		clear.albedo_color = Color(0.02, 0.025, 0.03, 0.12)
		clear.roughness = 0.05
		clear.metallic_specular = 0.35
		glass.material_override = clear

## Normalised view of one native bar (bars_state.gd entry): what the watch draws.
static func bar_view(bar: Dictionary) -> Dictionary:
	return Display.bar_view(bar)


## The watch face, drawn into the display viewport.
class Display extends Control:
	const CELL_LIFE := 128           # life per cell: 1024 (full capacity) = 8 cells
	const CAPACITY_PIPS := 8
	const MONTHS := ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"]
	const GREEN := Color(0.31, 0.9, 0.55)
	const YELLOW := Color(0.92, 0.79, 0.24)
	const RED := Color(0.93, 0.24, 0.2)
	const BLUE := Color(0.29, 0.6, 1.0)
	const ORANGE := Color(0.95, 0.59, 0.16)
	const TEXT := Color(0.8, 0.93, 0.87)
	const DIM := Color(0.2, 0.38, 0.31)
	const TRACK := Color(0.055, 0.11, 0.095)
	const BACK := Color(0.024, 0.047, 0.043)
	var font: Font = ThemeDB.fallback_font
	var life := {}
	var oxygen := {}
	var bosses: Array[Dictionary] = []
	var hud := false
	var fps := 0.0
	var target_fps := 90.0
	## Shown instead of the time when not empty (set_guns).
	var guns: Array = []
	var clock := 0.0
	var pulse_phase := 0.0
	var damage_flash := 0.0
	## The content's turn on the glass (radians, clockwise).
	var turn := 0.0

	func set_bars(bars: Array, hud_on: bool) -> void:
		hud = hud_on
		var seen_oxygen := false
		var others: Array[Dictionary] = []
		for bar in bars:
			var view: Dictionary = bar_view(bar)
			match int(bar.get("kind", 0)):
				1:
					if view.damage and not life.get("damage", false): damage_flash = 1.0
					life = view
				2:
					oxygen = view
					seen_oxygen = true
				_: if others.size() < 2: others.append(view)
		if not seen_oxygen and hud: oxygen = {}
		if hud: bosses = others

	func advance(delta: float) -> void:
		clock += delta
		damage_flash = maxf(0.0, damage_flash - delta * 2.0)
		var ratio: float = life.get("ratio", 1.0)
		# Heart rate rises as life falls: 60 bpm full, 140 bpm near death.
		pulse_phase = fmod(pulse_phase + delta * lerpf(60.0, 140.0, 1.0 - ratio) / 60.0, 1.0)

	# Layout in display pixels (DISPLAY_SIZE, 10 px per mm of glass). The glass's corners are
	# cut by CUT px: nothing is drawn where x + y < CUT from any corner.
	const CUT := 74.0
	const MARGIN := 16.0
	## The outline of everything drawn below, in the same pixels.
	const CONTENT: Array[Vector2] = [Vector2(58, 20), Vector2(420, 34), Vector2(444, 72), Vector2(444, 246), Vector2(416, 318),
		Vector2(310, 356), Vector2(150, 356), Vector2(44, 318), Vector2(16, 246), Vector2(16, 104)]

	## The content's size that keeps all of it on the octagonal glass when it is turned.
	static func fit(angle: float) -> float:
		var half := Vector2(DISPLAY_SIZE) * 0.5
		var over := 1.0
		for corner in CONTENT:
			var at := (corner - half).rotated(angle).abs()
			over = maxf(over, maxf(maxf(at.x / half.x, at.y / half.y), (at.x + at.y) / (half.x + half.y - CUT)))
		return 1.0 / over

	func _draw() -> void:
		var w := size.x
		draw_rect(Rect2(Vector2.ZERO, size), BACK)
		for y in range(0, int(size.y), 3): draw_line(Vector2(0, y), Vector2(w, y), Color(0.035, 0.065, 0.058), 1.0)
		if turn != 0.0: draw_set_transform_matrix(Transform2D(turn, Vector2.ONE * fit(turn), 0.0, size * 0.5) * Transform2D(0.0, -size * 0.5))
		var dim := not hud
		_draw_header(w)
		var life_color := _life_color(life.get("ratio", 1.0))
		if life.get("ratio", 1.0) < 0.25 and fmod(clock, 0.8) < 0.3: life_color = life_color.darkened(0.55)
		var label_color := TEXT.lerp(RED, damage_flash)
		if dim:
			life_color = life_color.darkened(0.6)
			label_color = DIM
		# LIFE: label and % above a thick full-width bar, capacity pips between them.
		draw_string(font, Vector2(MARGIN, 134), "LIFE", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, label_color)
		var track := Rect2(MARGIN, 142, w - 2 * MARGIN, 56)
		var cells := _track(track, life, life_color, dim, true)
		if not life.is_empty():
			draw_string(font, Vector2(0, 134), "%d%%" % life.percent, HORIZONTAL_ALIGNMENT_RIGHT, w - MARGIN, 40, life_color)
		var slots := maxi(CAPACITY_PIPS, cells)
		var pip := minf(22.0, 180.0 / slots)
		for i in slots:
			draw_rect(Rect2(130 + i * pip, 112, pip - 4.0, 14), (GREEN if not dim else DIM) if i < cells and not life.is_empty() else TRACK)
		# O2: one row, dimmed until the game sends its bar.
		var o2_color := DIM.darkened(0.3) if oxygen.is_empty() else (BLUE.darkened(0.6) if dim else BLUE)
		draw_string(font, Vector2(MARGIN, 242), "O2", HORIZONTAL_ALIGNMENT_LEFT, -1, 38, o2_color if not oxygen.is_empty() else DIM.darkened(0.3))
		_track(Rect2(82, 210, w - 82 - 96, 34), oxygen, o2_color, dim, true)
		if not oxygen.is_empty():
			draw_string(font, Vector2(0, 242), "%d%%" % oxygen.percent, HORIZONTAL_ALIGNMENT_RIGHT, w - MARGIN, 38, o2_color)
		# Lower zone: the bosses (main one large, a second one smaller) or the pulse line.
		if bosses.is_empty() or dim: _draw_pulse(w, 256, 58)
		elif bosses.size() == 1: _boss(Rect2(30, 256, w - 60, 54), bosses[0], 34)
		else:
			_boss(Rect2(30, 254, w - 60, 34), bosses[0], 26)
			_boss(Rect2(34, 292, w - 68, 22), bosses[1], 18)
		_draw_fps(w)

	func _draw_header(w: float) -> void:
		var now := Time.get_datetime_dict_from_system()
		var colon := ":" if int(clock * 2.0) % 2 == 0 else " "
		if shows_guns(): _draw_guns()
		else: draw_string(font, Vector2(58, 86), "%02d%s%02d" % [now.hour, colon, now.minute], HORIZONTAL_ALIGNMENT_LEFT, -1, 84, TEXT if hud else TEXT.darkened(0.35))
		draw_string(font, Vector2(0, 60), "%02d %s" % [now.day, MONTHS[now.month - 1]], HORIZONTAL_ALIGNMENT_RIGHT, w - 40, 30, DIM.lightened(0.25))
		var ratio: float = life.get("ratio", 1.0)
		var status := "STANDBY" if not hud else "STABLE" if ratio > 0.5 else "CAUTION" if ratio > 0.25 else "DANGER"
		var status_color := DIM if not hud else _life_color(ratio)
		draw_string(font, Vector2(0, 96), status, HORIZONTAL_ALIGNMENT_RIGHT, w - MARGIN, 30, status_color)

	## The rounds are on the display, in the place of the time (never under menus).
	func shows_guns() -> bool:
		return hud and not guns.is_empty()

	static func gun_text(gun: Dictionary) -> String:
		return "\u221e" if gun.endless else "%d/%d" % [gun.rounds, gun.capacity]

	static func gun_color(gun: Dictionary) -> Color:
		if gun.endless: return GREEN
		if gun.rounds <= 0: return RED
		return YELLOW if gun.rounds * 4 <= gun.capacity else GREEN

	## One gun at the size of the time; two in a line each, with the letter of the hand.
	const GUN_SIZE := 84
	const TWO_GUNS_SIZE := 42
	func _draw_guns() -> void:
		if guns.size() == 1:
			draw_string(font, Vector2(58, 86), gun_text(guns[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, GUN_SIZE, gun_color(guns[0]))
			return
		for index in guns.size():
			var at := Vector2(58, 52 + index * 42)
			draw_string(font, at, "L" if guns[index].side == "left" else "R", HORIZONTAL_ALIGNMENT_LEFT, -1, TWO_GUNS_SIZE, TEXT)
			draw_string(font, at + Vector2(42, 0), gun_text(guns[index]), HORIZONTAL_ALIGNMENT_LEFT, -1, TWO_GUNS_SIZE, gun_color(guns[index]))

	## Headset frame rate, large at the bottom edge (between the cut corners).
	func _draw_fps(w: float) -> void:
		var fps_ratio := fps / maxf(target_fps, 1.0)
		var fps_color := GREEN if fps_ratio >= 0.95 else YELLOW if fps_ratio >= 0.8 else RED
		if not hud: fps_color = fps_color.darkened(0.5)
		var line_y := 318.0
		draw_line(Vector2(48, line_y), Vector2(w - 48, line_y), Color(0.12, 0.24, 0.2), 2.0)
		draw_string(font, Vector2(0, 354), "%d FPS" % roundi(fps), HORIZONTAL_ALIGNMENT_CENTER, w, 44, fps_color)

	## Fixed-width track: fill by ratio, red damage trail, cell dividers. Returns the cells.
	func _track(track: Rect2, view: Dictionary, color: Color, dim: bool, show_cells: bool) -> int:
		draw_rect(track, TRACK)
		if view.is_empty(): return 0
		draw_rect(Rect2(track.position, Vector2(track.size.x * view.rest, track.size.y)), Color(0.66, 0.12, 0.12) if not dim else TRACK)
		draw_rect(Rect2(track.position, Vector2(track.size.x * view.ratio, track.size.y)), color)
		if show_cells:
			for i in range(1, view.cells):
				var x: float = track.position.x + track.size.x * i / view.cells
				draw_line(Vector2(x, track.position.y), Vector2(x, track.end.y), BACK, 3.0)
		return view.cells

	## Boss bar: name and % written over a thick bar (dark outline keeps them readable).
	func _boss(track: Rect2, view: Dictionary, font_size: int) -> void:
		_track(track, view, ORANGE, false, false)
		var title: String = view.name if not view.name.is_empty() else "ENEMY"
		# Long names shrink to fit beside the % instead of being cut.
		var room := track.size.x - 20 - font_size * 2.4
		var fit := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var name_size := maxi(int(font_size * minf(1.0, room / maxf(fit, 1.0))), int(font_size * 0.6))
		var base := Vector2(track.position.x + 10, track.position.y + track.size.y * 0.5 + font_size * 0.36)
		var outline := maxi(4, font_size / 5)
		draw_string_outline(font, base, title, HORIZONTAL_ALIGNMENT_LEFT, room, name_size, outline, BACK)
		draw_string(font, base, title, HORIZONTAL_ALIGNMENT_LEFT, room, name_size, Color.WHITE)
		var pct := "%d%%" % view.percent
		draw_string_outline(font, Vector2(track.position.x, base.y), pct, HORIZONTAL_ALIGNMENT_RIGHT, track.size.x - 10, font_size, outline, BACK)
		draw_string(font, Vector2(track.position.x, base.y), pct, HORIZONTAL_ALIGNMENT_RIGHT, track.size.x - 10, font_size, Color.WHITE)

	func _draw_pulse(w: float, top: float, height: float) -> void:
		var points := PackedVector2Array()
		var ratio: float = life.get("ratio", 1.0)
		var color := _life_color(ratio) if hud else DIM
		var steps := 120
		var base := top + height * 0.62
		for i in steps:
			var t := float(i) / (steps - 1)
			# Three beats across the panel, scrolling with the heart rate.
			var phase := fmod(t * 3.0 - pulse_phase + 3.0, 1.0)
			var lift := 0.0
			if phase > 0.40 and phase < 0.44: lift = -height * 0.6 * sin((phase - 0.40) / 0.04 * PI)
			elif phase > 0.44 and phase < 0.48: lift = height * 0.3 * sin((phase - 0.44) / 0.04 * PI)
			elif phase > 0.55 and phase < 0.65: lift = -height * 0.12 * sin((phase - 0.55) / 0.1 * PI)
			points.append(Vector2(44 + t * (w - 88), base + lift))
		draw_polyline(points, color, 4.0, true)

	static func bar_view(bar: Dictionary) -> Dictionary:
		var maximum := maxi(int(bar.get("maximum", 0)), 1)
		var value := clampi(int(bar.get("value", 0)), 0, maximum)
		var rest := clampi(int(bar.get("rest", value)), value, maximum)
		var cells := maxi(1, roundi(float(maximum) / CELL_LIFE))
		return {"ratio": float(value) / maximum, "rest": float(rest) / maximum, "cells": cells,
			"percent": roundi(100.0 * value / maximum), "maximum": maximum, "name": String(bar.get("name", "")),
			"damage": int(bar.get("damage", 0)) != 0}

	static func _life_color(ratio: float) -> Color:
		return GREEN if ratio > 0.5 else YELLOW if ratio > 0.25 else RED
