extends Node2D
## Mission selection page ("Operations map"), built from GameLevels.json (through
## GameLevelData, which loads and parses the file once and is shared with the rest of
## the game). Every look lives in the scenes (StyleBoxes, colours, fonts) or in
## Game_theme.tres; this script fills values. Nodes are found by name.
##
## Header
##   Button_Menu            back to the page that opened this one
##   Label_campaign /       missions cleared over all stages
##   ProgressBar_campaign
##   Label_star_total       stars earned / possible over all stages
##   Button_Settings        the settings page (Back returns here)
## VBoxContainer_stages     one ItemStageOrLevel tab per level in the JSON; tapping one
##                          shows its missions (locked ones shake)
## Mission panel            Label_Stage_1_Statge_name / Label_Stage_1_status (heading)
##                          and GridContainer_missions: one ItemSubLevel tile per
##                          sub-level of the selected stage; tapping a playable one
##                          chooses it (sealed ones shake)
## Dossier                  the chosen mission: Label_operation, Label_operation_info,
##                          Label_waves / Label_hostiles / Label_supply, ground and air
##                          hostiles (Label_ground / Label_air, from the waves' Enemy
##                          Count and the enemies' type), Label_air_hint, the reward
##                          (TextureRect_reward / Label_reward: the defender that
##                          UnlockDefenderId unlocks), the best result (Best_star1..3,
##                          Label_best_note) and the saved debrief (HBoxContainer_debrief)
##   Button_Recruit /       the difficulty mode (Difficulty, saved in Settings) for every
##   Button_Soldier /       battle; Label_difficulty_hint says what it changes, and
##   Button_Veteran         Label_supply follows it. The first time this page opens, a
##                          question ("New to tower defence?") picks Recruit or Soldier.
##   Button_Select_Weapons  hands the chosen mission to the game and opens the weapon
##                          selector (through the global SceneManager)

## The user picked a sub-level; `data` is its normalised JSON configuration.
signal sub_level_selected(stage_index: int, sub_level_index: int, data: Dictionary)

const STAGE_ITEM_SCENE := preload("res://scenes/GameLevels/ItemStageOrLevel.tscn")
const SUB_LEVEL_ITEM_SCENE := preload("res://scenes/GameLevels/ItemSubLevel.tscn")
const StageItem := preload("res://Scripts/GameLevels/item_stage_or_level.gd")
const SubLevelItem := preload("res://Scripts/GameLevels/item_sub_level.gd")
const LevelIcon := preload("res://Scripts/GameLevels/level_icon.gd")
## Where to go when there is no previous page (e.g. this scene was run on its own).
const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
const WEAPON_SELECTOR_SCENE := "res://scenes/WeaponSelector/WeaponSelector.tscn"
const SETTINGS_SCENE := "res://scenes/Settings/Settings.tscn"
## The weapon selector's message dialog, reused to say why a stage is locked by stars.
const DIALOG_SCENE := preload("res://scenes/WeaponSelector/DialogBoxOfWeponSelector.tscn")
## Canvas layer the dialog is shown on here: above this page's UI layer, below the
## scene transition's fade.
const DIALOG_LAYER := 20
const ICON_DIR := "res://assets/Icons-weapons/"
const DIFFICULTY_QUESTION_SCENE := preload("res://scenes/GameLevels/DifficultyQuestion.tscn")
## Difficulty.Mode -> its picker button.
const DIFFICULTY_BUTTONS: Array[String] = ["Button_Recruit", "Button_Soldier", "Button_Veteran"]

@export_group("Colours")
@export var status_color := Color(0.7608, 0.6588, 0.4196, 1)
@export var error_color := Color(1.0, 0.45, 0.4, 1)

