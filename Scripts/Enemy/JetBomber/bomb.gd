extends Node2D
## A dropped bomb (Bomb.tscn, jet_bomb.png), released by JetBomber.
##
## The battlefield is seen from above, and like the aircraft (drawn at their ground
## position, with the shadow showing their height) the bomb is drawn at the ground
## point it is over while its height falls: it starts at release_height with
## fall_speed and gains `gravity` (px/s²) until it reaches the ground. Meanwhile it
## moves from the release point to its impact point (the bomber's forward motion it
## kept), turns nose-first along that path with a slight wobble, shrinks a little
## as it drops away and its shadow closes in on it. A faint smoke trail follows it.
##
## At the ground it explodes (the rocket's explosion effects, sized to the blast)
## and damages EVERY defender whose shape is inside blast_radius, once each, with
## take_damage(damage, self) (shooter_group "player": enemy fire). Then it removes
## itself. It never steers: a target that dies meanwhile changes nothing.

signal exploded(position: Vector2, hits: Array[Node])

@export var damage := 45.0
@export_range(4.0, 1000.0, 1.0, "suffix:px") var blast_radius := 90.0
## Height at release (in the same pixels as the aircraft shadows' offset).
@export_range(1.0, 1000.0, 1.0, "suffix:px") var release_height := 120.0
## Downward speed at release.
@export_range(0.0, 2000.0, 1.0, "suffix:px/s") var fall_speed := 60.0
@export_range(0.0, 5000.0, 1.0, "suffix:px/s²") var gravity := 420.0
## Removed (exploding) after this long whatever happens.
@export_range(0.2, 15.0, 0.1, "suffix:s") var lifetime := 3.0
## Size at the ground relative to the release size.
@export_range(0.2, 1.0, 0.01) var ground_scale := 0.7
## Slight swing of the bomb while it falls.
@export_range(0.0, 45.0, 0.5, "suffix:°") var wobble_degrees := 5.0
## Direction the shadow falls in (as the aircraft shadows: down-right).
@export var shadow_direction := Vector2(0.6, 0.8)
## What the blast damages: physics layers (2 = defenders) and group.
@export_flags_2d_physics var damage_mask := 2
@export var target_group: StringName = &"defender"
## Whose bomb it is; targets use it to ignore friendly fire.
@export var shooter_group: StringName = &"player"
@export var explosion_sound_effect: SoundEffect
## Blast radius the explosion effects are designed for (they scale with the blast).
@export_range(10.0, 500.0, 1.0, "suffix:px") var effect_reference_radius := 70.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var shadow: Sprite2D = $Shadow
@onready var trail: CPUParticles2D = $Trail
@onready var explosion: CPUParticles2D = get_node_or_null("Explosion")
@onready var impact: Node2D = get_node_or_null("Impact")

var _start := Vector2.ZERO
var _impact_point := Vector2.ZERO
var _fall_time := 1.0
var _age := 0.0
var _base_scale := Vector2.ONE
var _heading := 0.0
var _exploded := false


## Seconds a bomb takes to fall from `height` (shared with the bomber's aiming).
static func time_to_ground(height: float, start_speed: float, accel: float) -> float:
	if accel <= 0.0:
		return height / maxf(start_speed, 0.001)
	return (-start_speed + sqrt(start_speed * start_speed + 2.0 * accel * height)) / accel


## Releases the bomb: it starts on `source` (the bomb on the aircraft, whose look
## and size it takes) and lands on `impact_point` (global).
func drop(source: Sprite2D, impact_point: Vector2) -> void:
	sprite.texture = source.texture
	sprite.flip_h = source.flip_h
	_base_scale = source.global_scale.abs()
	shadow.texture = source.texture
	_start = source.global_position
	_impact_point = impact_point
	global_position = _start
	_fall_time = maxf(time_to_ground(release_height, fall_speed, gravity), 0.05)
	var path := _impact_point - _start
	_heading = path.angle() if path.length() > 1.0 else source.global_rotation - PI * 0.5
	trail.emitting = true
	_apply_fall(0.0)


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	_age += delta
	if _age >= _fall_time or _age >= lifetime:
		_explode()
		return
	_apply_fall(_age)


## Places the bomb for time `t` of its fall.
func _apply_fall(t: float) -> void:
	var progress := clampf(t / _fall_time, 0.0, 1.0)
	global_position = _start.lerp(_impact_point, progress)
	var height := maxf(release_height - fall_speed * t - 0.5 * gravity * t * t, 0.0)
	var drop_ratio := height / release_height
	sprite.scale = _base_scale * lerpf(ground_scale, 1.0, drop_ratio)
	shadow.scale = sprite.scale
	shadow.global_position = global_position + shadow_direction.normalized() * height
	var wobble := deg_to_rad(wobble_degrees) * sin(t * 9.0)
	# The bomb's nose points up in its texture.
	sprite.global_rotation = _heading + PI * 0.5 + wobble
	shadow.global_rotation = sprite.global_rotation


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	set_physics_process(false)
	global_position = _impact_point
	sprite.hide()
	shadow.hide()
	trail.emitting = false
	var hits := _apply_blast_damage()
	BattleAudio.play(explosion_sound_effect, self, global_position)
	var linger := maxf(_play_explosion_effects(), trail.lifetime)
	exploded.emit(global_position, hits)
	var cleanup := create_tween()
	cleanup.tween_interval(linger)
	cleanup.tween_callback(queue_free)


## Every damageable target in the blast circle, once each.
func _apply_blast_damage() -> Array[Node]:
	var circle := CircleShape2D.new()
	circle.radius = blast_radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = damage_mask
	query.collide_with_areas = true
	query.collide_with_bodies = true
	var hits: Array[Node] = []
	for result in get_world_2d().direct_space_state.intersect_shape(query, 64):
		var unit := _damageable_of(result.collider)
		if unit and unit not in hits:
			hits.append(unit)
			unit.take_damage(damage, self)
	return hits


## The target owning a collider (it or a parent): in target_group, alive, damageable.
func _damageable_of(collider: Object) -> Node:
	var node := collider as Node
	while node:
		if node.is_in_group(target_group) and node.has_method("take_damage"):
			if node.has_method("is_alive") and not node.is_alive():
				return null
			return node
		node = node.get_parent()
	return null


## The explosion effects, scaled to the blast. Returns how long they need.
func _play_explosion_effects() -> float:
	var effect_scale := Vector2.ONE * (blast_radius / effect_reference_radius)
	var duration := 0.0
	if explosion:
		explosion.scale = effect_scale
		explosion.restart()
		duration = explosion.lifetime
	if impact:
		impact.scale = effect_scale
		impact.global_rotation = 0.0
		var fx := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		for node in impact.get_children():
			if node is CPUParticles2D:
				node.restart()
				duration = maxf(duration, node.lifetime)
			elif node is PointLight2D:
				node.energy = 2.0
				fx.tween_property(node, "energy", 0.0, 0.45)
			elif node is Sprite2D:
				node.show()
				node.scale = Vector2.ONE * 0.2
				node.modulate.a = 0.9
				fx.tween_property(node, "scale", Vector2.ONE, 0.45)
				fx.tween_property(node, "modulate:a", 0.0, 0.45)
				duration = maxf(duration, 0.45)
	return duration
