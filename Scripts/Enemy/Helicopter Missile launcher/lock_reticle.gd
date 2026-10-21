extends Node2D
## Missile-lock marker (LockReticle.tscn, Missile_lock_reticle.png). Drawn in world
## space on top of the defender it marks and follows it every frame; turns slowly
## and pulses. Frees itself as soon as the target is gone, so it can never be left
## behind (its launcher also removes it when the lock ends).

## Width of the reticle on screen (world pixels), whatever the target's size.
@export_range(8.0, 400.0, 1.0, "suffix:px") var size_pixels := 92.0
@export_range(0.0, 360.0, 1.0, "suffix:°/s") var spin_speed := 45.0
@export_range(0.0, 0.5, 0.01) var pulse_amount := 0.08

var target: Node2D
var _time := 0.0

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	top_level = true
	var tex_size := sprite.texture.get_size().x if sprite.texture else 64.0
	sprite.scale = Vector2.ONE * (size_pixels / maxf(tex_size, 1.0))
	_follow()


## Marks `node` (call before or right after adding the reticle to the tree).
func lock_onto(node: Node2D) -> void:
	target = node
	if is_inside_tree():
		_follow()


func _process(delta: float) -> void:
	_time += delta
	if not _follow():
		queue_free()
		return
	rotation += deg_to_rad(spin_speed) * delta
	var pulse := 1.0 + sin(_time * 7.0) * pulse_amount
	scale = Vector2.ONE * pulse


## Moves onto the target; false once the target is gone or out of play.
func _follow() -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		return false
	if target.has_method("is_alive") and not target.is_alive():
		return false
	global_position = target.global_position
	return true
