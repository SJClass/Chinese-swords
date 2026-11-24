class_name BackgroundMusic
extends Node
## Background music of the menus (audio/music/war_theme.wav, a 96 s seamless loop).
##
## One player for the whole game, created once by the SceneManager autoload, so it
## lives outside the scenes: it starts with the opening (Splash.tscn and its Teaser)
## and keeps playing, never restarting, while the player moves between the landing
## page, levels, weapon selector, units list and back. When a real battle starts (a
## scene with WarScene.tscn in it, other than the cinematic intro) it fades out and
## pauses; back in the menus it fades in again from where it stopped.
##
## It plays on its own audio bus, "Music" (created here, routed to Master), so the
## volume can be set without touching the sound effects. For the settings page:
##
##   BackgroundMusic.set_volume(0.7)      # 0..1 (linear, like a slider)
##   BackgroundMusic.get_volume()
##   BackgroundMusic.set_muted(true)
##   BackgroundMusic.is_muted()

const BUS := &"Music"
const MUSIC_PATH := "res://audio/music/war_theme.wav"
const BATTLE_SCENE := "res://scenes/ZGame/WarScene.tscn"
## Scenes that show a WarScene without being a battle (the cinematic intro).
const NON_BATTLE_SCENES: Array[String] = [
	"res://scenes/Splash/Splash.tscn",
	"res://scenes/Teaser/Teaser.tscn",
]

## Loudness of the music itself (the bus volume is the player's setting on top).
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var music_volume_db := -8.0
## In battles the music sits this much lower, under the gunfire (U10).
@export_range(-30.0, 0.0, 0.5, "suffix:dB") var battle_volume_offset_db := -8.0
@export_range(0.0, 10.0, 0.1, "suffix:s") var fade_in_time := 2.5
@export_range(0.0, 10.0, 0.1, "suffix:s") var fade_out_time := 1.5

const SILENT_DB := -60.0

var player: AudioStreamPlayer
var _fade: Tween


func _ready() -> void:
	# Keeps playing (and fading) while the game is paused or a scene is changing.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus()
	player = AudioStreamPlayer.new()
	player.name = "Player"
	player.bus = BUS
	player.volume_db = SILENT_DB
	player.stream = _load_stream()
	add_child(player)
	get_tree().scene_changed.connect(_on_scene_changed)
	var settings := get_node_or_null(^"/root/Settings")
	if settings:
		settings.connect("changed", _on_setting_changed)
	# The startup scene isn't in the tree yet while autoloads are readied.
	_on_scene_changed.call_deferred()


# --- Settings API (bus "Music") ----------------------------------------------------

## Music volume, 0 (silent) .. 1 (full).
static func set_volume(linear: float) -> void:
	var bus := _bus_index()
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(clampf(linear, 0.0, 1.0)))


static func get_volume() -> float:
	var bus := _bus_index()
	return db_to_linear(AudioServer.get_bus_volume_db(bus)) if bus >= 0 else 1.0


static func set_muted(muted: bool) -> void:
	var bus := _bus_index()
	if bus >= 0:
		AudioServer.set_bus_mute(bus, muted)


static func is_muted() -> bool:
	var bus := _bus_index()
	return bus >= 0 and AudioServer.is_bus_mute(bus)


static func _bus_index() -> int:
	return AudioServer.get_bus_index(BUS)


func _ensure_bus() -> void:
	if _bus_index() >= 0:
		return
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, BUS)
	AudioServer.set_bus_send(bus, &"Master")


func _load_stream() -> AudioStream:
	var stream := load(MUSIC_PATH) as AudioStream
	if stream == null:
		push_warning("BackgroundMusic: %s could not be loaded." % MUSIC_PATH)
		return null
	# The track is written as a seamless loop: loop the whole of it.
	if stream is AudioStreamWAV and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	return stream


# --- Following the scenes ----------------------------------------------------------

func _on_scene_changed() -> void:
	# Settings "Battle music during waves" keeps it playing in battles too.
	var settings := get_node_or_null(^"/root/Settings")
	var battle_music: bool = settings != null and bool(settings.call("get_value", "audio/battle_music"))
	var in_battle := _is_battle(get_tree().current_scene)
	if in_battle and not battle_music:
		_fade_out()
	else:
		_fade_in(music_volume_db + (battle_volume_offset_db if in_battle else 0.0))


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "audio/battle_music":
		_on_scene_changed()


## A real battle: the scene has a WarScene in it and isn't the cinematic intro.
func _is_battle(scene: Node) -> bool:
	if scene == null or String(scene.scene_file_path) in NON_BATTLE_SCENES:
		return false
	return _has_war_scene(scene)


func _has_war_scene(node: Node) -> bool:
	if node.scene_file_path == BATTLE_SCENE:
		return true
	for child in node.get_children():
		if _has_war_scene(child):
			return true
	return false


## Starts (the first time) or resumes where it paused, fading in.
func _fade_in(target_db := NAN) -> void:
	if is_nan(target_db):
		target_db = music_volume_db
	if player.stream == null:
		return
	# A paused player reports playing = false: unpause it rather than play() from 0.
	if player.stream_paused:
		player.stream_paused = false
	elif not player.playing:
		player.play()
	_fade_to(target_db, fade_in_time)


## Fades out and pauses, keeping its place for the way back to the menus.
func _fade_out() -> void:
	if not player.playing or player.stream_paused:
		return
	_fade_to(SILENT_DB, fade_out_time, func() -> void: player.stream_paused = true)


func _fade_to(db: float, duration: float, on_done := Callable()) -> void:
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(player, "volume_db", db, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT if db > SILENT_DB else Tween.EASE_IN)
	if on_done.is_valid():
		_fade.tween_callback(on_done)
