extends Node2D
## Top-level game screen. Shows the end-of-level result (Panel_result) once the
## battlefield (WarScene) reports that the game is finished: Panel_result holds the
## WinnigOrDefeat scene (scenes/ZGame/WinnigOrDefeat.tscn), which plays the military
## style VICTORY or DEFEAT sequence with the mission's debrief (enemies destroyed,
## defenders deployed / lost, ground captured -> victory stars). Its Restart and Back
## navigate through the global SceneManager.
## result_freeze_delay seconds after the panel appears the battlefield freezes where it
## is (WarScene disabled: units, shots, effects and waves stop, still drawn); the
## result and unlock panels, their animations and input keep working.
##
## Pause menu: Label_close (its frame panel is the button) pauses the SceneTree (every gameplay node inherits the
## pause: movement, firing, projectiles, timers, spawning, effects) and shows
## Panel_Pause (dimmer + PauseCard, sliding in), which alone keeps processing so its
## Button_Resume / Button_Restart / Button_Back stay usable. Restart and Back go through the SceneManager, which starts the next
## scene unpaused.
##
## Stars: on victory the result screen rates the mission from the ground the enemy
## captured, and GameManager.save_victory_result() keeps the best rating in the
## sub-level's "Stars" (GameLevels.json) with that run's EnemiesDestroyed,
## DefendersDeployed, DefendersLost and GroundCaptured (percent).
##
## Unlocks: on victory GameManager.complete_level() saves the mission's
## UnlockDefenderId defender as isEnabled = true and emits defender_unlocked (only when
## it was not unlocked before). Panel_unlock then shows that defender over the result
## (Sprite2D_defenderImage = res://assets/Icons-weapons/<imageName>, Label2_defenderName =
## WeaponName) until the next key press, click or tap. It plays an unlock reveal: the
## backdrop fades in, golden rays spin up behind the disc, the disc pops in, the icon
## turns from a dark silhouette into full colour with a flash and sparkles, "UNLOCKED"
## slams in, the name slides up and "Press any key" blinks. A press during the reveal
## skips to its end; the next one closes the card with a short exit.

@export var war_scene: Node
@export var result_panel: Control
## The WinnigOrDefeat scene inside result_panel (play(won, stats), restart_pressed,
## back_pressed).
@export var result_screen: Control

## Result stings (not positional).
@export var victory_sound: AudioStream = preload("res://audio/ui/victory.wav")
@export var defeat_sound: AudioStream = preload("res://audio/ui/defeat.wav")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var result_volume_db := -2.0
## Input is ignored this long after Panel_unlock appears, so a tap already on its way
## doesn't dismiss it unseen.
@export_range(0.0, 3.0, 0.05, "suffix:s") var unlock_dismiss_delay := 0.5
## Seconds after the result panel appears before the battle freezes (0 = at once,
## negative = never).
@export_range(-1.0, 30.0, 0.1, "suffix:s") var result_freeze_delay := 3.0

@export_group("HUD")
## The budget panel's look for a moment when a card is pressed that the budget can't
## pay for (its normal look is the panel's own style in the scene).
@export var budget_style_alert: StyleBox
## Seconds the budget counter takes to roll to a new value.
@export_range(0.0, 2.0, 0.05, "suffix:s") var budget_count_time := 0.45
## Budget delta label colours: gained (+N) / can't afford (Need N).
@export var budget_gain_color := Color(0.59, 0.77, 0.35)
@export var budget_alert_color := Color(1.0, 0.54, 0.48)
## Wave segment looks (HBoxContainer_progressBar labels): waves still to come, the
## wave being fought, waves done; the last (boss) wave has its own two.
@export var wave_style_upcoming: StyleBox
@export var wave_style_current: StyleBox
@export var wave_style_done: StyleBox
@export var wave_style_boss: StyleBox
@export var wave_style_boss_current: StyleBox
@export var wave_text_upcoming := Color(0.76, 0.66, 0.42)
@export var wave_text_current := Color(0.11, 0.09, 0.04)
@export var wave_text_done := Color(0.43, 0.5, 0.26)
@export var wave_text_boss := Color(1.0, 0.54, 0.48)
@export_group("")

const ICON_DIR := "res://assets/Icons-weapons/"

var game_winning := false
var result_shown := false
## Configuration of the mission chosen on the levels page (GameLevelData's normalised
## sub-level, complete JSON included); empty when the game was started another way
## (e.g. New Game). Not used by the battlefield yet.
var level_config: Dictionary = {}
## Set once Restart or Back is chosen from the pause menu; further taps are ignored.
var pause_action_in_progress := false
## The Defenders entry this victory unlocked ({} when none).
var unlocked_defender: Dictionary = {}
## Box the defender icon is fitted into: the scene's placeholder image size.
var _unlock_icon_box := Vector2.ZERO
var _unlock_shown_at := 0
## The reveal (skippable), the idle loops and the rays drawn behind the disc.
var _unlock_intro: Tween
var _unlock_loops: Array[Tween] = []
var _unlock_rays: Node2D
var _unlock_closing := false

@onready var label_close: Label = find_child("Label_close", true, false)
## The pause button: Label_close's frame panel when it has one (the "X" sits inside
## it), otherwise the label itself. It is what reacts to taps and hides while paused.
@onready var close_button: Control = _close_button_for(label_close)
@onready var panel_pause: Control = get_node_or_null("Screen/Panel_Pause")
## TopMenu progress bars (defined and styled in game.tscn; only their value is set here):
##   ProgressBar_Enemy       enemies added so far / the SubLevel's total
##   ProgressBar_DeathCount  enemies destroyed so far / the SubLevel's total
@onready var progress_bar_enemy: ProgressBar = find_child("ProgressBar_Enemy", true, false)
@onready var progress_bar_death_count: ProgressBar = find_child("ProgressBar_DeathCount", true, false)
## BottomMenu's "Defence Budget" value: WarScene.Total_destroyed_enemy_health, kept
## up to date (found by name, so it may sit in either side container).
@onready var label_budget_value: Label = find_child("Label_budget_value", true, false) as Label
## "+120" / "Need 1800" under the budget value (optional).
@onready var label_budget_delta: Label = find_child("Label_budget_delta", true, false) as Label
## The budget's frame (Label_budget_value's PanelContainer ancestor), flashed on "can't afford".
@onready var budget_panel: Control = _panel_above(label_budget_value)
## Wave bar extras (all optional): "WAVE n/N", the kills position marker, "dead / total".
@onready var label_wave_number: Label = find_child("Label_WaveNumber", true, false) as Label
@onready var wave_marker: Control = find_child("ColorRect_WaveMarker", true, false) as Control
@onready var label_kills: Label = find_child("Label_Kills", true, false) as Label
@onready var label_pause_mission: Label = find_child("Label_PauseMission", true, false) as Label
## Victory unlock card (hidden until a defender is unlocked).
@onready var panel_unlock: Control = get_node_or_null("Screen/Panel_unlock")
@onready var unlock_image: Sprite2D = panel_unlock.find_child("Sprite2D_defenderImage", true, false) as Sprite2D if panel_unlock else null
@onready var unlock_name: Label = panel_unlock.find_child("Label2_defenderName", true, false) as Label if panel_unlock else null
## The wave labels laid over the bars (HBoxContainer_progressBar: Label_EarlyWave,
## Label_MidWave, LabelLateWave, LabelBossWave, in that order). The container's width
## is 100% = the SubLevel's totalEneny; each label is as wide as its wave's share
## (numberOfEnemy / totalEneny), so the four add up to the full width.
@onready var wave_segments: HBoxContainer = find_child("HBoxContainer_progressBar", true, false) as HBoxContainer
## The budget value as shown (it rolls towards the real value).
var _budget_shown := -1.0
var _budget_tween: Tween
var _budget_alert_tween: Tween
var _delta_tween: Tween


