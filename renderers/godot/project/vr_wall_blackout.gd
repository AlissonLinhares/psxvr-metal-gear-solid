extends RefCounted
## The headset goes black when the player's real head is behind or inside the map.
##
## The view rides on Snake, but the head can lean or walk away from him, and the native
## collision only ever stops Snake: pressed against a wall, a step or a lean took the eyes
## through it. The native side checks the line from Snake to the headset against the map's
## walls, floors and closed doors each frame (mgs_godot_vr.c CheckHeadWall) and sends:
##  - BLOCKED: the line crosses one, the head is behind or inside something: black;
##  - NEAR: the nearest wall around the head, as the head it tested plus the step from it to
##    the wall (x, z). The headset measures its current head against that wall at its own
##    rate, so leaning into a wall darkens at once, not a few native frames later, and is
##    fully black before the camera's near plane (vr_rig.gd head.near) can cut into it.
## Only in gameplay, never on the cinema screen, in menus or in Ocelot's torture. The hands
## and the weapons are ignored: only the head counts.

## Byte offset of the result in the VR state (mgs_godot_vr.c VrState.wall).
const STATE_OFFSET := 624
const BLOCKED := 1
const NEAR := 2
## Distances to the wall, in renderer units (native / 1000): fully black at BLACK_DISTANCE
## (the near plane 0.02 and its corners at about twice that), clear from FADE_DISTANCE.
const BLACK_DISTANCE := 0.05
const FADE_DISTANCE := 0.12
## Into black quickly (a peek through the wall must not get through), out a little slower.
const FADE_IN_TIME := 0.08
const FADE_OUT_TIME := 0.15

var blocked := false
var near_valid := false
## The head the native side tested and the step from it to the nearest wall (native units).
var tested_head := Vector3.ZERO
var near_step := Vector2.ZERO
var alpha := 0.0
var quad: MeshInstance3D
var material: StandardMaterial3D

## A black quad just past the near plane, over both eyes and over everything (hands included).
func setup(visual_layer: int, eye: Node3D) -> void:
	material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.disable_fog = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.render_priority = Material.RENDER_PRIORITY_MAX
	material.albedo_color = Color(0, 0, 0, 0)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1.0, 1.0)
	quad = MeshInstance3D.new()
	quad.name = "WallBlackout"
	quad.mesh = mesh
	quad.material_override = material
	quad.layers = visual_layer
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position = Vector3(0, 0, -0.03)
	quad.visible = false
	eye.add_child(quad)

## state: the VrState payload. A payload without the result (older native) leaves it clear.
func read_state(payload: PackedByteArray, offset: int = STATE_OFFSET) -> void:
	blocked = false
	near_valid = false
	if payload.size() < offset + 24: return
	var flags := payload.decode_u32(offset)
	blocked = (flags & BLOCKED) != 0
	tested_head = Vector3(payload.decode_s32(offset + 4), payload.decode_s32(offset + 8), payload.decode_s32(offset + 12))
	near_step = Vector2(payload.decode_s32(offset + 16), payload.decode_s32(offset + 20))
	near_valid = (flags & NEAR) != 0 and near_step.length_squared() > 0.0

## Distance (native units) from `head` to the wall found around `tested`, along the step to it;
## 0 or less once the head has reached or crossed it.
static func wall_distance(head: Vector3, tested: Vector3, step: Vector2) -> float:
	var moved := Vector2(head.x - tested.x, head.z - tested.z)
	return step.length() - moved.dot(step.normalized())

## How black the view should be: 0 clear, 1 black. distance: to the nearest wall in renderer
## units (INF = none near).
static func target_alpha(active: bool, is_blocked: bool, distance: float) -> float:
	if not active: return 0.0
	if is_blocked or distance <= BLACK_DISTANCE: return 1.0
	if distance >= FADE_DISTANCE: return 0.0
	return inverse_lerp(FADE_DISTANCE, BLACK_DISTANCE, distance)

static func step_alpha(current: float, target: float, delta: float) -> float:
	if target > current: return minf(target, current + delta / FADE_IN_TIME)
	return maxf(target, current - delta / FADE_OUT_TIME)

## Each headset frame. active: gameplay in the headset (no cinema screen, menu or torture);
## head: the headset position now, native units. Returns the blackout (0..1).
func update(active: bool, head: Vector3, delta: float) -> float:
	var distance := INF
	if near_valid: distance = wall_distance(head, tested_head, near_step) * 0.001
	if not active:
		# Menus, cinema and cutscenes show at once, never behind a fading black.
		alpha = 0.0
	else:
		alpha = step_alpha(alpha, target_alpha(active, blocked, distance), delta)
	if quad != null:
		quad.visible = alpha > 0.001
		material.albedo_color = Color(0, 0, 0, alpha)
	return alpha
