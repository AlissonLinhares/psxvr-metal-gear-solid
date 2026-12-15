extends Node3D
## Fire in the headset: muzzle flashes, explosions and bullet hits. The game draws these as
## flat-window sprites that never reach the stereo view; the native side reports where they
## start (mgs_vr.c MgsVrEffect) and this node draws them with procedural fire (vr_fire.gdshader).

## Same values as MGS_VR_FX_* (include/mgs_vr.h).
enum { BLAST = 1, BLAST_MINI, BLAST_TINY, BLAST_HIGH, IMPACT }
enum { FIRE, SMOKE, STAR, FLAME, STREAK }

const SHADER = preload("res://vr_fire.gdshader")
const LIMIT := 160
const LIGHTS := 4
const FIRE_COLOR := Color(1.0, 0.68, 0.36)

var layer := 1
var particles: Array = []
var lights: Array = []
var quad: QuadMesh
## Quad hanging from its origin along -Z (muzzle flames) or -Z streaks.
var blade: ArrayMesh

func setup(visual_layer: int) -> void:
	layer = visual_layer
	_meshes()
	if not is_inside_tree():
		ready.connect(_warm, CONNECT_ONE_SHOT)
		return
	_warm()

func _warm() -> void:
	# First use compiles the shader: do it now, invisibly small, not in a fight.
	_add(FIRE, Vector3.ZERO, 0.0001, 0.0001, 0.5)

func _meshes() -> void:
	if quad != null: return
	quad = QuadMesh.new()
	quad.size = Vector2.ONE
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 0, -1), Vector3(-0.5, 0, -1)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	blade = ArrayMesh.new()
	blade.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

## A particle growing from `from` to `to` (world size); `frame` places the ones that do not
## face the viewer.
func _add(kind: int, at: Vector3, from: float, to: float, life: float, velocity := Vector3.ZERO, strength := 1.0, drag := 2.5, delay := 0.0) -> Dictionary:
	_meshes()
	if particles.size() >= LIMIT: _drop(particles[0])
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("kind", kind)
	material.set_shader_parameter("seed", randf() * 100.0)
	material.set_shader_parameter("strength", strength)
	material.set_shader_parameter("billboard", kind <= STAR)
	var node := MeshInstance3D.new()
	node.mesh = quad if kind <= STAR else blade
	node.material_override = material
	node.layers = layer
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.visible = delay <= 0.0
	add_child(node)
	node.global_position = at
	node.scale = Vector3.ONE * from
	var particle := {"node": node, "kind": kind, "age": -delay, "life": life, "from": from, "to": to, "velocity": velocity, "drag": drag, "pull": Vector3.ZERO}
	particles.append(particle)
	return particle

func _drop(particle: Dictionary) -> void:
	particles.erase(particle)
	if is_instance_valid(particle.node): particle.node.queue_free()

func _light(at: Vector3, energy: float, reach: float, life: float) -> void:
	if lights.size() >= LIGHTS:
		lights[0].node.queue_free()
		lights.remove_at(0)
	var node := OmniLight3D.new()
	node.light_color = FIRE_COLOR
	node.light_energy = energy
	node.omni_range = reach
	node.shadow_enabled = false
	add_child(node)
	node.global_position = at
	lights.append({"node": node, "age": 0.0, "life": life, "energy": energy})

## Gun shot: a short star and crossed flames of burning gas, then a wisp of smoke.
func flash(muzzle: Transform3D, world_scale: float, strength := 1.0) -> void:
	var frame := muzzle.orthonormalized()
	var forward := -frame.basis.z
	var size := world_scale * lerpf(0.5, 1.0, clampf(strength, 0.0, 1.0)) * randf_range(0.85, 1.15)
	# Over 1 (the M60's exaggerated flame, vr_guns.gd "flash"): the same flash, that many times
	# bigger; the particles keep full opacity.
	if strength > 1.0:
		size *= strength
		_light(frame.origin + forward * 0.1 * size, 1.6 * strength, 4.0 * strength, 0.06)
		strength = 1.0
	if strength >= 0.5:
		_add(STAR, frame.origin + forward * 0.03 * size, 0.15 * size, 0.2 * size, 0.045, Vector3.ZERO, strength)
		_light(frame.origin + forward * 0.1, 1.6 * strength, 4.0, 0.05)
	var spin := randf() * PI
	for turn in 3:
		var particle := _add(FLAME, frame.origin, 1.0, 1.0, 0.045, Vector3.ZERO, strength)
		var blade_basis := frame.basis * Basis(Vector3.BACK, spin + turn * PI / 3.0)
		var length := randf_range(0.16, 0.24) * size
		particle.node.global_transform = Transform3D(blade_basis.scaled_local(Vector3(length * 0.42, 1.0, length)), frame.origin)
		particle["fixed"] = true
	for wisp in 2:
		_add(SMOKE, frame.origin + forward * 0.05 * size, 0.04 * size, 0.28 * size, randf_range(0.35, 0.6),
			(forward * randf_range(0.4, 1.0) + _scatter(0.2)) * world_scale, 0.22, 3.0)

