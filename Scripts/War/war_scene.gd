extends Node2D
## Level state for the battlefield: the enemies still alive, the enemies still to
## spawn, the protected sector's fate, and the final result.
##
## The enemies actually alive in WarGround are the only authority. Nothing counts
## up or down: every check scans WarGround (recursively) for living enemy-group
## nodes, and the counts below are just the latest results of that scan.
##
##   planned_enemy_count        the level's spawn plan (+ enemies placed in the scene)
##   pending_enemy_spawn_count  planned but not yet spawned (from WarGround's streams)
##   active_enemy_count         alive in WarGround right now (dying ones excluded)
##
## Two ways the level ends; whichever comes first decides it (write-once):
##   Victory: no live enemy in WarGround and nothing left to spawn.
##   Defeat:  enemy fire takes the sector (Area2D_sector) to zero.
## evaluate_game_end() is the only place the result is decided. It runs on every
## spawn, enemy death and enemy removal, and every VALIDATION_INTERVAL seconds as a
## safety net for anything that slipped past those signals.

enum GameResult { NONE, VICTORY, DEFEAT }

## A destroyed enemy added `amount` to the defender budget; `at` is where it died (global).
signal enemy_reward(amount: float, at: Vector2)
## Remaining work changed: `remaining` = live enemies + enemies still to spawn.
signal enemy_count_changed(remaining: int, total: int)
## Total_destroyed_enemy_health changed (an enemy was destroyed, or a defender was
## claimed / refunded from the weapon menu).
signal destroyed_enemy_health_changed(total: float)
## The level is over. Emitted once. `won` = game_winning.
signal game_finished(won: bool)
## The player sent the next wave early and was paid `amount` Supply for it.
signal early_wave_bonus(amount: float)
## A ground enemy got past the defences (walked off the far edge): it is removed,
## pays nothing and did `damage` to the HQ.
signal enemy_escaped(enemy: Node, damage: float)

const ENEMY_GROUP := &"player"
## Safety-net scan interval (seconds). Events check immediately as well.
const VALIDATION_INTERVAL := 0.3
## A live enemy this far outside the battlefield is lost (no defender can reach it):
## it is reported and put back on the battlefield.
const OUT_OF_BOUNDS_TOLERANCE := 96.0

@export var war_ground: Node
## The air layer above WarGround (aircraft such as HelicopterGunship). Its enemies
## count exactly like the ground ones.
@export var war_sky: Node
## The protected sector; when it's destroyed the level is lost.
@export var sector: Node
## Print spawns, deaths, scans and the result decision (and a full enemy listing
## whenever something is off).
@export var debug_enemy_count := false

var planned_enemy_count: int = 0
var pending_enemy_spawn_count: int = 0
## Cached result of the last WarGround scan.
var active_enemy_count: int = 0
## active + pending: what still has to be destroyed.
var remaining_enemy_count: int = 0
## Same as planned_enemy_count, plus enemies added outside the plan (kept for the HUD).
var total_enemy_count: int = 0
var game_result := GameResult.NONE
## True only if the level was won.
var game_winning: bool = false
## Set once a result is decided; nothing changes the result after.
var game_over: bool = false
## False when a type spawns forever (no fixed total): the level can't be won then.
var victory_possible := true
## Defender budget for this game session: the maximum health of every enemy
## destroyed so far, minus the health cost of the defenders claimed from the weapon
## menu. Runtime only (never saved); set to the sub-level's StartingBudget
## (GameLevels.json; default_starting_budget when missing) plus its bonus (when it
## has one) at the start of every
## sublevel (start_level; a restart reloads the scene). Never negative. The weapon menu
## (WeaponPlacementManager) reads it through the methods under "Defender budget".
var Total_destroyed_enemy_health := 0.0
## Budget a sub-level starts with when GameLevels.json gives it no StartingBudget.
@export_range(0.0, 100000.0, 1.0) var default_starting_budget := 300.0
## The budget the current sub-level started with: its StartingBudget (else the
## default) plus its bonus.
var starting_budget := 0.0
## The HQ's damage limit before the difficulty mode (the mission's SectorMaxDamage, or
## the sector's default): what the early-send bonus is a share of.
var base_sector_max_damage := 0.0
## The most Supply one early send can pay, as a share of the sector's max damage (the
## mission's SectorMaxDamage). The bonus is paid per second skipped: skipping
## early_wave_bonus_full_seconds or more pays all of it, fewer seconds pay in
## proportion (see send_next_wave_now).
@export_range(0.0, 1.0, 0.01) var early_wave_bonus_share := 0.10
## Seconds of countdown that must be skipped for the full bonus (the deployment phase
## is this long, so starting wave 1 at once pays all of it; an 8 s gap pays 40%).
@export_range(1.0, 120.0, 1.0, "suffix:s") var early_wave_bonus_full_seconds := 20.0