@export_group("Texts")
## cleared, total
@export var text_campaign := "CAMPAIGN %d / %d"
## stars, max stars
@export var text_star_total := "%d / %d"
## stage number, stage name
@export var text_stage_heading := "STAGE %02d · %s"
## cleared, total, stars, max stars
@export var text_stage_status := "%d / %d CLEARED · %d / %d STARS"
## Added to the status of a cleared stage whose stars don't open the next one yet:
## stars missing, next stage's name.
@export var text_stars_missing := " · %d MORE STARS OPEN %s"
## The dialog on a stage locked by the star count: this stage, stars needed, previous
## stage, stars the player has there, stars missing. Two lines fit the dialog.
@export var text_star_gate := "%s needs %d stars from %s.\nYou have %d. Replay missions to earn %d more."
@export var text_operation := "OPERATION %s"
## stage name, state ("NEXT MISSION")
@export var text_operation_info := "%s · %s"
@export var text_ground := "GROUND ×%d"
@export var text_air := "AIR ×%d"
@export var text_air_hint := "Aircraft expected: bring anti-air defenders."
@export var text_no_air := "No aircraft expected."
## defender name
@export var text_reward := "New defender: %s"
@export var text_no_reward := "No new defender"
@export var text_not_played := "  NOT PLAYED YET"
@export var text_played := "  BEST SO FAR"
@export var text_no_mission := "NO MISSION CHOSEN"
## Label_difficulty_hint per Difficulty.Mode.
@export var text_difficulty_hints: Array[String] = [
	"Weaker enemies, more Supply, a tougher HQ, longer breaks.",
	"Standard enemies, Supply and HQ.",
	"Stronger enemies, less Supply, a weaker HQ, short breaks.",
]

@onready var menu_button: BaseButton = find_child("Button_Menu", true, false) as BaseButton
@onready var select_button: BaseButton = find_child("Button_Select_Weapons", true, false) as BaseButton
@onready var stage_list: Container = find_child("VBoxContainer_stages", true, false) as Container
@onready var sub_level_list: Container = find_child("GridContainer_missions", true, false) as Container
@onready var stage_name_label: Label = find_child("Label_Stage_1_Statge_name", true, false) as Label
@onready var stage_status_label: Label = find_child("Label_Stage_1_status", true, false) as Label
@onready var campaign_label: Label = find_child("Label_campaign", true, false) as Label
@onready var campaign_bar: Range = find_child("ProgressBar_campaign", true, false) as Range
@onready var star_total_label: Label = find_child("Label_star_total", true, false) as Label
@onready var dossier: Node = find_child("PanelContainer_dossier", true, false)

var level_data: GameLevelData
var selected_stage_index := -1
var selected_sub_level_index := -1
var _stage_items: Array[Control] = []
var _sub_level_items: Array[Control] = []
## The open message dialog, if any.
var _dialog: Node
## The mission shown in the briefing (to refresh it when the difficulty changes).
var _briefing_sub: Dictionary = {}
var _briefing_tile: Control


func _ready() -> void:
	_keep_in_safe_area()
	_connect_button(menu_button, go_back, "Button_Menu")
	_connect_button(select_button, start_game, "Button_Select_Weapons")
	_setup_settings_button()
	_setup_difficulty()
	_clear_design_placeholders()
	load_game_levels()
	_ask_difficulty_once.call_deferred()


# --- Data --------------------------------------------------------------------

## Reads the latest GameLevels data (configuration + saved IsCompleted) through the
## GameManager every time the page opens, then fills the page.
func load_game_levels() -> void:
	GameManager.reload_level_data()
	level_data = GameLevelData.get_shared()
	if not level_data.ok:
		_clear(stage_list, _stage_items)
		clear_sub_levels()
		_show_error("Can't load missions: %s" % "; ".join(level_data.errors))
		return
	# (Validation errors and warnings were already sent to the debugger by the loader.)
	_update_header()
	populate_stages()


## The configuration of the chosen sub-level (empty if none), for starting the game.
func get_selected_sub_level() -> Dictionary:
	if level_data == null:
		return {}
	return level_data.get_sub_level(selected_stage_index, selected_sub_level_index)


## Campaign progress and the star total over every stage.
func _update_header() -> void:
	var cleared := 0
	var total := 0
	var stars := 0
	var max_stars := 0
	for i in level_data.levels.size():
		var progress := level_data.get_stage_progress(i)
		cleared += int(progress.cleared)
		total += int(progress.total)
		stars += int(progress.stars)
		max_stars += int(progress.max_stars)
	if campaign_label:
		campaign_label.text = text_campaign % [cleared, total]
	if campaign_bar:
		campaign_bar.max_value = maxi(total, 1)
		campaign_bar.value = cleared
	if star_total_label:
		star_total_label.text = text_star_total % [stars, max_stars]


# --- Stages --------------------------------------------------------------------

func populate_stages() -> void:
	_clear(stage_list, _stage_items)
	if level_data.levels.is_empty():
		_show_error("No missions defined in %s." % level_data.path)
		clear_sub_levels()
		return
	for i in level_data.levels.size():
		create_stage_item(i, level_data.levels[i])
	select_stage(_initial_stage_index())


