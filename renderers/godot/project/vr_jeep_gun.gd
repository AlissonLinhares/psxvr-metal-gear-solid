extends RefCounted
## VR: in the final escape (the garage s19a and the tunnel s19b, with their resource variants)
## Snake no longer fires the jeep's mounted gun: the player holds the M60 (vr_guns.gd M60,
## include/mgs_vr_m60.h). The mounted gun (model "jeep_gun", 3fa9) and the pillar it stands on
## (a 9 cm square post in the middle of the jeep's body, 26c7) are taken out of the models.
##
## The surfaces are not removed (other scripts index a model's surfaces): their vertices are
## collapsed onto one point, so they draw nothing. scene_view.gd applies it to the parsed
## template of each model, in VR only.

const STAGES := ["s19a", "s19ar", "s19b", "s19br"]
const GUN := "3fa9.k"
const JEEP := "26c7.k"
## The pillar in the jeep body's frame (glTF metres; the post spans x -0.042..0.044,
## y -1.435..-0.5, z 0.881..0.968). A surface is the pillar when it lies inside this box.
const PILLAR_MIN := Vector3(-0.06, -1.5, 0.85)
const PILLAR_MAX := Vector3(0.06, -0.45, 1.0)

static func enabled() -> bool:
	return OS.get_environment("MGS_GODOT_VR") == "1"

## Catalog identity ("mgs/<edition>/disc<n>/stage/<stage>/<file>") of a model this edits.
static func applies(identity: String) -> bool:
	return identity.get_slice("/", 4) in STAGES and identity.get_slice("/", 5) in [GUN, JEEP]

## Whether a surface with these bounds is the pillar (jeep body) / to be removed.
static func removes(identity: String, box: AABB) -> bool:
	if identity.get_slice("/", 5) == GUN: return true
	var grown := AABB(PILLAR_MIN, PILLAR_MAX - PILLAR_MIN)
	return grown.encloses(box)

## Collapses the gun / pillar surfaces of a model template; returns how many it collapsed.
static func strip(identity: String, model: Node3D) -> int:
	if model == null or not applies(identity): return 0
	var collapsed := 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var view := node as MeshInstance3D
		var mesh := view.mesh as ArrayMesh
		if mesh == null: continue
		var remove: Array[int] = []
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if points.is_empty(): continue
			var box := AABB(points[0], Vector3.ZERO)
			for point in points: box = box.expand(point)
			if removes(identity, box): remove.append(surface)
		if remove.is_empty(): continue
		view.mesh = _collapsed(mesh, remove)
		collapsed += remove.size()
	if collapsed > 0: print("MGS_VR jeep gun: %d surface(s) of %s taken out (the M60 replaces it)" % [collapsed, identity])
	return collapsed

## A copy of the mesh with these surfaces' vertices all on their first vertex (no area).
static func _collapsed(mesh: ArrayMesh, remove: Array[int]) -> ArrayMesh:
	var result := ArrayMesh.new()
	result.resource_name = mesh.resource_name
	result.blend_shape_mode = mesh.blend_shape_mode
	for name in mesh.get_meta_list(): result.set_meta(name, mesh.get_meta(name))
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if surface in remove:
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var anchor := points[0]
			for index in points.size(): points[index] = anchor
			arrays[Mesh.ARRAY_VERTEX] = points
		# The surface's own format (custom channels, 8 bone weights), stored uncompressed.
		var flags := mesh.surface_get_format(surface) & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		result.add_surface_from_arrays(mesh.surface_get_primitive_type(surface), arrays, [], {}, flags)
		result.surface_set_material(surface, mesh.surface_get_material(surface))
		result.surface_set_name(surface, mesh.surface_get_name(surface))
	result.custom_aabb = mesh.custom_aabb
	return result
