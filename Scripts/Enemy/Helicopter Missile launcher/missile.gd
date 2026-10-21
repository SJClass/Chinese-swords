extends "res://Scripts/Defenders/Tower/Rocket Launcher/rocket.gd"
## Guided missile (Missile.tscn), fired by HelicopterMissileLauncher. Reuses the
## rocket's launch, exhaust trail, explosion, impact effects and damage (rocket.gd)
## and changes the flight:
##   - leaves the rail along its launch direction (angled away from the aircraft),
##     flies straight for guidance_delay, then steers onto its target: the turn rate
##     grows the longer it flies, so the path is a wide curve that always converges
##   - accelerates from its launch speed up to max_speed
##   - detonates only on its own target (by contact or within proximity_radius);
##     other defenders it flies over are ignored
##   - target destroyed/freed: flies on straight and self-destructs after
##     orphan_lifetime (or when lifetime / range runs out)
## A hot "Flame" emitter under the Trail follows the tail together with the smoke.

## Speed gained per second, up to max_speed.
@export_range(0.0, 3000.0, 10.0, "suffix:px/s²") var acceleration := 380.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var max_speed := 480.0
## Seconds of straight flight off the rail before guidance starts.
@export_range(0.0, 1.0, 0.01, "suffix:s") var guidance_delay := 0.15
## Extra turn rate per second of flight (keeps late corrections tight).
@export_range(0.0, 10.0, 0.1) var turn_rate_growth := 1.5
## Detonates when this close to its target, even without touching its shape.
@export_range(0.0, 200.0, 1.0, "suffix:px") var proximity_radius := 20.0
## Flight time left after the target is gone, before self-destruction.
@export_range(0.0, 5.0, 0.05, "suffix:s") var orphan_lifetime := 0.8

## Enemy missiles in the air that interceptors may shoot down (see mark_as_air_threat()).
const AIR_THREAT_GROUP := &"air_enemy_projectile"
## Physics layer 5: air threats. Only interceptors scan it.
const AIR_THREAT_LAYER := 1 << 4

@onready var flame: CPUParticles2D = get_node_or_null("Trail/Flame")

var _orphan_time := -1.0


func _ready() -> void:
	super._ready()
	homing = true


## Sets the per-launch values (called by the launcher before launch()).
func configure(missile_damage: float, launch_speed: float, missile_acceleration: float, top_speed: float, turn_speed: float, missile_lifetime: float) -> void:
	damage = missile_damage
	speed = launch_speed
	acceleration = missile_acceleration
	max_speed = maxf(top_speed, launch_speed)
	homing_turn_rate = turn_speed
	lifetime = missile_lifetime


func _create_rocket_trail() -> void:
	super._create_rocket_trail()
	if flame:
		flame.emitting = trail_enabled


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	speed = minf(speed + acceleration * delta, max_speed)
	var target := _live_target()
	if target:
		if _age >= guidance_delay:
			_steer_to(target, delta)
		if global_position.distance_to(_target_point(target)) <= proximity_radius:
			_handle_rocket_hit(target)
			return
	elif _orphan_time < 0.0:
		_orphan_time = orphan_lifetime
	global_position += _direction * speed * delta
	_age += delta
	if _orphan_time >= 0.0:
		_orphan_time -= delta
	var out_of_range := _max_range > 0.0 and global_position.distance_to(_start) > _max_range
	if out_of_range or _age >= lifetime or (target == null and _orphan_time <= 0.0):
		_explode()


## The assigned target while it is still in play, else null.
func _live_target() -> Node2D:
	var target: Node2D = _target.get_ref() if _target else null
	if target == null or not target.is_inside_tree() or target.is_queued_for_deletion():
		return null
	if target.has_method("is_alive") and not target.is_alive():
		return null
	return target


func _target_point(target: Node2D) -> Vector2:
	return target.get_aim_point_for(global_position) if target.has_method("get_aim_point_for") else target.global_position


func _steer_to(target: Node2D, delta: float) -> void:
	var desired := (_target_point(target) - global_position).angle()
	var rate := deg_to_rad(homing_turn_rate) * (1.0 + (_age - guidance_delay) * turn_rate_growth)
	_direction = Vector2.from_angle(rotate_toward(_direction.angle(), desired, rate * delta))
	_face_direction()


## Only the assigned target sets it off (or one of its own hit areas, such as an
## aircraft's Hurtbox); it passes over everything else.
func _on_body_entered(body: Node2D) -> void:
	if _exploded:
		return
	var target := _live_target()
	if target and (body == target or target.is_ancestor_of(body)):
		_handle_rocket_hit(target)


## Makes this missile an air threat: it joins AIR_THREAT_GROUP and shows on the
## AIR_THREAT_LAYER, so interceptors (AntiAirDefenceSystem) can find and shoot it
## down. Called by enemy aircraft for the missiles they fire.
func mark_as_air_threat() -> void:
	add_to_group(AIR_THREAT_GROUP)
	collision_layer |= AIR_THREAT_LAYER
	monitorable = true


## The target it is still flying at, or null.
func get_target() -> Node2D:
	return _live_target()


func is_alive() -> bool:
	return not _exploded


## Shot down by the other side (e.g. an interceptor): it explodes where it is and
## never reaches or damages its own target. Its own side's fire is ignored.
func take_damage(amount: float, source: Node = null) -> void:
	if _exploded or amount <= 0.0:
		return
	if source and "shooter_group" in source and source.get("shooter_group") == shooter_group:
		return
	_explode()


func _explode() -> void:
	if flame:
		flame.emitting = false
	remove_from_group(AIR_THREAT_GROUP)
	set_deferred("monitorable", false)
	super._explode()
