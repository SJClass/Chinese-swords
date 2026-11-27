extends Node2D
## One ballistic missile in flight, fired by the BallisticMissiles vehicle (launch(), at
## defenders) or by a GroundMissile strike (launch_from(), at enemies). Created in code
## and added to the battlefield, not to its launcher: the launcher's animations, its
## death or its next launch never touch a missile in the air.
##
## Flight (top-down with height, like the aircraft and bombs): the missile's ground
## point travels from the launch point to the target's aim point while its height
## rises and falls in an arc (apex_height at mid-flight), so on screen it climbs
## steeply off the launcher, arcs over and dives on the target; its shadow runs along
## the ground below it and it looks larger the higher it is. It turns nose-first along
## its path and leaves a smoke trail with a flame at the nozzle the whole way.
## The aim point follows the target while the target is valid; if the target is
## destroyed meanwhile, the missile still lands where the target was.
##
## Impact: one explosion (BallisticEffects.play_explosion) and one round of blast damage:
## every unit of target_group (on damage_mask) whose hit box is within blast_radius takes
## damage once, scaled by its distance from the centre (full at the centre,
## min_damage_ratio at the edge); units in exclude_group are spared. The sector (HQ)
## takes the same damage. shooter_group says whose fire it is
## ("player" = enemy fire, "defender" = the player's). The node frees itself once its
## trail has faded.

signal exploded(position: Vector2, hits: Array[Node])
## Destroyed in the air by a defender (no blast on the ground).
signal shot_down(position: Vector2)

const MISSILE_Z := 45
## An enemy's missile in flight (launch(), fired by the BallisticMissiles vehicle) joins
## this group so air defences (MLRStruck) can find and shoot it down. GroundMissile
## strikes (launch_from() directly) never do.
const INTERCEPTABLE_GROUP := &"ballistic_missile_flight"

## Damage at the centre of the blast (defenders and the sector alike).
var damage := 260.0
var blast_radius := 200.0
## Share of the damage dealt at the edge of the blast.
var min_damage_ratio := 0.25
## Ground speed (px/s); the flight time follows from it.
var flight_speed := 340.0
var min_flight_time := 1.6
var max_flight_time := 4.0
## Highest point of the arc for a long flight (shorter flights arc lower).
var apex_height := 260.0
var damage_mask := 2
var target_group: StringName = &"defender"
## Units of this group are never damaged (e.g. aircraft for a ground strike).
var exclude_group: StringName = &""
var shooter_group: StringName = &"player"
var explosion_sound_effect: SoundEffect
var screen_shake := 12.0
## Damage that destroys an interceptable missile in the air.
var health := 40.0
## Size of the burst when it is shot down.
var shot_down_radius := 60.0

var target: Node2D

var _sprite: Sprite2D
var _shadow: Sprite2D
var _trail: Array[CPUParticles2D] = []
var _start := Vector2.ZERO
var _impact_point := Vector2.ZERO
var _apex := 0.0
var _duration := 1.0
var _age := 0.0
var _base_scale := Vector2.ONE
var _exploded := false


## Starts the flight from `source` (the missile on the launcher, whose look, size and
## place it takes) toward `target_node` (aimed at `aim_point`).
func launch(source: Sprite2D, target_node: Node2D, aim_point: Vector2) -> void:
	launch_from(source.texture, source.global_scale.abs(), source.global_position, target_node, aim_point)
	add_to_group(INTERCEPTABLE_GROUP)


## Still flying (not exploded or shot down).
func is_alive() -> bool:
	return not _exploded and is_inside_tree() and not is_queued_for_deletion()


## Hits from the other side wear it down; at 0 it is shot down in the air.
func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or not is_in_group(INTERCEPTABLE_GROUP) or amount <= 0.0:
		return
	if source and "shooter_group" in source and source.get("shooter_group") == shooter_group:
		return
	health -= amount
	if health <= 0.0:
		_shoot_down()


## Where interceptors aim: where the missile is drawn.
func get_aim_point_for(_from: Vector2) -> Vector2:
	return global_position


## Destroyed mid-flight: a small burst where it is, no damage on the ground.
func _shoot_down() -> void:
	if _exploded:
		return
	_exploded = true
	remove_from_group(INTERCEPTABLE_GROUP)
	set_physics_process(false)
	_sprite.hide()
	_shadow.hide()
	var linger := 0.0
	for emitter in _trail:
		emitter.emitting = false
		linger = maxf(linger, emitter.lifetime)
	var at := global_position
	BattleAudio.play(explosion_sound_effect, self, at, -4.0)
	BallisticEffects.play_explosion(get_parent(), at, shot_down_radius, 3.0)
	shot_down.emit(at)
	var cleanup := create_tween()
	cleanup.tween_interval(linger)
	cleanup.tween_callback(queue_free)