## A ground enemy that walks off the far edge damages the HQ by its own weapon
## damage (its firingDamage, as the difficulty mode set it) times this.
@export_range(0.0, 50.0, 0.5) var escape_damage_shots := 3.0
## Least HQ damage for an escaped enemy (for units with little or no weapon damage).
@export_range(0.0, 1000.0, 1.0) var escape_damage_min := 5.0

## Runs the selected mission's waves (GameLevels.json); the only source of enemies.
var wave_director: Node

var _evaluation_queued := false
var _validation_timer: Timer


## In the game: rebuild the battlefield for Settings > Display > "Battlefield size"
## (BattlefieldLayout) and draw it that much bigger. Off elsewhere (teaser, trailer).
@export var use_battlefield_size_setting := false
## The Control the battlefield fills on screen (game.tscn's field container), when
## WarScene sits in its own CanvasLayer: the layer is scaled and placed onto it.
@export var play_area_path: NodePath
var play_area: Control


func _ready() -> void:
	if use_battlefield_size_setting:
		BattlefieldLayout.apply(self)
	else:
		BattlefieldLayout.reset()
	if war_ground == null:
		war_ground = find_child("WarGround", true, false)
	if war_sky == null:
		war_sky = find_child("WarSky", true, false)
	if sector == null:
		sector = find_child("Area2D_sector", true, false)
	if sector and sector.has_signal("sector_destroyed"):
		sector.connect("sector_destroyed", _on_sector_destroyed)
	_validation_timer = Timer.new()
	_validation_timer.name = "EnemyStateValidationTimer"
	_validation_timer.wait_time = VALIDATION_INTERVAL
	_validation_timer.timeout.connect(reconcile_enemy_state)
	add_child(_validation_timer)
	wave_director = preload("res://Scripts/War/wave_director.gd").new()
	wave_director.name = "WaveDirector"
	add_child(wave_director)
	wave_director.wave_completed.connect(func(_index, _reason): _queue_evaluation())
	wave_director.all_waves_completed.connect(_queue_evaluation)
	_setup_battlefield_fit()
	start_level()
	# Create the battlefield's shared audio players up front (not mid-battle).
	if war_ground:
		(func(): BattleAudio._pool_for(war_ground)).call_deferred()
		# F3 debug overlay for defenders (hidden until toggled).
		var overlay := preload("res://Scripts/Debug/defender_debug_overlay.gd").new()
		overlay.name = "DefenderDebugOverlay"
		war_ground.get_parent().add_child.call_deferred(overlay)
		# Ctrl+F3 debug overlay for the war areas (hidden until toggled).
		var areas := preload("res://Scripts/Debug/war_area_debug_overlay.gd").new()
		areas.name = "WarAreaDebugOverlay"
		war_ground.get_parent().add_child.call_deferred(areas)


func _exit_tree() -> void:
	if use_battlefield_size_setting:
		BattlefieldLayout.reset()
	_validation_timer.stop()


