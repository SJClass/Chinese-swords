extends Node2D
## Burning ground left by the FlameTank's flame stream.
##
## For `duration` seconds it flickers (a 4-frame sheet), damages every defender whose
## position lies inside `radius` (damage_per_second, applied every `tick` seconds) and
## blocks building there: WeaponPlacementManager's _rule_not_burning asks every node in
## GROUP whether a placement footprint touches it (blocks_rect). It fades in, fades out
## over its last `fade_time` seconds and frees itself. It lives on the battlefield, not
## on the tank, so it keeps burning after the tank is destroyed.

const GROUP := &"burning_ground"
const DEFENDER_GROUP := &"defender"
const ENEMY_GROUP := &"player"

var radius := 40.0
var duration := 6.0
var damage_per_second := 8.0
var tick := 0.5
var fade_time := 1.0
var texture: Texture2D
var frames := 4
var frames_per_second := 9.0
## Radius of the burning area inside one sheet frame, in texture pixels.
var texture_radius := 62.0
## Passed to take_damage as the damage source.
var source: Node

var _sprite: Sprite2D
var _age := 0.0
var _tick_left := 0.0
var _frame_time := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	_sprite = Sprite2D.new()
	_sprite.texture = texture
	_sprite.hframes = maxi(frames, 1)
	_sprite.frame = randi() % _sprite.hframes
	# The fire sits a little below the frame centre (smoke rises above it).
	_sprite.offset = Vector2(0, -22)
	_sprite.scale = Vector2.ONE * radius / maxf(texture_radius, 1.0)
	_sprite.rotation = randf_range(-0.25, 0.25)
	add_child(_sprite)
	modulate.a = 0.0
	_tick_left = tick * 0.5


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= duration:
		queue_free()
		return
	modulate.a = minf(_age / 0.2, 1.0) * clampf((duration - _age) / maxf(fade_time, 0.01), 0.0, 1.0)
	_frame_time += delta
	if _frame_time >= 1.0 / frames_per_second:
		_frame_time = 0.0
		_sprite.frame = (_sprite.frame + 1) % _sprite.hframes
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left += tick
		_burn(damage_per_second * tick)


func _burn(amount: float) -> void:
	if amount <= 0.0:
		return
	for node in get_tree().get_nodes_in_group(DEFENDER_GROUP):
		if not is_instance_valid(node) or node.is_in_group(ENEMY_GROUP) or not node is Node2D:
			continue
		if node.has_method("is_alive") and not node.is_alive():
			continue
		if (node as Node2D).global_position.distance_to(global_position) <= radius \
				and node.has_method("take_damage"):
			node.take_damage(amount, source if is_instance_valid(source) else self)


## True while burning and the world rectangle `rect` (a placement footprint) holds the
## fire's core: the tile under the patch centre, plus a neighbour when the centre lies
## close to its edge.
func blocks_rect(rect: Rect2) -> bool:
	if _age >= duration:
		return false
	var nearest := global_position.clamp(rect.position, rect.end)
	return nearest.distance_to(global_position) < radius * 0.4
