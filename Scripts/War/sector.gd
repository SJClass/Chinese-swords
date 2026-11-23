extends Area2D
## The protected sector/base (Area2D_sector). Accumulates the damage enemy
## projectiles deal to it; its ProgressBar shows that damage (0% = untouched,
## 100% = destroyed). At sector_max_damage it reports sector_destroyed so the level
## (WarScene) can end the game in defeat.
##
## Only enemy fire counts: a projectile says who fired it through `shooter_group`
## (enemies are the "player" group), and each projectile is counted once. Defender
## bullets and rockets can't reach it (they don't collide with the defender layer)
## and are ignored even if they did.
##
## Hit side: every enemy hit is classed as on the upper or the lower half of the sector
## (the hit point against the vertical middle of its CollisionShape2D) and reported by
## sector_hit.
##
## Damage stages: each hit plays the buildings' animations of the DAMAGE_STAGES rows for
## its half (upper / lower) whose threshold the damage taken (in percent of
## sector_max_damage) has reached. A building never steps back to a lighter stage (a later
## hit on the other half can only push it further), each explosion plays once, and the
## wall fires (Sprite2D_fire_on_wall_top / _bottom, hidden at the start) show once their
## Fire_Active is played.

signal sector_damaged(current_damage: float, max_damage: float)
signal sector_destroyed
## An enemy hit landed at `point` (global), on the upper half when `upper` is true.
signal sector_hit(point: Vector2, upper: bool)
## A building's AnimationPlayer `player_name` moved to a heavier damage stage `rank`
## (1..3; the wall fires report 1). SectorFx follows it (smoke, sparks).
signal stage_changed(player_name: String, rank: int)
## The explosion player `player_name` played, its explosion sprite at `at` (global).
signal building_exploded(player_name: String, at: Vector2)

## Enemies (soldiers, vehicles, rocket soldiers) are in this group.
const ENEMY_GROUP := &"player"
## Defenders are in this group; enemies look for targets in it.
const DEFENDER_GROUP := &"defender"

## Damage the sector can take before it is destroyed.
@export var sector_max_damage: float = 100.0
## Shows the damage taken, in percent (fills up as the sector is hit).
@export var health_bar: ProgressBar
## Let enemies aim at the sector like at a defender (so they actually attack it).
## Off = it only takes damage from enemy shots that happen to hit it.
@export var targetable_by_enemies := true
## Played on every enemy hit (not on the final, destroying hit).
@export var hit_sound_effect: SoundEffect
## Played once when the sector reaches 100% damage.
@export var destroyed_sound_effect: SoundEffect

@export_group("Damage visuals")
## Shown when their fire animation starts (found by name when left empty).
@export var fire_on_wall_top: CanvasItem
@export var fire_on_wall_bottom: CanvasItem

