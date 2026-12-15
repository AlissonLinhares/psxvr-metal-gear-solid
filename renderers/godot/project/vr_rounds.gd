extends RefCounted
## VR cartridges: live rounds (chamber, top of the magazine, ejected by hand) and spent cases,
## built from real calibre dimensions, plus the flight of everything the guns eject.

const SEGMENTS := 16
const LIFETIME := 12.0
const LIMIT := 48
const GRAVITY := 9.8
const REST_HEIGHT := 0.006

## Metres: case radius / length, neck radius and its shoulder start (bottlenecks), bullet
## radius, overall length.
const CALIBRES := {
	"45": {"case": 0.0060, "case_length": 0.0228, "neck": 0.0060, "shoulder": 0.0228, "bullet": 0.0057, "length": 0.0324},
	"9": {"case": 0.0049, "case_length": 0.0192, "neck": 0.0048, "shoulder": 0.0192, "bullet": 0.0045, "length": 0.0297},
	"556": {"case": 0.0048, "case_length": 0.0447, "neck": 0.0032, "shoulder": 0.0365, "bullet": 0.0028, "length": 0.0574},
	"762": {"case": 0.0060, "case_length": 0.0512, "neck": 0.0044, "shoulder": 0.0396, "bullet": 0.0039, "length": 0.0711},
}

static var _meshes: Dictionary = {}
static var _brass: StandardMaterial3D
static var _copper: StandardMaterial3D
static var _dark: StandardMaterial3D

var flying: Array = []

## Mesh centred on the cartridge, bullet towards -Z (the gun frame's muzzle direction).
static func mesh(calibre: String, spent: bool) -> ArrayMesh:
	var key := calibre + ("_spent" if spent else "")
	if _meshes.has(key): return _meshes[key]
	if _brass == null:
		_brass = _material(Color(0.80, 0.58, 0.24), 0.55, 0.35)
		_copper = _material(Color(0.66, 0.36, 0.20), 0.55, 0.35)
		_dark = _material(Color(0.05, 0.05, 0.05), 0.0, 0.9)
	var c: Dictionary = CALIBRES[calibre]
	var base: float = c.length / 2.0
	var r: float = c.case
	# Profiles as (radius, distance from the base): rim, extractor groove, body, shoulder, neck.
	var body: Array = [Vector2(0, 0), Vector2(r * 0.97, 0), Vector2(r, 0.0004), Vector2(r, 0.0012), Vector2(r * 0.84, 0.0016), Vector2(r * 0.84, 0.0024), Vector2(r, 0.0032), Vector2(r, c.shoulder)]
	if c.neck < r * 0.9: body.append(Vector2(c.neck, c.shoulder + (c.case_length - c.shoulder) * 0.35))
	body.append(Vector2(c.neck, c.case_length))
	var result := ArrayMesh.new()
	_lathe(result, body, base, _brass)
	if spent:
		_lathe(result, [Vector2(c.neck, c.case_length), Vector2(c.neck * 0.86, c.case_length), Vector2(c.neck * 0.86, c.case_length - 0.004), Vector2(0, c.case_length - 0.004)], base, _dark)
	else:
		var tip: float = c.length - c.case_length
		var ogive: Array = [Vector2(c.neck, c.case_length)]
		for step in 7:
			var t := step / 6.0
			ogive.append(Vector2(float(c.bullet) * sqrt(maxf(1.0 - t * t * t, 0.0)), c.case_length + tip * t))
		_lathe(result, ogive, base, _copper)
	_lathe(result, [Vector2(0, -0.00005), Vector2(r * 0.42, -0.00005), Vector2(r * 0.42, 0.0)], base, _copper)
	_meshes[key] = result
	return result

static func length(calibre: String) -> float:
	return CALIBRES[calibre].length

static func view(calibre: String, spent: bool, layer: int) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh(calibre, spent)
	node.layers = layer
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

static func _material(colour: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.metallic = metallic
	material.roughness = roughness
	return material

## Surface of revolution around Z; distances run from the base (+Z end) towards -Z.
static func _lathe(target: ArrayMesh, profile: Array, base: float, material: Material) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i + 1]
		for k in SEGMENTS:
			var t0 := TAU * k / SEGMENTS
			var t1 := TAU * (k + 1) / SEGMENTS
			var p00 := Vector3(cos(t0) * a.x, sin(t0) * a.x, base - a.y)
			var p01 := Vector3(cos(t1) * a.x, sin(t1) * a.x, base - a.y)
			var p10 := Vector3(cos(t0) * b.x, sin(t0) * b.x, base - b.y)
			var p11 := Vector3(cos(t1) * b.x, sin(t1) * b.x, base - b.y)
			# Outward normal of this band (Godot's front faces wind clockwise).
			var slope := Vector2(b.y - a.y, b.x - a.x).normalized()
			var n0 := Vector3(cos(t0) * slope.x, sin(t0) * slope.x, slope.y)
			var n1 := Vector3(cos(t1) * slope.x, sin(t1) * slope.x, slope.y)
			for corner in [[p00, n0], [p01, n1], [p11, n1], [p00, n0], [p11, n1], [p10, n0]]:
				tool.set_normal(corner[1])
				tool.add_vertex(corner[0])
	tool.set_material(material)
	tool.commit(target)

## Throws a round or a case out of the gun. `floor_at` is a point on the floor, `up` its normal.
func eject(parent: Node3D, calibre: String, spent: bool, layer: int, at: Transform3D, velocity: Vector3, floor_at: Vector3, up: Vector3, now: float) -> void:
	throw_node(parent, view(calibre, spent, layer), at, velocity, floor_at, up, now)

## Throws any small part (the M60's belt links): it flies, bounces and rests like a case.
func throw_node(parent: Node3D, node: Node3D, at: Transform3D, velocity: Vector3, floor_at: Vector3, up: Vector3, now: float) -> void:
	parent.add_child(node)
	node.global_transform = at
	var axis := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-0.3, 0.3))
	flying.append({"node": node, "velocity": velocity, "born": now, "floor": floor_at, "up": up, "axis": axis.normalized() if axis.length_squared() > 0.01 else Vector3.RIGHT,
		"spin": randf_range(14.0, 26.0), "still": false})
	while flying.size() > LIMIT: _remove(flying[0])

func update(now: float, delta: float, world_scale: float) -> void:
	for item in flying.duplicate():
		if not is_instance_valid(item.node) or now - float(item.born) > LIFETIME:
			_remove(item)
			continue
		if item.still: continue
		var node: Node3D = item.node
		var up: Vector3 = item.up
		item.velocity = (item.velocity as Vector3) - up * GRAVITY * world_scale * delta
		node.global_position += (item.velocity as Vector3) * delta
		node.global_basis = Basis(item.axis as Vector3, float(item.spin) * delta) * node.global_basis
		var height := (node.global_position - (item.floor as Vector3)).dot(up)
		var rest := REST_HEIGHT * world_scale
		if height < rest:
			node.global_position += up * (rest - height)
			var speed := (item.velocity as Vector3).dot(up)
			item.velocity = ((item.velocity as Vector3) - up * speed) * 0.55 + up * absf(speed) * 0.35
			item.spin = float(item.spin) * 0.5
			if absf(speed) < 0.5 * world_scale: item.still = true

func clear() -> void:
	for item in flying.duplicate(): _remove(item)

func _remove(item: Dictionary) -> void:
	flying.erase(item)
	if is_instance_valid(item.node): (item.node as Node).queue_free()
