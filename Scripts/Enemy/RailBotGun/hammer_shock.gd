extends Node2D
## The hammer giant's strike, seen on the ground (RailBotGun / RailBotHeavyGun): where
## the hammer lands the earth cracks and a ring of dust puffs out (strike()), and a wave
## of broken earth runs along the ground with the shot to its target, where it bursts in
## dust (follow()). Looks only: the shot itself (flight, hit, damage) is the vehicle's
## shell, untouched. Every effect is its own node and frees itself.

const DUST := Color(0.84, 0.75, 0.55)
const EARTH := Color(0.16, 0.11, 0.07)
## Seconds a crack stays before it fades, and the fade itself.
const CRACK_HOLD := 1.0
const CRACK_FADE := 1.4

var _slug: Node2D
var _crack: Line2D
var _crest: Line2D
var _emitters: Array[CPUParticles2D] = []
var _last := Vector2.ZERO
var _last_point := Vector2.ZERO
var _side := 1.0
var _size := 1.0
var _finished := false


## Cracks and a dust ring at `at` (global), `size` 1 = the light giant.
static func strike(container: Node, at: Vector2, size := 1.0) -> void:
	if container == null:
		return
	var marks := Node2D.new()
	marks.name = "HammerCracks"
	container.add_child(marks)
	container.move_child(marks, 0)  # on the ground, under every unit
	marks.global_position = at
	for i in 9:
		var crack := _crack_line(2.6 * size)
		var angle := TAU * float(i) / 9.0 + randf_range(-0.3, 0.3)
		var point := Vector2.ZERO
		crack.add_point(point)
		for step in 5:
			angle += randf_range(-0.5, 0.5)
			point += Vector2.from_angle(angle) * randf_range(4.0, 8.0) * size
			crack.add_point(point)
		marks.add_child(crack)
	_fade_and_free(marks, CRACK_HOLD, CRACK_FADE)
	var root := Node2D.new()
	root.name = "HammerDust"
	root.z_index = BallisticEffects.EFFECT_Z
	container.add_child(root)
	root.global_position = at
	_burst(root, size)
	BallisticEffects._free_after(root, 1.4)


## The wave that runs with `slug` (the giant's shot) from where it is now.
static func follow(container: Node, slug: Node2D, size := 1.0) -> void:
	if container == null or slug == null:
		return
	var wave := Node2D.new()
	wave.set_script(load("res://Scripts/Enemy/RailBotGun/hammer_shock.gd"))
	wave.name = "HammerWave"
	wave.z_index = BallisticEffects.EFFECT_Z
	container.add_child(wave)
	wave.global_position = Vector2.ZERO
	wave.call("_begin", slug, size)


func _begin(slug: Node2D, size: float) -> void:
	_slug = slug
	_size = size
	_last = slug.global_position
	_last_point = _last
	# The shot's own bright tracer is not shown: the wave is what you see.
	var tracer := slug.get_node_or_null("Tracer") as CanvasItem
	if tracer:
		tracer.visible = false
	_crack = _crack_line(2.4 * size)
	_crack.z_index = -1
	_crack.add_point(to_local(_last))
	add_child(_crack)
	_crest = Line2D.new()
	_crest.width = 3.0 * size
	_crest.default_color = Color(0.96, 0.92, 0.8, 0.85)
	_crest.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_crest.end_cap_mode = Line2D.LINE_CAP_ROUND
	for i in 7:
		var a := deg_to_rad(-60.0 + 20.0 * i)
		_crest.add_point(Vector2(cos(a) * 12.0 - 8.0, sin(a) * 15.0) * size)
	add_child(_crest)
	_emitters = [
		BallisticEffects.particles(self, {
			"amount": 46, "lifetime": 0.7, "local_coords": false,
			"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 6.0 * size,
			"spread": 180.0, "initial_velocity_min": 6.0, "initial_velocity_max": 26.0,
			"scale_amount_min": 0.22 * size, "scale_amount_max": 0.42 * size,
			"scale_amount_curve": BallisticEffects.curve([Vector2(0, 0.5), Vector2(0.4, 1.0), Vector2(1, 1.3)]),
			"color_ramp": BallisticEffects.ramp([0.0, 0.25, 1.0], [Color(DUST, 0.75), Color(DUST, 0.5), Color(DUST, 0.0)]),
		}),
		BallisticEffects.particles(self, {
			"amount": 26, "lifetime": 0.45, "local_coords": false,
			"spread": 180.0, "initial_velocity_min": 30.0, "initial_velocity_max": 90.0,
			"damping_min": 80.0, "damping_max": 160.0,
			"scale_amount_min": 0.035 * size, "scale_amount_max": 0.075 * size,
			"color_ramp": BallisticEffects.ramp([0.0, 0.7, 1.0], [Color(EARTH, 1.0), Color(EARTH, 0.9), Color(EARTH, 0.0)]),
		}),
	]
	for emitter in _emitters:
		emitter.global_position = _last
		emitter.emitting = true


