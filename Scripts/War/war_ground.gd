extends TileMapLayer
## The battlefield ground. Spawns enemies as children of this node.
##
## Enemies of a mission come from WarScene's wave director (GameLevels.json), which
## places each one with spawn_wave_enemy(): same entry rule, rows and spacing as
## below. The random "spawn streams" further down are the old way of filling a
## level; they only run when auto_start_streams is on (testing/sandbox).
##
## Every enemy type is a "spawn stream" with the same mechanism: its own timer,
## a fresh random wait between its min and max interval before each spawn, and a
## count after which it stops. All types enter the same way: from off-screen, just left
## of the battlefield's left edge (fully hidden, then moving into view),
## a random Y (spawn_mode), facing spawn_facing_degrees.
##
## To add an enemy type: add its exports and one entry in _stream_config() and
## ENEMY_TYPES; the timers, counting, positioning and cleanup are shared.
##
## A stream may also give a "rate" (0..1, default 1): the chance that each scheduled
## spawn attempt really spawns. A skipped attempt doesn't count, so exactly `count`
## enemies still arrive in the end, just more spread out.

## How the random Y position is picked. X is always 0 (the left edge).
## TILE: snaps to the center of a random tile row.
## METRIC: any random pixel height inside the ground area.
enum SpawnMode { TILE, METRIC }

## Every enemy this ground adds. `planned` = counted in get_total_planned_enemy_count().
signal enemy_spawned(enemy: Node2D, planned: bool)

## Frees ground enemies that other units hold up for good (see unstick_mover.gd).
const UNSTICK_MOVER := preload("res://Scripts/War/unstick_mover.gd")
const PLAYER_SCENE := preload("res://scenes/Enemy/Soldier/Soldier.tscn")
const SOLDIER_WITH_ROCKET_SCENE := preload("res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn")
const TANK_INFANTRY_FIGHTING_VEHICLE_SCENE := preload("res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn")
const TANK_HEAVY_VEHICLE_SCENE := preload("res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn")

## Spawn stream ids, in start order.
const SOLDIER := &"soldier"
const SOLDIER_WITH_ROCKET := &"soldier_with_rocket"
const TANK_INFANTRY_FIGHTING_VEHICLE := &"tank_infantry_fighting_vehicle"
const TANK_HEAVY_VEHICLE := &"tank_heavy_vehicle"
const ENEMY_TYPES: Array[StringName] = [SOLDIER, SOLDIER_WITH_ROCKET, TANK_INFANTRY_FIGHTING_VEHICLE, TANK_HEAVY_VEHICLE]

## Start the old random spawn streams on load. Off: enemies come from the waves of
## the selected mission (GameLevels.json) only.
@export var auto_start_streams := false
@export var spawn_mode := SpawnMode.TILE
## Number of soldiers to spawn over time after the scene starts. 0 = keep spawning forever.
@export var initial_random_players := 20
## Random wait between spawns, in seconds.
@export var min_spawn_interval := 0.5
@export var max_spawn_interval := 2.5
## Direction new enemies face, in degrees (0 = up, 90 = right, 180 = down, 270 = left).
@export var spawn_facing_degrees := 90.0
## Aircraft (scenes whose root has is_air_unit = true, e.g. HelicopterGunship) are
## placed here instead of on the ground: WarScene's WarSky layer, in the sky level
## AIR_SKY_LEVELS gives their scene (WarSky itself for any other aircraft).
@export var war_sky: Node2D
## Area (in tile cells) enemies may spawn in. Leave empty to use the painted rows that
## are fully visible on screen (enemies march along their row, so a hidden row would
## hide them, unreachable, for the whole level).
@export var spawn_area_cells := Rect2i()
## Keep METRIC spawns at least this many pixels away from the top and bottom edges.
@export var spawn_margin := 32.0
## A new enemy never appears closer than this to another enemy (overlapping bodies
## shove each other off the battlefield). Occupied spots are skipped; if every try is
## occupied the spawn waits for its next interval.
@export_range(0.0, 256.0, 1.0, "suffix:px") var spawn_clearance := 72.0
## New enemies are added left of the battlefield, fully off-screen, and move into view:
## this many pixels are kept between their right-most visible pixel and the edge.
@export_range(0.0, 256.0, 1.0, "suffix:px") var entry_margin := 16.0

