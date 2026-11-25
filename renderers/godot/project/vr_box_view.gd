extends MeshInstance3D
## Inside of a cardboard box worn over the head: real walls around the player with a slit to look
## through on each side, the floor open. Turns with the head's heading only, so looking down
## shows the open bottom and looking up the lid. Child of the headset camera (through vr_vision).

const HALF := 0.46
const TOP := 0.24
const BOTTOM := -0.75
const THICK := 0.012
## Slit half width and its lower / upper edge from the eyes: front, then the other sides.
const FRONT := [0.33, -0.15, 0.11]
const SIDES := [0.12, -0.10, 0.06]
const CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
varying vec3 at;
void vertex() { at = VERTEX; }
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	// UV is in metres; UV2.x is the light that leaks in (by the slits and the floor).
	float flutes = 0.5 + 0.5 * sin(UV.x * 6.2832 / 0.008);
	flutes = mix(flutes, 0.5, smoothstep(0.2, 0.8, fwidth(UV.x) / 0.008));
	float fibre = noise(UV * vec2(60.0, 420.0)) * 0.6 + noise(UV * 9.0) * 0.4;
	vec3 board = vec3(0.30, 0.175, 0.085) * (0.8 + 0.12 * flutes + 0.25 * fibre);
	float corner = min(max(0.46 - abs(at.x), 0.0), 0.2) + min(max(0.46 - abs(at.z), 0.0), 0.2);
	float crease = smoothstep(0.0, 0.16, corner);
	ALBEDO = board * mix(0.16, 1.0, UV2.x) * mix(0.55, 1.0, crease);
}
"""

func setup(layer: int) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for wall in 4:
		var turn := Basis(Vector3.UP, wall * PI / 2.0)
		var slit: Array = FRONT if wall == 0 else SIDES
		var w: float = slit[0]
		var low: float = slit[1]
		var high: float = slit[2]
		_panel(tool, turn, -HALF, HALF, high, TOP, 0.75, 0.2)
		_panel(tool, turn, -HALF, HALF, BOTTOM, low, 0.8, 0.6)
		for edge in [-1.0, 1.0]: _side(tool, turn, edge, w, low, high)
		# Cut edge of the cardboard around the slit, lit from outside.
		for lip in [[Vector3(-w, low, 0), Vector3(w, low, 0)], [Vector3(w, high, 0), Vector3(-w, high, 0)],
				[Vector3(-w, high, 0), Vector3(-w, low, 0)], [Vector3(w, low, 0), Vector3(w, high, 0)]]:
			var a: Vector3 = lip[0] + Vector3(0, 0, -HALF)
			var b: Vector3 = lip[1] + Vector3(0, 0, -HALF)
			var out := Vector3(0, 0, -THICK)
			_quad(tool, [turn * a, turn * b, turn * (b + out), turn * (a + out)], [Vector2.ZERO, Vector2(a.distance_to(b), 0), Vector2(a.distance_to(b), THICK), Vector2(0, THICK)], [1.3, 1.3, 1.6, 1.6])
	# Lid: two flaps meeting in the middle.
	_quad(tool, [Vector3(-HALF, TOP, -HALF), Vector3(HALF, TOP, -HALF), Vector3(HALF, TOP, -0.0015), Vector3(-HALF, TOP, -0.0015)],
		[Vector2(-HALF, -HALF), Vector2(HALF, -HALF), Vector2(HALF, 0), Vector2(-HALF, 0)], [0.2, 0.2, 0.15, 0.15])
	_quad(tool, [Vector3(-HALF, TOP, 0.0015), Vector3(HALF, TOP, 0.0015), Vector3(HALF, TOP, HALF), Vector3(-HALF, TOP, HALF)],
		[Vector2(-HALF, 0), Vector2(HALF, 0), Vector2(HALF, HALF), Vector2(-HALF, HALF)], [0.12, 0.12, 0.2, 0.2])
	mesh = tool.commit()
	var shader := Shader.new()
	shader.code = CODE
	var material := ShaderMaterial.new()
	material.shader = shader
	material_override = material
	layers = layer
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visible = false

func _panel(tool: SurfaceTool, turn: Basis, left: float, right: float, low: float, high: float, light_low: float, light_high: float) -> void:
	_quad(tool, [turn * Vector3(left, low, -HALF), turn * Vector3(right, low, -HALF), turn * Vector3(right, high, -HALF), turn * Vector3(left, high, -HALF)],
		[Vector2(left, -low), Vector2(right, -low), Vector2(right, -high), Vector2(left, -high)], [light_low, light_low, light_high, light_high])

func _side(tool: SurfaceTool, turn: Basis, edge: float, w: float, low: float, high: float) -> void:
	_quad(tool, [turn * Vector3(edge * HALF, low, -HALF), turn * Vector3(edge * w, low, -HALF), turn * Vector3(edge * w, high, -HALF), turn * Vector3(edge * HALF, high, -HALF)],
		[Vector2(edge * HALF, -low), Vector2(edge * w, -low), Vector2(edge * w, -high), Vector2(edge * HALF, -high)], [0.45, 0.75, 0.7, 0.35])

func _quad(tool: SurfaceTool, points: Array, uvs: Array, light: Array) -> void:
	for index in [0, 1, 2, 0, 2, 3]:
		tool.set_uv(uvs[index])
		tool.set_uv2(Vector2(light[index], 0))
		tool.add_vertex(points[index])

## Heading of the head only (its sideways axis stays usable when looking straight up or down).
func follow(head: Transform3D) -> void:
	var side := head.basis.x
	side.y = 0
	if side.length_squared() < 0.01: return
	side = side.normalized()
	var level := Basis(side, Vector3.UP, side.cross(Vector3.UP))
	transform = Transform3D(head.basis.orthonormalized().inverse() * level, Vector3.ZERO)
