extends Node
## Player settings (autoload "Settings"): stored in user://settings.cfg (never in
## GameLevels.json), applied at startup and as soon as a value changes.
##
##   Settings.get_value("audio/master")        # -> 80
##   Settings.set_value("audio/master", 60)    # applies at once
##   Settings.save()                           # writes user://settings.cfg
##   Settings.reset_section("audio")           # back to DEFAULTS
##   Settings.shake_factor()                   # 0..1, for every screen shake
##
## What each value drives:
##   audio/*         bus volumes Master / Music / SFX / UI / Voice (SFX, UI and Voice are created here;
##                   every player still on "Master" when it enters the tree moves to
##                   "SFX"), mute while the app is in the background, music during
##                   battles (BackgroundMusic), the star-lost warning (CapturedPanel)
##   display/*       battlefield size (BattlefieldLayout, next battle), the ground: each
##                   Stage's own "TileMap", or one default ground everywhere
##                   (CommonBgTiles, which listens to `changed`), window mode,
##                   resolution, V-Sync, frame limit (desktop only, and
##                   only once the player has changed them), particle amounts (quality x
##                   particles, for CPU/GPU particles entering the tree), screen shake,
##                   CapturedArea tiles and GroundMarks visibility
##   gameplay/*      pause the battle when the app loses focus, default battle speed (game.gd),
##                   difficulty mode (Difficulty, picked on the mission briefing),
##                   the intro the splash plays (a random one, or the chosen one)
##   accessibility/* reduce flashing / motion, result screen animation speed

signal changed(key: String, value: Variant)

const PATH := "user://settings.cfg"
const BUS_SFX := &"SFX"
const BUS_UI := &"UI"
const BUS_MUSIC := &"Music"
const BUS_VOICE := &"Voice"

## Key -> default. Ints for sliders (0..100) and choices (option index), bools for toggles.
const DEFAULTS := {
	"audio/master": 100,
	"audio/music": 100,
	"audio/sfx": 100,
	"audio/ui": 100,
	"audio/voice": 100,
	"audio/mute_in_background": true,
	"audio/battle_music": true,   # quiet music in battles (BackgroundMusic battle offset)
	"audio/star_warning": true,
	"display/window_mode": 1,       # Windowed, Fullscreen, Borderless
	"display/resolution": 2,        # RESOLUTIONS index (windowed only)
	"display/vsync": true,
	"display/frame_limit": 3,       # FRAME_LIMITS index
	"display/quality": 2,           # Low, Medium, High
	"display/particles": 2,         # Off, Low, High
	"display/screen_shake": 100,
	"display/captured_tiles": true,
	"display/track_marks": true,
	"display/battlefield_size": 0,  # BattlefieldLayout.SIZES index (phones: MOBILE_DEFAULT)
	"display/tile_map_mode": 0,     # ground: 0 = by Stage (GameLevels.json "TileMap"), 1 = the default ground below
	"display/tile_map": 0,          # that default ground: common_bg_tiles.gd TILE_MAPS index (0 = background_GreenMud)
	"gameplay/pause_on_focus_loss": true,
	"gameplay/battle_speed": 0,      # BATTLE_SPEEDS index: what every battle starts at
	"gameplay/difficulty": 1,        # Difficulty.Mode: Recruit, Soldier, Veteran
	"gameplay/difficulty_asked": false,  # the first-launch "New to tower defence?" answered
	"gameplay/tutorial": true,       # training in missions 1-1 and 1-2 and the later field tips (TutorialDirector)
	"gameplay/tutorial_seen": 0,     # bit per training order already shown
	"gameplay/intro_random": true,   # the splash plays one of its intro videos at random
	"gameplay/intro_video": 1,       # with random off: Intro video one, Intro video two (splash.gd INTROS)
	"accessibility/reduce_flashing": false,
	"accessibility/reduce_motion": false,
	"accessibility/radio_captions": true,  # BattleVoice shows each radio line as text
	"accessibility/result_speed": 1,  # Normal, Fast, Skip
	"ads/missions_since_interstitial": 0,  # Ads: finished missions since the last interstitial
}
## Kept by reset_section: not a preference (the first-launch question stays answered).
const KEEP_ON_RESET: Array[String] = ["gameplay/difficulty_asked", "gameplay/tutorial_seen"]
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i.ZERO]
const FRAME_LIMITS: Array[int] = [30, 60, 120, 0]
const QUALITY_PARTICLES: Array[float] = [0.5, 0.75, 1.0]
const PARTICLES: Array[float] = [0.0, 0.5, 1.0]
const RESULT_SPEEDS: Array[float] = [1.0, 1.5, 6.0]
const BATTLE_SPEEDS: Array[float] = [1.0, 1.5, 2.0]

