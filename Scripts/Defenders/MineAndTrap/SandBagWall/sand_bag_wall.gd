extends Area2D
## Sand bag wall (Defender, SandBagWall.tscn): a two-tile barricade placed on WarGround
## like the Tank Trap (footprint 1 x 2 tiles across the enemies' route,
## data/weapons/sand_bag_wall.tres). Unlike the trap it is a solid obstacle:
##
##   Vehicles  Its hit box is on the defenders' physics layer (2), so every ground
##             vehicle's path check stops at it, and it is in the "defender" group, so
##             vehicles that can shoot it do. A vehicle only gets past once the wall's
##             health is zero. Every enemy vehicle held up at it (its path check touches
##             the wall) also wears it down by blocked_vehicle_damage_per_second, so a
##             vehicle that cannot shoot it (BallisticMissiles) still breaks through.
##   Soldiers  Soldier.tscn / SoldierWithRocket.tscn never attack it (it is in group
##             GROUND_OBSTACLE_GROUP, which Soldier.gd skips) and it doesn't stop them:
##             a soldier walking into it jumps one tile left or right into the nearest
##             free row beside it and marches on, or waits while that tile is taken.
##
## Damage animations (damage taken = 100% - health%):
##   from debris_start_percent (20%), every debris_step_percent (2%) more damage:
##       one of debris_animations (breaking_1 / breaking_2) on AnimationPlayer_breaking,
##       picked at random
##   stage_percents 50 / 80 / 98%: stage_animations breaking_1 / breaking_2 /
##       breaking_3 on AnimationPlayer_wall (each once, the highest crossed if a big hit
##       crosses several)
## At zero health it is destroyed like the Tank Trap: out of the defender group, hit box
## off (vehicles drive on), the collapse plays, the wreck darkens, fades and is removed.

enum WallState { ACTIVE, DESTROYED }

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, source: Node)
signal wall_destroyed(wall: Node2D)

const DEFENDER_GROUP := &"defender"
const ENEMY_GROUP := &"player"
const VEHICLE_GROUP := &"vehicle"
## Soldiers neither attack nor stop at members of this group (Soldier.gd); they jump
## round them. Vehicles stop at them like at any defender.
const GROUND_OBSTACLE_GROUP := &"ground_obstacle"

@export_category("Defender Menu")
## Balance rank (Combat_Balance_Sheet.xlsx). Informational: the menu's ready time is
## GameLevels.json -> Defenders[].creationTime, its cost is max_health x 2.
@export var rank := 3.0

@export_category("Health")
## Wall health; also the defender-budget basis of its creation cost (WeaponData).
@export_range(1.0, 20000.0, 1.0) var max_health := 1000.0
@export var health_bar: ProgressBar
## Health lost per second for every enemy vehicle held up at the wall.
@export_range(0.0, 500.0, 0.5, "suffix:/s") var blocked_vehicle_damage_per_second := 6.0
## Accept damage from sources that don't say who fired them. Off = enemy fire only.
@export var accept_unowned_damage := false

@export_category("Damage Animations")
@export var breaking_animation_player: AnimationPlayer
@export var wall_animation_player: AnimationPlayer
## Debris bursts start once this much damage is taken (percent of max_health)...
@export_range(0.0, 100.0, 0.5, "suffix:%") var debris_start_percent := 20.0
## ...and repeat every this much more.
@export_range(0.5, 50.0, 0.5, "suffix:%") var debris_step_percent := 2.0
## One of these is played (at random) on breaking_animation_player per debris step.
@export var debris_animations: Array[StringName] = [&"breaking_1", &"breaking_2"]
## Damage taken (percent) at which each wall animation below plays, in rising order.
@export var stage_percents: PackedFloat32Array = PackedFloat32Array([50.0, 80.0, 98.0])
@export var stage_animations: Array[StringName] = [&"breaking_1", &"breaking_2", &"breaking_3"]

@export_category("Destruction")
@export var destroyed_tint := Color(0.5, 0.45, 0.4)
## Time the wreck stays (the collapse animation plays) before fading.
@export_range(0.0, 10.0, 0.1, "suffix:s") var destroyed_linger_time := 1.4
@export_range(0.05, 5.0, 0.05, "suffix:s") var destroyed_fade_time := 0.8
@export var destroyed_sound_effect: SoundEffect

var state := WallState.ACTIVE
var health := 0.0

@onready var wall_sprite: Sprite2D = get_node_or_null("Sprite2D_wall") as Sprite2D
@onready var hurtbox: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D

var _debris_steps_played := 0
var _stage_played := 0
var _pending_drain := 0.0
var _drain_tick := 0.0
const DRAIN_TICK := 0.1


func _ready() -> void:
	add_to_group(DEFENDER_GROUP)
	add_to_group(GROUND_OBSTACLE_GROUP)
	if breaking_animation_player == null:
		breaking_animation_player = find_child("AnimationPlayer_breaking", true, false) as AnimationPlayer
	if wall_animation_player == null:
		wall_animation_player = get_node_or_null("AnimationPlayer_wall") as AnimationPlayer
	if health_bar == null:
		health_bar = get_node_or_null("ProgressBar") as ProgressBar
	health = max_health
	_update_health_bar()
	_reset_animations()


func is_alive() -> bool:
	return state == WallState.ACTIVE and health > 0.0


