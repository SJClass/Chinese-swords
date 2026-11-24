class_name EngineLoopLimiter
extends Node
## Keeps only the nearest few vehicle / aircraft engine loops audible in a battle
## (U10). Made by Game (game.gd). Every AudioStreamPlayer2D that enters the tree with
## a stream from res://audio/vehicles/ (engines, rotors, flight loops) is tracked;
## every `interval` seconds the `max_loops` closest to the centre of their screen
## stay on their bus and the rest move to the muted "EnginesMuted" bus (and back
## when they come close again). The enemy scripts start, stop and fade their loops
## as before; only the bus changes.

const LOOP_DIR := "res://audio/vehicles/"
const MUTED_BUS := &"EnginesMuted"

@export_range(1, 16) var max_loops := 4
@export_range(0.05, 2.0, 0.05, "suffix:s") var interval := 0.25
## Prints the audible / tracked counts once a second (for testing).
@export var debug_log := false

## player -> the bus it had before being muted.
var _players := {}
var _timer := 0.0
var _log_timer := 0.0


func _ready() -> void:
	_ensure_muted_bus()
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "AudioStreamPlayer2D", true, false):
		_on_node_added(node)


func _exit_tree() -> void:
	# Players that outlive the battle (none should) get their own bus back.
	for player in _players:
		if is_instance_valid(player) and player.bus == MUTED_BUS:
			player.bus = _players[player]


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = interval
	_update()


## How many tracked loops are playing and how many of those can be heard.
func get_counts() -> Dictionary:
	var playing := 0
	var audible := 0
	for player in _players:
		if is_instance_valid(player) and player.playing:
			playing += 1
			if player.bus != MUTED_BUS:
				audible += 1
	return {"playing": playing, "audible": audible}


func _on_node_added(node: Node) -> void:
	if node is AudioStreamPlayer2D:
		# The stream may be set right after the node enters (scripts that build their
		# player in code); look again next frame.
		_track.call_deferred(node)


func _track(player: AudioStreamPlayer2D) -> void:
	if not is_instance_valid(player) or _players.has(player):
		return
	var stream := player.stream
	if stream == null or not String(stream.resource_path).begins_with(LOOP_DIR):
		return
	_players[player] = player.bus
	player.tree_exiting.connect(func() -> void: _players.erase(player), CONNECT_ONE_SHOT)


func _update() -> void:
	var ranked: Array = []
	for key in _players.keys():
		if not is_instance_valid(key):
			_players.erase(key)
			continue
		var player := key as AudioStreamPlayer2D
		if not player.playing:
			continue
		var viewport: Viewport = player.get_viewport()
		var centre: Vector2 = viewport.get_visible_rect().size * 0.5 if viewport else Vector2.ZERO
		ranked.append([player.get_global_transform_with_canvas().origin.distance_squared_to(centre), player])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in ranked.size():
		var player: AudioStreamPlayer2D = ranked[i][1]
		var wanted: StringName = _players[player] if i < max_loops else MUTED_BUS
		if player.bus != wanted:
			if wanted == MUTED_BUS:
				_players[player] = player.bus
			player.bus = wanted
	if debug_log:
		_log_timer -= interval
		if _log_timer <= 0.0:
			_log_timer = 1.0
			var counts := get_counts()
			print("[Engines] playing %d, audible %d" % [counts.playing, counts.audible])


func _ensure_muted_bus() -> void:
	if AudioServer.get_bus_index(MUTED_BUS) >= 0:
		return
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, MUTED_BUS)
	AudioServer.set_bus_send(bus, &"Master")
	AudioServer.set_bus_mute(bus, true)