func create_stage_item(index: int, stage: Dictionary) -> Control:
	var item := STAGE_ITEM_SCENE.instantiate()
	stage_list.add_child(item)
	var progress := level_data.get_stage_progress(index)
	if level_data.is_stage_star_locked(index):
		# Locked only by the star count: the card shows "have / needed" in its footer.
		progress["star_gate_have"] = int(level_data.get_stage_progress(index - 1).stars)
		progress["star_gate_need"] = level_data.get_stars_to_unlock(index)
	item.set_stage(index, stage, progress)
	item.set_state(get_stage_state(index))
	item.selected.connect(_on_stage_item_selected)
	_stage_items.append(item)
	return item


## Progression from IsCompleted: finished stages are COMPLETED, the first unfinished
## one is CURRENT, everything after it is LOCKED. The first unfinished stage is LOCKED
## too while the stage before it has too few stars (GameLevelData.is_stage_unlocked).
func get_stage_state(index: int) -> int:
	if not level_data.is_stage_unlocked(index):
		return StageItem.State.LOCKED
	var progress := level_data.get_stage_progress(index)
	if progress.cleared >= progress.total:
		var current := level_data.get_current_stage_index()
		return StageItem.State.COMPLETED if current == -1 or index < current else StageItem.State.LOCKED
	return StageItem.State.CURRENT if index == level_data.get_current_stage_index() else StageItem.State.LOCKED


## The current stage (or the last one when all are done). When the current stage is
## still locked by the star count, the stage before it: the one to replay.
func _initial_stage_index() -> int:
	var current := level_data.get_current_stage_index()
	if current > 0 and not level_data.is_stage_unlocked(current):
		return current - 1
	return current if current >= 0 else level_data.levels.size() - 1


func _on_stage_item_selected(item: Control) -> void:
	if item.state == StageItem.State.LOCKED:
		item.deny()
		if level_data.is_stage_star_locked(item.stage_index):
			_show_star_gate_dialog(item.stage_index)
		return
	select_stage(item.stage_index)


## Why a stage locked by the star count is closed, in the weapon selector's message
## dialog (closes on the next tap).
func _show_star_gate_dialog(index: int) -> void:
	var need := level_data.get_stars_to_unlock(index)
	var have := int(level_data.get_stage_progress(index - 1).stars)
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = DIALOG_SCENE.instantiate()
	# This page's panels are on a CanvasLayer of their own (UI), at the dialog's default
	# layer: lift the dialog above it, so it is seen and takes the tap that closes it.
	var layer := _dialog.find_child("CanvasLayer", true, false) as CanvasLayer
	if layer:
		layer.layer = DIALOG_LAYER
	add_child(_dialog)
	_dialog.show_message(text_star_gate % [_stage_title(index), need, _stage_title(index - 1), have, maxi(need - have, 0)])


## A stage's name in capitals, or "STAGE n" when it has none.
func _stage_title(index: int) -> String:
	var stage_name := str(level_data.get_level(index).get("name", "")).strip_edges()
	return stage_name.to_upper() if stage_name != "" else "STAGE %d" % (index + 1)


func select_stage(index: int) -> void:
	if index < 0 or index >= level_data.levels.size():
		return
	selected_stage_index = index
	selected_sub_level_index = -1
	for item in _stage_items:
		item.set_selected(item.stage_index == index)
	var stage: Dictionary = level_data.levels[index]
	if stage_name_label:
		stage_name_label.text = text_stage_heading % [index + 1, str(stage.name).to_upper() if stage.name != "" else "(UNNAMED)"]
	_show_stage_ground(stage)
	populate_sub_levels(index, stage)


## The page's ground follows the selected Stage's "TileMap" (GameLevels.json), unless
## the player chose "Default" for the ground on the Settings screen.
func _show_stage_ground(stage: Dictionary) -> void:
	var ground := get_node_or_null("Content/CommonBgTiles")
	if ground and ground.has_method("set_tile_map"):
		ground.call("set_tile_map", str(stage.get("tile_map", "")))


# --- Sub-levels ----------------------------------------------------------------