## Sets up the selected mission (Level + SubLevel from GameLevelData: the one
## chosen on the levels page, else the first in GameLevels.json) and starts its
## first wave. (A restart reloads the whole scene, so a fresh WarScene runs this
## again from wave 1 with the same mission.)
func start_level() -> void:
	game_result = GameResult.NONE
	game_winning = false
	game_over = false
	if war_ground and not war_ground.is_connected("enemy_spawned", _on_enemy_spawned):
		war_ground.connect("enemy_spawned", _on_enemy_spawned)
	var planned := load_selected_sublevel()
	_set_destroyed_enemy_health(starting_budget)
	# Enemies already standing in the level (placed in the scene) count as well.
	var existing := get_live_enemies()
	for enemy in existing:
		_watch_enemy(enemy)
	planned_enemy_count = planned + existing.size()
	total_enemy_count = planned_enemy_count
	_refresh_counts(existing.size())
	_validation_timer.start()
	if victory_possible:
		wave_director.begin.call_deferred()


## Loads the selected mission into the wave director. Returns its enemy total, or 0
## (and makes victory impossible, loudly) when the mission can't be played.
func load_selected_sublevel() -> int:
	var mission := GameLevelData.resolve_active_sub_level()
	var sub: Dictionary = mission.get("sub_level", {})
	var from_json: float = float(sub.get("starting_budget", -1.0))
	starting_budget = Difficulty.supply((from_json if from_json >= 0.0 else default_starting_budget) + float(sub.get("bonus", 0.0)))
	# A rewarded retry (Ads) adds its share once, on top of everything else.
	var ads := get_node_or_null("/root/Ads")
	if ads:
		starting_budget = roundf(starting_budget * (1.0 + float(ads.call("take_supply_bonus"))))
	# The HQ's damage limit for this mission (SectorMaxDamage; missing = the sector's
	# default), times the difficulty mode's HQ health.
	var sector_max := float(sub.get("sector_max_damage", -1.0))
	if sector:
		base_sector_max_damage = sector_max if sector_max > 0.0 else float(sector.get("sector_max_damage"))
		if sector.has_method("set_max_damage"):
			sector.set_max_damage(base_sector_max_damage * Difficulty.factor(Difficulty.HQ_HEALTH))
	victory_possible = wave_director.configure(war_ground, mission)
	if not victory_possible:
		push_error("WarScene: can't start the mission: %s" % wave_director.error_message)
		return 0
	print("[Waves] Level %d (%s), SubLevel %d, %s: %d waves, %d enemies, HQ max damage %s, Supply %d, wave gap %.1f s" % [
		mission.level.id, mission.level.name, mission.sub_level.id, Difficulty.mode_label(),
		wave_director.waves.size(), wave_director.get_total_count(),
		str(sector.get("sector_max_damage")) if sector else "?", int(starting_budget), float(wave_director.wave_gap)])
	return wave_director.get_total_count()


# --- Live enemies: the authority ---------------------------------------------

## Every living enemy anywhere under WarGround and WarSky (searched recursively).
func get_live_enemies() -> Array[Node]:
	var enemies: Array[Node] = []
	if is_instance_valid(war_ground):
		_collect_live_enemies(war_ground, enemies)
	if is_instance_valid(war_sky):
		_collect_live_enemies(war_sky, enemies)
	return enemies


func get_live_enemy_count() -> int:
	return get_live_enemies().size()


func _collect_live_enemies(node: Node, enemies: Array[Node]) -> void:
	for child in node.get_children():
		if not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		if child.is_in_group(ENEMY_GROUP) and not _is_enemy_dead_or_dying(child):
			enemies.append(child)
		_collect_live_enemies(child, enemies)


## Uses each enemy's own life state: is_alive() is false from the moment health
## reaches zero (all enemies also leave the enemy group then), while the death
## animation or explosion may still be playing.
func _is_enemy_dead_or_dying(enemy: Node) -> bool:
	if not enemy.is_inside_tree():
		return true
	if enemy.has_method("is_alive"):
		return not enemy.is_alive()
	return "is_dead" in enemy and enemy.is_dead


