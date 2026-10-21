extends Node
## Runs the waves of the selected mission (GameLevels.json → Level → SubLevel →
## Waves → Enemy). WarScene owns it; WarGround does the actual placing.
##
## For each wave, in JSON order:
##   start_wave()   build the spawn queue: exactly `Count` of every `Name`
##                  (shuffled, so types mix), start the 60 s wave timer
##   spawning       one enemy at a time at WarGround's entry positions; intervals
##                  are spread so the whole queue is out well before the time limit
##   next wave when  a) every enemy of the wave was spawned AND destroyed, or
##                   b) the wave time ran out: what is still queued is dropped,
##                      living enemies stay on the battlefield (still tracked)
##   after the last wave: all_waves_completed (victory is still WarScene's call:
##                        it also waits for every living enemy to be gone)
##
## Every wave keeps its own tally (expected / spawned / alive / destroyed /
## dropped). An enemy is counted once: its instance id is removed the first time
## it dies or leaves the tree. Timers are children of this node, so pausing the
## game pauses the waves and restarting the scene starts fresh.

signal wave_started(index: int, wave_name: String)
signal wave_completed(index: int, reason: String)
signal all_waves_completed
## A SubLevel was loaded: its counters start at 0 (total_enemy = its totalEneny).
signal sublevel_started(total_enemy: int)
## An enemy was added to the battlefield / died (each enemy once). The counts are
## for the whole SubLevel and never reset between waves.
signal enemy_added(added_enemy_count: int)
signal enemy_died(dead_enemy_count: int)

enum WaveState { NOT_STARTED, SPAWNING, WAITING_FOR_CLEAR, COMPLETED }

## Seconds a wave may last before the next one starts.
@export var wave_duration := 60.0
## Random wait between two spawns of a wave...
@export var spawn_interval_min := 0.4
@export var spawn_interval_max := 1.6
## ...shortened when needed so the whole wave is out within this share of its time.
@export_range(0.2, 1.0, 0.05) var spawn_window := 0.75
## Pause between a wave ending and the next one starting.
@export var wave_gap := 2.0
## Print every spawn and death (wave starts/ends are always printed).
@export var debug_waves := false

var war_ground: Node
## True once a valid mission was loaded; nothing spawns otherwise.
var valid := false
var error_message := ""
var level_id := -1
var sub_level_id := -1
var waves: Array = []
var current_wave := -1
var wave_state := WaveState.NOT_STARTED
## True after the last wave has completed.
var finished := false
## SubLevel counters, across all its waves: the configured total (GameLevels.json
## totalEneny), enemies actually added to the battlefield and enemies dead so far.
var total_enemy := 0
var added_enemy_count := 0
var dead_enemy_count := 0
## One entry per wave: {name, expected, spawned, alive (id -> true), destroyed, dropped}.
var wave_stats: Array[Dictionary] = []

var _queue: Array[PackedScene] = []
var _enemy_wave := {}
var _scene_cache := {}
var _spawn_timer: Timer
var _wave_timer: Timer
var _gap_timer: Timer


func _ready() -> void:
	_spawn_timer = _make_timer(_on_spawn_timer_timeout)
	_wave_timer = _make_timer(_on_wave_timeout)
	_gap_timer = _make_timer(_on_gap_timeout)


## Takes the result of GameLevelData.resolve_active_sub_level(). Returns false (with
## error_message set) when the mission can't be played.
func configure(ground: Node, mission: Dictionary) -> bool:
	war_ground = ground
	reset_wave_state()
	if not mission.get("ok", false):
		error_message = mission.get("error", "no mission selected")
		return false
	var sub: Dictionary = mission.sub_level
	level_id = int(sub.level_id)
	sub_level_id = int(sub.id)
	waves = sub.waves
	total_enemy = int(sub.total_enemies)
	if waves.is_empty():
		error_message = "Level %d, SubLevel %d has no waves." % [level_id, sub_level_id]
		return false
	for i in waves.size():
		wave_stats.append({"name": waves[i].name, "expected": 0, "spawned": 0, "alive": {}, "destroyed": 0, "dropped": 0})
		for unit in waves[i].units:
			if _scene_for(unit, i) != null:
				wave_stats[i].expected += int(unit.count)
	valid = true
	sublevel_started.emit(total_enemy)
	return true