@export_category("Stuck Units")
## A ground enemy that wants to advance but hasn't moved for this long is held up by
## another enemy (or a wall it can't pass): it eases into a free tile next to it
## (UnstickMover). Vehicles wait half as long again before they move aside, so the
## lighter units give way first.
@export_range(0.5, 10.0, 0.1, "suffix:s") var unstick_after := 2.5
## Rows to either side a stuck unit may move to.
@export_range(1, 4, 1) var unstick_max_rows := 2
## Speed of the move aside (eased in and out, never a jump).
@export_range(10.0, 300.0, 1.0, "suffix:px/s") var unstick_speed := 70.0
## While every tile around it is taken, it waits and looks again this often.
@export_range(0.1, 3.0, 0.05, "suffix:s") var unstick_retry := 0.5

@export_category("Soldier With Rocket")
## Spawn rocket soldiers at all. Off = their timer never starts.
@export var soldier_with_rocket_spawn_enabled := true
@export var soldier_with_rocket_scene: PackedScene = SOLDIER_WITH_ROCKET_SCENE
## Exactly this many rocket soldiers are spawned for the level/wave.
@export_range(0, 1000, 1) var soldier_with_rocket_count := 50
## Same mechanism as the soldiers: a new random wait between these values is drawn
## before every rocket soldier. Defaults match the soldier interval.
@export_range(0.0, 120.0, 0.1, "suffix:s") var soldier_with_rocket_spawn_interval_min := 0.5
@export_range(0.0, 120.0, 0.1, "suffix:s") var soldier_with_rocket_spawn_interval_max := 2.5

@export_category("Tank Infantry Fighting Vehicle")
## Spawn vehicles at all. Off = the timer never starts.
@export var tank_spawn_enabled := true
@export var tank_infantry_fighting_vehicle_scene: PackedScene = TANK_INFANTRY_FIGHTING_VEHICLE_SCENE
## Exactly this many vehicles are spawned for the level/wave.
@export_range(0, 500, 1) var tank_infantry_fighting_vehicle_count := 50
## A new random wait between these values is drawn before every vehicle.
@export_range(0.0, 120.0, 0.1, "suffix:s") var tank_spawn_interval_min := 2.0
@export_range(0.0, 120.0, 0.1, "suffix:s") var tank_spawn_interval_max := 5.0

@export_category("Heavy Tank Spawning")
## Spawn heavy tanks at all. Off = the timer never starts.
@export var heavy_tank_spawn_enabled := true
@export var tank_heavy_vehicle_scene: PackedScene = TANK_HEAVY_VEHICLE_SCENE
## Exactly this many heavy tanks are spawned for the level/wave (never more).
@export_range(0, 500, 1) var heavy_tank_spawn_count := 1
## Chance (0..1) that each scheduled attempt spawns a heavy tank; a missed attempt
## just waits for the next random interval. 1 = every attempt spawns.
@export_range(0.0, 1.0, 0.01) var heavy_tank_spawn_rate := 1.0
## A new random wait between these values is drawn before every attempt.
@export_range(0.0, 300.0, 0.1, "suffix:s") var heavy_tank_spawn_min_interval := 2.0
@export_range(0.0, 300.0, 0.1, "suffix:s") var heavy_tank_spawn_max_interval := 6.0

## Per stream: {"timer": Timer, "spawned": int}.
var _streams := {}


func _ready() -> void:
	# Every ground enemy that comes onto this ground (spawned, landed, deployed) gets
	# an UnstickMover, which frees it when another unit holds it up for good.
	child_entered_tree.connect(func(child: Node) -> void:
		if child is CharacterBody2D and child.has_method("wants_to_advance"):
			UNSTICK_MOVER.attach.call_deferred(child))
	# Tyre / track / foot marks of moving enemies, on the ground under every unit.
	var marks: Node2D = preload("res://Scripts/War/ground_marks.gd").new()
	marks.name = "GroundMarks"
	add_child(marks)
	move_child(marks, 0)
	for type in ENEMY_TYPES:
		# Each stream owns a Timer child: freed with this node, so a pending spawn can
		# never fire into a scene that has been left or reloaded.
		var timer := Timer.new()
		timer.one_shot = true
		timer.timeout.connect(_on_stream_timeout.bind(type))
		add_child(timer)
		_streams[type] = {"timer": timer, "spawned": 0}
		if auto_start_streams and _stream_config(type).enabled:
			start_enemy_spawn(type)