## Per half: [damage % reached, {AnimationPlayer name: animation}], lightest first.
const DAMAGE_STAGES := {
	"upper": [
		[10, {"AnimationPlayer_fire": "Fire_Active"}],
		[25, {"AnimationPlayer_fuel": "fuel_fire_stage_1"}],
		[35, {"AnimationPlayer_fuel": "fuel_fire_stage_2", "AnimationPlayer_radar": "Radar_fire_stage_1"}],
		[45, {"AnimationPlayer_fuel": "fuel_fire_stage_2", "AnimationPlayer_radar": "Radar_fire_stage_1",
			"AnimationPlayer_barreck": "Barreck_fire_stage_1"}],
		[50, {"AnimationPlayer_fuel": "fuel_fire_stage_3", "AnimationPlayer_radar": "Radar_fire_stage_2",
			"AnimationPlayer_barreck": "Barreck_fire_stage_1", "AnimationPlayer_antenna": "Antenna_fire_stage_1"}],
		[60, {"AnimationPlayer_fuel": "fuel_fire_stage_3", "AnimationPlayer_radar": "Radar_fire_stage_3",
			"AnimationPlayer_radar_explosion": "Radar_Explosion", "AnimationPlayer_barreck": "Barreck_fire_stage_2",
			"AnimationPlayer_antenna": "Antenna_fire_stage_2", "AnimationPlayer_radar_2": "Radar_fire_stage_1",
			"AnimationPlayer_fire_2": "Fire_Active"}],
		[70, {"AnimationPlayer_fuel": "fuel_fire_stage_3", "AnimationPlayer_radar": "Radar_fire_stage_3",
			"AnimationPlayer_barreck": "Barreck_fire_stage_2", "AnimationPlayer_antenna": "Antenna_fire_stage_3",
			"AnimationPlayer_Antinna_explosion": "Antinna_explosion", "AnimationPlayer_radar_2": "Radar_fire_stage_2",
			"AnimationPlayer_fire_2": "Fire_Active"}],
		[80, {"AnimationPlayer_fuel": "fuel_fire_stage_3", "AnimationPlayer_radar": "Radar_fire_stage_3",
			"AnimationPlayer_barreck": "Barreck_fire_stage_2", "AnimationPlayer_antenna": "Antenna_fire_stage_3",
			"AnimationPlayer_radar_2": "Radar_fire_stage_3", "AnimationPlayer_Radar_2_explosion": "Radar_2_explosion",
			"AnimationPlayer_fire_2": "Fire_Active"}],
		[90, {"AnimationPlayer_fuel": "fuel_fire_stage_3", "AnimationPlayer_radar": "Radar_fire_stage_3",
			"AnimationPlayer_barreck": "Barreck_fire_stage_3", "AnimationPlayer_barreck_explosion": "Barreck_explosion",
			"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_radar_2": "Radar_fire_stage_3",
			"AnimationPlayer_fire_2": "Fire_Active"}],
	],
	"lower": [
		[10, {"AnimationPlayer_fire_2": "Fire_Active"}],
		[25, {"AnimationPlayer_antenna": "Antenna_fire_stage_1"}],
		[35, {"AnimationPlayer_antenna": "Antenna_fire_stage_2", "AnimationPlayer_radar_2": "Radar_fire_stage_1"}],
		[45, {"AnimationPlayer_antenna": "Antenna_fire_stage_2", "AnimationPlayer_radar_2": "Radar_fire_stage_1",
			"AnimationPlayer_barreck": "Barreck_fire_stage_1"}],
		[50, {"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_Antinna_explosion": "Antinna_explosion",
			"AnimationPlayer_radar_2": "Radar_fire_stage_2", "AnimationPlayer_barreck": "Barreck_fire_stage_1",
			"AnimationPlayer_radar": "Radar_fire_stage_1"}],
		[60, {"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_radar_2": "Radar_fire_stage_2",
			"AnimationPlayer_barreck": "Barreck_fire_stage_2", "AnimationPlayer_radar": "Radar_fire_stage_2",
			"AnimationPlayer_fuel": "fuel_fire_stage_1", "AnimationPlayer_fire": "Fire_Active"}],
		[70, {"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_radar_2": "Radar_fire_stage_3",
			"AnimationPlayer_Radar_2_explosion": "Radar_2_explosion", "AnimationPlayer_barreck": "Barreck_fire_stage_2",
			"AnimationPlayer_radar": "Radar_fire_stage_2", "AnimationPlayer_fuel": "fuel_fire_stage_2",
			"AnimationPlayer_fire": "Fire_Active"}],
		[80, {"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_radar_2": "Radar_fire_stage_3",
			"AnimationPlayer_barreck": "Barreck_fire_stage_2", "AnimationPlayer_radar": "Radar_fire_stage_3",
			"AnimationPlayer_radar_explosion": "Radar_Explosion", "AnimationPlayer_fuel": "fuel_fire_stage_3",
			"AnimationPlayer_fire": "Fire_Active"}],
		[90, {"AnimationPlayer_antenna": "Antenna_fire_stage_3", "AnimationPlayer_radar_2": "Radar_fire_stage_3",
			"AnimationPlayer_barreck": "Barreck_fire_stage_3", "AnimationPlayer_barreck_explosion": "Barreck_explosion",
			"AnimationPlayer_radar": "Radar_fire_stage_3", "AnimationPlayer_fuel": "fuel_fire_stage_3",
			"AnimationPlayer_fire": "Fire_Active"}],
	],
}