# --- Events: each one re-evaluates -------------------------------------------

## Enemies only report events; they never change any count.
func _watch_enemy(enemy: Node) -> void:
	if enemy.has_meta(&"war_scene_watched"):
		return
	enemy.set_meta(&"war_scene_watched", true)
	if enemy.has_signal("enemy_destroyed"):
		enemy.connect("enemy_destroyed", _on_enemy_destroyed, CONNECT_ONE_SHOT)
	enemy.tree_exited.connect(_on_enemy_tree_exited.bind(enemy.get_instance_id()), CONNECT_ONE_SHOT)


func _on_enemy_spawned(enemy: Node2D, planned: bool) -> void:
	if game_over:
		return
	if not planned:
		total_enemy_count += 1  # added outside the spawn plan
		planned_enemy_count += 1
	_watch_enemy(enemy)
	_log("Spawned %s" % enemy.name)
	_queue_evaluation()


## Death confirmed (the explosion may still play): the enemy's wave counts it now,
## and its bounty is added to the defender budget: its GameLevels.json "Bounty" when
## it has one, otherwise its maximum health (UnitStats.bounty_of). enemy_destroyed fires
## once per enemy (also for a drone caught by a DronCatcher net) and is connected
## once (CONNECT_ONE_SHOT), so each enemy is credited exactly once; an enemy that
## only leaves the battlefield (_on_enemy_tree_exited) earns nothing.
func _on_enemy_destroyed(enemy: Variant) -> void:
	_log("Death reported: %s" % (enemy.name if is_instance_valid(enemy) else "?"))
	if is_instance_valid(enemy) and "max_health" in enemy:
		var reward := UnitStats.bounty_of(enemy as Node)
		add_destroyed_enemy_health(reward)
		if enemy is Node2D and reward > 0.0:
			enemy_reward.emit(reward, (enemy as Node2D).global_position)
	if is_instance_valid(enemy) and is_inside_tree():
		wave_director.on_enemy_destroyed(enemy.get_instance_id())
	_queue_evaluation()


## A ground enemy reached the far edge of the battlefield (it used to wrap round to
## the start): it damages the HQ, earns nothing and is removed (its wave counts it
## through _on_enemy_tree_exited). Aircraft keep wrapping and never come here.
## Called by the enemy itself (EnemyEscape.escape); safe to call more than once.
func on_enemy_escaped(enemy: Node) -> void:
	if not is_instance_valid(enemy) or enemy.has_meta(&"escaped") or game_result != GameResult.NONE:
		return
	enemy.set_meta(&"escaped", true)
	var damage := escape_damage_for(enemy)
	_log("Escaped: %s, HQ damage %.0f" % [enemy.name, damage])
	if sector and sector.has_method("take_damage") and damage > 0.0:
		sector.take_damage(damage, enemy)
	enemy_escaped.emit(enemy, damage)
	enemy.queue_free()
	_queue_evaluation()


## HQ damage of `enemy` getting through: its weapon damage x escape_damage_shots, at
## least escape_damage_min.
func escape_damage_for(enemy: Node) -> float:
	var weapon := 0.0
	var fields: Dictionary = UnitStats.FIELDS.get(enemy.scene_file_path.get_file(), {})
	var property: String = fields.get("damage", "")
	if property != "" and property in enemy:
		weapon = float(enemy.get(property))
	return maxf(weapon * escape_damage_shots, escape_damage_min)


## Left the battlefield (freed, or removed without dying): counted once as well.
func _on_enemy_tree_exited(enemy_id: int) -> void:
	if is_inside_tree():
		wave_director.on_enemy_destroyed(enemy_id)
	_queue_evaluation()


## Several events in one frame (e.g. a blast killing many) lead to one evaluation.
func _queue_evaluation() -> void:
	if _evaluation_queued or not is_inside_tree():
		return
	_evaluation_queued = true
	# A method (not a lambda): dropped safely if this scene is freed first (restart).
	reconcile_enemy_state.call_deferred()