## Settings of one enemy type, read fresh each time so Inspector/runtime changes apply.
## count: how many to spawn; unlimited_when_zero: count 0 means "forever" (soldiers).
func _stream_config(type: StringName) -> Dictionary:
	match type:
		SOLDIER:
			return {"scene": PLAYER_SCENE, "enabled": true, "count": initial_random_players,
				"unlimited_when_zero": true, "min": min_spawn_interval, "max": max_spawn_interval}
		SOLDIER_WITH_ROCKET:
			return {"scene": soldier_with_rocket_scene, "enabled": soldier_with_rocket_spawn_enabled,
				"count": soldier_with_rocket_count, "unlimited_when_zero": false,
				"min": soldier_with_rocket_spawn_interval_min, "max": soldier_with_rocket_spawn_interval_max}
		TANK_INFANTRY_FIGHTING_VEHICLE:
			return {"scene": tank_infantry_fighting_vehicle_scene, "enabled": tank_spawn_enabled,
				"count": tank_infantry_fighting_vehicle_count, "unlimited_when_zero": false,
				"min": tank_spawn_interval_min, "max": tank_spawn_interval_max}
		TANK_HEAVY_VEHICLE:
			return {"scene": tank_heavy_vehicle_scene, "enabled": heavy_tank_spawn_enabled,
				"count": heavy_tank_spawn_count, "unlimited_when_zero": false,
				"min": heavy_tank_spawn_min_interval, "max": heavy_tank_spawn_max_interval,
				"rate": heavy_tank_spawn_rate}
	return {"scene": null, "enabled": false, "count": 0, "unlimited_when_zero": false, "min": 0.0, "max": 0.0}


# --- Spawn streams (shared by every enemy type) ----------------------------

## (Re)starts a type's spawning from zero, e.g. for a new level/wave.
func start_enemy_spawn(type: StringName) -> void:
	var stream: Dictionary = _streams[type]
	stream.timer.stop()
	stream.spawned = 0
	_schedule_next(type)


## Stops a type's pending spawn (e.g. when a wave/level is reset).
func stop_enemy_spawn(type: StringName) -> void:
	_streams[type].timer.stop()


func stop_all_spawning() -> void:
	for type in ENEMY_TYPES:
		stop_enemy_spawn(type)


func get_spawned_count(type: StringName) -> int:
	return _streams[type].spawned


## How many enemies of `type` this level will spawn: its count if the stream is
## enabled, 0 if disabled, -1 if it spawns forever (no fixed total).
func get_planned_count(type: StringName) -> int:
	var config := _stream_config(type)
	if not config.enabled:
		return 0
	if config.unlimited_when_zero and config.count <= 0:
		return -1
	return config.count


## Enemies of every type still to be spawned (planned minus already spawned), or -1
## if a type spawns forever.
func get_pending_spawn_count() -> int:
	var pending := 0
	for type in ENEMY_TYPES:
		var planned := get_planned_count(type)
		if planned < 0:
			return -1
		pending += maxi(planned - get_spawned_count(type), 0)
	return pending


## Places one enemy of a wave at the shared entry (left of the field's edge, off-screen, on a
## random visible row, away from other enemies). Returns null when the entry is crowded; try again shortly.
func spawn_wave_enemy(scene: PackedScene) -> Node2D:
	if scene == null or not is_inside_tree():
		return null
	if war_sky and _is_air_scene(scene):
		return _spawn_air_enemy(scene)
	var spawn_position: Variant = _get_enemy_spawn_position()
	if spawn_position == null:
		return null
	return _spawn_enemy(scene, spawn_position, true)


