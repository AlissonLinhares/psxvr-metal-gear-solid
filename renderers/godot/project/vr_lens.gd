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
	"psg1": {"eyes": [Vector3(0.0, 0.0, -0.0062)], "radius": 0.0155, "objective": Vector3(0.0, 0.0, -0.392), "zoom": 3000.0, "reticle": true},
	1: {"eyes": [Vector3(-0.032, 0.0, 0.0655), Vector3(0.032, 0.0, 0.0655)], "radius": 0.0098, "objective": Vector3(0.0, 0.0, -0.075)},
}

var viewport := SubViewport.new()
var camera := Camera3D.new()
var discs: Array[MeshInstance3D] = []
var material := ShaderMaterial.new()
var layer := 1
var level := 0
var active := false
var shown_id: Variant = null
var aim := Basis.IDENTITY

static func requested() -> bool:
	return OS.get_environment("MGS_VR_LENS") == "1"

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
		"uniform sampler2D image : source_color, filter_linear; uniform bool reticle = false; " + \
		"void fragment() { float r = length(UV - vec2(0.5)) * 2.0; if (r > 1.0) discard; " + \
		"ALBEDO = texture(image, UV).rgb * (1.0 - smoothstep(0.88, 1.0, r)); " + \
		"if (reticle) { vec2 p = abs(UV - vec2(0.5)); if (min(p.x, p.y) < 0.0022 && max(p.x, p.y) > 0.02) ALBEDO = vec3(0.0); } }"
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

func zoom() -> float:
	return LEVELS[level]

## Shows the lens on the optic held at `item` (global transform, world scale included).
func show_lens(id: Variant, item: Transform3D, world_camera: Camera3D, delta: float) -> void:
	if not OPTICS.has(id):
		hide_lens()
		return
	if typeof(shown_id) != typeof(id) or shown_id != id: _build(id)
	var rigid := item.orthonormalized().basis
	if not active:
		aim = rigid
		active = true
		visible = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	global_transform = item
	# A gun is never smoothed: the picture must match the shot.
	if OPTICS[id].has("zoom"):
		aim = rigid
	else:
		var steady: float = STEADY_TIME * zoom() / LEVELS[-1]
		aim = Basis(aim.get_rotation_quaternion().slerp(rigid.get_rotation_quaternion(), 1.0 - exp(-delta / steady)))
	var scale_now := item.basis.get_scale().x
	if world_camera != null:
		camera.cull_mask = world_camera.cull_mask & ~layer & ~INTERNAL_LAYERS
		camera.environment = world_camera.environment
	camera.fov = fov_of(float(OPTICS[id].get("zoom", zoom())))
	camera.near = 0.02 * scale_now
	camera.far = 250.0
	# The camera is in its own viewport: it does not inherit this node's transform.
	camera.global_transform = Transform3D(aim, item * (OPTICS[id].objective as Vector3))

func _build(id: Variant) -> void:
	for disc in discs: disc.queue_free()
	discs.clear()
	shown_id = id
	var optic: Dictionary = OPTICS[id]
	material.set_shader_parameter("reticle", bool(optic.get("reticle", false)))
	for at in optic.eyes:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * float(optic.radius) * 2.0
		quad.material = material
		var disc := MeshInstance3D.new()
		disc.mesh = quad
		disc.layers = layer
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.position = at
		add_child(disc)
		discs.append(disc)
