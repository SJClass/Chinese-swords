extends Node2D
## Proximity mine (Defender). Placed like any other defender, then lies still and
## hidden from enemies until one steps inside its activation radius. It then
## detonates exactly once: every enemy inside the larger blast radius takes damage
## that falls off with distance from the mine, the Explosion animation and sound
## play, and the mine removes itself when the explosion has finished.
##
## Event driven (Area2D signals and one-shot timers), no per-frame processing.
## Radii left at 0 are derived from the battlefield's tile size:
##   activation radius = 1 tile  (trigger circle about 2 tiles across)
##   blast radius      = 1.6 tiles (reaches the 8 surrounding tiles)

signal detonated(targets_hit: int)

const DEFENDER_GROUP := &"defender"
const ENEMY_GROUP := &"player"
## Enemy bodies are on physics layer 1.
const ENEMY_LAYER_MASK := 1
const FALLBACK_TILE_SIZE := 64.0
const ACTIVATION_TILES := 1.0
const BLAST_TILES := 1.6

@export_category("Defender Menu")
## The mine's health value. The mine cannot be damaged, so it is not used as health:
## it is the mine's cost from the defender budget in game.tscn's weapon menu
## (WeaponData.get_health_cost() reads max_health from every defender scene).
@export_range(0.0, 5000.0, 1.0) var max_health := 50.0

@export_category("Mine Detection")
## Distance from the mine's centre that sets it off. 0 = one grid tile.
@export_range(0.0, 512.0, 1.0, "suffix:px") var activation_radius := 0.0
## Distance from the mine's centre that takes damage. Always kept larger than the
## activation radius. 0 = 1.6 grid tiles (the mine's 8 neighbouring tiles).
@export_range(0.0, 1024.0, 1.0, "suffix:px") var blast_radius := 0.0

@export_category("Mine Damage")
## Damage at the centre of the blast.
@export_range(0.0, 5000.0, 1.0) var max_damage := 120.0
## Damage at the outer edge of the blast radius. Outside it: none.
@export_range(0.0, 5000.0, 1.0) var minimum_damage := 15.0
## Shape of the falloff from centre to edge: 1 = linear, >1 drops faster near the
## centre, <1 keeps damage high further out.
@export_range(0.25, 4.0, 0.05) var falloff_exponent := 1.0

@export_category("Effects")
@export var explosion_animation: StringName = &"Explosion"
@export var idle_animation: StringName = &"Idle"
## Seconds into the explosion when the blast hits (the animation's flash frame).
@export_range(0.0, 2.0, 0.05, "suffix:s") var impact_delay := 0.1
## Longest the mine waits for the explosion animation before removing itself.
@export_range(0.1, 10.0, 0.1, "suffix:s") var explosion_duration := 1.6
@export var explosion_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var explosion_volume_db := 0.0

@export_category("Behaviour")
## A disabled mine can't be triggered.
@export var enabled := true

## Set once the mine has been triggered; it can never trigger again.
var has_exploded := false
## Tagged on the blast so damaged targets treat it as defender fire.
var shooter_group: StringName = DEFENDER_GROUP

@onready var mine_sprite: Sprite2D = $Sprite2D
@onready var explosion_sprite: Sprite2D = $Sprite2D2
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var activation_area: Area2D = $Area2D_Activation
@onready var blast_area: Area2D = $Area2D_Blast

var _impact_timer: Timer
var _cleanup_timer: Timer


func _ready() -> void:
	add_to_group(DEFENDER_GROUP)
	set_process(false)
	set_physics_process(false)
	_resolve_radii()
	_setup_detection_areas()
	explosion_sprite.visible = false
	_impact_timer = _make_timer(_apply_blast_damage)
	_cleanup_timer = _make_timer(_cleanup_mine)
	if animation_player.has_animation(idle_animation):
		animation_player.play(idle_animation)


## Trigger reach, for tools such as the F3 defender overlay.
func get_detection_reach() -> float:
	return activation_radius


# --- Detection -------------------------------------------------------------

func _resolve_radii() -> void:
	var tile := _grid_tile_size()
	if activation_radius <= 0.0:
		activation_radius = tile * ACTIVATION_TILES
	if blast_radius <= 0.0:
		blast_radius = tile * BLAST_TILES
	if blast_radius <= activation_radius:
		push_warning("%s: blast_radius (%.0f) must be larger than activation_radius (%.0f); using %.0f." \
				% [name, blast_radius, activation_radius, activation_radius + 1.0])
		blast_radius = activation_radius + 1.0