func _process(_delta: float) -> void:
	if _finished:
		return
	if not is_instance_valid(_slug) or _slug.is_queued_for_deletion():
		_finish()
		return
	var here := _slug.global_position
	var step := here - _last_point
	if step.length() >= 9.0:
		# A jagged line: each new point steps a little to one side, then the other.
		_side = -_side
		var aside := step.normalized().orthogonal() * randf_range(1.5, 5.0) * _side * _size
		_crack.add_point(to_local(here + aside))
		_last_point = here
	if here != _last:
		_crest.rotation = (here - _last).angle()
	_crest.position = to_local(here)
	for emitter in _emitters:
		emitter.global_position = here
	_last = here


## The wave has arrived (or run out of reach): a burst of dust, then everything fades.
func _finish() -> void:
	_finished = true
	for emitter in _emitters:
		emitter.emitting = false
	_crest.visible = false
	var burst := Node2D.new()
	add_child(burst)
	burst.global_position = _last
	_burst(burst, _size * 1.15)
	var fade := create_tween()
	fade.tween_interval(CRACK_HOLD)
	fade.tween_property(_crack, "modulate:a", 0.0, CRACK_FADE)
	fade.tween_callback(queue_free)


static func _crack_line(width: float) -> Line2D:
	var crack := Line2D.new()
	crack.width = width
	crack.default_color = Color(EARTH, 0.85)
	crack.joint_mode = Line2D.LINE_JOINT_ROUND
	crack.begin_cap_mode = Line2D.LINE_CAP_ROUND
	crack.end_cap_mode = Line2D.LINE_CAP_ROUND
	return crack


## A ring of dust and a scatter of pebbles around `root`.
static func _burst(root: Node2D, size: float) -> void:
	var dust := BallisticEffects.particles(root, {
		"amount": 30, "lifetime": 0.8, "one_shot": true, "explosiveness": 0.95,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE, "emission_sphere_radius": 8.0 * size,
		"spread": 180.0, "initial_velocity_min": 45.0 * size, "initial_velocity_max": 95.0 * size,
		"damping_min": 110.0, "damping_max": 170.0,
		"scale_amount_min": 0.3 * size, "scale_amount_max": 0.55 * size,
		"scale_amount_curve": BallisticEffects.curve([Vector2(0, 0.5), Vector2(0.4, 1.0), Vector2(1, 1.4)]),
		"color_ramp": BallisticEffects.ramp([0.0, 0.3, 1.0], [Color(DUST, 0.8), Color(DUST, 0.55), Color(DUST, 0.0)]),
	})
	var pebbles := BallisticEffects.particles(root, {
		"amount": 18, "lifetime": 0.5, "one_shot": true, "explosiveness": 1.0,
		"spread": 180.0, "initial_velocity_min": 70.0 * size, "initial_velocity_max": 190.0 * size,
		"damping_min": 200.0, "damping_max": 380.0,
		"scale_amount_min": 0.04 * size, "scale_amount_max": 0.09 * size,
		"color_ramp": BallisticEffects.ramp([0.0, 0.7, 1.0], [Color(EARTH, 1.0), Color(EARTH, 0.9), Color(EARTH, 0.0)]),
	})
	dust.emitting = true
	pebbles.emitting = true


static func _fade_and_free(node: CanvasItem, hold: float, fade_time: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(hold)
	tween.tween_property(node, "modulate:a", 0.0, fade_time)
	tween.tween_callback(node.queue_free)