const GROUP_CAPTURED := &"settings_captured_tiles"
const GROUP_MARKS := &"settings_track_marks"

var _values := {}
## What is stored in user://settings.cfg: only the keys the player has changed (display
## values are applied only once changed, so the project's own window settings stay in
## charge until then).
var _config := ConfigFile.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load()
	_ensure_bus(BUS_SFX)
	_ensure_bus(BUS_UI)
	_ensure_bus(BUS_VOICE)
	get_tree().node_added.connect(_on_node_added)
	_apply_audio()
	_apply_display()
	# The Music bus is made by BackgroundMusic (SceneManager), which may be readied later.
	_apply_audio.call_deferred()


func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key) or _values.get(key) == value:
		return
	_values[key] = value
	_config.set_value(key.get_slice("/", 0), key.get_slice("/", 1), value)
	_apply(key)
	changed.emit(key, value)


## Writes the values to user://settings.cfg.
func save() -> void:
	var error := _config.save(PATH)
	if error != OK:
		push_warning("Settings: could not save %s (%s)." % [PATH, error_string(error)])


## Every key of `section` ("audio", "display", …) back to its default.
func reset_section(section: String) -> void:
	for key in DEFAULTS:
		if key.begins_with(section + "/") and not key in KEEP_ON_RESET:
			set_value(key, _default_for(key))
			if _config.has_section_key(section, key.get_slice("/", 1)):
				_config.erase_section_key(section, key.get_slice("/", 1))


## A key's default on this device (phones: bigger battlefield tiles).
func _default_for(key: String) -> Variant:
	if key == "display/battlefield_size" and OS.has_feature("mobile"):
		return BattlefieldLayout.MOBILE_DEFAULT
	return DEFAULTS.get(key)


## Multiplier for every screen shake: 0 with reduce motion, else the shake slider.
func shake_factor() -> float:
	if get_value("accessibility/reduce_motion"):
		return 0.0
	return clampf(float(get_value("display/screen_shake")) / 100.0, 0.0, 1.0)


func reduce_flashing() -> bool:
	return bool(get_value("accessibility/reduce_flashing"))


## The speed every battle starts at (game.gd; its speed button changes only that battle).
func battle_speed() -> float:
	return BATTLE_SPEEDS[clampi(int(get_value("gameplay/battle_speed")), 0, BATTLE_SPEEDS.size() - 1)]


func result_animation_speed() -> float:
	return RESULT_SPEEDS[clampi(int(get_value("accessibility/result_speed")), 0, RESULT_SPEEDS.size() - 1)]


## Window settings only exist on desktop (not Web, not phones).
static func is_desktop() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web")


# --- Applying ----------------------------------------------------------------------

func _apply(key: String) -> void:
	# Training switched back on: every order shows again.
	if key == "gameplay/tutorial" and bool(get_value(key)):
		set_value("gameplay/tutorial_seen", 0)
	var section := key.get_slice("/", 0)
	if section == "audio":
		_apply_audio()
	elif key in ["display/window_mode", "display/resolution", "display/vsync", "display/frame_limit"]:
		_apply_display()
	elif key == "display/captured_tiles":
		for node in get_tree().get_nodes_in_group(GROUP_CAPTURED):
			(node as CanvasItem).visible = bool(get_value(key))
	elif key == "display/track_marks":
		for node in get_tree().get_nodes_in_group(GROUP_MARKS):
			(node as CanvasItem).visible = bool(get_value(key))