## Width of one battlefield grid tile (the TileMapLayer the mine is placed on).
func _grid_tile_size() -> float:
	var node := get_parent()
	while node:
		if node is TileMapLayer and node.tile_set:
			return float(node.tile_set.tile_size.x)
		node = node.get_parent()
	return FALLBACK_TILE_SIZE


func _setup_detection_areas() -> void:
	for area in [activation_area, blast_area]:
		# Sense enemy bodies only; invisible to everything else, including enemy
		# targeting (which looks for defenders on layer 2).
		area.collision_layer = 0
		area.collision_mask = ENEMY_LAYER_MASK
		area.monitorable = false
		area.monitoring = true
	_set_area_radius(activation_area, activation_radius)
	_set_area_radius(blast_area, blast_radius)
	activation_area.body_entered.connect(_detect_trigger_enemy)


func _set_area_radius(area: Area2D, radius: float) -> void:
	var circle := CircleShape2D.new()  # per mine, so mines can differ
	circle.radius = radius
	(area.get_node("CollisionShape2D") as CollisionShape2D).shape = circle


func _detect_trigger_enemy(body: Node2D) -> void:
	if has_exploded or not enabled:
		return
	if _is_enemy(body):
		_trigger_mine()


func _is_enemy(body: Node) -> bool:
	if not is_instance_valid(body) or not body.is_in_group(ENEMY_GROUP):
		return false
	return not body.has_method("is_alive") or body.is_alive()


# --- Detonation ------------------------------------------------------------

func _trigger_mine() -> void:
	if has_exploded:
		return
	has_exploded = true
	activation_area.set_deferred("monitoring", false)
	_play_explosion()
	# The blast lands on the explosion's flash frame.
	if impact_delay > 0.0:
		_impact_timer.start(impact_delay)
	else:
		_apply_blast_damage()


## Every living enemy currently inside the blast radius.
func _collect_blast_targets() -> Array[Node2D]:
	var targets: Array[Node2D] = []
	for body in blast_area.get_overlapping_bodies():
		if _is_enemy(body):
			targets.append(body)
	return targets


## Damage for an enemy whose body is `distance` px from the mine: max_damage at the
## centre down to minimum_damage at the blast edge.
func _calculate_damage(distance: float) -> float:
	var normalized := clampf(distance / blast_radius, 0.0, 1.0)
	var falloff := pow(1.0 - normalized, falloff_exponent)
	return lerpf(minimum_damage, max_damage, falloff)


func _apply_blast_damage() -> void:
	var targets := _collect_blast_targets()
	blast_area.set_deferred("monitoring", false)
	for target in targets:
		if target.has_method("take_damage"):
			target.take_damage(_calculate_damage(_blast_distance(target)), self)
	detonated.emit(targets.size())


## Distance from the mine to the near side of the target's body (not its centre):
## a body touches the trigger circle with its edge, so the enemy that sets the mine
## off, or a big vehicle beside it, is measured by how close it really is.
func _blast_distance(target: Node2D) -> float:
	var distance := global_position.distance_to(target.global_position)
	return maxf(distance - _body_radius(target), 0.0)


## Half the narrowest width of the target's own collision shape(s), in world px.
func _body_radius(target: Node2D) -> float:
	var radius := 0.0
	for child in target.get_children():
		if child is CollisionShape2D and child.shape and not child.disabled:
			var size: Vector2 = child.shape.get_rect().size * child.global_scale.abs()
			radius = maxf(radius, minf(size.x, size.y) * 0.5)
	return radius


func _play_explosion() -> void:
	mine_sprite.visible = false
	explosion_sprite.visible = true
	explosion_sprite.frame = 0
	if animation_player.has_animation(explosion_animation):
		animation_player.play(explosion_animation)
		animation_player.animation_finished.connect(_on_animation_finished, CONNECT_ONE_SHOT)
	# Removal never depends on the animation (or the sound) finishing.
	_cleanup_timer.start(explosion_duration + 0.5)
	if explosion_sound_effect:
		BattleAudio.play(explosion_sound_effect, self, global_position, explosion_volume_db)


func _on_animation_finished(_animation: StringName) -> void:
	_cleanup_mine()


func _cleanup_mine() -> void:
	if is_queued_for_deletion():
		return
	_impact_timer.stop()
	_cleanup_timer.stop()
	activation_area.set_deferred("monitoring", false)
	blast_area.set_deferred("monitoring", false)
	animation_player.stop()
	queue_free()


func _make_timer(on_timeout: Callable) -> Timer:
	var timer := Timer.new()
	timer.one_shot = true
	timer.timeout.connect(on_timeout)
	add_child(timer)
	return timer
