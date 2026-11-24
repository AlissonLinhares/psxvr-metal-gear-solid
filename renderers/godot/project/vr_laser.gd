extends Node3D
## Red aiming laser of a VR gun (the SOCOM's module): a thin beam along -Z that ends on the first
## surface, with a dot there. The game has no Godot collision to ray cast, so a tiny viewport
## looking along the beam measures the distance (walls, props, guards) and the beam and dot
## shaders read it straight from the GPU.

const LENGTH := 30.0
const SLEEVE := 0.12
const PROBE_LAYER := 1 << 25
const INTERNAL_LAYERS := 1 << 17 | 1 << 19 # thermal and metadata copies
const PROBE_NEAR := 0.1

var beam: MeshInstance3D
var sleeve: MeshInstance3D
var dot_material: ShaderMaterial
var beam_material: ShaderMaterial
var probe_material: ShaderMaterial
var probe: SubViewport
var eye: Camera3D

func build(layer: int) -> void:
	probe = SubViewport.new()
	probe.size = Vector2i(16, 16)
	probe.use_hdr_2d = true
	# Plain rendering: the project default (FSR2, anti-aliasing) does not fit a few pixels.
	probe.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	probe.scaling_3d_scale = 1.0
	probe.msaa_3d = Viewport.MSAA_DISABLED
	probe.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	probe.use_taa = false
	probe.use_debanding = false
	probe.own_world_3d = false
	probe.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(probe)
	eye = Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.cull_mask = (0xfffff & ~layer & ~INTERNAL_LAYERS) | PROBE_LAYER
	# Its own plain environment: the measured distance must not be tone mapped or fogged.
	eye.environment = Environment.new()
	eye.environment.background_mode = Environment.BG_COLOR
	eye.environment.background_color = Color.BLACK
	eye.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	probe.add_child(eye)
	eye.current = true
	probe_material = ShaderMaterial.new()
	probe_material.shader = load("res://vr_laser_probe.gdshader")
	probe_material.render_priority = 127
	var screen := MeshInstance3D.new()
	screen.mesh = QuadMesh.new()
	screen.material_override = probe_material
	screen.layers = PROBE_LAYER
	screen.custom_aabb = AABB(Vector3.ONE * -100.0, Vector3.ONE * 200.0)
	eye.add_child(screen)
	var texture := probe.get_texture()
	beam_material = ShaderMaterial.new()
	beam_material.shader = load("res://vr_laser_beam.gdshader")
	beam_material.set_shader_parameter("probe", texture)
	beam_material.set_shader_parameter("tube_length", LENGTH)
	beam = _tube(0.0007, 0.0035, beam_material, layer)
	dot_material = ShaderMaterial.new()
	dot_material.shader = load("res://vr_laser.gdshader")
	dot_material.set_shader_parameter("probe", texture)
	dot_material.render_priority = 1
	sleeve = _tube(SLEEVE, SLEEVE * 1.6, dot_material, layer)
	show_beam(false)

func show_beam(on: bool) -> void:
	visible = on
	probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

## Beam from this node along its -Z; called every frame the laser is on.
func aim(world_scale: float) -> void:
	var at := global_transform.orthonormalized()
	var length := LENGTH * world_scale
	eye.global_transform = at
	eye.size = 0.004 * world_scale
	eye.near = PROBE_NEAR * world_scale
	eye.far = length
	probe_material.set_shader_parameter("beam_length", length)
	dot_material.set_shader_parameter("beam_from", at.origin)
	dot_material.set_shader_parameter("beam_dir", -at.basis.z)
	dot_material.set_shader_parameter("beam_length", length)
	dot_material.set_shader_parameter("start_gap", PROBE_NEAR * world_scale)
	dot_material.set_shader_parameter("dot_size", 0.004 * world_scale)

func _tube(near: float, far: float, material: Material, layer: int) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = far
	mesh.bottom_radius = near
	mesh.height = LENGTH
	mesh.radial_segments = 8
	mesh.rings = 1
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.layers = layer
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Cylinder +Y (its top, the far end) onto -Z, starting at the origin.
	node.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0, -LENGTH / 2.0))
	add_child(node)
	return node