func _apply_audio() -> void:
	_set_bus_volume(&"Master", get_value("audio/master"))
	_set_bus_volume(BUS_MUSIC, get_value("audio/music"))
	_set_bus_volume(BUS_SFX, get_value("audio/sfx"))
	_set_bus_volume(BUS_UI, get_value("audio/ui"))
	_set_bus_volume(BUS_VOICE, get_value("audio/voice"))


func _set_bus_volume(bus_name: StringName, percent: Variant) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		return
	var linear := clampf(float(percent) / 100.0, 0.0, 1.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(bus, linear <= 0.0)


func _apply_display() -> void:
	if not is_desktop():
		return
	var touched := false
	for key in ["window_mode", "resolution", "vsync", "frame_limit"]:
		touched = touched or _config.has_section_key("display", key)
	if not touched:
		return  # the project's own window settings until the player changes one
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_value("display/vsync") else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = FRAME_LIMITS[clampi(int(get_value("display/frame_limit")), 0, FRAME_LIMITS.size() - 1)]
	match int(get_value("display/window_mode")):
		0:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			var size: Vector2i = RESOLUTIONS[clampi(int(get_value("display/resolution")), 0, RESOLUTIONS.size() - 1)]
			if size != Vector2i.ZERO:
				DisplayServer.window_set_size(size)
				var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
				DisplayServer.window_set_position(screen.position + (screen.size - size) / 2)
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			DisplayServer.window_set_position(screen.position)
			DisplayServer.window_set_size(screen.size)


## New nodes: sound players to the SFX bus, particle amounts, overlay visibility.
func _on_node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		if node.bus == &"Master":
			node.bus = BUS_SFX
	elif node is CPUParticles2D or node is GPUParticles2D:
		if node.has_meta(&"settings_scaled"):
			return
		node.set_meta(&"settings_scaled", true)
		var factor := _particle_factor()
		if factor <= 0.0:
			node.visible = false
		elif factor < 1.0:
			node.amount = maxi(1, roundi(node.amount * factor))
	elif node is CapturedArea:
		node.add_to_group(GROUP_CAPTURED)
		node.visible = bool(get_value("display/captured_tiles"))
	elif node.name == &"GroundMarks" and node is CanvasItem:
		node.add_to_group(GROUP_MARKS)
		node.visible = bool(get_value("display/track_marks"))


func _particle_factor() -> float:
	var quality := QUALITY_PARTICLES[clampi(int(get_value("display/quality")), 0, 2)]
	return quality * PARTICLES[clampi(int(get_value("display/particles")), 0, 2)]


## Mute everything while the app is in the background (when switched on).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and get_value("audio/mute_in_background"):
		AudioServer.set_bus_mute(0, true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		AudioServer.set_bus_mute(0, float(get_value("audio/master")) <= 0.0)


func _load() -> void:
	_values = DEFAULTS.duplicate()
	# Phones and tablets start with bigger battlefield tiles (until the player picks).
	_values["display/battlefield_size"] = _default_for("display/battlefield_size")
	if _config.load(PATH) != OK:
		_config = ConfigFile.new()
		return
	for key in DEFAULTS:
		var section: String = key.get_slice("/", 0)
		var name: String = key.get_slice("/", 1)
		if _config.has_section_key(section, name):
			var value: Variant = _config.get_value(section, name)
			if typeof(value) == typeof(DEFAULTS[key]) or (DEFAULTS[key] is int and value is float):
				_values[key] = int(value) if DEFAULTS[key] is int else value


func _ensure_bus(bus_name: StringName) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, bus_name)
	AudioServer.set_bus_send(bus, &"Master")
