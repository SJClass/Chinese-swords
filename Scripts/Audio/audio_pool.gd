class_name AudioPool
extends Node2D
## A fixed set of reusable AudioStreamPlayer2D nodes for one world (viewport).
## Created on demand by BattleAudio; sounds are played by moving a free player to
## the sound's position. When all players are busy, the one that started longest
## ago is reused, so the node count never grows.

const POOL_SIZE := 32

var _players: Array[AudioStreamPlayer2D] = []
## Sound effect -> number of copies currently playing.
var _active := {}
var _effect_of := {}
var _started_at := {}


func _ready() -> void:
	for i in POOL_SIZE:
		var player := AudioStreamPlayer2D.new()
		player.name = "Player%d" % i
		player.finished.connect(_on_player_finished.bind(player))
		add_child(player)
		_players.append(player)


func play(effect: SoundEffect, at: Vector2, volume_offset_db := 0.0) -> AudioStreamPlayer2D:
	var stream := effect.pick_stream()
	if stream == null:
		return null
	if _active.get(effect, 0) >= effect.max_instances:
		return null
	var player := _free_player()
	_release(player)
	player.stream = stream
	player.global_position = at
	player.max_distance = effect.max_distance
	player.volume_db = effect.volume_db + volume_offset_db \
		+ randf_range(-effect.volume_jitter_db, effect.volume_jitter_db)
	player.pitch_scale = randf_range(effect.pitch_min, maxf(effect.pitch_min, effect.pitch_max))
	player.play()
	_effect_of[player] = effect
	_active[effect] = _active.get(effect, 0) + 1
	_started_at[player] = Time.get_ticks_msec()
	return player


func _free_player() -> AudioStreamPlayer2D:
	var oldest: AudioStreamPlayer2D = _players[0]
	for player in _players:
		if not player.playing:
			return player
		if _started_at.get(player, 0) < _started_at.get(oldest, 0):
			oldest = player
	oldest.stop()
	return oldest


func _on_player_finished(player: AudioStreamPlayer2D) -> void:
	_release(player)


func _release(player: AudioStreamPlayer2D) -> void:
	var effect: SoundEffect = _effect_of.get(player)
	if effect:
		_active[effect] = maxi(_active.get(effect, 1) - 1, 0)
		_effect_of.erase(player)