## How far the wall "reaches" (soldiers compare their fire range with this); it has no
## weapon.
func get_detection_reach() -> float:
	return 0.0


# --- Damage ----------------------------------------------------------------------------

## Projectiles and other enemies call this. Only enemy damage counts.
func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or amount <= 0.0 or not _is_valid_damage_source(source):
		return
	damaged.emit(amount, source)
	_lose_health(amount)


## A projectile says who fired it through shooter_group; a node source counts by its own
## group. Defender fire is always ignored.
func _is_valid_damage_source(source: Node) -> bool:
	if source == null or not is_instance_valid(source):
		return accept_unowned_damage
	if source == self:
		return true
	var shooter_group: StringName = source.get("shooter_group") if "shooter_group" in source else &""
	if shooter_group != &"":
		return shooter_group == ENEMY_GROUP
	if source.is_in_group(DEFENDER_GROUP):
		return false
	if source.is_in_group(ENEMY_GROUP):
		return true
	return accept_unowned_damage


func _lose_health(amount: float) -> void:
	if state != WallState.ACTIVE:
		return
	health = clampf(health - amount, 0.0, max_health)
	_update_health_bar()
	_update_damage_animations()
	if health <= 0.0:
		_destroy()


## Damage taken in percent of max_health (rounded to 1/1000 %, so 800 of 1000 health
## reads exactly 20 %).
func get_damage_percent() -> float:
	return snappedf((1.0 - health / maxf(max_health, 0.001)) * 100.0, 0.001)


func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar:
		health_bar.max_value = max_health
		health_bar.value = health


# --- Vehicles held up at the wall ----------------------------------------------------

func _physics_process(delta: float) -> void:
	if state != WallState.ACTIVE or blocked_vehicle_damage_per_second <= 0.0:
		return
	var blocked := _count_blocked_vehicles()
	if blocked == 0:
		_drain_tick = 0.0
		return
	_pending_drain += blocked_vehicle_damage_per_second * blocked * delta
	_drain_tick += delta
	if _drain_tick >= DRAIN_TICK:
		_drain_tick = 0.0
		var amount := _pending_drain
		_pending_drain = 0.0
		damaged.emit(amount, self)
		_lose_health(amount)


## Enemy vehicles whose path check (obstacle_cast) currently touches this wall.
func _count_blocked_vehicles() -> int:
	var count := 0
	for node in get_tree().get_nodes_in_group(VEHICLE_GROUP):
		if not node.is_in_group(ENEMY_GROUP) or (node.has_method("is_alive") and not node.is_alive()):
			continue
		var cast := node.get("obstacle_cast") as ShapeCast2D
		if cast == null or not cast.enabled:
			continue
		for i in cast.get_collision_count():
			if cast.get_collider(i) == self:
				count += 1
				break
	return count


# --- Damage animations -----------------------------------------------------------------

func _reset_animations() -> void:
	for player in [wall_animation_player, breaking_animation_player]:
		if player and player.has_animation(&"RESET"):
			player.play(&"RESET")
			player.advance(0.0)
			player.stop()


func _update_damage_animations() -> void:
	var damage := get_damage_percent()
	# Debris bursts: one per debris_step_percent crossed from debris_start_percent on.
	if damage >= debris_start_percent and not debris_animations.is_empty():
		var steps := floori((damage - debris_start_percent) / debris_step_percent) + 1
		if steps > _debris_steps_played:
			_debris_steps_played = steps
			_play_restart(breaking_animation_player, debris_animations.pick_random())
	# Wall stages: the highest newly crossed one.
	var reached := _stage_played
	for i in mini(stage_percents.size(), stage_animations.size()):
		if damage >= stage_percents[i]:
			reached = maxi(reached, i + 1)
	if reached > _stage_played:
		_stage_played = reached
		_play_restart(wall_animation_player, stage_animations[reached - 1])


func _play_restart(player: AnimationPlayer, animation: StringName) -> void:
	if player and player.has_animation(animation):
		player.stop()
		player.play(animation)


# --- Destruction -----------------------------------------------------------------------

## Out of play: no longer a defender or an obstacle; the collapse plays, the wreck
## darkens, fades and is removed.
func _destroy() -> void:
	if state == WallState.DESTROYED:
		return
	state = WallState.DESTROYED
	set_physics_process(false)
	remove_from_group(DEFENDER_GROUP)
	remove_from_group(GROUND_OBSTACLE_GROUP)
	set_deferred("monitorable", false)
	if hurtbox:
		hurtbox.set_deferred("disabled", true)
	if health_bar:
		health_bar.hide()
	# The full collapse, whatever stage it had reached.
	if stage_animations.size() > 0 and _stage_played < stage_animations.size():
		_stage_played = stage_animations.size()
		_play_restart(wall_animation_player, stage_animations[-1])
	_play_restart(breaking_animation_player, debris_animations.pick_random() if not debris_animations.is_empty() else &"")
	BattleAudio.play(destroyed_sound_effect, self, global_position)
	wall_destroyed.emit(self)
	var wreck := create_tween()
	if wall_sprite:
		wreck.tween_property(wall_sprite, "modulate", destroyed_tint, 0.25)
	wreck.tween_interval(destroyed_linger_time)
	wreck.tween_property(self, "modulate:a", 0.0, destroyed_fade_time)
	wreck.tween_callback(queue_free)
