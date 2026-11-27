@tool
extends "res://Scripts/Defenders/Tower/turret.gd"
## Machine-gun nest: circular detection all around the nest; the MG sprite turns to
## track (and lead) its target and fires once aimed within [member max_aim_error_degrees].
## MG_base never moves. Firing, effects, health and destruction live in Turret.

@export_group("Detection")
## Detection radius in world pixels (not affected by this node's scale).
@export_range(16.0, 2000.0, 1.0, "suffix:px") var detection_radius := 320.0:
	set(value):
		detection_radius = value
		_configure_detection()

@export_group("Aiming")
## How fast the gun turns toward its target.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var rotation_speed_degrees := 220.0
## The gun only fires once it's pointing within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var max_aim_error_degrees := 6.0
## Aim slightly ahead of moving targets, based on the projectile's speed.
@export var lead_target := true


## Infantry and light vehicles last: every other ground enemy first.
const LIGHT_TARGETS: PackedStringArray = [
	"Soldier.tscn", "SoldierWithRocket.tscn", "TankInfantryFightingVehicle.tscn",
	"ArmoredPersonnelCarrier.tscn", "ParaTank.tscn",
]


func _init() -> void:
	target_priority_tiers = [PackedStringArray(["*"]), LIGHT_TARGETS]


func _bind_nodes() -> void:
	gun = $MG
	base = $MG_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _configure_detection() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	# The radius is set in world pixels, so undo this node's scale.
	var node_scale := absf(global_scale.x if is_inside_tree() else scale.x)
	circle.radius = detection_radius / maxf(node_scale, 0.001)


func get_detection_reach() -> float:
	return detection_radius


# --- Aiming ----------------------------------------------------------------

func _update_aim(delta: float) -> void:
	if target == null:
		return
	var desired := _desired_gun_rotation()
	_aim_rotation = rotate_toward(_aim_rotation, desired, deg_to_rad(rotation_speed_degrees) * delta)
	_aim_rotation = wrapf(_aim_rotation, -PI, PI)


func _is_aimed() -> bool:
	return target != null and _aim_error() <= deg_to_rad(max_aim_error_degrees)


## The MG sprite's local rotation that points its barrel at the target.
func _desired_gun_rotation() -> float:
	var aim_position := _get_aim_position()
	var world_angle := (aim_position - gun.global_position).angle()
	return world_angle - global_rotation - deg_to_rad(barrel_direction_degrees)


func _get_aim_position() -> Vector2:
	var aim_position := _target_aim_node.global_position
	if lead_target and _projectile_speed > 0.0 and "velocity" in target:
		var flight_time := _muzzle_position().distance_to(aim_position) / _projectile_speed
		aim_position += (target.get("velocity") as Vector2) * flight_time
	return aim_position


func _aim_error() -> float:
	return absf(angle_difference(_aim_rotation, _desired_gun_rotation()))