func reset_wave_state() -> void:
	valid = false
	finished = false
	error_message = ""
	waves = []
	wave_stats.clear()
	total_enemy = 0
	added_enemy_count = 0
	dead_enemy_count = 0
	current_wave = -1
	wave_state = WaveState.NOT_STARTED
	_queue.clear()
	_enemy_wave.clear()
	for timer in [_spawn_timer, _wave_timer, _gap_timer]:
		if timer:
			timer.stop()


## Starts the first wave.
func begin() -> void:
	if valid and current_wave == -1:
		start_wave(0)


func start_wave(index: int) -> void:
	if not valid or index >= waves.size() or index == current_wave:
		return
	current_wave = index
	wave_state = WaveState.SPAWNING
	_queue = _build_queue(index)
	var wave: Dictionary = waves[index]
	print("[Waves] Level %d / SubLevel %d: %s started (%s) — %d enemies" % [level_id, sub_level_id, wave.name,
		", ".join(wave.units.map(func(u): return "%s x%d" % [u.scene.get_basename(), u.count])), _queue.size()])
	wave_started.emit(index, wave.name)
	_wave_timer.start(wave_duration)
	if _queue.is_empty():
		wave_state = WaveState.WAITING_FOR_CLEAR
		_check_wave_complete()
	else:
		_spawn_timer.start(0.3)


## Expected units of a wave as a shuffled list of scenes (exactly Count of each).
func _build_queue(index: int) -> Array[PackedScene]:
	var queue: Array[PackedScene] = []
	for unit in waves[index].units:
		var scene := _scene_for(unit, index)
		if scene:
			for n in int(unit.count):
				queue.append(scene)
	queue.shuffle()
	return queue


func _on_spawn_timer_timeout() -> void:
	if wave_state != WaveState.SPAWNING or _queue.is_empty():
		return
	spawn_enemy_from_config(_queue[0])
	if _queue.is_empty():
		wave_state = WaveState.WAITING_FOR_CLEAR
		_check_wave_complete()
	else:
		_spawn_timer.start(_next_interval())


## Places one queued enemy through WarGround. A crowded entry just means "try again
## shortly"; the enemy stays queued.
func spawn_enemy_from_config(scene: PackedScene) -> void:
	var enemy: Node2D = war_ground.spawn_wave_enemy(scene) if war_ground else null
	if enemy == null:
		return
	_queue.remove_at(0)
	on_enemy_spawned(enemy)


func on_enemy_spawned(enemy: Node) -> void:
	var stats: Dictionary = wave_stats[current_wave]
	_enemy_wave[enemy.get_instance_id()] = current_wave
	stats.alive[enemy.get_instance_id()] = true
	stats.spawned += 1
	if debug_waves:
		print("[Waves] %s: spawned %s (%d/%d)" % [stats.name, enemy.name, stats.spawned, stats.expected])
	added_enemy_count += 1
	enemy_added.emit(added_enemy_count)


## An enemy died or left the battlefield (called by WarScene for every enemy;
## enemies that aren't from a wave are ignored). Counts each enemy once.
func on_enemy_destroyed(enemy_id: int) -> void:
	if not _enemy_wave.has(enemy_id):
		return
	var index: int = _enemy_wave[enemy_id]
	_enemy_wave.erase(enemy_id)
	var stats: Dictionary = wave_stats[index]
	stats.alive.erase(enemy_id)
	stats.destroyed += 1
	if debug_waves:
		print("[Waves] %s: destroyed (%d destroyed, %d alive)" % [stats.name, stats.destroyed, stats.alive.size()])
	dead_enemy_count += 1
	enemy_died.emit(dead_enemy_count)
	if index == current_wave:
		_check_wave_complete()


## Every configured enemy of the wave is out and none of them is alive.
func is_current_wave_complete() -> bool:
	return wave_state == WaveState.WAITING_FOR_CLEAR and _queue.is_empty() \
		and wave_stats[current_wave].alive.is_empty()


func _check_wave_complete() -> void:
	if is_current_wave_complete():
		complete_wave("cleared")