func populate_sub_levels(stage_index: int, stage: Dictionary) -> void:
	clear_sub_levels()
	var sub_levels: Array = stage.get("sub_levels", [])
	if sub_levels.is_empty():
		_set_status("NO MISSIONS IN THIS STAGE YET", false)
		show_briefing({})
		return
	var progress := level_data.get_stage_progress(stage_index)
	var next := _first_uncleared(sub_levels)
	for i in sub_levels.size():
		var tile := create_sub_level_item(stage_index, i, sub_levels[i])
		tile.set_state(_sub_level_state(i, next, sub_levels.size(), sub_levels[i]))
		tile.appear(0.03 * i)
	var broken := sub_levels.filter(func(sub): return not sub.get("valid", true)).size()
	if broken > 0:
		_set_status("%d / %d CLEARED · %d MISSION%s WITH DATA ERRORS" % [progress.cleared, progress.total, broken, "" if broken == 1 else "S"], true)
	else:
		var status := text_stage_status % [progress.cleared, progress.total, progress.stars, progress.max_stars]
		# Cleared, but its stars don't open the next stage yet: say how many are missing.
		if level_data.is_stage_star_locked(stage_index + 1):
			var missing := level_data.get_stars_to_unlock(stage_index + 1) - int(progress.stars)
			status += text_stars_missing % [maxi(missing, 0), _stage_title(stage_index + 1)]
		_set_status(status, false)
	# Ready to play: the next mission, or the last one when the stage is finished
	# (never one whose data is broken).
	var preferred := next if next >= 0 else sub_levels.size() - 1
	for i in [preferred] + range(sub_levels.size() - 1, -1, -1):
		if not _sub_level_items[i].is_sealed():
			_choose_sub_level(_sub_level_items[i])
			return
	show_briefing({})


func create_sub_level_item(stage_index: int, index: int, sub_level: Dictionary) -> Control:
	var item := SUB_LEVEL_ITEM_SCENE.instantiate()
	sub_level_list.add_child(item)
	item.set_sub_level(stage_index, index, sub_level)
	item.selected.connect(_on_sub_level_item_selected)
	_sub_level_items.append(item)
	return item


static func _first_uncleared(sub_levels: Array) -> int:
	for i in sub_levels.size():
		if not sub_levels[i].get("is_completed", false):
			return i
	return -1


## Cleared missions are CLEARED, the first uncleared is NEXT, later ones are SEALED
## (the stage's last mission shows as BOSS).
func _sub_level_state(index: int, next: int, count: int, sub_level: Dictionary) -> int:
	if not sub_level.get("valid", true):
		return SubLevelItem.State.INVALID
	if sub_level.get("is_completed", false):
		return SubLevelItem.State.CLEARED
	if index == next:
		return SubLevelItem.State.NEXT
	return SubLevelItem.State.BOSS if index == count - 1 else SubLevelItem.State.SEALED


func clear_sub_levels() -> void:
	_clear(sub_level_list, _sub_level_items)


func _on_sub_level_item_selected(item: Control) -> void:
	if item.is_sealed():
		item.deny()
		return
	_choose_sub_level(item)


func _choose_sub_level(item: Control) -> void:
	selected_sub_level_index = item.sub_level_index
	for tile in _sub_level_items:
		tile.set_selected(tile == item)
	print_verbose("GameLevels: selected sub-level ", item.get_id())
	show_briefing(item.sub_level_data, item)
	sub_level_selected.emit(item.stage_index, item.sub_level_index, item.sub_level_data)


# --- Dossier -----------------------------------------------------------------------

## Fills the dossier with one normalised sub-level (empty: nothing chosen).
func show_briefing(sub: Dictionary, tile: Control = null) -> void:
	_briefing_sub = sub
	_briefing_tile = tile
	var has_mission := not sub.is_empty() and tile != null
	if select_button:
		select_button.disabled = not has_mission
	_set_dossier_text("Label_operation", text_operation % tile.get_id() if has_mission else text_no_mission)
	if not has_mission:
		for node_name in ["Label_operation_info", "Label_waves", "Label_hostiles", "Label_supply", "Label_reward"]:
			_set_dossier_text(node_name, "-")
		return
	var stage: Dictionary = level_data.levels[tile.stage_index]
	var state_names := {SubLevelItem.State.CLEARED: "CLEARED", SubLevelItem.State.NEXT: "NEXT MISSION"}
	_set_dossier_text("Label_operation_info", text_operation_info % [str(stage.name).to_upper(), state_names.get(tile.state, "")])
	_set_dossier_text("Label_waves", str((sub.get("waves", []) as Array).size()))
	_set_dossier_text("Label_hostiles", str(int(sub.get("total_enemies", 0))))
	var budget := float(sub.get("starting_budget", -1.0))
	_set_dossier_text("Label_supply", str(int(Difficulty.supply(budget + float(sub.get("bonus", 0.0))))) if budget >= 0.0 else "-")
	var hostiles := _hostile_counts(sub)
	_set_dossier_text("Label_ground", text_ground % hostiles.ground)
	_set_dossier_text("Label_air", text_air % hostiles.air)
	_set_dossier_text("Label_air_hint", text_air_hint if hostiles.air > 0 else text_no_air)
	_show_reward(sub)
	_show_best(sub, tile)


