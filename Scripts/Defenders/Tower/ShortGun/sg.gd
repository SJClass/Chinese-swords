@tool
extends "res://Scripts/Defenders/Tower/turret.gd"
## Sentry gun with a limited traverse. SG_Base never moves; the SG gun assembly turns
## to aim at targets, but only within ±aim_angle/2 of the direction it was placed with
## in the scene. Targets are only detected inside that same arc, out to
## detection_distance. Bullets leave along the SG's actual barrel direction.
## Firing, effects, health, destruction and cleanup live in Turret (shared with the MG).
##
##                  -60°    0°    +60°        (aim_angle = 120)
##                     \    |    /
##                      \   |   /     <- detection_distance
##                       \  |  /
##                        [ SG ]  -> initial barrel direction = centre of the arc

## How to choose between several targets inside the arc.
enum TargetPriority {
	## Nearest to the gun.
	CLOSEST,
	## Closest to the initial barrel direction (least traverse needed).
	MOST_CENTERED,
}

@export_group("Detection")
## How far the arc reaches from the gun, in world pixels.
@export_range(16.0, 3000.0, 1.0, "suffix:px") var detection_distance := 360.0:
	set(value):
		detection_distance = value
		_configure_detection()
@export var target_priority := TargetPriority.CLOSEST
## Number of straight edges used to draw the curved end of the arc.
@export_range(4, 64, 1) var arc_segments := 24:
	set(value):
		arc_segments = value
		_configure_detection()

@export_group("Aiming")
## Total traverse of the gun, centred on its initial direction (120 = ±60°).
## Also the width of the detection arc.
@export_range(1.0, 360.0, 1.0, "suffix:°") var aim_angle := 120.0:
	set(value):
		aim_angle = value
		_configure_detection()
## How fast the gun turns.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var aim_speed := 150.0
## Only fire once the barrel is within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var aim_tolerance := 5.0
## Swing back to the initial direction when there's nothing to shoot.
@export var return_to_initial_rotation := true

## Arc origin (the gun's pivot) and initial barrel direction, in this node's local space.
var _origin_local := Vector2.ZERO
var _forward_local := Vector2.RIGHT


## Infantry and light vehicles first; then every other ground enemy.
const LIGHT_TARGETS: PackedStringArray = [
	"Soldier.tscn", "SoldierWithRocket.tscn", "TankInfantryFightingVehicle.tscn",
	"ArmoredPersonnelCarrier.tscn", "ParaTank.tscn",
]


func _init() -> void:
	target_priority_tiers = [LIGHT_TARGETS, PackedStringArray(["*"])]


func _bind_nodes() -> void:
	gun = $SG
	base = $SG_Base
	detection_area = $SensingZone
	hurtbox_shape = $CollisionShape2D


## Builds the arc-shaped sensing polygon from the gun's initial pose in the scene.
## Also runs in the editor, so the arc previews live while tweaking the values.
func _configure_detection() -> void:
	var gun_node := get_node_or_null("SG") as Node2D
	var polygon_node := get_node_or_null("SensingZone/ArcShape") as CollisionPolygon2D
	if gun_node == null or polygon_node == null:
		return
	# At runtime the gun may already be turned; the arc always uses the initial pose.
	var initial_rotation := _gun_rest_rotation if _rest_pose_captured else gun_node.rotation
	var initial_position := _gun_rest_position if _rest_pose_captured else gun_node.position

	_origin_local = initial_position
	_forward_local = Vector2.from_angle(initial_rotation + deg_to_rad(barrel_direction_degrees))

	# Sizes are in world pixels, so undo this node's scale.
	var node_scale := maxf(absf(global_scale.x if is_inside_tree() else scale.x), 0.001)
	var radius := detection_distance / node_scale
	var half := _half_aim_angle()
	var start := _forward_local.angle() - half

	var points := PackedVector2Array()
	var full_circle := aim_angle >= 360.0
	if not full_circle:
		points.append(_origin_local)
	var steps := arc_segments if not full_circle else arc_segments - 1
	for i in steps + 1:
		var angle := start + (2.0 * half) * float(i) / float(arc_segments)
		points.append(_origin_local + Vector2.from_angle(angle) * radius)
	polygon_node.position = Vector2.ZERO
	polygon_node.rotation = 0.0
	polygon_node.polygon = points