# --- Reconciliation and the result -------------------------------------------

## Scans WarGround, refreshes every count from what is really there, and decides
## the result. Runs on events and on the validation timer.
func reconcile_enemy_state() -> void:
	_evaluation_queued = false
	if game_result != GameResult.NONE or not is_inside_tree() or is_queued_for_deletion():
		return
	var live := get_live_enemies()
	_recover_lost_enemies(live)
	if active_enemy_count != live.size():
		_log("Live WarGround count %d (cached was %d)" % [live.size(), active_enemy_count])
	_refresh_counts(live.size())
	evaluate_game_end(live)


func _refresh_counts(live_count: int) -> void:
	active_enemy_count = live_count
	pending_enemy_spawn_count = wave_director.get_pending_count()
	var remaining := active_enemy_count + pending_enemy_spawn_count
	if remaining != remaining_enemy_count:
		remaining_enemy_count = remaining
		enemy_count_changed.emit(remaining_enemy_count, total_enemy_count)


## The only place victory is decided: every wave of the mission done, nothing left
## to spawn and no live enemy in WarGround. Defeat comes from the sector.
func evaluate_game_end(live: Array[Node] = get_live_enemies()) -> void:
	if game_result != GameResult.NONE or not victory_possible:
		return
	if wave_director.finished and live.is_empty() and pending_enemy_spawn_count == 0:
		trigger_victory()


func trigger_victory() -> void:
	if game_result != GameResult.NONE:
		return
	# Final confirmation straight from the scene, never from a cached number.
	var live := get_live_enemies()
	if not live.is_empty() or pending_enemy_spawn_count > 0 or not wave_director.finished:
		return
	active_enemy_count = 0
	_finish_game(GameResult.VICTORY)


func trigger_defeat() -> void:
	_finish_game(GameResult.DEFEAT)


## The sector has been reduced to zero: the level is lost, even if every enemy
## happens to be gone too.
func _on_sector_destroyed() -> void:
	trigger_defeat()


## Kept for callers of the previous API.
func declare_defeat() -> void:
	trigger_defeat()


## Locks the result and announces it once (the Game shows Panel_result with the
## Victory or DEFEAT text). No more enemies are spawned; late deaths change nothing.
func _finish_game(result: GameResult) -> void:
	if game_result != GameResult.NONE:
		return
	game_result = result
	game_over = true
	game_winning = result == GameResult.VICTORY
	_validation_timer.stop()
	stop_all_enemy_spawning()
	_log("Result: %s" % GameResult.keys()[result])
	if result == GameResult.VICTORY:
		record_level_completion()
	if debug_enemy_count:
		print_enemy_debug_state()
	game_finished.emit(game_winning)


## Confirmed victory only: saves IsCompleted = true for the mission that was played
## (the ids the wave director loaded from GameLevelData's active mission).
func record_level_completion() -> void:
	if not is_inside_tree() or not victory_possible:
		return
	if not GameManager.complete_level(wave_director.level_id, wave_director.sub_level_id):
		push_error("WarScene: victory could not be saved for LevelId %d, SublevelId %d." \
			% [wave_director.level_id, wave_director.sub_level_id])


# --- Defender budget (Total_destroyed_enemy_health) ---------------------------

func add_destroyed_enemy_health(amount: float) -> void:
	if amount > 0.0:
		_set_destroyed_enemy_health(Total_destroyed_enemy_health + amount)


# --- Sending the next wave early ----------------------------------------------------