## Ground and air enemies the mission's waves send (Enemy Count, by the enemies' type).
func _hostile_counts(sub: Dictionary) -> Dictionary:
	var types_by_id := {}
	var types_by_scene := {}
	for enemy in GameManager.get_enemies():
		if enemy is Dictionary:
			var kind := "air" if str(enemy.get("type", "")).to_lower() == "air" else "ground"
			if enemy.get("EnemiesId") != null:
				types_by_id[int(enemy.EnemiesId)] = kind
			types_by_scene[enemy.get("SceneName")] = kind
	var counts := {"ground": 0, "air": 0}
	var raw: Variant = sub.get("raw")
	var waves: Variant = raw.get("Waves") if raw is Dictionary else null
	if waves is Array:
		for wave in waves:
			var items: Variant = wave.get("Enemy") if wave is Dictionary else null
			if not items is Array:
				continue
			for item in items:
				if not item is Dictionary:
					continue
				var count := int(item.get("Count", 1)) if (item.get("Count") is int or item.get("Count") is float) else 1
				var kind: String = types_by_id.get(int(item.EnemiesId), "") if (item.get("EnemiesId") is int or item.get("EnemiesId") is float) else ""
				if kind == "":
					kind = types_by_scene.get(item.get("Name"), "ground")
				counts[kind] += maxi(count, 0)
	return counts


## The defender this mission unlocks (UnlockDefenderId), with its picture.
func _show_reward(sub: Dictionary) -> void:
	var raw: Variant = sub.get("raw")
	var unlock: Variant = raw.get("UnlockDefenderId") if raw is Dictionary else null
	var defender: Dictionary = {}
	if unlock is int or unlock is float:
		for entry in GameManager.get_defenders():
			if entry is Dictionary and (entry.get("DefenderId") is int or entry.get("DefenderId") is float) \
					and int(entry.DefenderId) == int(unlock):
				defender = entry
				break
	_set_dossier_text("Label_reward", text_reward % defender.get("WeaponName", "?") if not defender.is_empty() else text_no_reward)
	var picture := _dossier("TextureRect_reward") as TextureRect
	if picture:
		var image_name: Variant = defender.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		picture.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		picture.visible = picture.texture != null


## Stars earned and the saved debrief ("-" when there's nothing saved).
func _show_best(sub: Dictionary, tile: Control) -> void:
	var earned: int = tile.earned_stars()
	for i in 3:
		var star := _dossier("Best_star%d" % (i + 1))
		if star:
			star.set("kind", LevelIcon.Kind.STAR_FILLED if i < earned else LevelIcon.Kind.STAR_EMPTY)
	var completed: bool = sub.get("is_completed", false)
	_set_dossier_text("Label_best_note", text_played if completed else text_not_played)
	var stats: Dictionary = sub.get("victory_stats", {})
	var has_stats: bool = completed and stats.values().any(func(v): return int(v) > 0)
	for key in GameLevelData.VICTORY_STAT_KEYS:
		var chip := _dossier(key)
		var value := chip.find_child("Value", true, false) as Label if chip else null
		if value:
			value.text = (str(int(stats.get(key, 0))) + ("%" if key == GameLevelData.KEY_GROUND_CAPTURED else "")) if has_stats else "-"


func _dossier(node_name: String) -> Node:
	return dossier.find_child(node_name, true, false) if dossier else null


func _set_dossier_text(node_name: String, text: String) -> void:
	var label := _dossier(node_name) as Label
	if label:
		label.text = text


# --- Difficulty ------------------------------------------------------------------

func _setup_difficulty() -> void:
	for mode in DIFFICULTY_BUTTONS.size():
		var button := _dossier(DIFFICULTY_BUTTONS[mode]) as BaseButton
		if button == null:
			push_warning("GameLevels: no %s node found; that difficulty can't be picked." % DIFFICULTY_BUTTONS[mode])
			continue
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.toggled.connect(func(on: bool) -> void:
			if on:
				_set_difficulty(mode))
		MenuButtonFX.attach(button)
	_show_difficulty()