var _air_scenes := {}
## Which child of war_sky each aircraft scene (file name without .tscn) is placed in.
const AIR_SKY_LEVELS := {
	"DroneWithGun": "SkyLevel_1", "HelicopterGunship": "SkyLevel_1",
	"DroneWithRockets": "SkyLevel_2", "HelicopterMissileLauncher": "SkyLevel_2",
	"JetFighter": "SkyLevel_3", "JetBomber": "SkyLevel_3", "StealthBomber": "SkyLevel_3",
	"A10JetBomber": "SkyLevel_3", "AirDropFlight": "SkyLevel_3",
	"HeavyLiftTiltrotor": "SkyLevel_3",
	"SuicideHeavyDrone": "SkyLevel_3",
	"SuicideLightDrone": "SkyLevel_3",
}
var _warned_sky_levels := {}
## Largest distance an enemy has been placed left of the battlefield (see _note_entry_depth).
var _max_entry_offset := 0.0


## Whether the scene's root is an aircraft (checked once per scene).
func _is_air_scene(scene: PackedScene) -> bool:
	if not _air_scenes.has(scene.resource_path):
		var probe := scene.instantiate()
		_air_scenes[scene.resource_path] = probe.get("is_air_unit") == true
		probe.free()
	return _air_scenes[scene.resource_path]


## The sky level `scene`'s aircraft go in (see AIR_SKY_LEVELS); war_sky itself when the
## scene isn't listed or the level node is missing (warned once).
func _sky_parent_for(scene: PackedScene) -> Node:
	var scene_name := scene.resource_path.get_file().get_basename()
	var level: String = AIR_SKY_LEVELS.get(scene_name, "")
	var parent := war_sky.get_node_or_null(level) if level != "" else null
	if parent == null and not _warned_sky_levels.has(scene_name):
		_warned_sky_levels[scene_name] = true
		push_warning("WarGround: no sky level for %s (%s); placed in %s." % [scene_name, level if level != "" else "not listed", war_sky.name])
	return parent if parent else war_sky


## An aircraft enters its sky level in WarSky just outside the battlefield's entry edge (off-screen), at a random height,
## facing the same way as ground enemies. Reported like any other wave enemy.
func _spawn_air_enemy(scene: PackedScene) -> Node2D:
	var field := get_battlefield_rect()
	var margin := minf(96.0, field.size.y * 0.25)
	var enemy: Node2D = scene.instantiate()
	enemy.rotation_degrees = spawn_facing_degrees
	_sky_parent_for(scene).add_child(enemy)
	enemy.global_position = Vector2(_entry_edge_global_x() - _entry_offset(enemy), randf_range(field.position.y + margin, field.end.y - margin))
	_note_entry_depth(enemy)
	enemy_spawned.emit(enemy, true)
	return enemy


## Sum of every enemy type's planned count, or -1 if any type spawns forever.
func get_total_planned_enemy_count() -> int:
	var total := 0
	for type in ENEMY_TYPES:
		var planned := get_planned_count(type)
		if planned < 0:
			return -1
		total += planned
	return total


func _is_stream_done(type: StringName) -> bool:
	var config := _stream_config(type)
	if config.unlimited_when_zero and config.count <= 0:
		return false
	return _streams[type].spawned >= config.count


## Draws a fresh random interval before the next spawn, until the count is reached.
func _schedule_next(type: StringName) -> void:
	if _is_stream_done(type):
		return
	var config := _stream_config(type)
	var interval := randf_range(config["min"], maxf(config["min"], config["max"]))
	_streams[type].timer.start(maxf(interval, 0.001))


func _on_stream_timeout(type: StringName) -> void:
	if randf() < float(_stream_config(type).get("rate", 1.0)):
		_spawn_random(type)
	_schedule_next(type)


## One enemy of `type` at the shared entry position. Checks the ground is still in
## the tree and the count isn't reached.
func _spawn_random(type: StringName) -> Node2D:
	var config := _stream_config(type)
	if not is_inside_tree() or config.scene == null or _is_stream_done(type):
		return null
	var spawn_position: Variant = _get_enemy_spawn_position()
	if spawn_position == null:
		return null
	# Counted as spawned before it is announced, so listeners never see it as both
	# active and still pending.
	_streams[type].spawned += 1
	return _spawn_enemy(config.scene, spawn_position, true)


# --- Soldiers --------------------------------------------------------------

## Adds a soldier at x = 0 and a random Y on this tile map, using [member spawn_mode].
func add_player_randomly() -> Node2D:
	var spawn_position: Variant = _get_enemy_spawn_position()
	if spawn_position == null:
		return null
	return add_player_at_position(spawn_position)