func get_detection_reach() -> float:
	return detection_distance


func _half_aim_angle() -> float:
	return deg_to_rad(clampf(aim_angle, 1.0, 360.0)) * 0.5


# --- Geometry --------------------------------------------------------------

## World-space unit vector of the gun's initial barrel direction (centre of the arc).
func _get_initial_forward() -> Vector2:
	return global_transform.basis_xform(_forward_local).normalized()


## World position of the arc's origin (the gun's pivot).
func _arc_origin() -> Vector2:
	return global_transform * _origin_local


## The point on a body that's checked and aimed at: its aim point / hit box center.
func _target_point(body: Node2D) -> Vector2:
	return _find_aim_node(body).global_position


## Signed angle (radians) from the initial barrel direction to the target, as seen
## from the gun. 0 = dead ahead of the initial direction.
func _get_target_angle(body: Node2D) -> float:
	var to_target := _target_point(body) - _arc_origin()
	return angle_difference(_get_initial_forward().angle(), to_target.angle())


func _target_reference_point() -> Vector2:
	return _arc_origin()


func _range_center() -> Vector2:
	return _arc_origin()


# --- Targeting -------------------------------------------------------------

## Alive, in the target group, within detection_distance and inside the aim arc.
func _is_valid_target(body: Variant) -> bool:
	return super(body) \
		and _is_target_in_range(body) \
		and _is_target_within_aim_arc(body)


func _is_target_in_range(body: Node2D) -> bool:
	return _arc_origin().distance_to(_target_point(body)) <= detection_distance


func _is_target_within_aim_arc(body: Node2D) -> bool:
	return absf(_get_target_angle(body)) <= _half_aim_angle()


## Every valid target currently inside the arc. Drops freed entries.
func _find_targets() -> Array[Node2D]:
	for i in range(_bodies_in_range.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_in_range[i]):
			_bodies_in_range.remove_at(i)
	var found: Array[Node2D] = []
	for body in _bodies_in_range:
		if _is_valid_target(body):
			found.append(body)
	return found


## Best target in the arc: the highest-priority tier first (target_priority_tiers),
## then target_priority within it (lowest score wins).
func _find_target() -> Node2D:
	var best: Node2D = null
	var best_rank := 1 << 30
	var best_score := INF
	for body in _find_targets():
		var rank := _target_rank(body)
		var score := _target_score(body)
		if rank < best_rank or (rank == best_rank and score < best_score):
			best_rank = rank
			best_score = score
			best = body
	return best


func _target_score(body: Node2D) -> float:
	match target_priority:
		TargetPriority.MOST_CENTERED:
			return absf(_get_target_angle(body))
		_:
			return _arc_origin().distance_squared_to(_target_point(body))


# --- Aiming (traverse limited to the arc) ----------------------------------

func _update_aim(delta: float) -> void:
	if target:
		_aim_at_target(delta)
	elif return_to_initial_rotation:
		_return_to_initial_rotation(delta)


func _aim_at_target(delta: float) -> void:
	_turn_toward(_get_clamped_target_rotation(target), delta)


func _return_to_initial_rotation(delta: float) -> void:
	_turn_toward(_gun_rest_rotation, delta)


## SG local rotation that points the barrel at the target, clamped to the arc.
func _get_clamped_target_rotation(body: Node2D) -> float:
	var half := _half_aim_angle()
	return _gun_rest_rotation + clampf(_get_target_angle(body), -half, half)


## Turns within the arc only: works on the offset from the initial rotation, so the
## gun can never swing the "short way" round through the forbidden side.
func _turn_toward(desired_rotation: float, delta: float) -> void:
	var half := _half_aim_angle()
	var current_offset := angle_difference(_gun_rest_rotation, _aim_rotation)
	var desired_offset := clampf(angle_difference(_gun_rest_rotation, desired_rotation), -half, half)
	var new_offset := move_toward(current_offset, desired_offset, deg_to_rad(aim_speed) * delta)
	_aim_rotation = _gun_rest_rotation + clampf(new_offset, -half, half)


func _is_aimed() -> bool:
	return _is_aim_aligned()


func _is_aim_aligned() -> bool:
	if target == null:
		return false
	return absf(angle_difference(_aim_rotation, _get_clamped_target_rotation(target))) <= deg_to_rad(aim_tolerance)