## Damage taken so far (0 .. sector_max_damage).
var sector_damage: float = 0.0

var _destroyed := false
var _hit_projectiles := {}
## Damage stages: the stage each building player shows (see _stage_rank), the explosion
## players that have played, and the players found by name.
var _stage_ranks := {}
var _explosions_played := {}
var _stage_players := {}


func _ready() -> void:
	sector_damage = 0.0
	if targetable_by_enemies:
		add_to_group(DEFENDER_GROUP)
	if fire_on_wall_top == null:
		fire_on_wall_top = find_child("Sprite2D_fire_on_wall_top", true, false) as CanvasItem
	if fire_on_wall_bottom == null:
		fire_on_wall_bottom = find_child("Sprite2D_fire_on_wall_bottom", true, false) as CanvasItem
	for fire in [fire_on_wall_top, fire_on_wall_bottom]:
		if fire:
			fire.visible = false
	_stage_ranks.clear()
	_explosions_played.clear()
	_stage_players.clear()
	_update_damage_bar()


func is_alive() -> bool:
	return not _destroyed


## Projectiles call this when they hit the sector.
func take_damage(amount: float, source: Node = null) -> void:
	if _destroyed or amount <= 0.0:
		return
	if not _is_valid_damage_source(source):
		return
	# Each projectile only ever counts once, however long it overlaps the sector.
	if source:
		var id := source.get_instance_id()
		if _hit_projectiles.has(id):
			return
		_hit_projectiles[id] = true

	sector_damage = minf(sector_damage + amount, sector_max_damage)
	_update_damage_bar()
	sector_damaged.emit(sector_damage, sector_max_damage)
	var point: Vector2 = source.global_position if source is Node2D else global_position
	var upper := is_upper_half(point)
	sector_hit.emit(point, upper)
	_play_damage_stage(upper)
	if sector_damage >= sector_max_damage:
		sector_damage = sector_max_damage
		_update_damage_bar()
		_on_sector_destroyed()
	else:
		BattleAudio.play(hit_sound_effect, self, get_aim_point_for(source.global_position) if source is Node2D else global_position)


## Enemy projectiles only: identified by the group that fired them (or, for a
## source without that information, by the source's own group).
func _is_valid_damage_source(source: Node) -> bool:
	if source == null or not is_instance_valid(source):
		return false
	var shooter_group: StringName = source.get("shooter_group") if "shooter_group" in source else &""
	if shooter_group != &"":
		return shooter_group == ENEMY_GROUP
	return source.is_in_group(ENEMY_GROUP)


## Whether `point` (global) is on the upper half of the sector: above the vertical
## middle of its collision area (its own position when it has no shape).
func is_upper_half(point: Vector2) -> bool:
	var shape_node := get_node_or_null("CollisionShape2D") as Node2D
	var middle := shape_node.global_position.y if shape_node else global_position.y
	return point.y < middle


## Plays the damage stage a hit on the upper / lower half has reached: the rows of
## DAMAGE_STAGES for that half whose threshold the damage taken has reached, lightest
## first. Buildings end on the highest row's stage; a big hit that jumps past a row still
## sets off that row's wall fire / explosion.
func _play_damage_stage(upper: bool) -> void:
	var percent := get_damage_percent()
	for row: Array in DAMAGE_STAGES["upper" if upper else "lower"]:
		if percent < row[0]:
			break
		for player_name: String in row[1]:
			_play_stage_animation(player_name, row[1][player_name])