func _scatter(amount: float) -> Vector3:
	return Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * amount

## An effect the game started; `back` points back along a bullet's path.
func start(kind: int, at: Vector3, back: Vector3, up: Vector3) -> void:
	match kind:
		BLAST: explosion(at, up, 1.0)
		BLAST_MINI: explosion(at, up, 0.5)
		BLAST_TINY: explosion(at, up, 0.2)
		BLAST_HIGH: explosion(at, up, 1.3)
		IMPACT: impact(at, back.normalized() if back.length_squared() > 0.0 else up, up)

## Fireball, rolling fire, thrown sparks and a rising smoke cloud. `size` 1 = a grenade or missile.
func explosion(at: Vector3, up: Vector3, size: float) -> void:
	var centre := at + up * 0.5 * size
	_light(centre + up * 0.3 * size, 6.0 * minf(size, 1.0), 9.0 * size, 0.45)
	_add(STAR, centre, 1.6 * size, 3.2 * size, 0.09, Vector3.ZERO, 1.2)
	_add(FIRE, centre, 1.1 * size, 3.4 * size, 0.5, up * 0.8 * size)
	for ball in (7 if size > 0.3 else 3):
		var way := (_scatter(1.0) + up * 0.6).normalized()
		_add(FIRE, centre + way * 0.25 * size, 0.7 * size, randf_range(1.5, 2.4) * size, randf_range(0.45, 0.85),
			way * randf_range(2.2, 5.0) * size, 1.0, 3.5, randf_range(0.0, 0.06))
	for puff in (7 if size > 0.3 else 3):
		var way := _scatter(1.0) + up * 0.8
		var particle := _add(SMOKE, centre + way * 0.3 * size, 1.2 * size, randf_range(2.6, 4.0) * size, randf_range(1.6, 2.8),
			way * randf_range(0.7, 2.0) * size, 0.75, 1.8, randf_range(0.08, 0.25))
		particle.pull = up * 0.45 * size
	_sparks(centre, up, up, 14 if size > 0.3 else 6, 4.0 + 3.0 * size, 0.7, 0.02 * size, 1.0)

## Bullet hit: a few sparks off the surface and a puff of dust.
func impact(at: Vector3, back: Vector3, up: Vector3) -> void:
	var from := at + back * 0.03
	_add(STAR, from, 0.05, 0.1, 0.05)
	_sparks(from, back, up, 6, 2.6, 0.28, 0.006, 0.8)
	_add(SMOKE, from + back * 0.03, 0.06, randf_range(0.3, 0.45), randf_range(0.5, 0.8), back * 0.5 + _scatter(0.15), 0.4, 3.0)

func _sparks(at: Vector3, way: Vector3, up: Vector3, count: int, speed: float, life: float, width: float, spread: float) -> void:
	for spark in count:
		var direction := (way + _scatter(spread)).normalized()
		var particle := _add(STREAK, at, 1.0, 1.0, life * randf_range(0.5, 1.0), direction * speed * randf_range(0.4, 1.0), 1.0, 1.2)
		particle.pull = up * -6.0
		particle["width"] = width
		_stretch(particle)

## Sparks are drawn along their flight.
func _stretch(particle: Dictionary) -> void:
	var velocity: Vector3 = particle.velocity
	if velocity.length_squared() < 1e-6: return
	var forward := velocity.normalized()
	var side := Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT
	var frame := Basis.looking_at(forward, side).scaled_local(Vector3(particle.width, 1.0, maxf(velocity.length() * 0.03, particle.width * 2.0)))
	particle.node.global_transform = Transform3D(frame, particle.node.global_position)

func update(delta: float) -> void:
	for particle in particles.duplicate():
		particle.age += delta
		if particle.age < 0.0: continue
		var part: float = particle.age / particle.life
		if part >= 1.0 or not is_instance_valid(particle.node):
			_drop(particle)
			continue
		var node: MeshInstance3D = particle.node
		node.visible = true
		(node.material_override as ShaderMaterial).set_shader_parameter("age", part)
		if particle.has("fixed"): continue
		particle.velocity = (particle.velocity + particle.pull * delta) * exp(-float(particle.drag) * delta)
		node.global_position += particle.velocity * delta
		if particle.has("width"): _stretch(particle)
		else: node.scale = Vector3.ONE * lerpf(particle.from, particle.to, 1.0 - pow(1.0 - part, 2.5))
	for light in lights.duplicate():
		light.age += delta
		var left: float = 1.0 - light.age / light.life
		if left <= 0.0:
			lights.erase(light)
			light.node.queue_free()
			continue
		light.node.light_energy = light.energy * left * left