## The battle's ground: the active Stage's "TileMap" (GameLevels.json Levels[]).
## CommonBgTiles shows it unless the player chose "Default" for the ground on the
## Settings screen (then their own ground shows), and falls back to its own ground when
## the Stage names none.
func _apply_stage_tile_map() -> void:
	var ground := get_node_or_null("BattlefieldLayer/CommonBgTiles")
	if ground == null or not ground.has_method("set_tile_map"):
		return
	var mission := GameLevelData.resolve_active_sub_level()
	var level: Dictionary = mission.level if mission.ok else {}
	ground.call("set_tile_map", str(level.get("tile_map", "")))


func _ready() -> void:
	_lift_panels_above_battlefield()
	_keep_hud_in_frame()
	level_config = GameLevelData.get_active_sub_level()
	_apply_stage_tile_map()
	if not level_config.is_empty():
		print_verbose("Game: mission %s (stage %s), %d waves, %d enemies" % [level_config.id, level_config.level_id, level_config.waves.size(), level_config.total_enemies])
	result_panel.visible = false
	if result_screen:
		result_screen.connect("restart_pressed", _on_restart_pressed)
		result_screen.connect("back_pressed", _on_back_pressed)
		if result_screen.has_signal("next_pressed"):
			result_screen.connect("next_pressed", _on_next_pressed)
		if result_screen.has_signal("rewarded_pressed"):
			result_screen.connect("rewarded_pressed", _on_rewarded_pressed)
	else:
		push_warning("Game: result_screen (WinnigOrDefeat) is not set; the result has no Restart / Back.")
	_track_defenders()
	_connect_captured_panel()
	_setup_battle_speed()
	_setup_battle_hud()
	_setup_pause_menu()
	if war_scene and war_scene.has_signal("game_finished"):
		war_scene.connect("game_finished", _on_game_finished)
	_connect_enemy_progress()
	_connect_budget_label()
	_setup_unlock_panel()
	var manager := _placement_manager()
	if manager and manager.has_signal("weapon_unaffordable"):
		manager.weapon_unaffordable.connect(_on_weapon_unaffordable)


# --- Panels above the battlefield ------------------------------------------------

## The result, pause and unlock panels move onto their own canvas layer above Screen.
## In Screen they were ordered with the battlefield by z_index only, and aircraft (35),
## missiles (40), lock reticles (50)… outrank them, so they were drawn over the menus.
## A higher CanvasLayer always draws above, whatever z_index the battlefield uses.
func _lift_panels_above_battlefield() -> void:
	var screen := get_node_or_null("Screen") as CanvasLayer
	if screen == null:
		return
	var overlays := CanvasLayer.new()
	overlays.name = "Overlays"
	overlays.layer = screen.layer + 1
	add_child(overlays)
	# In their scene order (result, pause, unlock): the unlock card stays over the result.
	for panel_name in ["Panel_result", "Panel_Pause", "Panel_unlock"]:
		var panel := screen.get_node_or_null(panel_name) as Control
		if panel:
			panel.reparent(overlays, false)


# --- Defender budget ------------------------------------------------------------

## Shows WarScene's Total_destroyed_enemy_health now and on every change (enemy
## destroyed, defender claimed or refunded, new sublevel).
func _connect_budget_label() -> void:
	if label_budget_value == null or war_scene == null or not war_scene.has_signal("destroyed_enemy_health_changed"):
		push_warning("Game: Label_budget_value or the WarScene budget is missing; the defence budget is not shown.")
		return
	war_scene.destroyed_enemy_health_changed.connect(_show_budget)
	_show_budget(war_scene.Total_destroyed_enemy_health)