## Adds a soldier centered on the given tile cell (tile map coordinates).
func add_player_at_cell(cell: Vector2i) -> Node2D:
	return add_player_at_position(map_to_local(cell))


## Adds a soldier at the given pixel position, local to this tile map (metric coordinates).
func add_player_at_position(local_position: Vector2) -> Node2D:
	return _spawn_enemy(PLAYER_SCENE, local_position)


# --- Soldiers With Rocket --------------------------------------------------

## (Re)starts the rocket-soldier wave: `count` of them (-1 = soldier_with_rocket_count).
func start_soldier_with_rocket_spawn(count := -1) -> void:
	if count >= 0:
		soldier_with_rocket_count = count
	start_enemy_spawn(SOLDIER_WITH_ROCKET)


func stop_soldier_with_rocket_spawn() -> void:
	stop_enemy_spawn(SOLDIER_WITH_ROCKET)


## Adds a rocket soldier at the shared entry position.
func _spawn_soldier_with_rocket() -> Node2D:
	return _spawn_random(SOLDIER_WITH_ROCKET)


# --- Tank Infantry Fighting Vehicles ---------------------------------------

## (Re)starts the vehicle wave: `count` vehicles (-1 = tank_infantry_fighting_vehicle_count),
## each after its own random wait. Call again with a new count for another level/wave.
func start_tank_infantry_fighting_vehicle_spawn(count := -1) -> void:
	if count >= 0:
		tank_infantry_fighting_vehicle_count = count
	start_enemy_spawn(TANK_INFANTRY_FIGHTING_VEHICLE)


## Stops any pending vehicle spawn (e.g. when a wave/level is reset).
func stop_tank_infantry_fighting_vehicle_spawn() -> void:
	stop_enemy_spawn(TANK_INFANTRY_FIGHTING_VEHICLE)


# --- Heavy Tanks -------------------------------------------------------------

## (Re)starts the heavy-tank wave: `count` tanks (-1 = heavy_tank_spawn_count), each
## after its own random wait. Restarting replaces the pending timer, never adds one.
func start_heavy_tank_spawn(count := -1) -> void:
	if count >= 0:
		heavy_tank_spawn_count = count
	start_enemy_spawn(TANK_HEAVY_VEHICLE)


func stop_heavy_tank_spawn() -> void:
	stop_enemy_spawn(TANK_HEAVY_VEHICLE)


# --- Shared spawning -------------------------------------------------------

## Entry point for every enemy type: the spawn area's left edge (the enemy itself is
## then moved off-screen to the left of it, see _spawn_enemy) and a random Y, using
## [member spawn_mode], away from other enemies. Returns null when there is no area
## to spawn in or every tried spot is occupied (the caller tries again later).
func _get_enemy_spawn_position() -> Variant:
	var area := _get_spawn_area()
	if area.size.x <= 0 or area.size.y <= 0:
		push_warning("WarGround: no spawn area; paint tiles or set spawn_area_cells.")
		return null

	for attempt in 8:
		var y: float
		match spawn_mode:
			SpawnMode.METRIC:
				y = _random_y_in(area)
			_:
				var row := randi_range(area.position.y, area.end.y - 1)
				y = map_to_local(Vector2i(area.position.x, row)).y
		var point := Vector2(_entry_edge_x(area), y)
		if _is_spawn_point_clear(point):
			return point
	return null


## A new enemy is placed fully left of `local_point` (the entry edge, see _spawn_enemy),
## in its row. The spot is clear when every ground enemy whose body reaches into that
## row has driven at least spawn_clearance past the entry edge (and none is waiting
## further left to come in), so a new one never appears on, or right behind, another.
func _is_spawn_point_clear(local_point: Vector2) -> bool:
	var half_row := (float(tile_set.tile_size.y) if tile_set else 64.0) * 0.45
	for child in get_children():
		if not (child is Node2D and child.is_in_group(&"player")) or child.is_queued_for_deletion():
			continue
		var span := _unit_span(child)
		if span.end.y < local_point.y - half_row or span.position.y > local_point.y + half_row:
			continue  # another row
		if span.position.x < local_point.x + spawn_clearance:
			return false
	return true


