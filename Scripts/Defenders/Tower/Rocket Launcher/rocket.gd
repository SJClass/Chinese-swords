extends Area2D
## A fired rocket: flies nose-first trailing smoke and explodes on the first
## target_group member it touches (or when it runs out of range). Damages only what
## it hits, once. Used by the defenders' rocket launcher (target_group "player") and
## by enemy RPG soldiers (target_group "defender"); collision_mask decides what it
## can touch.
##
## Optional (off by default, so existing shooters are unchanged): thrust_acceleration
## speeds the rocket up in flight (to top_speed), and blast_radius > 0 adds splash
## damage: on exploding, blast_damage to every other live target_group member within
## blast_radius (the one it hit takes `damage`). DroneWithRockets uses both.
##
## Lifecycle: launch() -> FLYING (trail on) -> hit/out of range -> explode (sprite
## hidden, trail stops, burst plays) -> removed once the trail and burst have faded.

signal hit(body: Node2D)

## Enemies (soldiers, vehicles) join this group.
const ENEMY_GROUP := &"player"

@export var speed := 300.0
@export var damage := 50.0
## Group of whoever fired the rocket; targets use it to ignore friendly fire.
@export var shooter_group: StringName = &"defender"
## What this rocket is meant to hit ("player" = enemies, "defender" = defenders).
@export var target_group: StringName = ENEMY_GROUP
## Seconds before the rocket gives up if it hits nothing.
@export var lifetime := 4.0
@export var trail_enabled := true
## Played with the explosion (same frame as the visual burst).
@export var explosion_sound_effect: SoundEffect
## Quiet whoosh played once when the rocket leaves.
@export var flight_sound_effect: SoundEffect
## Steer toward the target during flight (off = straight line from launch).
@export var homing := false
@export_range(0.0, 720.0, 1.0, "suffix:°/s") var homing_turn_rate := 90.0
## Speed gained per second in flight (0 = constant speed).
@export_range(0.0, 5000.0, 1.0, "suffix:px/s²") var thrust_acceleration := 0.0
## Speed cap while accelerating (0 = no cap).
@export_range(0.0, 5000.0, 1.0, "suffix:px/s") var top_speed := 0.0
## Splash radius around the explosion (0 = no splash, only the hit target is damaged).
@export_range(0.0, 1000.0, 1.0, "suffix:px") var blast_radius := 0.0
## Damage to each other target_group member inside blast_radius.
@export_range(0.0, 5000.0, 1.0) var blast_damage := 0.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var trail: CPUParticles2D = $Trail
@onready var explosion: CPUParticles2D = get_node_or_null("Explosion")
## Optional extra impact effects: every CPUParticles2D under it bursts, a
## PointLight2D flashes and a Sprite2D ring expands.
@onready var impact: Node2D = get_node_or_null("Impact")

var _direction := Vector2.UP
var _start := Vector2.ZERO
var _max_range := 0.0
var _age := 0.0
var _target: WeakRef
var _exploded := false
## What the rocket hit directly (it takes `damage`, not the splash).
var _direct_hit: Node


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_body_entered)
	if explosion:
		explosion.emitting = false


## Called right after the rocket is added to the scene.
## `source` is the mounted rocket sprite it copies; `flight_texture` optionally
## replaces its texture (e.g. the version with an exhaust flame).
func launch(source: Sprite2D, direction: Vector2, max_range: float, target: Node2D = null, flight_texture: Texture2D = null) -> void:
	_copy_visual(source, flight_texture)
	_launch_at(source.global_position, direction, max_range, target)


## Like launch(), for shooters without a mounted rocket sprite: the rocket uses
## `texture` at `sprite_scale` and starts at `from` (global).
func launch_with_texture(texture: Texture2D, sprite_scale: Vector2, from: Vector2, direction: Vector2, max_range: float, target: Node2D = null) -> void:
	sprite.texture = texture
	sprite.scale = sprite_scale
	_launch_at(from, direction, max_range, target)


func _launch_at(from: Vector2, direction: Vector2, max_range: float, target: Node2D) -> void:
	global_position = from
	BattleAudio.play(flight_sound_effect, self, from)
	_direction = direction.normalized()
	_start = global_position
	_max_range = max_range
	_target = weakref(target) if target else null
	_face_direction()
	_create_rocket_trail()