## Starts the next wave now (deployment phase, gap between waves, or a wave whose
## enemies are all out) and pays the early bonus into the budget:
## early_wave_bonus_share x the sector's max damage x (seconds skipped /
## early_wave_bonus_full_seconds, at most 1). Returns the Supply paid, or -1 when the
## wave can't be sent (still spawning, last wave, game over).
func send_next_wave_now() -> float:
	if game_result != GameResult.NONE or wave_director == null or not wave_director.has_method("send_next_wave_now"):
		return -1.0
	# The seconds left are read before sending: sending ends the countdown.
	var seconds_skipped := float(wave_director.get_countdown().get("seconds", 0.0))
	if float(wave_director.send_next_wave_now()) < 0.0:
		return -1.0
	var bonus := _early_wave_bonus_for(seconds_skipped)
	add_destroyed_enemy_health(bonus)
	early_wave_bonus.emit(bonus)
	_log("Next wave sent %.1f s early: +%.0f budget" % [seconds_skipped, bonus])
	_queue_evaluation()
	return bonus


## The Supply send_next_wave_now() would pay right now (0 when it can't be sent).
func get_early_wave_bonus() -> float:
	if wave_director == null or not wave_director.has_method("get_countdown"):
		return 0.0
	var countdown: Dictionary = wave_director.get_countdown()
	if not countdown.get("can_send", false):
		return 0.0
	return _early_wave_bonus_for(float(countdown.get("seconds", 0.0)))


func _early_wave_bonus_for(seconds_skipped: float) -> float:
	# The mission's own SectorMaxDamage, not the difficulty-scaled one: an easier mode
	# (tougher HQ) doesn't pay a bigger bonus.
	var max_damage := base_sector_max_damage
	if max_damage <= 0.0:
		max_damage = float(sector.get("sector_max_damage")) if sector and "sector_max_damage" in sector else 0.0
	var share := clampf(seconds_skipped / maxf(early_wave_bonus_full_seconds, 0.001), 0.0, 1.0)
	return roundf(early_wave_bonus_share * max_damage * share)


## Whether a defender with this health cost could be claimed right now.
func can_afford_defender(defender_health: float) -> bool:
	return defender_health <= Total_destroyed_enemy_health + 0.001


## Checks and deducts in one step (nothing can run in between), so two quick picks
## can never spend the same budget. Returns false (and deducts nothing) when the
## budget is too small.
func try_claim_defender(defender_id: StringName, defender_health: float) -> bool:
	if defender_health < 0.0 or not can_afford_defender(defender_health):
		return false
	_set_destroyed_enemy_health(maxf(Total_destroyed_enemy_health - defender_health, 0.0))
	_log("Defender %s claimed for %.0f (budget %.0f)" % [defender_id, defender_health, Total_destroyed_enemy_health])
	return true


## A claimed defender was not placed after all (pick cancelled): its cost comes back.
func refund_defender(defender_id: StringName, defender_health: float) -> void:
	if defender_health > 0.0:
		_set_destroyed_enemy_health(Total_destroyed_enemy_health + defender_health)
		_log("Defender %s refunded %.0f (budget %.0f)" % [defender_id, defender_health, Total_destroyed_enemy_health])


func _set_destroyed_enemy_health(value: float) -> void:
	value = maxf(value, 0.0)
	if is_equal_approx(value, Total_destroyed_enemy_health) and value != 0.0:
		return
	Total_destroyed_enemy_health = value
	destroyed_enemy_health_changed.emit(Total_destroyed_enemy_health)


# --- Fit to the screen (screens of another shape) ------------------------------

## The playable battlefield (its SubViewportContainer, 1920 x 832 visible rows) keeps
## its design size on every screen: on wider (iPhone) or taller (iPad) screens it is
## centred in the space it gets, and GroundSurround (+ GroundSurroundPath for the
## rocky edge) continues the battlefield's own edge tiles around it, so there are no
## empty strips. Gameplay never changes: every
## battlefield rect, spawn point and enemy bound lives inside the unchanged viewport.
const BATTLEFIELD_DESIGN_SIZE := Vector2(1920.0, 832.0)

var _battlefield_view: Control
var _surround: TileMapLayer
var _surround_source: TileMapLayer
var _surround_path: TileMapLayer
var _path_source: TileMapLayer