## `unit`'s visible extent in this ground's coordinates (its body when it has no sprites).
func _unit_span(unit: Node2D) -> Rect2:
	var bounds := WeaponVisuals.get_visual_bounds(unit, true)
	if not bounds.has_area():
		bounds = Rect2(-24.0, -24.0, 48.0, 48.0)
	return Rect2(unit.position + bounds.position, bounds.size)


## Whether `unit` may re-enter the battlefield at `global_point` (it wraps round from
## the far side): nothing in its row overlaps where it would be, spawn_clearance kept
## either side. Units hold at the far edge until it is.
func is_wrap_entry_clear(unit: Node2D, global_point: Vector2) -> bool:
	var local_point := to_local(global_point)
	var own := _unit_span(unit)
	var size := own.size
	var span := Rect2(local_point + (own.position - unit.position), size).grow_individual(spawn_clearance, 0.0, spawn_clearance, 0.0)
	for child in get_children():
		if child == unit or not (child is Node2D and child.is_in_group(&"player")) or child.is_queued_for_deletion():
			continue
		if span.intersects(_unit_span(child)):
			return false
	return true


## The centre of the nearest free tile to `global_point` (itself first, then rings of
## tiles around it, up to `max_rings`) on the battlefield, clear of ground units and
## defenders by `clearance`; null when there is none. Used where a unit lands.
func find_free_spot_near(global_point: Vector2, clearance := 40.0, max_rings := 3) -> Variant:
	var field := get_battlefield_rect()
	var tile := Vector2(tile_set.tile_size) * global_scale.abs() if tile_set else Vector2(64, 64)
	var cell := local_to_map(to_local(global_point))
	for ring in range(0, max_rings + 1):
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var spot := to_global(map_to_local(cell + Vector2i(dx, dy)))
				if field.has_area() and not field.grow(-tile.y * 0.25).has_point(spot):
					continue
				if _is_spot_free(spot, clearance):
					return spot
	return null


func _is_spot_free(global_point: Vector2, clearance: float) -> bool:
	var circle := CircleShape2D.new()
	circle.radius = clearance
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, global_point)
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	query.collide_with_bodies = true
	for hit in get_world_2d().direct_space_state.intersect_shape(query, 8):
		var collider := hit.collider as CollisionObject2D
		if collider and collider.collision_layer & (1 | 2) != 0:
			return false
	return true


## The battlefield enemies may occupy, in global coordinates: the painted area
## trimmed to the rows that are on screen. Enemies wrap along their direction of
## travel and are kept inside it across it.
func get_battlefield_rect() -> Rect2:
	if battlefield_override.has_area():
		return global_transform * battlefield_override
	var cells := _visible_rows(get_used_rect())
	var tile_size := Vector2(tile_set.tile_size) if tile_set else Vector2(64, 64)
	return global_transform * Rect2(Vector2(cells.position) * tile_size, Vector2(cells.size) * tile_size)


## Instances `scene` as a child of this ground at `local_position`, facing the
## battlefield's travel direction. `planned` = part of a spawn stream's count (and
## so already in the level's planned total); extra enemies added by hand are not.
func _spawn_enemy(scene: PackedScene, local_position: Vector2, planned := false) -> Node2D:
	var enemy: Node2D = scene.instantiate()
	enemy.rotation_degrees = spawn_facing_degrees
	# Fully left of the entry edge, so it drives into view instead of popping in.
	enemy.position = local_position - Vector2(_entry_offset(enemy), 0.0)
	add_child(enemy)
	_note_entry_depth(enemy)
	enemy_spawned.emit(enemy, planned)
	return enemy


## Local X of the entry edge: the left side of the spawn area's first column, or the
## left edge of the visible screen when that is further left (the area beside the field
## can be on screen, e.g. ground tiles around it).
func _entry_edge_x(area: Rect2i) -> float:
	var tile_w := float(tile_set.tile_size.x) if tile_set else 64.0
	var field_left := area.position.x * tile_w
	if not is_inside_tree():
		return field_left
	var viewport_to_local := get_global_transform_with_canvas().affine_inverse()
	var screen_left: float = (viewport_to_local * get_viewport().get_visible_rect()).position.x
	return minf(field_left, screen_left)


