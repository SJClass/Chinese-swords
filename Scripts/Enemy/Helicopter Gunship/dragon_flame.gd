extends "res://Scripts/Enemy/Drones/fire_ball.gd"
## Dragon's fire breath (dragon_flame.tscn): one gout of flame. It flies and hits like any
## bullet (mg_bullet.gd). Its picture is a ragged tongue of fire that swells and cools as it
## travels, and it leaves burning flame and then smoke behind it in the air, so shots fired
## close together read as one jet of fire breath.

## Picture size as it leaves the mouth and when fully grown.
@export var start_scale := 0.3
@export var end_scale := 1.1
## How long the gout takes to grow to full size.
@export_range(0.05, 2.0, 0.01, "suffix:s") var grow_time := 0.3
## Colour at the mouth and when cooled.
@export var hot_color := Color(1.0, 1.0, 0.9, 1.0)
@export var cool_color := Color(1.0, 0.45, 0.2, 0.5)

@onready var _flame: Sprite2D = $Tracer/Sprite2D

var _flame_age := 0.0
var _spin := 0.0
var _trails: Array[CPUParticles2D] = []


func _ready() -> void:
	super._ready()
	_spin = randf_range(-2.5, 2.5)
	_flame.frame = randi() % maxi(_flame.hframes, 1)
	_flame.rotation = randf() * TAU
	_flame.scale = Vector2.ONE * start_scale
	_flame.modulate = hot_color
	_detach_trails.call_deferred()
	tree_exiting.connect(_release_trails)


## The flame and smoke are left in the world, so they burn out where they are after the
## gout itself has hit something and gone.
func _detach_trails() -> void:
	var holder := get_parent()
	if holder == null or not is_inside_tree():
		return
	for node in [get_node_or_null(^"Fire"), get_node_or_null(^"Smoke")]:
		var trail := node as CPUParticles2D
		if trail == null:
			continue
		remove_child(trail)
		holder.add_child(trail)
		trail.global_position = global_position
		trail.global_rotation = global_rotation
		trail.emitting = true
		_trails.append(trail)


func _release_trails() -> void:
	for trail in _trails:
		if not is_instance_valid(trail) or not trail.is_inside_tree():
			continue
		trail.emitting = false
		trail.get_tree().create_timer(trail.lifetime + 0.1).timeout.connect(trail.queue_free)
	_trails.clear()


func _process(delta: float) -> void:
	_flame_age += delta
	var k := clampf(_flame_age / grow_time, 0.0, 1.0)
	_flame.scale = Vector2.ONE * lerpf(start_scale, end_scale, sqrt(k))
	_flame.rotation += _spin * delta
	_flame.modulate = hot_color.lerp(cool_color, k)
	for trail in _trails:
		if is_instance_valid(trail):
			trail.global_position = global_position
			trail.global_rotation = global_rotation
