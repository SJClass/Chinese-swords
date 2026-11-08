extends "res://Scripts/Enemy/Helicopter Missile launcher/missile.gd"
## MLRS missile (MLRSMissile.tscn, inherits AAMissile.tscn): the defenders' guided
## missile (missile.gd: launch, smoke + flame exhaust, acceleration, guidance that
## converges, proximity / contact detonation on its own target only, explosion, damage)
## with a visibly curved flight and a lasting smoke line:
##   - curve: for curve_time after leaving the rail it steers at a point off to one side
##     of its target (curve_side, chosen by the launcher; curve_degrees off the direct
##     line, fading out), so it swings out in a wide arc and then bends in onto the
##     target - on top of the launcher's own launch spread
##   - contrail: a fading Line2D left along the path (a point every contrail_spacing px,
##     at most contrail_max_points), which dissolves after the missile explodes

## Sideways bias of the guidance at launch, fading to 0 over curve_time.
@export_range(0.0, 80.0, 1.0, "suffix:°") var curve_degrees := 35.0
@export_range(0.05, 5.0, 0.05, "suffix:s") var curve_time := 0.9
## +1 = curve to the missile's right, -1 = left (set by the launcher before launch()).
@export_range(-1.0, 1.0, 1.0) var curve_side := 1.0

@export_group("Contrail")
@export var contrail_enabled := true
@export var contrail_color := Color(0.82, 0.8, 0.76, 0.55)
@export_range(0.5, 20.0, 0.5, "suffix:px") var contrail_width := 3.0
@export_range(2.0, 60.0, 1.0, "suffix:px") var contrail_spacing := 7.0
@export_range(4, 400, 1) var contrail_max_points := 90
@export_range(0.1, 10.0, 0.1, "suffix:s") var contrail_fade_time := 1.4

var _contrail: Line2D


func _launch_at(from: Vector2, direction: Vector2, max_range: float, target: Node2D) -> void:
	super(from, direction, max_range, target)
	if contrail_enabled:
		_create_contrail(from)


func _steer_to(target: Node2D, delta: float) -> void:
	var to_target := _target_point(target) - global_position
	var fade := clampf(1.0 - (_age - guidance_delay) / maxf(curve_time, 0.01), 0.0, 1.0)
	var desired := to_target.angle() + curve_side * deg_to_rad(curve_degrees) * fade
	var rate := deg_to_rad(homing_turn_rate) * (1.0 + (_age - guidance_delay) * turn_rate_growth)
	_direction = Vector2.from_angle(rotate_toward(_direction.angle(), desired, rate * delta))
	_face_direction()


func _physics_process(delta: float) -> void:
	super(delta)
	if _contrail and not _exploded:
		_extend_contrail(global_position)


func _explode() -> void:
	if _contrail and is_instance_valid(_contrail):
		_extend_contrail(global_position, true)
		var trail := _contrail
		_contrail = null
		var fade := trail.create_tween()
		fade.tween_property(trail, "modulate:a", 0.0, contrail_fade_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		fade.tween_callback(trail.queue_free)
	super()


## A world-space line in the missile's container, just under the missile.
func _create_contrail(from: Vector2) -> void:
	var holder := get_parent()
	if holder == null:
		return
	_contrail = Line2D.new()
	_contrail.name = "MLRSContrail"
	_contrail.top_level = true
	_contrail.z_as_relative = false
	_contrail.z_index = maxi(z_index - 1, 0)
	_contrail.width = contrail_width
	_contrail.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_contrail.end_cap_mode = Line2D.LINE_CAP_ROUND
	_contrail.joint_mode = Line2D.LINE_JOINT_ROUND
	var ramp := Gradient.new()
	ramp.set_color(0, Color(contrail_color, 0.0))
	ramp.set_color(1, contrail_color)
	_contrail.gradient = ramp
	var taper := Curve.new()
	taper.add_point(Vector2(0.0, 0.35))
	taper.add_point(Vector2(1.0, 1.0))
	_contrail.width_curve = taper
	holder.add_child(_contrail)
	_contrail.global_transform = Transform2D.IDENTITY
	_contrail.add_point(from)


func _extend_contrail(point: Vector2, force := false) -> void:
	var count := _contrail.get_point_count()
	if count > 0 and not force and _contrail.get_point_position(count - 1).distance_to(point) < contrail_spacing:
		return
	_contrail.add_point(point)
	while _contrail.get_point_count() > contrail_max_points:
		_contrail.remove_point(0)