func _set_difficulty(mode: int) -> void:
	if mode != Difficulty.current():
		Difficulty.set_current(mode)
	_show_difficulty()
	if _briefing_tile != null:
		show_briefing(_briefing_sub, _briefing_tile)


## The picker and its hint for the saved mode.
func _show_difficulty() -> void:
	var mode := Difficulty.current()
	# Every button, not just the new one: set_pressed_no_signal doesn't release the rest
	# of the ButtonGroup.
	for i in DIFFICULTY_BUTTONS.size():
		var button := _dossier(DIFFICULTY_BUTTONS[i]) as BaseButton
		if button:
			button.set_pressed_no_signal(i == mode)
	_set_dossier_text("Label_difficulty_hint", text_difficulty_hints[mode] if mode < text_difficulty_hints.size() else "")


## The first time this page opens: "New to tower defence?" Yes = Recruit, No = Soldier
## (Difficulty.SETTING_ASKED keeps it from coming back; the picker changes it later).
func _ask_difficulty_once() -> void:
	if not Settings.get_value(Difficulty.SETTING_ASKED):
		var question := DIFFICULTY_QUESTION_SCENE.instantiate()
		var layer := question.find_child("CanvasLayer", true, false) as CanvasLayer
		if layer:
			layer.layer = DIALOG_LAYER
		question.answered.connect(func(new_player: bool) -> void:
			Settings.set_value(Difficulty.SETTING_ASKED, true)
			_set_difficulty(Difficulty.Mode.RECRUIT if new_player else Difficulty.Mode.SOLDIER)
			# Players who have played tower defence before skip the training.
			Settings.set_value("gameplay/tutorial", new_player)
			Settings.save())
		add_child(question)


# --- Helpers -------------------------------------------------------------------

## The scene shows example tabs and tiles for designing; the real ones come from the
## JSON.
func _clear_design_placeholders() -> void:
	for container in [stage_list, sub_level_list]:
		if container == null:
			continue
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()


func _clear(container: Node, items: Array[Control]) -> void:
	for item in items:
		if is_instance_valid(item):
			container.remove_child(item)
			item.queue_free()
	items.clear()


func _set_status(text: String, is_error: bool) -> void:
	if stage_status_label:
		stage_status_label.text = text
		stage_status_label.add_theme_color_override("font_color", error_color if is_error else status_color)


func _show_error(message: String) -> void:
	push_error("GameLevels: %s" % message)
	if stage_name_label:
		stage_name_label.text = "MISSIONS UNAVAILABLE"
	_set_status(message, true)


func _connect_button(button: BaseButton, action: Callable, node_name: String) -> void:
	if button == null:
		push_warning("GameLevels: no %s node found; that button is unavailable." % node_name)
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(action)
	MenuButtonFX.attach(button)


# --- Settings ----------------------------------------------------------------------

## The header's SETTINGS button opens the settings page (Back returns here).
func _setup_settings_button() -> void:
	var button := find_child("Button_Settings", true, false) as BaseButton
	if button == null:
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(SceneManager.change_scene.bind(SETTINGS_SCENE))
	MenuButtonFX.attach(button)


# --- Navigation --------------------------------------------------------------------

## Hands the chosen mission to the game (by id) and opens the weapon selector;
## refuses a broken or missing one.
func start_game() -> void:
	if SceneManager.is_transitioning:
		return
	var mission := get_selected_sub_level()
	if mission.is_empty() or not mission.get("valid", false):
		push_warning("GameLevels: no playable mission selected.")
		return
	GameLevelData.set_active_sub_level(int(mission.level_id), int(mission.id))
	SceneManager.change_scene(WEAPON_SELECTOR_SCENE)


func go_back() -> void:
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


# --- Screen safe area ---------------------------------------------------------

## The page's side margins grow by the device's safe-area insets (notch, rounded
## corners) so the MENU and SELECT WEAPONS buttons stay fully visible on phones.
var _content_margins: MarginContainer
var _base_margins := Vector2.ZERO


func _keep_in_safe_area() -> void:
	_content_margins = find_child("MarginContainer", true, false) as MarginContainer
	if _content_margins == null:
		return
	_base_margins = Vector2(_content_margins.get_theme_constant("margin_left"), _content_margins.get_theme_constant("margin_right"))
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func _apply_safe_area() -> void:
	var inset := ScreenFit.safe_margins(self)
	_content_margins.add_theme_constant_override("margin_left", int(_base_margins.x + inset.x))
	_content_margins.add_theme_constant_override("margin_right", int(_base_margins.y + inset.z))
