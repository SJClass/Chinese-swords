extends "res://Scripts/Defenders/Tower/Rocket Launcher/rocket.gd"
## An artillery shell (ArtilleryGunSystem): fired fast and almost flat (a shallow arc)
## from the muzzle to the point where its target will be, drawing its trajectory as a fading line behind it.
## It can't be stopped in flight (no collisions until it lands); on landing it bursts
## with the rocket's impact effects: `damage` to the target when it is within
## hit_radius of the landing point, and blast_damage to the other enemies within
## blast_radius.
##
## Top-down height: the shell is drawn `height` px above its ground point (up the
## screen), pointing along its flight, with its shadow staying on the ground.

## Highest point of the arc above the ground (px), reached halfway.
@export_range(0.0, 600.0, 1.0, "suffix:px") var arc_height := 14.0
## The target is hit directly when it is this close to the landing point.
@export_range(0.0, 300.0, 1.0, "suffix:px") var hit_radius := 48.0
## Shell size (px) and colours.
@export var shell_radius := 4.0
@export var shell_color := Color(0.2, 0.19, 0.15)
@export var shell_highlight := Color(0.62, 0.58, 0.46)
## The trajectory line behind the shell.
@export var path_color := Color(1.0, 0.9, 0.62, 0.55)
@export_range(0.5, 12.0, 0.5, "suffix:px") var path_width := 2.0
## How long the trajectory line takes to fade after landing.
@export_range(0.0, 5.0, 0.05, "suffix:s") var path_fade_time := 0.6

var _end := Vector2.ZERO
var _flight_time := 1.0
var _progress := 0.0
var _height := 0.0
var _path: Line2D


## Fires the shell from `from` to land on `to` (both global), at `speed` px/s along
## the ground. `target` is hit directly if it is near the landing point then.
func lob(from: Vector2, to: Vector2, target: Node2D = null) -> void:
	_launch_at(from, (to - from).normalized(), 0.0, target)
	global_rotation = 0.0
	_end = to
	_flight_time = maxf(from.distance_to(to) / maxf(speed, 1.0), 0.15)
	# Nothing can intercept a shell in flight; it only acts where it lands.
	set_deferred("monitoring", false)
	collision_shape.set_deferred("disabled", true)
	trail.emitting = false
	trail.visible = false
	sprite.hide()
	_path = Line2D.new()
	_path.top_level = true
	_path.width = path_width
	_path.default_color = path_color
	_path.joint_mode = Line2D.LINE_JOINT_ROUND
	_path.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_path.end_cap_mode = Line2D.LINE_CAP_ROUND
	var fade := Gradient.new()
	fade.set_color(0, Color(path_color, 0.0))
	fade.set_color(1, path_color)
	_path.gradient = fade
	add_child(_path)
	_path.add_point(from)


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	_progress = minf(_progress + delta / _flight_time, 1.0)
	global_position = _start.lerp(_end, _progress)
	_height = 4.0 * arc_height * _progress * (1.0 - _progress)
	if _path:
		_path.add_point(global_position + Vector2(0.0, -_height))
	queue_redraw()
	if _progress >= 1.0:
		_land()


func _draw() -> void:
	if _exploded:
		return
	var heading := (_end - _start).angle()
	# Shadow on the ground (fainter while the shell is up), then the shell pointing
	# along its path (tilted with the arc: nose up while climbing, down when falling).
	draw_set_transform(Vector2.ZERO, heading, Vector2(1.8, 0.7))
	draw_circle(Vector2.ZERO, shell_radius, Color(0, 0, 0, 0.3 - 0.1 * _height / maxf(arc_height, 1.0)))
	var flight := (_end - _start).length()
	var climb := 4.0 * arc_height * (1.0 - 2.0 * _progress) / maxf(flight, 1.0)
	var along := Vector2.from_angle(heading) + Vector2(0.0, -climb)
	draw_set_transform(Vector2(0.0, -_height), along.angle(), Vector2(2.0, 0.8))
	draw_circle(Vector2.ZERO, shell_radius, shell_color)
	draw_circle(Vector2(shell_radius * 0.35, -shell_radius * 0.3), shell_radius * 0.35, shell_highlight)
	draw_set_transform(Vector2.ZERO)


## Lands: hits the target if it's there, splashes the rest, then bursts.
func _land() -> void:
	var target: Node2D = _target.get_ref() if _target else null
	if target and target.is_inside_tree() and not (target.has_method("is_alive") and not target.is_alive()):
		var point: Vector2 = target.get_aim_point_for(global_position) if target.has_method("get_aim_point_for") else target.global_position
		if point.distance_to(global_position) <= hit_radius:
			_handle_rocket_hit(target)
	_explode()
	queue_redraw()
	if _path:
		# The shell is removed when its burst ends (explosion lifetime), so the line
		# fades within that.
		var fade := create_tween()
		fade.tween_property(_path, "modulate:a", 0.0, minf(path_fade_time, explosion.lifetime if explosion else path_fade_time))
