extends Node3D
## Physical lens of a VR optic (binoculars first; see docs/VR_LENS_TODO.md): a camera in the
## shared game world draws the magnified view into the optic's own eyepieces. Purely Godot side:
## the native subjective view (cinema screen) is never entered. On with MGS_VR_LENS=1 (launcher option).
##
## Zoom uses the game's projection distance (GM_Camera.zoom: 320 = 1x, 3200 = the original
## binoculars' maximum) over the original 160-pixel half width.

const HALF_WIDTH := 160.0
const BASE_ZOOM := 320.0
const LEVELS := [640.0, 1280.0, 2240.0, 3200.0]
const RESOLUTION := 768
const INTERNAL_LAYERS := 1 << 17 | 1 << 19 # thermal and metadata copies
## The optic's hand shake is damped more the higher the zoom (seconds at maximum zoom).
const STEADY_TIME := 0.06

## Optics in the item's frame (metres, barrel along -Z): eyepiece centres and radius, the point
## the camera looks from.
const OPTICS := {
	# PSG1: 20% past the game's maximum (3000), asked for in the headset, is "3x"; "1x" and "2x"
	# are a quarter and half of that distance. The front hand's trigger steps through them
	# (vr_firearm.gd); the eyepiece shows the step at the bottom.
	"psg1": {"eyes": [Vector3(0.0, 0.0, -0.0062)], "radius": 0.0155, "objective": Vector3(0.0, 0.0, -0.392), "zoom": 3600.0, "reticle": true,
		"zoom_steps": [900.0, 1800.0, 3600.0], "zoom_names": ["ZOOM 1x", "ZOOM 2x", "ZOOM 3x"]},
	# Photo camera: a display on its back shows the photo's own frame (288 x 176 pixels of the
	# native 320 x 224 picture); continuous zoom with the right stick. "frames" = housing boxes.
	12: {"eyes": [Vector3(0.0, 0.0305, 0.0219)], "size": Vector2(0.0712, 0.0435), "frames": [[Vector3(0.0, 0.0305, 0.0206), Vector3(0.0770, 0.0492, 0.0022)]], "objective": Vector3(0.0, 0.032, -0.056), "half_width": 144.0, "resolution": Vector2i(864, 528), "free_zoom": true},
	# Nikita: the screen of its own folding monitor (frame: that part), the missile's view.
	"nikita": {"eyes": [Vector3(-0.081, 0.013, 0.0268)], "size": Vector2(0.1025, 0.065), "objective": Vector3.ZERO, "zoom": 280.0, "resolution": Vector2i(880, 558)},
	# Stinger: the display on its sight (SCREEN in stinger.py), the view along the tube at 2x with
	# a red square on the target the game has locked.
	"stinger": {"eyes": [Vector3(-0.08, 0.145, 0.112)], "size": Vector2(0.094, 0.059), "objective": Vector3.ZERO, "zoom": 640.0, "resolution": Vector2i(880, 552), "sight": true},
	1: {"eyes": [Vector3(-0.032, 0.0, 0.0655), Vector3(0.032, 0.0, 0.0655)], "radius": 0.0098, "objective": Vector3(0.0, 0.0, -0.075)},
}

var viewport := SubViewport.new()
var camera := Camera3D.new()
var discs: Array[MeshInstance3D] = []
var material := ShaderMaterial.new()
var layer := 1
var level := 0
var free_zoom := BASE_ZOOM
var active := false
var shown_id: Variant = null
var aim := Basis.IDENTITY
## Scope zoom step (OPTICS "zoom_steps"); starts at the strongest.
var scope_step := -1
var zoom_label: Label3D

static func requested() -> bool:
	return OS.get_environment("MGS_VR_LENS") == "1"

static func takes_photos(id: Variant) -> bool:
	return OPTICS.get(id, {}).get("free_zoom", false)

## Photo camera zoom, like the original's steps of 1/32 per frame. `amount` -1..1.
func change_zoom(amount: float, delta: float) -> void:
	free_zoom = clampf(free_zoom * exp(amount * delta), BASE_ZOOM, LEVELS[-1])

static func has_optic(id: Variant) -> bool:
	return OPTICS.has(id)

static func fov_of(zoom: float) -> float:
	return rad_to_deg(2.0 * atan(HALF_WIDTH / maxf(zoom, 1.0)))

static func magnification(zoom: float) -> float:
	return zoom / BASE_ZOOM

