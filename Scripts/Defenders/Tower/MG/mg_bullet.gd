extends Area2D
## Simple fast-moving bullet with a tracer. Travels along its local +X axis.
## Shared by every gun: collision_mask decides what it can hit (bodies such as
## soldiers, or areas such as the MG's hit box).
##
## Lifecycle: FLYING -> (hit) apply damage once -> collision off -> impact effect
## -> removed. Expiring (lifetime, or leaving the weapon's range) skips straight to removal.

signal hit(body: Node2D)

@export var speed := 900.0
## Damage dealt to anything with a take_damage(amount, source) method.
@export var damage := 10.0
## Seconds before the bullet removes itself if it hits nothing.
@export var lifetime := 1.2
## Tracer streak length in pixels (grows in as the bullet leaves the muzzle).
@export var tracer_length := 26.0
## Group of whoever fired the bullet (e.g. "defender", or "player" for enemies). Set by
## the shooter; targets use it to ignore friendly fire.
@export var shooter_group: StringName = &""
## Played once where the bullet hits something.
@export var impact_sound_effect: SoundEffect
## How long the tracer takes to fade out after an impact.
@export_range(0.0, 0.5, 0.01, "suffix:s") var impact_effect_duration := 0.06

@onready var tracer: Line2D = $Tracer
@onready var collision_shape: CollisionShape2D = $CollisionShape2D

var _age := 0.0
var _travelled := 0.0
var _consumed := false
var _removing := false
var _impact_tween: Tween
var _range_center := Vector2.ZERO
var _max_range := 0.0


func _ready() -> void:
	body_entered.connect(_on_hit_detected)
	area_entered.connect(_on_hit_detected)
	_update_tracer()


## Removes the bullet once it's farther than `max_range` from `center` (global
## coordinates). Set by the weapon that fires it; 0 means no range limit.
func set_range_limit(center: Vector2, max_range: float) -> void:
	_range_center = center
	_max_range = max_range


func _physics_process(delta: float) -> void:
	var step := speed * delta
	position += Vector2.RIGHT.rotated(rotation) * step
	_travelled += step
	_update_tracer()

	if _is_out_of_range():
		_cleanup_projectile()
		_remove_projectile()
		return

	_age += delta
	if _age >= lifetime:
		_cleanup_projectile()
		_remove_projectile()


func _is_out_of_range() -> bool:
	return _max_range > 0.0 and global_position.distance_squared_to(_range_center) > _max_range * _max_range


func _update_tracer() -> void:
	# The streak never extends behind the muzzle, so it doesn't poke out of the gun.
	tracer.points = PackedVector2Array([Vector2.ZERO, Vector2(-minf(tracer_length, _travelled), 0.0)])


func _on_hit_detected(body: Node2D) -> void:
	# Ignore anything that is already out of play (e.g. a soldier mid-death).
	if body.has_method("is_alive") and not body.is_alive():
		return
	_hit_target(body)


func _hit_target(body: Node2D) -> void:
	if _consumed:
		return
	_consumed = true
	_disable_collision()
	BattleAudio.play(impact_sound_effect, self, global_position)
	_apply_damage(body)
	hit.emit(body)
	_cleanup_projectile()
	_play_impact_effect()


func _apply_damage(body: Node2D) -> void:
	if body.has_method("take_damage"):
		body.take_damage(damage, self)


func _disable_collision() -> void:
	# Deferred: we're inside a physics callback.
	set_deferred("monitoring", false)
	collision_shape.set_deferred("disabled", true)


## Stops the bullet: no more movement, lifetime ticks or hit detection.
func _cleanup_projectile() -> void:
	set_physics_process(false)
	if not _consumed:
		_consumed = true
		_disable_collision()


func _play_impact_effect() -> void:
	if impact_effect_duration <= 0.0:
		_remove_projectile()
		return
	_impact_tween = create_tween()
	_impact_tween.tween_property(tracer, "modulate:a", 0.0, impact_effect_duration)
	_impact_tween.tween_callback(_remove_projectile)


func _remove_projectile() -> void:
	if _removing:
		return
	_removing = true
	if _impact_tween:
		_impact_tween.kill()
	queue_free()