func _copy_visual(source: Sprite2D, flight_texture: Texture2D) -> void:
	sprite.texture = flight_texture if flight_texture else source.texture
	sprite.centered = source.centered
	sprite.offset = source.offset
	sprite.flip_h = source.flip_h
	sprite.flip_v = source.flip_v
	sprite.region_enabled = source.region_enabled
	sprite.region_rect = source.region_rect
	sprite.modulate = source.modulate
	sprite.scale = source.global_scale


## Trail comes out of the tail (the rocket's nose points up in its texture).
func _create_rocket_trail() -> void:
	var tail := sprite.get_rect().size.y * 0.5 * sprite.scale.y
	trail.position = Vector2(0.0, tail)
	trail.emitting = trail_enabled
	trail.visible = trail_enabled


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	if homing:
		_steer_toward_target(delta)
	if thrust_acceleration > 0.0:
		speed += thrust_acceleration * delta
		if top_speed > 0.0:
			speed = minf(speed, top_speed)
	global_position += _direction * speed * delta
	_age += delta
	var out_of_range := _max_range > 0.0 and global_position.distance_to(_start) > _max_range
	if out_of_range or _age >= lifetime:
		_explode()


func _steer_toward_target(delta: float) -> void:
	var target: Node2D = _target.get_ref() if _target else null
	if target == null or not target.is_inside_tree():
		return
	var desired := (target.global_position - global_position).angle()
	var turned := rotate_toward(_direction.angle(), desired, deg_to_rad(homing_turn_rate) * delta)
	_direction = Vector2.from_angle(turned)
	_face_direction()


func _face_direction() -> void:
	global_rotation = _direction.angle() + PI * 0.5


func _on_body_entered(body: Node2D) -> void:
	if _exploded:
		return
	# Its targets, or anything else damageable that isn't on the shooter's side (e.g.
	# the protected sector); anything else in the way (a wall) just stops the rocket.
	var hittable := body.is_in_group(target_group) \
		or (body.has_method("take_damage") and not body.is_in_group(shooter_group))
	if hittable:
		if body.has_method("is_alive") and not body.is_alive():
			return
		_handle_rocket_hit(body)
	else:
		_explode()


func _handle_rocket_hit(body: Node2D) -> void:
	_direct_hit = body
	_explode()
	if body.has_method("take_damage"):
		body.take_damage(damage, self)
	hit.emit(body)


## Stops the rocket, lets its trail drift away and plays the impact burst, then
## removes it once both have finished. Runs once.
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	set_physics_process(false)
	set_deferred("monitoring", false)
	collision_shape.set_deferred("disabled", true)
	sprite.hide()
	trail.emitting = false
	if blast_radius > 0.0:
		_apply_blast_damage()
	BattleAudio.play(explosion_sound_effect, self, global_position)
	var linger := maxf(_play_impact_explosion(), trail.lifetime if trail_enabled else 0.0)
	var cleanup := create_tween()
	cleanup.tween_interval(linger)
	cleanup.tween_callback(queue_free)


## Splash: blast_damage once to every other live, damageable target_group member
## whose nearest point is within blast_radius. Never the shooter's side.
func _apply_blast_damage() -> void:
	for node in get_tree().get_nodes_in_group(target_group):
		if node == _direct_hit or not node is Node2D or not node.has_method("take_damage"):
			continue
		if node.is_in_group(shooter_group) or (node.has_method("is_alive") and not node.is_alive()):
			continue
		var point: Vector2 = node.get_aim_point_for(global_position) if node.has_method("get_aim_point_for") else node.global_position
		if point.distance_to(global_position) <= blast_radius:
			node.take_damage(blast_damage, self)


## Bursts the impact effects at the rocket's current position. Returns how long
## they need to finish.
func _play_impact_explosion() -> float:
	var duration := 0.0
	if explosion:
		explosion.restart()
		duration = explosion.lifetime
	if impact == null:
		return duration
	impact.global_rotation = 0.0
	var fx := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for node in impact.get_children():
		if node is CPUParticles2D:
			node.restart()
			duration = maxf(duration, node.lifetime)
		elif node is PointLight2D:
			var energy: float = node.energy
			node.energy = energy if energy > 0.0 else 1.5
			fx.tween_property(node, "energy", 0.0, 0.4)
		elif node is Sprite2D:
			node.show()
			node.scale = Vector2.ONE * 0.2
			node.modulate.a = 0.9
			fx.tween_property(node, "scale", Vector2.ONE, 0.4)
			fx.tween_property(node, "modulate:a", 0.0, 0.4)
			duration = maxf(duration, 0.4)
	return duration