## Global X of the entry edge (see _entry_edge_x), for enemies placed in WarSky.
func _entry_edge_global_x() -> float:
	return to_global(Vector2(_entry_edge_x(_get_spawn_area()), 0.0)).x


## How far left of the entry edge `enemy` (already rotated to its travel direction)
## must start to be completely off-screen: its right-most visible pixel + entry_margin.
func _entry_offset(enemy: Node2D) -> float:
	var bounds := WeaponVisuals.get_visual_bounds(enemy, true)
	return (maxf(bounds.end.x, 0.0) if bounds.has_area() else 48.0) + entry_margin


## Remembers how far left of the battlefield a new enemy starts.
func _note_entry_depth(enemy: Node2D) -> void:
	_max_entry_offset = maxf(_max_entry_offset, get_battlefield_rect().position.x - enemy.global_position.x)


## The furthest an enemy has started left of the battlefield (px); enemies there are
## still entering, not lost.
func get_entry_depth() -> float:
	return _max_entry_offset


func _get_spawn_area() -> Rect2i:
	if spawn_area_cells.has_area():
		return spawn_area_cells
	return _visible_rows(get_used_rect())


## Staged scenes (teaser, trailer) move and zoom their own camera, so "the rows on
## screen" changes from shot to shot: they turn the trimming off and use the whole
## painted battlefield.
var trim_battlefield_to_screen := true
## A staged scene can fight over a larger area than the painted field (the promo's
## wide-open battlefield): a rect here (local to this ground) replaces the battlefield.
## Empty (the default) = the painted field, as in the game.
var battlefield_override := Rect2()


## `area` trimmed to the rows that are playable: completely on screen and, in the game,
## with their centre inside the play area between the menus (_play_area_local). The
## painted ground can be taller than that (e.g. a row continued under the top menu),
## and enemies keep to their spawn row, so a hidden row must never be used.
func _visible_rows(area: Rect2i) -> Rect2i:
	if not trim_battlefield_to_screen or not is_inside_tree() or tile_set == null:
		return area
	var viewport_to_local := get_global_transform_with_canvas().affine_inverse()
	var visible_area: Rect2 = viewport_to_local * get_viewport().get_visible_rect()
	var tile_h := float(tile_set.tile_size.y)
	var first := maxi(area.position.y, ceili(visible_area.position.y / tile_h - 0.001))
	var last := mini(area.end.y, floori(visible_area.end.y / tile_h + 0.001))  # exclusive
	# The game's menus cover part of the screen: only rows whose centre lies inside the
	# play area between them (WarScene's container) count. Ground painted under the menus
	# (for looks) is never part of the battlefield, wherever the layout puts WarScene.
	var play_area := _play_area_local()
	if play_area.has_area():
		first = maxi(first, ceili(play_area.position.y / tile_h - 0.5 - 0.001))
		last = mini(last, floori(play_area.end.y / tile_h - 0.5 + 0.001) + 1)
	if last <= first:
		return area  # nothing fully visible: don't block spawning
	return Rect2i(area.position.x, first, area.size.x, last - first)


## The play area between the game's menus, local to this ground: the rect of the Control
## that holds WarScene (game.tscn's field container). Empty when WarScene isn't inside a
## Control (e.g. the teaser), which then goes by the screen alone.
func _play_area_local() -> Rect2:
	# WarScene in its own CanvasLayer knows its play area; otherwise it's the Control
	# that holds WarScene.
	var scene := get_parent()
	var holder: Control = scene.get("play_area") as Control if scene and "play_area" in scene else null
	if holder == null:
		holder = scene.get_parent() as Control if scene else null
	if holder == null or not holder.is_inside_tree():
		return Rect2()
	var rect := holder.get_global_rect()
	# The holder is in screen (viewport) coordinates; this ground may be on a scaled layer.
	var to_local := get_global_transform_with_canvas().affine_inverse()
	return Rect2(to_local * rect.position, to_local.basis_xform(rect.size))


func _random_y_in(area: Rect2i) -> float:
	var tile_h := float(tile_set.tile_size.y)
	var top := area.position.y * tile_h
	var bottom := area.end.y * tile_h
	var margin := minf(spawn_margin, (bottom - top) * 0.5)
	return randf_range(top + margin, bottom - margin)
