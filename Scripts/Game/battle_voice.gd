class_name BattleVoice
extends Node
## Radio voice callouts during a battle ("Here they come!", "Tanks! Tanks!", …), each
## also shown as a short caption at the top of the screen (U10: every alarm has a
## visual; the caption shows even with the Voice volume at 0). Made
## by Game (game.gd) and pointed at its WarScene with watch(). Clips live in
## res://assets/Audio/Voice/<event>_<n>.wav and play on the "Voice" bus (volume:
## Settings > Audio > Voice).
##
## One line at a time: a line that comes while another is playing, or within
## `cooldown` seconds after it, is dropped unless its event is more important
## (PRIORITY), which cuts in. Requests made in
## the same frame are merged and the most important one plays (sending a wave early
## says "Go go go!", not "Here they come!"). An event never repeats the line it said
## last time.
##
##   event            when
##   deploy           the placement countdown before wave 1 starts
##   wave_start       a wave starts (not the last one)
##   last_wave        the last wave starts
##   early_send       the player sent the next wave early
##   aircraft         first aircraft of a wave
##   armour           first heavy armour of a wave (ARMOUR_SCENES)
##   paratroopers     first air drop / airborne tank of a wave (PARATROOPER_SCENES)
##   hq_hit           the HQ's first hit of the battle
##   hq_critical      the HQ falls to half health, then to a quarter
##   big_kill         an enemy worth at least big_kill_bounty is destroyed
##   defender_placed  a defender is placed (now and then: placed_chance)
##   defender_lost    a placed defender is destroyed
##   no_supply        a defender is picked without enough Supply
##   wave_cleared     every enemy of a wave is destroyed (not the last wave)
##   victory / defeat the battle ends
## (flank_*.wav are recorded but not used yet: no event says "from the side".)

const VOICE_DIR := "res://assets/Audio/Voice/"
const BUS := &"Voice"

## Event -> what each clip says (<event>_1.wav is the first line, …); also the
## radio caption shown on screen.
const LINES := {
	&"deploy": ["Dig in, men!", "Set up the defences!", "Get those guns in place!", "We've got time, use it!"],
	&"wave_start": ["Here they come!", "Contact front!", "Enemy wave inbound!", "Stand to! Stand to!"],
	&"early_send": ["Bring it on!", "Go go go!", "Push maximum!", "Let's finish this!"],
	&"aircraft": ["Aircraft! Take cover!", "Bandits overhead!", "Air raid! Air raid!", "Get those AA guns up!"],
	&"armour": ["Armour incoming!", "Tanks! Tanks!", "Heavy armour on the road!"],
	&"paratroopers": ["Paratroopers!", "They're dropping behind us!", "Watch the skies!"],
	&"flank": ["Flanking left!", "They're coming around the side!", "Watch the flank!"],
	&"hq_hit": ["HQ is under fire!", "They've hit the command post!"],
	&"hq_critical": ["HQ is taking a beating!", "Hold the line!", "We can't take much more!", "Don't let them through!"],
	&"big_kill": ["Target down!", "Got him!", "Splash one!", "Tank destroyed!"],
	&"defender_placed": ["In position!", "Gun's ready!", "Ready to fire!"],
	&"defender_lost": ["We lost a gun!", "Man down!", "Position overrun!"],
	&"no_supply": ["No supplies, sir!", "We need more supply!"],
	&"wave_cleared": ["Wave repelled!", "They're falling back!", "Reload and regroup!"],
	&"last_wave": ["This is it, final push!", "Everything they've got!", "Last stand, men!"],
	&"victory": ["Sector secured!", "We held the line!", "Victory!"],
	&"defeat": ["HQ has fallen!", "Fall back! Fall back!", "We've lost the sector!"],
}
## Higher cuts in over lower; equal or lower waits for the cooldown.
const PRIORITY := {
	&"defender_placed": 0, &"big_kill": 1, &"no_supply": 1, &"defender_lost": 1,
	&"wave_cleared": 2, &"deploy": 2, &"wave_start": 3, &"aircraft": 3, &"armour": 3,
	&"paratroopers": 3, &"flank": 3, &"early_send": 4, &"hq_hit": 4, &"last_wave": 5,
	&"hq_critical": 6, &"victory": 9, &"defeat": 9,
}
const ARMOUR_SCENES := ["TankHeavyVehicle.tscn", "FlameTank.tscn", "HowitzerGunTanker.tscn", "RailBotHeavyGun.tscn"]
const PARATROOPER_SCENES := ["AirDropFlight.tscn", "ParaTank.tscn", "HeavyLiftTiltrotor.tscn"]