func _show_budget(total: float) -> void:
	var from := _budget_shown
	_budget_shown = total
	if from < 0.0 or budget_count_time <= 0.0 or not is_inside_tree():
		label_budget_value.text = "%03d" % roundi(total)
		return
	if _budget_tween:
		_budget_tween.kill()
	_budget_tween = create_tween()
	_budget_tween.tween_method(func(value: float): label_budget_value.text = "%03d" % roundi(value),
		from, total, budget_count_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if total > from:
		_show_budget_delta("+%d" % roundi(total - from), budget_gain_color)
		label_budget_value.pivot_offset = label_budget_value.size * 0.5
		var pop := create_tween()
		pop.tween_property(label_budget_value, "scale", Vector2.ONE * 1.18, 0.1)
		pop.tween_property(label_budget_value, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _show_budget_delta(text: String, color: Color) -> void:
	if label_budget_delta == null:
		return
	label_budget_delta.text = text
	label_budget_delta.add_theme_color_override("font_color", color)
	label_budget_delta.modulate.a = 1.0
	if _delta_tween:
		_delta_tween.kill()
	_delta_tween = create_tween()
	_delta_tween.tween_interval(0.8)
	_delta_tween.tween_property(label_budget_delta, "modulate:a", 0.0, 0.3)


## A card was pressed that the budget can't pay for: the budget flashes and shakes.
func _on_weapon_unaffordable(_data: WeaponData, cost: float) -> void:
	_show_budget_delta("Need %d" % ceili(cost), budget_alert_color)
	var panel := budget_panel as Control
	if panel == null:
		return
	# The panel's own look (its style in the scene) is put back after the flash.
	if not panel.has_meta(&"normal_style"):
		panel.set_meta(&"normal_style", panel.get_theme_stylebox("panel"))
	var normal_style: StyleBox = panel.get_meta(&"normal_style")
	if budget_style_alert:
		panel.add_theme_stylebox_override("panel", budget_style_alert)
	if _budget_alert_tween:
		_budget_alert_tween.kill()
	var rest := panel.position.x
	_budget_alert_tween = create_tween()
	for offset in [-6.0, 6.0, -4.0, 3.0, 0.0]:
		_budget_alert_tween.tween_property(panel, "position:x", rest + offset, 0.05)
	_budget_alert_tween.tween_interval(0.1)
	_budget_alert_tween.tween_callback(func(): panel.add_theme_stylebox_override("panel", normal_style))


static func _panel_above(node: Node) -> Control:
	while node:
		node = node.get_parent()
		if node is PanelContainer or node is Panel:
			return node as Control
	return null


# --- Enemy progress bars --------------------------------------------------------

## The WaveDirector (WarScene is ready first) counts for the whole SubLevel:
## total_enemy (GameLevels.json totalEneny), added_enemy_count, dead_enemy_count.
func _connect_enemy_progress() -> void:
	var director: Node = war_scene.get("wave_director") if war_scene else null
	if director == null or progress_bar_enemy == null or progress_bar_death_count == null:
		push_warning("Game: WaveDirector, ProgressBar_Enemy or ProgressBar_DeathCount is missing; the enemy progress bars are not updated.")
		return
	director.sublevel_started.connect(update_enemy_progress_bars.unbind(1))
	director.enemy_added.connect(update_enemy_progress_bars.unbind(1))
	director.enemy_died.connect(update_enemy_progress_bars.unbind(1))
	director.wave_started.connect(func(_index, _name): update_wave_display())
	director.wave_completed.connect(func(_index, _reason): update_wave_display())
	update_enemy_progress_bars()
	_layout_wave_segments(director.total_enemy)
	update_wave_display.call_deferred()


## Sizes the wave labels from the mission's waves (GameLevels.json): label i gets
## container width * wave i's numberOfEnemy / the SubLevel's totalEneny. If the waves
## add up to more than totalEneny, their sum is used instead, so the labels never
## overflow the bar. Rounding leftovers go to the last label, so the shares always
## add up to the container's width; the gaps between labels (the container's
## separation) are taken from the labels evenly. Labels without a wave are hidden; the labels'
## text is left as designed.
func _layout_wave_segments(total_enemy: int) -> void:
	if wave_segments == null:
		push_warning("Game: no HBoxContainer_progressBar; the wave labels are not sized.")
		return
	if level_config.is_empty():
		return
	var waves: Array = level_config.get("waves", [])
	var counts: Array[int] = []
	var wave_sum := 0
	for wave in waves:
		var count := maxi(int(wave.get("number_of_enemies", 0)), 0)
		counts.append(count)
		wave_sum += count
	var total := maxi(total_enemy, int(level_config.get("total_enemies", 0)))
	if wave_sum > total:
		push_warning("Game: the waves add up to %d enemies, more than totalEneny %d; the wave labels use %d as 100%%." % [wave_sum, total, wave_sum])
	var denominator := maxi(maxi(total, wave_sum), 1)
	# The container's designed width (its offsets in game.tscn). Its current size can
	# be wider: unclipped label text grows it past the design before this runs.
	var bar_width: float = wave_segments.offset_right - wave_segments.offset_left
	if bar_width <= 0.0:
		bar_width = wave_segments.size.x
	var labels := wave_segments.get_children().filter(func(child): return child is Label)
	if labels.size() < waves.size():
		push_warning("Game: the mission has %d waves but the progress bar has %d wave labels." % [waves.size(), labels.size()])
	var shown := mini(labels.size(), waves.size())
	var gap := float(wave_segments.get_theme_constant("separation"))
	var gap_share := gap * (shown - 1) / maxf(shown, 1)
	var used := 0.0
	for i in labels.size():
		var label: Label = labels[i]
		label.visible = i < shown
		if not label.visible:
			continue
		var width := floorf(bar_width * counts[i] / denominator)
		# The last label takes the rounding leftover only when the waves fill the bar.
		if i == shown - 1 and wave_sum >= total:
			width = bar_width - used
		used += width
		width = maxf(width - gap_share, 0.0)
		label.clip_text = true
		label.custom_minimum_size.x = width
		label.custom_maximum_size.x = width
	wave_segments.size.x = bar_width


## Both bars use the SubLevel's total enemy count as the denominator.
func update_enemy_progress_bars() -> void:
	var director: Node = war_scene.wave_director
	var total_enemy: int = director.total_enemy
	if total_enemy <= 0:
		progress_bar_enemy.value = 0.0
		progress_bar_death_count.value = 0.0
		return
	progress_bar_enemy.value = clampf(float(director.added_enemy_count) / float(total_enemy) * 100.0, 0.0, 100.0)
	progress_bar_death_count.value = clampf(float(director.dead_enemy_count) / float(total_enemy) * 100.0, 0.0, 100.0)
	if label_kills:
		label_kills.text = "%d / %d" % [director.dead_enemy_count, total_enemy]
	if wave_marker and wave_segments:
		var width: float = wave_segments.offset_right - wave_segments.offset_left
		var share := clampf(float(director.dead_enemy_count) / float(total_enemy), 0.0, 1.0)
		var x := wave_segments.offset_left + width * share - wave_marker.size.x * 0.5
		create_tween().tween_property(wave_marker, "position:x", x, 0.25)


## "WAVE n/N" and each wave segment's look: done, being fought, still to come (the
## last wave is the boss wave and keeps its red look).
func update_wave_display() -> void:
	var director: Node = war_scene.get("wave_director") if war_scene else null
	if director == null:
		return
	var wave_count: int = level_config.get("waves", []).size() if not level_config.is_empty() else 0
	var current: int = director.current_wave
	if label_wave_number:
		label_wave_number.text = "WAVE %d/%d" % [clampi(current + 1, 1, maxi(wave_count, 1)), maxi(wave_count, 1)]
	if wave_segments == null:
		return
	var labels := wave_segments.get_children().filter(func(child): return child is Label)
	for i in labels.size():
		var label: Label = labels[i]
		var boss := i == mini(wave_count, labels.size()) - 1
		var style: StyleBox
		var color: Color
		if boss:
			style = wave_style_boss_current if i == current else wave_style_boss
			color = wave_text_current if i == current and wave_style_boss_current == null else wave_text_boss
		elif i == current:
			style = wave_style_current
			color = wave_text_current
		elif i < current:
			style = wave_style_done
			color = wave_text_done
		else:
			style = wave_style_upcoming
			color = wave_text_upcoming
		if style:
			label.add_theme_stylebox_override("normal", style)
		label.add_theme_color_override("font_color", color)


func _on_game_finished(won: bool) -> void:
	game_winning = won
	show_game_result()


func show_game_result() -> void:
	if result_shown:
		return
	result_shown = true
	_set_time_scale(1.0)  # the result and unlock card play at normal speed
	result_panel.visible = true
	var stats := _mission_stats()
	if game_winning and result_screen and result_screen.has_method("stars_for"):
		stats["stars"] = int(result_screen.call("stars_for", float(stats.ground_held)))
		_save_victory_result(stats)
	if result_screen and "has_next" in result_screen:
		result_screen.set("has_next", game_winning and not next_mission().is_empty())
	var ads := _ads()
	if ads:
		ads.call("mission_finished")
	if result_screen and "has_rewarded" in result_screen:
		result_screen.set("has_rewarded", not game_winning and ads != null and bool(ads.call("is_rewarded_ready")))
	if result_screen:
		result_screen.call("play", game_winning, stats)
	_play_result_sound()
	if result_freeze_delay >= 0.0:
		get_tree().create_timer(result_freeze_delay).timeout.connect(_freeze_battlefield)
	if game_winning and not unlocked_defender.is_empty():
		_show_unlock_panel(unlocked_defender)


## Stops the battle where it is: everything under WarScene stops processing (movement,
## firing, projectiles, effects, waves; their sounds pause) and stays on screen. The
## result and unlock panels and this node are outside it and keep running.
func _freeze_battlefield() -> void:
	if not is_inside_tree() or not is_instance_valid(war_scene):
		return
	war_scene.process_mode = Node.PROCESS_MODE_DISABLED


# --- Mission debrief -------------------------------------------------------------

## Every defender placed this mission (WeaponPlacementManager.placement_confirmed);
## the ones no longer valid at the end were destroyed.
var _deployed_defenders: Array[Node] = []


func _track_defenders() -> void:
	var manager := _placement_manager()
	if manager and manager.has_signal("placement_confirmed"):
		manager.connect("placement_confirmed", func(weapon: Node2D, _data, _tile) -> void:
			_deployed_defenders.append(weapon))


## Bottom-left HUD (CapturedPanel): the ground the defenders hold (blue share) and the
## stars it would earn, updated on every change WeaponPlacementManager reports.
@onready var captured_panel: Control = get_node_or_null("Screen/CapturedPanel")


func _connect_captured_panel() -> void:
	var manager := _placement_manager()
	if captured_panel == null or manager == null or not manager.has_signal("held_ratio_changed"):
		return
	manager.connect("held_ratio_changed", _on_captured_ratio_changed)
	_on_captured_ratio_changed(float(manager.call("get_held_ratio")))


func _on_captured_ratio_changed(ratio: float) -> void:
	if result_shown or not is_instance_valid(captured_panel):
		return
	var stars := 3
	if result_screen and result_screen.has_method("stars_for"):
		stars = int(result_screen.call("stars_for", ratio))
	captured_panel.call("set_ratio", ratio, stars)


func _placement_manager() -> Node:
	return get_tree().get_first_node_in_group(&"weapon_placement_manager")


## The numbers WinnigOrDefeat shows: enemies destroyed (WaveDirector), defenders
## deployed / lost, and the share of the battlefield the enemy holds (CapturedArea),
## which rates a victory.
func _mission_stats() -> Dictionary:
	var director: Node = war_scene.get("wave_director") if war_scene else null
	var lost := 0
	for defender in _deployed_defenders:
		if not is_instance_valid(defender) or defender.is_queued_for_deletion():
			lost += 1
	var manager := _placement_manager()
	return {
		"enemies_destroyed": int(director.dead_enemy_count) if director else 0,
		"defenders_deployed": _deployed_defenders.size(),
		"defenders_lost": lost,
		"ground_captured": float(manager.call("get_captured_ratio")) if manager and manager.has_method("get_captured_ratio") else 0.0,
		"ground_held": float(manager.call("get_held_ratio")) if manager and manager.has_method("get_held_ratio") else 0.0,
	}


## Writes the victory into the mission's SubLevel item in GameLevels.json: "Stars"
## and EnemiesDestroyed, DefendersDeployed, DefendersLost, GroundCaptured (percent).
## GameManager keeps the best rating. Skipped when the game was not started from a
## mission.
func _save_victory_result(stats: Dictionary) -> void:
	var director: Node = war_scene.get("wave_director") if war_scene else null
	if director == null or int(director.level_id) < 0 or int(director.sub_level_id) < 0:
		return
	var debrief := {
		GameLevelData.KEY_ENEMIES_DESTROYED: int(stats.enemies_destroyed),
		GameLevelData.KEY_DEFENDERS_DEPLOYED: int(stats.defenders_deployed),
		GameLevelData.KEY_DEFENDERS_LOST: int(stats.defenders_lost),
		GameLevelData.KEY_GROUND_CAPTURED: roundi(float(stats.ground_captured) * 100.0),
	}
	if not GameManager.save_victory_result(int(director.level_id), int(director.sub_level_id), int(stats.stars), debrief):
		push_error("Game: the victory could not be saved for LevelId %d, SublevelId %d." % [director.level_id, director.sub_level_id])


# --- Defender unlock -----------------------------------------------------------

func _setup_unlock_panel() -> void:
	if panel_unlock == null:
		push_warning("Game: Panel_unlock is missing; unlocked defenders are saved but not shown.")
		return
	panel_unlock.visible = false
	var hint := _unlock_hint() as Label
	if hint and DisplayServer.is_touchscreen_available():
		hint.text = "Tap to continue"
	if unlock_image and unlock_image.texture:
		_unlock_icon_box = unlock_image.texture.get_size() * unlock_image.scale.abs()
	GameManager.defender_unlocked.connect(_on_defender_unlocked)


## GameManager saved a defender as unlocked (during this victory, before the result).
func _on_defender_unlocked(defender_id: int) -> void:
	for entry in GameManager.get_defenders():
		if entry is Dictionary and entry.get(GameManager.KEY_DEFENDER_ID) == defender_id:
			unlocked_defender = entry
			return


func _show_unlock_panel(entry: Dictionary) -> void:
	if panel_unlock == null:
		return
	if unlock_name:
		unlock_name.text = str(entry.get("WeaponName", ""))
	if unlock_image:
		var image_name: Variant = entry.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		var texture: Texture2D = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		if texture:
			unlock_image.texture = texture
			if _unlock_icon_box != Vector2.ZERO:
				var size := texture.get_size()
				unlock_image.scale = Vector2.ONE * minf(_unlock_icon_box.x / size.x, _unlock_icon_box.y / size.y)
		else:
			push_warning("Game: no icon for unlocked defender \"%s\" (imageName = %s)." % [entry.get("WeaponName", "?"), image_name])
		unlock_image.visible = texture != null
	panel_unlock.visible = true
	_unlock_shown_at = Time.get_ticks_msec()
	_animate_unlock_panel()


## "Press any key": the first key press, click or tap closes the unlock card (and goes
## no further), showing the result panel beneath it.
func _input(event: InputEvent) -> void:
	if panel_unlock == null or not panel_unlock.visible:
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or ((event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	if Time.get_ticks_msec() - _unlock_shown_at < int(unlock_dismiss_delay * 1000.0):
		return
	if _unlock_intro and _unlock_intro.is_valid() and _unlock_intro.is_running():
		_unlock_intro.custom_step(60.0)  # skip to the end of the reveal
	else:
		_close_unlock_panel()


# --- Unlock card animation ---------------------------------------------------

func _unlock_disc() -> Control:
	return panel_unlock.get_node_or_null("HBoxContainer/Panel") as Control


func _unlock_banner() -> Control:
	var disc := _unlock_disc()
	return disc.get_node_or_null("Label") as Control if disc else null


func _unlock_hint() -> Control:
	return panel_unlock.get_node_or_null("Label") as Control


## The reveal, then idle loops. Every part is optional (missing nodes are skipped).
func _animate_unlock_panel() -> void:
	_stop_unlock_animation()
	_unlock_closing = false
	var disc := _unlock_disc()
	var banner := _unlock_banner()
	var hint := _unlock_hint()
	# Start states (applied now, before the first frame is drawn).
	panel_unlock.modulate.a = 0.0
	for part: CanvasItem in [disc, banner, unlock_name, hint]:
		if part:
			part.modulate.a = 0.0
	var icon_scale := unlock_image.scale if unlock_image else Vector2.ONE
	if unlock_image:
		unlock_image.modulate = Color.BLACK
		unlock_image.scale = icon_scale * 0.6
	# Sizes and positions are known once the containers have laid the card out.
	await get_tree().process_frame
	if not panel_unlock.visible:
		return
	var name_rest := unlock_name.position if unlock_name else Vector2.ZERO
	if disc:
		disc.pivot_offset = disc.size * 0.5
		disc.scale = Vector2.ONE * 0.2
		disc.rotation = deg_to_rad(-12.0)
	if banner:
		banner.pivot_offset = banner.size * 0.5
		banner.scale = Vector2.ONE * 2.4
	if unlock_name:
		unlock_name.position = name_rest + Vector2(0, 20)
	_unlock_rays = _make_unlock_rays(disc)

	var t := create_tween()
	_unlock_intro = t
	# 1. backdrop
	t.tween_property(panel_unlock, "modulate:a", 1.0, 0.25)
	# 2. rays + 3. disc pop
	if _unlock_rays:
		t.parallel().tween_property(_unlock_rays, "modulate:a", 1.0, 0.5).set_delay(0.1)
		t.parallel().tween_property(_unlock_rays, "scale", Vector2.ONE, 0.6).set_delay(0.1) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if disc:
		t.parallel().tween_property(disc, "modulate:a", 1.0, 0.15).set_delay(0.15)
		t.parallel().tween_property(disc, "scale", Vector2.ONE, 0.45).set_delay(0.15) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(disc, "rotation", 0.0, 0.45).set_delay(0.15) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 4. icon: silhouette -> flash -> full colour, with a bounce and sparkles
	if unlock_image:
		t.tween_property(unlock_image, "modulate", Color(2.2, 2.0, 1.4), 0.12)
		t.parallel().tween_property(unlock_image, "scale", icon_scale * 1.15, 0.12)
		t.tween_callback(func(): _unlock_sparkles(unlock_image.position))
		t.tween_property(unlock_image, "modulate", Color.WHITE, 0.3)
		t.parallel().tween_property(unlock_image, "scale", icon_scale, 0.5) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	# 5. "UNLOCKED" slams in, the disc shudders
	if banner:
		t.parallel().tween_property(banner, "modulate:a", 1.0, 0.1).set_delay(0.12)
		t.parallel().tween_property(banner, "scale", Vector2.ONE, 0.16).set_delay(0.12) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_callback(func():
			_play_unlock_sound("res://audio/impacts/heavy_impact_1.wav", -2.0, 0.9)
			_shudder(disc))
	# 6. name slides up
	if unlock_name:
		t.tween_property(unlock_name, "modulate:a", 1.0, 0.25)
		t.parallel().tween_property(unlock_name, "position", name_rest, 0.3) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# 7. hint
	if hint:
		t.tween_property(hint, "modulate:a", 1.0, 0.3).set_delay(0.2)
	t.tween_callback(_start_unlock_loops.bind(icon_scale))


## Gentle loops once the reveal is done: glowing disc, bobbing icon, blinking hint.
func _start_unlock_loops(icon_scale: Vector2) -> void:
	var disc := _unlock_disc()
	var hint := _unlock_hint()
	if unlock_image:
		unlock_image.scale = icon_scale
	if disc:
		var glow := create_tween().set_loops()
		glow.tween_property(disc, "self_modulate", Color(1.3, 1.2, 0.9), 0.8).set_trans(Tween.TRANS_SINE)
		glow.tween_property(disc, "self_modulate", Color.WHITE, 0.8).set_trans(Tween.TRANS_SINE)
		_unlock_loops.append(glow)
	if unlock_image:
		var rest := unlock_image.position
		var bob := create_tween().set_loops()
		bob.tween_property(unlock_image, "position", rest + Vector2(0, -6), 0.9).set_trans(Tween.TRANS_SINE)
		bob.tween_property(unlock_image, "position", rest, 0.9).set_trans(Tween.TRANS_SINE)
		_unlock_loops.append(bob)
	if hint:
		var blink := create_tween().set_loops()
		blink.tween_property(hint, "modulate:a", 0.25, 0.6)
		blink.tween_property(hint, "modulate:a", 1.0, 0.6)
		_unlock_loops.append(blink)


## Golden rays behind the disc, spinning slowly while the card is open.
func _make_unlock_rays(disc: Control) -> Node2D:
	if disc == null:
		return null
	var rays := Node2D.new()
	rays.name = "UnlockRays"
	panel_unlock.add_child(rays)
	panel_unlock.move_child(rays, 0)  # behind the disc
	rays.position = disc.get_global_rect().get_center() - panel_unlock.get_global_rect().position
	rays.modulate.a = 0.0
	rays.scale = Vector2.ONE * 0.3
	var radius := maxf(disc.size.x, disc.size.y) * 1.1
	rays.draw.connect(func():
		var count := 16
		for i in count:
			var a := TAU * i / count
			var half := TAU / count * 0.22
			rays.draw_colored_polygon(PackedVector2Array([Vector2.ZERO,
				Vector2.from_angle(a - half) * radius, Vector2.from_angle(a + half) * radius]),
				Color(1.0, 0.72, 0.2, 0.22))
		rays.draw_circle(Vector2.ZERO, radius * 0.62, Color(1.0, 0.75, 0.25, 0.12)))
	rays.queue_redraw()
	var spin := create_tween().set_loops()
	spin.tween_property(rays, "rotation", TAU, 14.0).from(0.0)
	_unlock_loops.append(spin)
	return rays


func _unlock_sparkles(at: Vector2) -> void:
	var disc := _unlock_disc()
	if disc == null:
		return
	var sparks := CPUParticles2D.new()
	sparks.one_shot = true
	sparks.explosiveness = 0.9
	sparks.amount = 36
	sparks.lifetime = 0.8
	sparks.position = at
	sparks.direction = Vector2.UP
	sparks.spread = 180.0
	sparks.initial_velocity_min = 140.0
	sparks.initial_velocity_max = 320.0
	sparks.gravity = Vector2(0, 180)
	sparks.damping_min = 60.0
	sparks.damping_max = 120.0
	sparks.scale_amount_min = 3.0
	sparks.scale_amount_max = 7.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	fade.set_color(1, Color(1.0, 0.6, 0.1, 0.0))
	sparks.color_ramp = fade
	disc.add_child(sparks)
	sparks.emitting = true
	sparks.finished.connect(sparks.queue_free)


func _shudder(target: Control) -> void:
	if target == null:
		return
	var shake := create_tween()
	for angle in [3.0, -2.5, 1.5, -1.0, 0.0]:
		shake.tween_property(target, "rotation", deg_to_rad(angle), 0.04)


func _play_unlock_sound(path: String, volume_db: float, pitch: float) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = load(path)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


## Short exit (the card shrinks and fades), then the result panel beneath it.
func _close_unlock_panel() -> void:
	if _unlock_closing:
		return
	_unlock_closing = true
	var disc := _unlock_disc()
	var out := create_tween().set_parallel()
	out.tween_property(panel_unlock, "modulate:a", 0.0, 0.2)
	if disc:
		out.tween_property(disc, "scale", Vector2.ONE * 0.8, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	out.chain().tween_callback(func():
		panel_unlock.visible = false
		panel_unlock.modulate.a = 1.0
		_stop_unlock_animation())


func _stop_unlock_animation() -> void:
	if _unlock_intro and _unlock_intro.is_valid():
		_unlock_intro.kill()
	for loop in _unlock_loops:
		if loop and loop.is_valid():
			loop.kill()
	_unlock_loops.clear()
	if is_instance_valid(_unlock_rays):
		_unlock_rays.queue_free()
	_unlock_rays = null


# --- Pause menu --------------------------------------------------------------

func _setup_pause_menu() -> void:
	if label_close == null or panel_pause == null:
		push_warning("Game: Label_close or Panel_Pause is missing; the pause menu is unavailable.")
		return
	_hide_pause_panel()
	# Only the pause menu keeps running while the tree is paused.
	panel_pause.process_mode = Node.PROCESS_MODE_ALWAYS
	# The whole frame is the button; the X inside lets taps through to it.
	label_close.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_make_clickable(close_button, _on_close_pressed)
	_make_clickable(_find_either(panel_pause, "Button_Resume", "Label_Resume"), resume_game)
	_make_clickable(_find_either(panel_pause, "Button_Restart", "Label_restart"), restart_game)
	_make_clickable(_find_either(panel_pause, "Button_Back", "Label_back"), navigate_back)
	var settings_button := panel_pause.find_child("Button_Settings", true, false) as Control
	if settings_button:
		_make_clickable(settings_button, open_settings)
	for button in panel_pause.find_children("*", "BaseButton", true, false):
		MenuButtonFX.attach(button)


static func _find_either(root: Node, first: String, second: String) -> Control:
	var node := root.find_child(first, true, false) as Control
	return node if node else root.find_child(second, true, false) as Control


func _on_close_pressed() -> void:
	pause_game()


## Freezes the game exactly where it is and opens the pause menu.
func pause_game() -> void:
	if get_tree().paused or result_shown or SceneManager.is_transitioning:
		return
	get_tree().paused = true
	_set_time_scale(1.0)  # the pause menu animates at normal speed
	_show_pause_panel()


# --- Battle HUD: HQ bar, wave banner, entry arrows, health colours, reward pops -------

const RewardPop := preload("res://Scripts/Game/reward_pop.gd")
const HealthBarTint := preload("res://Scripts/Game/health_bar_tint.gd")
## Bottom centre, above the wave bar: HQ health (HqBar) and, at each wave start, the
## wave banner in the same spot (WaveBanner; the HQ bar steps aside meanwhile).
@onready var hq_bar: Control = get_node_or_null("Screen/HqBar")
@onready var wave_banner: Control = get_node_or_null("Screen/WaveBanner")


func _setup_battle_hud() -> void:
	if war_scene == null:
		return
	if hq_bar:
		hq_bar.call("watch", war_scene.get("sector"))
	var danger_edge := get_node_or_null(^"Screen/HqDangerEdge")
	if danger_edge:
		danger_edge.call("watch", war_scene.get("sector"))
	var director: Node = war_scene.get("wave_director")
	if wave_banner and director:
		director.connect("wave_started", func(index: int, _name: String) -> void: _announce_wave(index))
		var ground: Node = war_scene.get("war_ground")
		if ground and ground.has_signal("enemy_spawned"):
			ground.connect("enemy_spawned", func(enemy: Node2D, _planned: bool) -> void:
				if is_instance_valid(enemy) and enemy.is_inside_tree():
					wave_banner.call("add_entry_arrow", enemy.get_global_transform_with_canvas().origin.y))
		# The first wave may already have started while WarScene got ready.
		if int(director.get("current_wave")) >= 0:
			_announce_wave.call_deferred(int(director.get("current_wave")))
	_setup_next_wave_button(director)
	_setup_remove_button()
	# Radio callouts (BattleVoice): waves, aircraft, HQ hits, kills, victory / defeat.
	var voice := BattleVoice.new()
	voice.name = "BattleVoice"
	add_child(voice)
	voice.watch(war_scene, _placement_manager())
	# Training (TutorialDirector): missions 1-1 and 1-2, and a few field tips in later
	# missions; frees itself when it has nothing left to show.
	var training := TutorialDirector.new()
	training.name = "TutorialDirector"
	var screen_layer := get_node_or_null(^"Screen") as CanvasLayer
	training.layer = screen_layer.layer if screen_layer else 5
	add_child(training)
	training.watch(self, war_scene, _placement_manager())
	# Only the nearest few engine / rotor loops are heard (EngineLoopLimiter).
	var engines := EngineLoopLimiter.new()
	engines.name = "EngineLoopLimiter"
	add_child(engines)
	var tint := HealthBarTint.new()
	tint.name = "HealthBarTint"
	add_child(tint)
	tint.tint_existing(war_scene)
	if war_scene.has_signal("enemy_reward"):
		war_scene.connect("enemy_reward", func(amount: float, at: Vector2) -> void:
			RewardPop.spawn(war_scene, at, amount))


func _announce_wave(index: int) -> void:
	if result_shown or wave_banner == null:
		return
	var director: Node = war_scene.get("wave_director") if war_scene else null
	var total := (director.get("waves") as Array).size() if director else 0
	var stats: Array = director.get("wave_stats") if director else []
	var enemies := int(stats[index].get("expected", 0)) if index < stats.size() else 0
	wave_banner.call("show_wave", index, total, enemies)
	if hq_bar:
		hq_bar.call("hide_for", float(wave_banner.call("banner_time")))


# --- Next wave: countdown, "send now" button, deployment phase ---------------------

## The countdown / "send next wave now" button (NextWaveButton.tscn). Added here, not in
## game.tscn, so the scene stays as designed; its size, place and font are in its own
## scene. WaveDirector owns the countdown, WarScene pays the early bonus.
const NEXT_WAVE_BUTTON := preload("res://scenes/ZGame/NextWaveButton.tscn")
var next_wave_button: Button
## The button's offsets as designed in its scene (left, top, right, bottom):
## _place_next_wave_button() moves it from there.
var _next_wave_offsets := Vector4.ZERO


func _setup_next_wave_button(director: Node) -> void:
	var screen := get_node_or_null(^"Screen")
	if screen == null or director == null or not war_scene.has_method("send_next_wave_now"):
		return
	next_wave_button = NEXT_WAVE_BUTTON.instantiate() as Button
	screen.add_child(next_wave_button)
	next_wave_button.call("watch", war_scene)
	next_wave_button.pressed.connect(_on_next_wave_pressed)
	MenuButtonFX.attach(next_wave_button)
	_next_wave_offsets = Vector4(next_wave_button.offset_left, next_wave_button.offset_top,
		next_wave_button.offset_right, next_wave_button.offset_bottom)
	# Deferred: the battlefield is laid out for the screen first.
	_place_next_wave_button.call_deferred()
	if director.has_signal("countdown_started"):
		director.connect("countdown_started", _on_wave_countdown_started)
		# The deployment countdown may already be running while WarScene got ready.
		var countdown: Dictionary = director.call("get_countdown")
		if countdown.get("kind", "none") == "deploy":
			_on_wave_countdown_started.call_deferred("deploy", float(countdown.get("seconds", 0.0)))


## Keeps the button on the left edge of the HUD frame (_fit_hud) and level with the
## middle of the play area: its scene puts it at the middle of the screen, and the
## battlefield sits a little higher, between the top bar and the bottom strip.
func _place_next_wave_button() -> void:
	if next_wave_button == null or not is_instance_valid(next_wave_button):
		return
	var shift_y := 0.0
	var ground: Node = war_scene.get("war_ground") if war_scene else null
	if ground is CanvasItem and ground.has_method("get_battlefield_rect"):
		var item := ground as CanvasItem
		# The battlefield's centre (WarGround's global space) in screen coordinates.
		var rect: Rect2 = ground.call("get_battlefield_rect")
		var local_centre: Vector2 = item.get_global_transform().affine_inverse() * rect.get_center()
		var on_screen: Vector2 = item.get_global_transform_with_canvas() * local_centre
		shift_y = on_screen.y - get_viewport().get_visible_rect().size.y * 0.5
	next_wave_button.offset_left = _next_wave_offsets.x + _hud_left
	next_wave_button.offset_right = _next_wave_offsets.z + _hud_left
	next_wave_button.offset_top = _next_wave_offsets.y + shift_y
	next_wave_button.offset_bottom = _next_wave_offsets.w + shift_y


## The shovel (Screen/RemoveButton in game.tscn, a RemoveButton.tscn instance), bottom
## right above the speed button: removes one of the player's defenders and gives its
## health left back to the supply. Move or resize it in the scene; it keeps to the HUD
## frame with the speed button (_keep_hud_in_frame).
@onready var remove_button: TextureButton = get_node_or_null("Screen/RemoveButton") as TextureButton


func _setup_remove_button() -> void:
	var manager := _placement_manager()
	if remove_button == null:
		return
	if manager == null or not manager.has_method("start_removal"):
		remove_button.hide()
		return
	remove_button.call("watch", manager)
	# "+N" where the defender was dug out, like an enemy's reward.
	manager.connect("defender_removed", func(weapon: Node2D, refund: float) -> void:
		if refund > 0.0 and is_instance_valid(weapon):
			RewardPop.spawn(war_scene, weapon.global_position, refund))
	if war_scene and war_scene.has_signal("game_finished"):
		war_scene.connect("game_finished", func(_won: bool) -> void: manager.call("cancel_removal"))


## Deployment phase before the first wave: announced in the wave banner's box.
func _on_wave_countdown_started(kind: String, seconds: float) -> void:
	if kind != "deploy" or result_shown or wave_banner == null:
		return
	wave_banner.call("show_message", "DEPLOY DEFENCES", "FIRST WAVE IN %d s" % roundi(seconds))
	if hq_bar:
		hq_bar.call("hide_for", float(wave_banner.call("banner_time")))


func _on_next_wave_pressed() -> void:
	if get_tree().paused or result_shown or war_scene == null:
		return
	war_scene.call("send_next_wave_now")


# --- Battle speed ----------------------------------------------------------------

## The battle runs at `battle_speed` (Engine.time_scale): it starts at Settings
## "Default battle speed" and SpeedButton / SPACE cycle 1x -> 1.5x -> 2x for this
## battle only. Physics ticks rise by the same factor so each physics step stays as
## short as at 1x. Paused, on the result screen and after leaving, it is 1x.
var battle_speed := 1.0
@onready var speed_button: Button = get_node_or_null("Screen/SpeedButton") as Button
@onready var _base_physics_ticks: int = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))


func _setup_battle_speed() -> void:
	var settings := get_node_or_null(^"/root/Settings")
	battle_speed = float(settings.call("battle_speed")) if settings else 1.0
	if speed_button:
		speed_button.pressed.connect(cycle_battle_speed)
		MenuButtonFX.attach(speed_button)
	_apply_battle_speed()


## Next speed (1x -> 1.5x -> 2x -> 1x), for this battle only.
func cycle_battle_speed() -> void:
	if get_tree().paused or result_shown:
		return
	var speeds: Array[float] = [1.0, 1.5, 2.0]  # Settings.BATTLE_SPEEDS
	var index := speeds.find(battle_speed)
	battle_speed = float(speeds[(index + 1) % speeds.size()])
	_apply_battle_speed()


func _apply_battle_speed() -> void:
	if speed_button:
		speed_button.call("set_speed", battle_speed)
	if get_tree().paused or result_shown:
		return
	_set_time_scale(battle_speed)


func _set_time_scale(speed: float) -> void:
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = maxi(1, roundi(_base_physics_ticks * speed))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if not get_tree().paused and not result_shown:
			get_viewport().set_input_as_handled()
			cycle_battle_speed()


## Leaving the battle (restart, back to menu): menus always run at normal speed.
func _exit_tree() -> void:
	_set_time_scale(1.0)


## Settings over the paused battle; closing it shows the pause menu again.
const SETTINGS_SCENE := "res://scenes/Settings/Settings.tscn"
var _settings_page: Node


func open_settings() -> void:
	if not get_tree().paused or pause_action_in_progress or is_instance_valid(_settings_page):
		return
	var scene := load(SETTINGS_SCENE) as PackedScene
	if scene == null:
		push_warning("Game: %s is missing." % SETTINGS_SCENE)
		return
	_settings_page = scene.instantiate()
	add_child(_settings_page)
	panel_pause.visible = false
	_settings_page.call("open_overlay")
	_settings_page.tree_exited.connect(func() -> void:
		if is_instance_valid(panel_pause) and get_tree() and get_tree().paused:
			panel_pause.visible = true)


## Settings "Pause when the app loses focus": the battle pauses (pause menu open)
## when the player switches away or the phone locks.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_FOCUS_OUT and what != NOTIFICATION_APPLICATION_PAUSED:
		return
	var settings := get_node_or_null(^"/root/Settings")
	if settings and settings.call("get_value", "gameplay/pause_on_focus_loss") and is_node_ready():
		pause_game()


## Closes the pause menu and carries on from the frozen state.
func resume_game() -> void:
	if not get_tree().paused or pause_action_in_progress:
		return
	_hide_pause_panel()
	get_tree().paused = false
	_apply_battle_speed()


## A completely fresh game.tscn. The game stays frozen during the fade; the
## SceneManager unpauses once the new copy is in place.
func restart_game() -> void:
	if pause_action_in_progress:
		return
	pause_action_in_progress = true
	SceneManager.restart_current_scene()


## Back to the scene that opened the game (from the SceneManager's history).
func navigate_back() -> void:
	if pause_action_in_progress:
		return
	if not SceneManager.can_go_back():
		push_warning("Game: no previous scene to go back to.")
		return
	pause_action_in_progress = true
	SceneManager.go_back()


func _show_pause_panel() -> void:
	if label_pause_mission:
		label_pause_mission.text = _mission_line()
	panel_pause.show()
	close_button.hide()
	# Slide/fade in (the panel keeps processing while the tree is paused). The card's
	# centring container is moved, so its layout in the scene stays as designed.
	var holder := panel_pause.find_child("CenterContainer", false, false) as Control
	panel_pause.modulate.a = 0.0
	var show := panel_pause.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	show.tween_property(panel_pause, "modulate:a", 1.0, 0.2)
	if holder:
		show.tween_property(holder, "offset_top", 0.0, 0.25).from(40.0)
		show.tween_property(holder, "offset_bottom", 0.0, 0.25).from(40.0)
	var first := _find_either(panel_pause, "Button_Resume", "Label_Resume")
	if first and first.focus_mode != Control.FOCUS_NONE:
		first.grab_focus.call_deferred()


## "BOOT CAMP · MISSION 1-3 · WAVE 2/4" for the pause card.
func _mission_line() -> String:
	var parts: PackedStringArray = []
	if not level_config.is_empty():
		var data := GameLevelData.get_shared()
		var level: Dictionary = data.get_level_by_id(level_config.level_id) if data else {}
		if not level.is_empty():
			parts.append(str(level.get("name", "")).to_upper())
			var stage := (data.levels.find(level) + 1) if "levels" in data else 0
			var mission: int = level.get("sub_levels", []).find(data.get_sub_level_by_id(level_config.id)) + 1
			if mission > 0:
				parts.append("MISSION %s%d" % [("%d-" % stage) if stage > 0 else "", mission])
	if label_wave_number:
		parts.append(label_wave_number.text)
	return "  ·  ".join(parts)


func _hide_pause_panel() -> void:
	panel_pause.hide()
	close_button.show()


# --- Result panel --------------------------------------------------------------

func _on_restart_pressed() -> void:
	_leave_result(SceneManager.restart_current_scene)


func _on_back_pressed() -> void:
	if SceneManager.can_go_back():
		_leave_result(SceneManager.go_back)


## The Ads autoload, or null (not in the project).
func _ads() -> Node:
	return get_node_or_null("/root/Ads")


## Leaving the result screen: Ads may show an interstitial first (when one is due),
## then `go` runs. Only one press counts.
var _leaving := false

func _leave_result(go: Callable) -> void:
	if _leaving or SceneManager.is_transitioning:
		return
	_leaving = true
	var ads := _ads()
	if ads:
		ads.call("maybe_show_interstitial", go)
	else:
		go.call()


## RETRY +25% (defeat): a rewarded ad; once earned, this mission restarts with the
## bonus Supply (Ads.take_supply_bonus, applied by WarScene). Closed early: nothing.
func _on_rewarded_pressed() -> void:
	var ads := _ads()
	if _leaving or ads == null:
		return
	ads.call("show_rewarded", func() -> void: ads.call("grant_supply_bonus"),
		func(earned: bool) -> void:
			if earned:
				_leaving = true
				SceneManager.restart_current_scene()
			elif result_screen and "has_rewarded" in result_screen:
				result_screen.get("label_rewarded").visible = bool(ads.call("is_rewarded_ready")))


const WEAPON_SELECTOR_SCENE := "res://scenes/WeaponSelector/WeaponSelector.tscn"


## NEXT (victory): the following mission becomes the active one and its Weapon
## Selector opens in the game's place, so the selector's Back leads to the mission map.
func _on_next_pressed() -> void:
	if SceneManager.is_transitioning:
		return
	var next := next_mission()
	if next.is_empty():
		return
	_leave_result(func() -> void:
		GameLevelData.set_active_sub_level(int(next.level_id), int(next.sub_level_id))
		SceneManager.replace_scene(WEAPON_SELECTOR_SCENE))


## The mission right after this one in GameLevels.json order (the next of the stage,
## else the first of the next stage) as {level_id, sub_level_id}, or {} when there is
## none, it isn't valid or its stage is still locked (star gate).
func next_mission() -> Dictionary:
	var director: Node = war_scene.get("wave_director") if war_scene else null
	if director == null:
		return {}
	var data := GameLevelData.get_shared()
	var found := false
	for stage in data.levels.size():
		var level: Dictionary = data.levels[stage]
		for sub in level.get("sub_levels", []):
			if found:
				if not sub.get("valid", true) or not data.is_stage_unlocked(stage):
					return {}
				return {"level_id": int(level.id), "sub_level_id": int(sub.id)}
			found = int(level.id) == int(director.level_id) and int(sub.id) == int(director.sub_level_id)
	return {}


# --- HUD frame -------------------------------------------------------------------

## Like the Weapon Selector, the battle screen keeps its HUD inside one centred frame:
## the 1920-wide design area (ScreenFit.design_offset), moved further in where the
## device's safe area (notch, rounded corners) needs more. On a wider phone the
## strips either side show only the battlefield's surrounding ground, so nothing sits
## under the screen's corners. The top bar / wave bar (Screen/VBoxContainer) narrow
## to the frame, so the play area, and with it the battlefield, centres inside it too
## (WarScene follows play_area.resized). Offsets in the scenes are the design; the
## frame margins are added to them here.
var _hud_left := 0.0
var _hud_right := 0.0
var _hud_items: Array[Control] = []
var _hud_offsets: Array[Vector2] = []  # each item's designed offset_left / offset_right


func _keep_hud_in_frame() -> void:
	for path in [^"Screen/VBoxContainer", ^"Screen/CapturedPanel", ^"Screen/SpeedButton", ^"Screen/RemoveButton"]:
		var item := get_node_or_null(path) as Control
		if item:
			_hud_items.append(item)
			_hud_offsets.append(Vector2(item.offset_left, item.offset_right))
	get_viewport().size_changed.connect(_fit_hud)
	_fit_hud()


func _fit_hud() -> void:
	var screen := get_node_or_null(^"Screen/VBoxContainer") as Control
	if screen == null:
		return
	var rect := ScreenFit.visible_rect(screen)
	var design := ScreenFit.design_offset(screen)
	var inset := ScreenFit.safe_margins(self)
	_hud_left = maxf(design.x - rect.position.x, inset.x)
	_hud_right = maxf(rect.end.x - (design.x + ScreenFit.DESIGN_SIZE.x), inset.z)
	for i in _hud_items.size():
		var item := _hud_items[i]
		if not is_instance_valid(item):
			continue
		# Stretched across (the bars) moves both edges in; a corner item moves with its side.
		var on_left := item.anchor_left < 0.5
		var on_right := item.anchor_right > 0.5
		item.offset_left = _hud_offsets[i].x + (_hud_left if on_left else -_hud_right)
		item.offset_right = _hud_offsets[i].y + (_hud_left if not on_right else -_hud_right)
	if next_wave_button:
		_place_next_wave_button()


static func _close_button_for(label: Label) -> Control:
	if label == null:
		return null
	var frame := label.get_parent() as Control
	return frame if frame and frame.get_child_count() == 1 else label


## Labels ignore the mouse by default: let this one react to a click or tap. A Button
## simply calls `on_pressed` when pressed.
## Repeated clicks are ignored by SceneManager while a transition is running.
func _make_clickable(label: Control, on_pressed: Callable) -> void:
	if label == null:
		push_warning("Game: a menu label is missing; check the scene.")
		return
	if label is BaseButton:
		(label as BaseButton).pressed.connect(on_pressed)
		return
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	label.gui_input.connect(func(event: InputEvent) -> void:
		# Touch arrives as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
		# raw touch is used only when that emulation is off, so a tap triggers once.
		var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var touch: bool = event is InputEventScreenTouch and event.pressed \
				and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
		if mouse_click or touch:
			label.accept_event()
			on_pressed.call())


func _play_result_sound() -> void:
	var sound := victory_sound if game_winning else defeat_sound
	if sound == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = sound
	player.volume_db = result_volume_db
	if AudioServer.get_bus_index(&"UI") >= 0:
		player.bus = &"UI"  # Settings: Interface sounds
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
