extends MeshInstance3D
## Debugging picture: the head shot colliders of the guards, in red (Alisson 2026-12-26, to check
## with his own eyes that they sit on the heads).
##
## The native side sends the corners of the very boxes a bullet is tested against (game/target.c
## GM_HeadshotBoxes, margin included), read with the same matrices the scene of that frame is
## drawn with. Nothing here decides a hit. Seen through heads and walls.
##
## Off since 2026-12-27, it was only for that check. To see them again: SHOW = true.

const SHOW := false
## Byte offset of the count in the VR state (mgs_godot_vr.c VrState.head_count).
const STATE_OFFSET := 696
const LIMIT := 16
const BOX_BYTES := 96
const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)
const FILL := Color(1.0, 0.0, 0.0, 0.3)
const EDGE := Color(1.0, 0.0, 0.0, 1.0)
## Corner i is on the high side of x, y, z where bits 0, 1, 2 are set.
const FACES := [[0, 2, 6, 4], [1, 3, 7, 5], [0, 1, 5, 4], [2, 3, 7, 6], [0, 1, 3, 2], [4, 5, 7, 6]]
const EDGES := [0, 1, 2, 3, 4, 5, 6, 7, 0, 2, 1, 3, 4, 6, 5, 7, 0, 4, 1, 5, 2, 6, 3, 7]

var enabled := SHOW and OS.get_environment("MGS_VR_HEAD_BOXES") != "0"
## Boxes of the state just read, and the ones drawn (each 8 corners in the world).
var waiting: Array[PackedVector3Array] = []
var shown: Array[PackedVector3Array] = []
var fill_material: StandardMaterial3D
var edge_material: StandardMaterial3D

func setup(visual_layer: int) -> void:
	mesh = ImmediateMesh.new()
	layers = visual_layer
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visible = false
	fill_material = _material(FILL)
	edge_material = _material(EDGE)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.disable_fog = true
	material.render_priority = 80
	material.albedo_color = color
	return material

## payload: a VrState. An older one without the boxes shows none.
func read_state(payload: PackedByteArray) -> void:
	waiting.clear()
	if not enabled or payload.size() < STATE_OFFSET + 4: return
	for index in clampi(payload.decode_s32(STATE_OFFSET), 0, LIMIT):
		var at := STATE_OFFSET + 4 + index * BOX_BYTES
		if payload.size() < at + BOX_BYTES: return
		var corners := PackedVector3Array()
		for corner in 8:
			corners.append(Vector3(payload.decode_s32(at), payload.decode_s32(at + 4), payload.decode_s32(at + 8)) * NATIVE_TO_GODOT)
			at += 12
		waiting.append(corners)

## The scene of the same native frame has just been posed. The skeletons reach the renderer in the
## message queue (scene_view.gd place_now), so the boxes go there too, behind them.
func scene_posed() -> void:
	if enabled: _draw_boxes.call_deferred(waiting.duplicate())

func _draw_boxes(boxes: Array[PackedVector3Array]) -> void:
	if boxes.is_empty() and shown.is_empty(): return
	shown = boxes
	var drawing: ImmediateMesh = mesh
	drawing.clear_surfaces()
	if shown.is_empty(): return
	drawing.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fill_material)
	for corners in shown:
		for face in FACES:
			for index in [0, 1, 2, 0, 2, 3]: drawing.surface_add_vertex(corners[face[index]])
	drawing.surface_end()
	drawing.surface_begin(Mesh.PRIMITIVE_LINES, edge_material)
	for corners in shown:
		for index in EDGES: drawing.surface_add_vertex(corners[index])
	drawing.surface_end()

## gameplay: Snake's own eyes, not the cinema screen or a menu.
func update(gameplay: bool) -> void:
	visible = enabled and gameplay and not shown.is_empty()