## Plays `animation` on the player named `player_name`: an explosion only once, any other
## stage only when it is heavier than what the player shows (never back to a lighter one).
func _play_stage_animation(player_name: String, animation: String) -> void:
	var player := _get_stage_player(player_name)
	if player == null:
		return
	if not player.has_animation(animation):
		push_warning("Sector: %s has no animation \"%s\"." % [player_name, animation])
		return
	if player_name.containsn("explosion"):
		if _explosions_played.has(player_name):
			return
		_explosions_played[player_name] = true
		player.play(animation)
		var blast := player.get_parent().get_node_or_null(^"Sprite2D") as Node2D
		building_exploded.emit(player_name, blast.global_position if blast else (player.get_parent() as Node2D).global_position)
		return
	var rank := _stage_rank(animation)
	if rank <= _stage_ranks.get(player_name, 0):
		return
	_stage_ranks[player_name] = rank
	player.play(animation)
	stage_changed.emit(player_name, rank)
	# The wall fires are hidden until their fire starts.
	var fire := player.get_parent() as CanvasItem
	if fire and (fire == fire_on_wall_top or fire == fire_on_wall_bottom):
		fire.visible = true


## How heavy a stage animation is: *_fire_stage_N = N, Fire_Active = 1 (idle/active = 0).
static func _stage_rank(animation: String) -> int:
	var at := animation.findn("stage_")
	if at >= 0:
		return animation.substr(at + 6).to_int()
	return 1 if animation.containsn("fire") else 0


func _get_stage_player(player_name: String) -> AnimationPlayer:
	if not _stage_players.has(player_name):
		var player := find_child(player_name, true, false) as AnimationPlayer
		if player == null:
			push_warning("Sector: no AnimationPlayer named %s." % player_name)
		_stage_players[player_name] = player
	return _stage_players[player_name]


## Where an enemy at `from` should aim: the nearest point of the sector's area (just
## inside its edge), so shots go straight at the long strip instead of its corner.
func get_aim_point_for(from: Vector2) -> Vector2:
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	var rect := shape_node.shape as RectangleShape2D if shape_node else null
	if rect == null:
		return global_position
	var half := rect.size * 0.5 * shape_node.global_scale.abs()
	var center := shape_node.global_position
	var inset := Vector2(minf(8.0, half.x), minf(8.0, half.y))
	return Vector2(
		clampf(from.x, center.x - half.x + inset.x, center.x + half.x - inset.x),
		clampf(from.y, center.y - half.y + inset.y, center.y + half.y - inset.y))


## Sets the damage the sector can take (the mission's SectorMaxDamage from
## GameLevels.json, applied by WarScene). Values <= 0 are ignored (the exported default
## stays). Damage already taken is kept, capped at the new maximum.
func set_max_damage(value: float) -> void:
	if value <= 0.0:
		return
	sector_max_damage = value
	sector_damage = minf(sector_damage, sector_max_damage)
	_update_damage_bar()
	sector_damaged.emit(sector_damage, sector_max_damage)


## Damage taken in percent: 0 = untouched, 100 = destroyed.
func get_damage_percent() -> float:
	return sector_damage / sector_max_damage * 100.0 if sector_max_damage > 0.0 else 100.0


## What's left, in percent (100 - damage).
func get_health_percent() -> float:
	return 100.0 - get_damage_percent()


func _update_damage_bar() -> void:
	if health_bar:
		health_bar.max_value = 100.0
		health_bar.value = get_damage_percent()


func _on_sector_destroyed() -> void:
	if _destroyed:
		return
	_destroyed = true
	# No longer a target, and nothing more can hit it.
	remove_from_group(DEFENDER_GROUP)
	set_deferred("monitorable", false)
	_hit_projectiles.clear()
	BattleAudio.play(destroyed_sound_effect, self, get_aim_point_for(get_viewport_rect().get_center()))
	sector_destroyed.emit()