func _on_wave_timeout() -> void:
	if wave_state != WaveState.SPAWNING and wave_state != WaveState.WAITING_FOR_CLEAR:
		return
	# Time is up: stop this wave's spawning; its living enemies stay in play.
	wave_stats[current_wave].dropped = _queue.size()
	if not _queue.is_empty():
		push_warning("[Waves] %s ran out of time with %d enemies not yet spawned; they are skipped." \
			% [wave_stats[current_wave].name, _queue.size()])
	_queue.clear()
	complete_wave("time limit")


## Ends the current wave exactly once and moves on.
func complete_wave(reason: String) -> void:
	if wave_state == WaveState.COMPLETED or current_wave < 0:
		return
	wave_state = WaveState.COMPLETED
	var elapsed := _elapsed()
	_spawn_timer.stop()
	_wave_timer.stop()
	var stats: Dictionary = wave_stats[current_wave]
	print("[Waves] %s complete (%s, %.0f s): spawned %d/%d, destroyed %d, still alive %d, skipped %d" % [stats.name,
		reason, elapsed, stats.spawned, stats.expected, stats.destroyed, stats.alive.size(), stats.dropped])
	wave_completed.emit(current_wave, reason)
	advance_to_next_wave()


func advance_to_next_wave() -> void:
	if current_wave + 1 < waves.size():
		_gap_timer.start(wave_gap)
	else:
		complete_sublevel()


func _on_gap_timeout() -> void:
	start_wave(current_wave + 1)


func complete_sublevel() -> void:
	if finished:
		return
	finished = true
	print("[Waves] Level %d / SubLevel %d: all %d waves done" % [level_id, sub_level_id, waves.size()])
	all_waves_completed.emit()


## Stops every timer (the game is over).
func stop() -> void:
	_queue.clear()
	for timer in [_spawn_timer, _wave_timer, _gap_timer]:
		timer.stop()


# --- Counts for WarScene ----------------------------------------------------------

## All configured enemies of the mission.
func get_total_count() -> int:
	var total := 0
	for stats in wave_stats:
		total += int(stats.expected)
	return total


## Enemies still to come: the current wave's queue plus every wave not started yet.
func get_pending_count() -> int:
	if not valid or finished:
		return 0
	var pending := _queue.size()
	for i in range(maxi(current_wave + 1, 0), wave_stats.size()):
		pending += int(wave_stats[i].expected)
	return pending


func get_current_wave_name() -> String:
	return wave_stats[current_wave].name if current_wave >= 0 and current_wave < wave_stats.size() else ""


# --- Helpers ------------------------------------------------------------------------

## The enemy scene of a JSON unit, loaded once. Unknown names are reported with
## their exact place and skipped (the rest of the wave still plays).
func _scene_for(unit: Dictionary, wave_index: int) -> PackedScene:
	var path: String = unit.get("scene_path", "")
	if path == "" or not ResourceLoader.exists(path):
		if not _scene_cache.has("bad:" + str(unit.scene)):
			_scene_cache["bad:" + str(unit.scene)] = true
			push_error("[Waves] Level %d, SubLevel %d, %s: enemy \"%s\" can't be found; it is skipped." \
				% [level_id, sub_level_id, waves[wave_index].name if wave_index < waves.size() else "wave %d" % (wave_index + 1), unit.scene])
		return null
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	return _scene_cache[path]


## Random gap between spawns, shortened so the rest of the queue fits in the window.
func _next_interval() -> float:
	var interval := randf_range(spawn_interval_min, spawn_interval_max)
	var window_left := wave_duration * spawn_window - _elapsed()
	if _queue.size() > 0 and window_left > 0.0:
		interval = minf(interval, window_left / _queue.size())
	return maxf(interval, 0.15)


## Seconds the current wave has been running (stops while paused, like the timers).
func _elapsed() -> float:
	if _wave_timer.is_stopped():
		return wave_duration if wave_state != WaveState.NOT_STARTED else 0.0  # ran its full time
	return wave_duration - _wave_timer.time_left


func _make_timer(on_timeout: Callable) -> Timer:
	var timer := Timer.new()
	timer.one_shot = true
	timer.timeout.connect(on_timeout)
	add_child(timer)
	return timer