## Starts the flight of a missile looking like `texture` at `size` (global scale) from
## `from` (global) toward `aim_point`, following `target_node` while it is valid (null
## = a fixed point).
func launch_from(texture: Texture2D, size: Vector2, from: Vector2, target_node: Node2D, aim_point: Vector2) -> void:
	z_index = MISSILE_Z
	target = target_node
	_start = from
	_impact_point = aim_point
	_base_scale = size
	_shadow = Sprite2D.new()
	_shadow.texture = texture
	_shadow.modulate = Color(0, 0, 0, 0.3)
	_shadow.z_as_relative = false
	_shadow.z_index = 5
	add_child(_shadow)
	_sprite = Sprite2D.new()
	_sprite.texture = texture
	add_child(_sprite)
	var tail := Node2D.new()
	tail.name = "Tail"
	# The texture's nose points up: the nozzle is at its bottom edge.
	tail.position = Vector2(0, texture.get_height() * 0.5)
	_sprite.add_child(tail)
	_trail = BallisticEffects.make_trail(tail, clampf(_base_scale.x * 2.2, 0.6, 1.6))
	var distance := _start.distance_to(_impact_point)
	_duration = clampf(distance / maxf(flight_speed, 1.0), min_flight_time, max_flight_time)
	_apex = apex_height * clampf(distance / 600.0, 0.45, 1.0)
	_apply_flight(0.0)


func _physics_process(delta: float) -> void:
	if _exploded or _sprite == null:
		return
	_age += delta
	_follow_target()
	if _age >= _duration:
		_explode()
		return
	_apply_flight(_age / _duration)


## Keeps aiming at the target while it is still a valid one.
func _follow_target() -> void:
	if target == null:
		return
	if not is_instance_valid(target) or (target.has_method("is_alive") and not target.is_alive()):
		target = null
		return
	_impact_point = target.get_aim_point_for(_start) if target.has_method("get_aim_point_for") else target.global_position


## Ground point and height at flight progress `t` (0..1).
func _ground_point(t: float) -> Vector2:
	# Slow off the rail, then a steady ground speed.
	var along := lerpf(t * t, t, 0.7)
	return _start.lerp(_impact_point, along)


func _height(t: float) -> float:
	return _apex * 4.0 * t * (1.0 - t)


## Where the missile is drawn: its ground point raised by its height.
func _screen_point(t: float) -> Vector2:
	return _ground_point(t) + Vector2.UP * _height(t)


func _apply_flight(t: float) -> void:
	var ground := _ground_point(t)
	var drawn := _screen_point(t)
	global_position = drawn
	_shadow.global_position = ground
	# Nose-first along the path (the texture's nose points up).
	var ahead := _screen_point(minf(t + 0.02, 1.0)) - drawn
	if t >= 0.98:
		ahead = drawn - _screen_point(t - 0.02)
	if ahead.length() > 0.01:
		_sprite.global_rotation = ahead.angle() + PI * 0.5
		var ground_ahead := _ground_point(minf(t + 0.02, 1.0)) - ground
		if ground_ahead.length() > 0.01:
			_shadow.global_rotation = ground_ahead.angle() + PI * 0.5
	# Larger the higher it flies.
	var lift := _height(t) / maxf(_apex, 1.0)
	_sprite.global_scale = _base_scale * (1.0 + 0.45 * lift)
	_shadow.global_scale = _base_scale * (1.0 - 0.25 * lift)


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	remove_from_group(INTERCEPTABLE_GROUP)
	set_physics_process(false)
	global_position = _impact_point
	_sprite.hide()
	_shadow.hide()
	var linger := 0.0
	for emitter in _trail:
		emitter.emitting = false
		linger = maxf(linger, emitter.lifetime)
	var hits := _apply_blast_damage()
	var parent := get_parent()
	BattleAudio.play(explosion_sound_effect, self, _impact_point, 4.0)
	BallisticEffects.play_explosion(parent, _impact_point, blast_radius, screen_shake)
	exploded.emit(_impact_point, hits)
	# The trail already in the air fades out where it is.
	var cleanup := create_tween()
	cleanup.tween_interval(linger)
	cleanup.tween_callback(queue_free)


## Damages every target in the blast once, more the closer it is to the centre.
func _apply_blast_damage() -> Array[Node]:
	var circle := CircleShape2D.new()
	circle.radius = blast_radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, _impact_point)
	query.collision_mask = damage_mask
	query.collide_with_areas = true
	query.collide_with_bodies = true
	var hits: Array[Node] = []
	for result in get_world_2d().direct_space_state.intersect_shape(query, 64):
		var unit := _damageable_of(result.collider)
		if unit == null or unit in hits:
			continue
		hits.append(unit)
		unit.take_damage(damage * damage_ratio_at(_distance_to(unit)), self)
	return hits


## Share of the full damage a target `distance` px from the centre takes.
func damage_ratio_at(distance: float) -> float:
	return lerpf(1.0, min_damage_ratio, clampf(distance / maxf(blast_radius, 1.0), 0.0, 1.0))


## Distance from the blast centre to the nearest part of the unit (its aim point
## from here when it has one, e.g. the long sector).
func _distance_to(unit: Node) -> float:
	var point: Vector2 = unit.get_aim_point_for(_impact_point) if unit.has_method("get_aim_point_for") else unit.global_position
	return _impact_point.distance_to(point)


## The target owning a collider (it or a parent): in target_group, alive, damageable.
func _damageable_of(collider: Object) -> Node:
	var node := collider as Node
	while node:
		if exclude_group != &"" and node.is_in_group(exclude_group):
			return null
		if node.is_in_group(target_group) and node.has_method("take_damage"):
			if node.has_method("is_alive") and not node.is_alive():
				return null
			return node
		node = node.get_parent()
	return null
