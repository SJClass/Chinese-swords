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

signal sector_damaged(current_damage: float, max_damage: float)
signal sector_destroyed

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

## Damage taken so far (0 .. sector_max_damage).
var sector_damage: float = 0.0

var _destroyed := false
var _hit_projectiles := {}


func _ready() -> void:
	sector_damage = 0.0
	if targetable_by_enemies:
		add_to_group(DEFENDER_GROUP)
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