func _setup_battlefield_fit() -> void:
	_battlefield_view = get_node_or_null("SubViewportContainer") as Control
	_surround = get_node_or_null("GroundSurround") as TileMapLayer
	_surround_source = find_child("Background", true, false) as TileMapLayer
	_surround_path = get_node_or_null("GroundSurroundPath") as TileMapLayer
	_path_source = find_child("Path", true, false) as TileMapLayer
	if _battlefield_view == null:
		if get_parent() is CanvasLayer:
			_fit_canvas_layer()
			return
		_centre_in_layout()
		return
	# Exactly the battlefield's visible rows (not the 4 px of the row below them).
	_battlefield_view.size = BATTLEFIELD_DESIGN_SIZE
	get_viewport().size_changed.connect(_fit_battlefield)
	_fit_battlefield()


## Without its own SubViewportContainer (the game layout places WarScene directly in
## a container row): on screens wider than the design the battlefield moves right by
## half the extra width, so it sits centred in the row. Everything in it moves
## together, so gameplay doesn't change; enemies still enter from the screen's left
## edge (WarGround's entry edge follows the visible screen).
var _authored_position := Vector2.ZERO


## WarScene in its own CanvasLayer (game.tscn's BattlefieldLayer): the layer is scaled
## by BattlefieldLayout.display_scale() and placed on the play area (centred across,
## top-aligned), so the world keeps its 64 px tiles while everything is drawn bigger.
## Node positions stay in world units (global_position is relative to the layer).
func _fit_canvas_layer() -> void:
	play_area = get_node_or_null(play_area_path) as Control
	if play_area == null:
		return
	play_area.resized.connect(_place_canvas_layer)
	_place_canvas_layer()
	_place_canvas_layer.call_deferred()  # once the containers have their sizes


func _place_canvas_layer() -> void:
	var layer := get_parent() as CanvasLayer
	if layer == null or not is_instance_valid(play_area):
		return
	var k := BattlefieldLayout.display_scale()
	var field_width := float(BattlefieldLayout.current().x) * 64.0 * k
	var area := play_area.get_global_rect()
	layer.scale = Vector2(k, k)
	var base_offset := Vector2(area.position.x + floorf(maxf(area.size.x - field_width, 0.0) * 0.5), area.position.y)
	# A running screen shake keeps its own base; only move it when none is running.
	if layer.has_meta(&"shake_base"):
		layer.set_meta(&"shake_base", base_offset)
	else:
		layer.offset = base_offset


func _centre_in_layout() -> void:
	var row := get_parent() as Control
	if row == null:
		return
	_authored_position = position
	row.resized.connect(_centre_in_row.bind(row))
	_centre_in_row(row)


func _centre_in_row(row: Control) -> void:
	var extra := maxf(row.size.x - BATTLEFIELD_DESIGN_SIZE.x, 0.0)
	position.x = _authored_position.x + floorf(extra * 0.5)


func _fit_battlefield() -> void:
	if not is_instance_valid(_battlefield_view):
		return
	var available := get_viewport().get_visible_rect().size
	var fit := minf(1.0, minf(available.x / BATTLEFIELD_DESIGN_SIZE.x, available.y / BATTLEFIELD_DESIGN_SIZE.y))
	_battlefield_view.scale = Vector2.ONE * fit
	_battlefield_view.position = ((available - BATTLEFIELD_DESIGN_SIZE * fit) * 0.5).floor()
	_paint_surround(available, fit)


## Each surrounding cell repeats the battlefield's nearest edge tile (plain ground on
## the left, the sector's ground on the right, each column's own tile above/below).
func _paint_surround(available: Vector2, fit: float) -> void:
	if _surround == null or _surround_source == null or _surround.tile_set == null:
		return
	_surround.clear()
	_surround.position = _battlefield_view.position
	_surround.scale = _battlefield_view.scale
	var used := _surround_source.get_used_rect()
	if used.size == Vector2i.ZERO:
		return
	var tile := Vector2(_surround.tile_set.tile_size) * fit
	var from := Vector2i(((-_surround.position) / tile).floor()) - Vector2i.ONE
	var to := Vector2i(((available - _surround.position) / tile).ceil()) + Vector2i.ONE
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			var src := Vector2i(clampi(x, used.position.x, used.end.x - 1), clampi(y, used.position.y, used.end.y - 1))
			var source_id := _surround_source.get_cell_source_id(src)
			if source_id != -1:
				_surround.set_cell(Vector2i(x, y), source_id, _surround_source.get_cell_atlas_coords(src), _surround_source.get_cell_alternative_tile(src))
	_paint_rock_edge(used, from, to)