func setup(vr_layer: int, shadow_atlas: int = 0) -> void:
	layer = vr_layer
	viewport.name = "LensViewport"
	viewport.size = Vector2i(RESOLUTION, RESOLUTION)
	viewport.own_world_3d = false
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = 1.0
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	if shadow_atlas > 0: viewport.positional_shadow_atlas_size = shadow_atlas
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	viewport.add_child(camera)
	camera.current = true
	var shader := Shader.new()
	shader.code = "shader_type spatial; render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled; " + \
		"uniform sampler2D image : source_color, filter_linear; uniform bool reticle = false; uniform bool rectangle = false; uniform float link = 1.0; uniform vec2 fit = vec2(1.0); " + \
		"uniform bool sight = false; uniform vec4 lock = vec4(0.0); uniform float aspect = 1.0; " + \
		"void fragment() { float r = rectangle ? 0.0 : length(UV - vec2(0.5)) * 2.0; if (r > 1.0) discard; " + \
		"vec2 uv = (UV - vec2(0.5)) * fit + vec2(0.5); float inside = step(0.0, min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y))); " + \
		"ALBEDO = texture(image, uv).rgb * inside * (1.0 - smoothstep(0.88, 1.0, r)); " + \
		"if (link < 0.5) { float n = fract(sin(dot(floor(UV * vec2(160.0, 96.0)) + vec2(floor(TIME * 24.0)), vec2(12.9898, 78.233))) * 43758.5453); ALBEDO = vec3(n * 0.45); } " + \
		"if (link < -0.5) ALBEDO = vec3(0.01, 0.012, 0.012); " + \
		"if (reticle) { vec2 p = abs(UV - vec2(0.5)); if (min(p.x, p.y) < 0.0022 && max(p.x, p.y) > 0.02) ALBEDO = vec3(0.0); } " + \
		"if (sight && link > 0.5) { vec2 shape = vec2(aspect, 1.0); vec2 c = abs(UV - vec2(0.5)) * shape; " + \
		"if (min(c.x, c.y) < 0.003 && max(c.x, c.y) > 0.025 && max(c.x, c.y) < 0.07) ALBEDO = vec3(0.55, 0.75, 0.55); " + \
		"vec2 b = (abs(UV - lock.xy) - lock.zw) * shape; if (lock.z > 0.0 && abs(max(b.x, b.y)) < 0.009) ALBEDO = vec3(1.0, 0.02, 0.01); } }"
	material.shader = shader
	material.set_shader_parameter("image", viewport.get_texture())
	hide_lens()

func hide_lens() -> void:
	active = false
	visible = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

## Next zoom step; wraps back to the widest.
func next_level() -> void:
	level = (level + 1) % LEVELS.size()

## Next scope zoom step (PSG1): 1x, 2x, 3x, then 1x again.
func next_scope_zoom() -> void:
	var steps: Array = OPTICS.psg1.zoom_steps
	scope_step = (_scope_step(steps) + 1) % steps.size()
	_show_zoom_label()

func _scope_step(steps: Array) -> int:
	return scope_step if scope_step >= 0 and scope_step < steps.size() else steps.size() - 1

## Projection distance of an optic with a fixed zoom or zoom steps.
func optic_zoom(id: Variant) -> float:
	var optic: Dictionary = OPTICS.get(id, {})
	if optic.has("zoom_steps"): return float(optic.zoom_steps[_scope_step(optic.zoom_steps)])
	return float(optic.get("zoom", zoom()))

func _show_zoom_label() -> void:
	if zoom_label == null: return
	var optic: Dictionary = OPTICS.get(shown_id, {})
	zoom_label.visible = optic.has("zoom_names")
	if zoom_label.visible: zoom_label.text = optic.zoom_names[_scope_step(optic.zoom_steps)]

func zoom() -> float:
	return free_zoom if takes_photos(shown_id) else LEVELS[level]

## Shows the lens on the optic held at `item` (global transform, world scale included).
## `view`: where the picture is taken instead of the optic's own objective (the missile).
## `link`: 1 picture, 0 lost signal, -1 display off.
func show_lens(id: Variant, item: Transform3D, world_camera: Camera3D, delta: float, view: Variant = null, link := 1) -> void:
	if not OPTICS.has(id):
		hide_lens()
		return
	if typeof(shown_id) != typeof(id) or shown_id != id: _build(id)
	material.set_shader_parameter("image", viewport.get_texture())
	material.set_shader_parameter("fit", Vector2.ONE)
	material.set_shader_parameter("link", float(link))
	material.set_shader_parameter("lock", Vector4.ZERO)
	var rigid := item.orthonormalized().basis
	if not active:
		aim = rigid
		active = true
		visible = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if link == 1 else SubViewport.UPDATE_DISABLED
	global_transform = item
	# A gun is never smoothed here: the picture must match the shot (vr_firearm.gd steadies the gun itself).
	if OPTICS[id].has("zoom"):
		aim = rigid
	else:
		var steady: float = STEADY_TIME * zoom() / LEVELS[-1]
		aim = Basis(aim.get_rotation_quaternion().slerp(rigid.get_rotation_quaternion(), 1.0 - exp(-delta / steady)))
	var scale_now := item.basis.get_scale().x
	if world_camera != null:
		camera.cull_mask = world_camera.cull_mask & ~layer & ~INTERNAL_LAYERS
		camera.environment = world_camera.environment
	var distance := optic_zoom(id)
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = rad_to_deg(2.0 * atan(float(OPTICS[id].get("half_width", HALF_WIDTH)) / distance))
	camera.near = 0.02 * scale_now
	camera.far = 250.0
	# The camera is in its own viewport: it does not inherit this node's transform.
	camera.global_transform = view if view is Transform3D else Transform3D(aim, item * (OPTICS[id].objective as Vector3))