## Seconds of quiet after a line ends before an equal or less important one plays.
@export var cooldown := 4.0
@export var volume_db := 0.0
## An enemy at least this valuable (its bounty) gets a "Target down!".
@export var big_kill_bounty := 400.0
## Share of placements that get a "Gun's ready!" (every one would be too chatty).
@export_range(0.0, 1.0, 0.05) var placed_chance := 0.35
## Seconds the same event stays quiet after it spoke (kills and placements come often).
@export var repeat_gap := 12.0
## Logs each line to the output (for testing).
@export var debug_log := false
## Seconds a radio caption stays on screen (then fades).
@export var caption_time := 2.5
@export var caption_color := Color(0.9098, 0.6039, 0.0353, 1)
@export var caption_font_size := 30
## Caption distance from the top of the screen.
@export var caption_top := 150.0

var _player: AudioStreamPlayer
var _streams := {}
var _last_clip := {}
var _last_said := {}
var _playing_priority := -1
## Priority of the last line said (what the cooldown protects).
var _last_priority := -1
var _quiet_until := 0.0
var _pending: StringName = &""
var _war_scene: Node
var _director: Node
var _finished := false
var _hq_steps := 0
var _wave_seen := {}
var _caption: Label
var _caption_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
	_player.volume_db = volume_db
	_player.finished.connect(_on_line_finished)
	add_child(_player)
	_build_caption()
	for event in LINES:
		var clips: Array[AudioStream] = []
		for i in (LINES[event] as Array).size():
			var path := VOICE_DIR + "%s_%d.wav" % [event, i + 1]
			if ResourceLoader.exists(path):
				clips.append(load(path) as AudioStream)
		_streams[event] = clips


## Starts listening to `war_scene` (its wave director, ground, sector and Supply) and
## to `placement_manager` (placed / lost / unaffordable defenders; may be null).
func watch(war_scene: Node, placement_manager: Node = null) -> void:
	_war_scene = war_scene
	if war_scene == null:
		return
	_director = war_scene.get("wave_director")
	if _director:
		_director.connect("countdown_started", func(kind: String, _seconds: float) -> void:
			if kind == "deploy":
				say(&"deploy"))
		_director.connect("wave_started", _on_wave_started)
		_director.connect("wave_completed", func(index: int, reason: String) -> void:
			# Only when every enemy of it is gone (not "time limit" / "sent early").
			if reason == "cleared" and index < _wave_count() - 1:
				say(&"wave_cleared"))
	var ground: Node = war_scene.get("war_ground")
	if ground and ground.has_signal("enemy_spawned"):
		ground.connect("enemy_spawned", func(enemy: Node2D, _planned: bool) -> void: _on_enemy_spawned(enemy))
	var sector: Node = war_scene.get("sector")
	if sector and sector.has_signal("sector_damaged"):
		sector.connect("sector_damaged", _on_sector_damaged)
	if war_scene.has_signal("early_wave_bonus"):
		war_scene.connect("early_wave_bonus", func(_amount: float) -> void: say(&"early_send"))
	if war_scene.has_signal("enemy_reward"):
		war_scene.connect("enemy_reward", func(amount: float, _at: Vector2) -> void:
			if amount >= big_kill_bounty:
				say(&"big_kill"))
	if war_scene.has_signal("game_finished"):
		war_scene.connect("game_finished", func(won: bool) -> void:
			say(&"victory" if won else &"defeat")
			_finished = true)
	if placement_manager:
		if placement_manager.has_signal("placement_confirmed"):
			placement_manager.connect("placement_confirmed", func(_weapon, _data, _tile) -> void:
				if randf() < placed_chance:
					say(&"defender_placed"))
		if placement_manager.has_signal("weapon_unaffordable"):
			placement_manager.connect("weapon_unaffordable", func(_data, _cost) -> void: say(&"no_supply"))
		if placement_manager.has_signal("weapon_removed"):
			placement_manager.connect("weapon_removed", func(weapon: Node2D, _tiles) -> void:
				# Removed because it was destroyed (not because the battle is closing, and
				# not dug out with the shovel by the player).
				if placement_manager.has_method("is_player_removal") and placement_manager.call("is_player_removal", weapon):
					return
				if not _finished and is_inside_tree() and not get_tree().paused and _war_scene_alive():
					say(&"defender_lost"))