## The battlefield's rocky entry edge (Path columns with a tile in every row)
## continues above and below the field, repeating its two-row pattern.
func _paint_rock_edge(field: Rect2i, from: Vector2i, to: Vector2i) -> void:
	if _surround_path == null or _path_source == null:
		return
	_surround_path.clear()
	_surround_path.position = _surround.position
	_surround_path.scale = _surround.scale
	var rows := int(BATTLEFIELD_DESIGN_SIZE.y / float(_path_source.tile_set.tile_size.y))
	for x in range(field.position.x, field.end.x):
		var full := true
		for y in rows:
			if _path_source.get_cell_source_id(Vector2i(x, y)) == -1:
				full = false
				break
		if not full:
			continue
		for y in range(from.y, to.y + 1):
			if y >= 0 and y < rows:
				continue
			var src := Vector2i(x, posmod(y, 2))
			_surround_path.set_cell(Vector2i(x, y), _path_source.get_cell_source_id(src), _path_source.get_cell_atlas_coords(src), _path_source.get_cell_alternative_tile(src))


func stop_all_enemy_spawning() -> void:
	wave_director.stop()
	if war_ground and war_ground.has_method("stop_all_spawning"):
		war_ground.stop_all_spawning()


# --- Safety net and diagnostics ----------------------------------------------

## A live enemy far outside the battlefield can't be reached by any defender and
## would block victory for ever. Report it loudly and put it back on the field.
func _recover_lost_enemies(live: Array[Node]) -> void:
	if not war_ground or not war_ground.has_method("get_battlefield_rect"):
		return
	var field: Rect2 = war_ground.get_battlefield_rect()
	if not field.has_area():
		return
	# Enemies start off-screen left of the field and drive in: that side allows for it.
	var entry_depth: float = war_ground.get_entry_depth() if war_ground.has_method("get_entry_depth") else 0.0
	var tolerance := field.grow_individual(OUT_OF_BOUNDS_TOLERANCE + entry_depth, OUT_OF_BOUNDS_TOLERANCE, OUT_OF_BOUNDS_TOLERANCE, OUT_OF_BOUNDS_TOLERANCE)
	for enemy in live:
		# Aircraft leave and re-enter the screen on purpose (they wrap around).
		if enemy.get("is_air_unit") == true:
			continue
		if enemy is Node2D and not tolerance.has_point(enemy.global_position):
			push_warning("[Enemy OUT OF BOUNDS] %s at %s (battlefield %s): returned to the battlefield." \
				% [enemy.name, enemy.global_position.round(), field])
			if debug_enemy_count:
				print_enemy_debug_state()
			enemy.global_position = enemy.global_position.clamp(field.position, field.end)


func print_enemy_debug_state() -> void:
	var live := get_live_enemies()
	print("")
	print("========== ENEMY DEBUG ==========")
	print("Live actual count: ", live.size())
	print("Active cached count: ", active_enemy_count)
	print("Planned count: ", planned_enemy_count)
	print("Pending spawn count: ", pending_enemy_spawn_count)
	print("Game result: ", GameResult.keys()[game_result])
	for enemy in live:
		print("Enemy: ", enemy.name, " | ", enemy.get_path(), " | at ", (enemy as Node2D).global_position.round() if enemy is Node2D else "-")
	print("=================================")


func _log(message: String) -> void:
	if debug_enemy_count:
		print("[Enemy] ", message)