## Red square on a display with a "sight": around `at` (world), `half` metres to each side. Call it
## after show_lens. It never gets too small to see, and stays at the edge for a target out of view.
func mark_target(at: Vector3, half: float) -> void:
	var optic: Dictionary = OPTICS.get(shown_id, {})
	if not active or not optic.get("sight", false): return
	var seen := camera.global_transform.affine_inverse() * at
	if seen.z > -0.01: return
	var aspect: float = (optic.size as Vector2).aspect()
	var width := -seen.z * 2.0 * tan(deg_to_rad(camera.fov) / 2.0)
	var reach := clampf(half / width, 0.04, 0.26)
	var side := Vector2(reach, reach * aspect)
	var centre := (Vector2(0.5, 0.5) + Vector2(seen.x, -seen.y * aspect) / width).clamp(side + Vector2(0.01, 0.01), Vector2(0.99, 0.99) - side)
	material.set_shader_parameter("lock", Vector4(centre.x, centre.y, side.x, side.y))

## The device's display shows another picture (the flat game screen while a photo is saved).
func show_picture(id: Variant, item: Transform3D, picture: Texture2D) -> void:
	if not OPTICS.has(id) or not OPTICS[id].has("size"): return
	if typeof(shown_id) != typeof(id) or shown_id != id: _build(id)
	active = false
	visible = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	global_transform = item
	var shape := Vector2(picture.get_size())
	var ratio: float = (shape.x / maxf(shape.y, 1.0)) / ((OPTICS[id].size as Vector2).x / (OPTICS[id].size as Vector2).y)
	material.set_shader_parameter("image", picture)
	material.set_shader_parameter("fit", Vector2(1.0, ratio) if ratio > 1.0 else Vector2(1.0 / ratio, 1.0))
	material.set_shader_parameter("link", 1.0)

func _build(id: Variant) -> void:
	for disc in discs: disc.queue_free()
	discs.clear()
	shown_id = id
	var optic: Dictionary = OPTICS[id]
	material.set_shader_parameter("reticle", bool(optic.get("reticle", false)))
	viewport.size = optic.get("resolution", Vector2i(RESOLUTION, RESOLUTION))
	material.set_shader_parameter("rectangle", optic.has("size"))
	material.set_shader_parameter("sight", bool(optic.get("sight", false)))
	material.set_shader_parameter("lock", Vector4.ZERO)
	if optic.has("size"): material.set_shader_parameter("aspect", (optic.size as Vector2).aspect())
	for housing in optic.get("frames", []):
		var box := BoxMesh.new()
		box.size = housing[1]
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color(0.035, 0.037, 0.04)
		paint.roughness = 0.6
		box.material = paint
		var body := MeshInstance3D.new()
		body.mesh = box
		body.layers = layer
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.position = housing[0]
		add_child(body)
		discs.append(body)
	if zoom_label == null:
		zoom_label = Label3D.new()
		zoom_label.name = "ZoomStep"
		zoom_label.layers = layer
		zoom_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		zoom_label.shaded = false
		zoom_label.double_sided = false
		zoom_label.font_size = 48
		zoom_label.outline_size = 10
		zoom_label.modulate = Color(0.55, 1.0, 0.55)
		zoom_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
		zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		add_child(zoom_label)
	zoom_label.visible = false
	if optic.has("zoom_names"):
		# Inside the bottom of the eyepiece, just in front of the picture; about 2.5 mm tall.
		var eye: Vector3 = optic.eyes[0]
		zoom_label.pixel_size = float(optic.radius) * 0.16 / zoom_label.font_size
		zoom_label.position = eye + Vector3(0.0, -float(optic.radius) * 0.62, 0.0004)
		_show_zoom_label()
	for at in optic.eyes:
		var quad := QuadMesh.new()
		quad.size = optic.size if optic.has("size") else Vector2.ONE * float(optic.radius) * 2.0
		quad.material = material
		var disc := MeshInstance3D.new()
		disc.mesh = quad
		disc.layers = layer
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.position = at
		add_child(disc)
		discs.append(disc)