## Asks for a line of `event`; the most important request of this frame plays.
func say(event: StringName) -> void:
	if _finished or not _streams.has(event) or (_streams[event] as Array).size() != (LINES[event] as Array).size():
		return
	if _pending == &"" or int(PRIORITY.get(event, 0)) > int(PRIORITY.get(_pending, 0)):
		if _pending == &"":
			_flush.call_deferred()
		_pending = event


func _flush() -> void:
	var event := _pending
	_pending = &""
	if event == &"":
		return
	var now := Time.get_ticks_msec() / 1000.0
	var priority := int(PRIORITY.get(event, 0))
	if _player.playing:
		if priority <= _playing_priority:
			return  # equal or less important than the line being said
	elif now < _quiet_until and priority <= _last_priority:
		return  # still in the pause after a line at least as important
	if now - float(_last_said.get(event, -1000.0)) < repeat_gap and priority < 5:
		return
	var clips: Array = _streams[event]
	var index := randi() % clips.size()
	if clips.size() > 1 and index == int(_last_clip.get(event, -1)):
		index = (index + 1) % clips.size()
	_last_clip[event] = index
	_last_said[event] = now
	_playing_priority = priority
	_last_priority = priority
	_player.stream = clips[index]
	_player.play()
	_show_caption(String(LINES[event][index]))
	if debug_log:
		print("[Voice] %.1f s  %s_%d" % [now, event, index + 1])


## The line as text at the top of the screen, so a muted or hard-of-hearing player
## gets the same warning (Settings > Accessibility > Radio captions).
func _show_caption(text: String) -> void:
	if _caption == null or not bool(Settings.get_value("accessibility/radio_captions")):
		return
	_caption.text = "RADIO  ·  " + text.to_upper()
	if _caption_tween:
		_caption_tween.kill()
	_caption.modulate.a = 1.0
	_caption.visible = true
	_caption_tween = create_tween()
	_caption_tween.tween_interval(caption_time)
	_caption_tween.tween_property(_caption, "modulate:a", 0.0, 0.4)
	_caption_tween.tween_callback(_caption.hide)


func _build_caption() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RadioCaption"
	layer.layer = 12
	add_child(layer)
	_caption = Label.new()
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.position.y = caption_top
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.add_theme_color_override("font_color", caption_color)
	_caption.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.02, 1))
	_caption.add_theme_constant_override("outline_size", 8)
	_caption.add_theme_font_size_override("font_size", caption_font_size)
	_caption.visible = false
	layer.add_child(_caption)


func _on_line_finished() -> void:
	_playing_priority = -1
	_quiet_until = Time.get_ticks_msec() / 1000.0 + cooldown


func _on_wave_started(index: int, _wave_name: String) -> void:
	_wave_seen.clear()
	say(&"last_wave" if index == _wave_count() - 1 and index > 0 else &"wave_start")


func _on_enemy_spawned(enemy: Node2D) -> void:
	if not is_instance_valid(enemy):
		return
	var scene := enemy.scene_file_path.get_file()
	var event: StringName = &""
	if scene in PARATROOPER_SCENES:
		event = &"paratroopers"
	elif scene in ARMOUR_SCENES:
		event = &"armour"
	elif enemy.get("is_air_unit") == true:
		event = &"aircraft"
	if event != &"" and not _wave_seen.has(event):
		_wave_seen[event] = true
		say(event)


func _on_sector_damaged(damage: float, max_damage: float) -> void:
	if max_damage <= 0.0 or damage <= 0.0:
		return
	var left := 1.0 - damage / max_damage
	if _hq_steps == 0:
		_hq_steps = 1
		say(&"hq_hit")
	if _hq_steps < 2 and left <= 0.5:
		_hq_steps = 2
		say(&"hq_critical")
	elif _hq_steps < 3 and left <= 0.25:
		_hq_steps = 3
		_last_said.erase(&"hq_critical")
		say(&"hq_critical")


func _wave_count() -> int:
	return (_director.get("waves") as Array).size() if _director else 0


func _war_scene_alive() -> bool:
	return is_instance_valid(_war_scene) and _war_scene.is_inside_tree() and not _war_scene.is_queued_for_deletion()
