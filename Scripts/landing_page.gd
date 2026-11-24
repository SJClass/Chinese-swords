extends Node2D
## Landing page (LandingPage.tscn). Every look lives in the scene (StyleBoxes, colours,
## fonts) or in Game_theme.tres; this script fills values. Nodes are found by name.
##
## Menu column
##   Button_Continue     the next mission straight into the weapon selector ("START
##                       GAME" before any progress); disabled when there's none
##   Button_Missions     the mission page (Game Levels)
##   Button_UnitsTowers  the Game Admin Panel
##   Button_Settings     the settings page
##   Button_Quit         quits the game (desktop builds only; hidden on phones and Web)
##   Label_version       application/config/version ("dev" when not set)
## Title (VBoxContainer_title) slides in once when the page opens (not with Reduce
## motion on).
## Bottom bar
##   Target card         the next mission: Label_mission, Label_brief, Label_air, and
##                       campaign progress (ProgressBar_campaign, Label_campaign,
##                       Label_stars)
##   Supply drop         the next defender a mission unlocks (TextureRect_reward,
##                       Label_reward_name, Label_reward_hint); hidden when every
##                       defender is unlocked
## Pages open through the global SceneManager, which animates the change and ignores
## repeated presses during the transition. MenuButtonFX adds hover and press motion.
## The splash intro's end card is a copy of this page with preview_only set: it shows
## the same values but wires no buttons and plays no intro (the splash handles taps).

const LEVELS_SCENE := "res://scenes/GameLevels/GameLevels.tscn"
const UNITS_SCENE := "res://scenes/Game Admin Panel/GameAdminPanel.tscn"
const SETTINGS_SCENE := "res://scenes/Settings/Settings.tscn"
const WEAPON_SELECTOR_SCENE := "res://scenes/WeaponSelector/WeaponSelector.tscn"
const ICON_DIR := "res://assets/Icons-weapons/"

@export_group("Texts")
@export var text_continue := "CONTINUE ›"
@export var text_start := "START GAME ›"
## stage number, mission number, stage name
@export var text_mission := "MISSION %d-%d · %s"
## waves, hostiles
@export var text_brief := "%d waves · %d hostiles"
@export var text_air := "Aircraft expected"
@export var text_no_mission := "ALL MISSIONS CLEARED"
## The next stage is still locked by the star count: stars missing, the stage to replay.
@export var text_star_gate := "EARN %d MORE STARS IN %s"
## cleared, total
@export var text_campaign := "%d / %d"
## stars, max stars
@export var text_stars := "%d / %d"
## mission ("2-12")
@export var text_reward_hint := "Clear %s to unlock"

@export_group("Title intro")
## How far the title starts below its place, and how long it takes to settle.
@export var intro_offset := 60.0
@export var intro_time := 0.7

## A picture of the page (the splash's end card): values only, no actions, no intro.
@export var preview_only := false

@onready var button_continue: Button = find_child("Button_Continue", true, false) as Button
@onready var title_box: Control = find_child("VBoxContainer_title", true, false) as Control

## {stage, sub, level, data} of the next mission, or {} when there's none.
var _next := {}
## Set when the next mission's stage is locked by the star count (then _next is {}):
## {missing: stars still needed, previous: the stage to replay, in capitals}.
var _star_gate := {}


func _ready() -> void:
	var quit := find_child("Button_Quit", true, false) as BaseButton
	if quit:
		quit.visible = Settings.is_desktop()
	_set_text("Label_version", "v " + _version())
	_keep_in_safe_area()
	_fill_mission_cards()
	if preview_only:
		return
	_make_menu_entry(find_child("Button_Missions", true, false) as BaseButton, SceneManager.change_scene.bind(LEVELS_SCENE))
	_make_menu_entry(find_child("Button_UnitsTowers", true, false) as BaseButton, SceneManager.change_scene.bind(UNITS_SCENE))
	_make_menu_entry(find_child("Button_Settings", true, false) as BaseButton, SceneManager.change_scene.bind(SETTINGS_SCENE))
	_make_menu_entry(button_continue, continue_campaign)
	if quit:
		_make_menu_entry(quit, get_tree().quit)
	# Not after the splash's seamless hand-over: its end card already showed the title.
	if SceneManager.transitions_enabled:
		_play_title_intro.call_deferred()


func _make_menu_entry(button: BaseButton, action: Callable) -> void:
	if button == null:
		push_warning("LandingPage: a menu button is missing; check the scene.")
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(action)
	MenuButtonFX.attach(button)


## The next mission straight into the weapon selector.
func continue_campaign() -> void:
	if SceneManager.is_transitioning:
		return
	if not _star_gate.is_empty():
		# The next stage needs more stars: to the mission map, to replay missions.
		SceneManager.change_scene(LEVELS_SCENE)
		return
	if not prepare_continue():
		return
	SceneManager.change_scene(WEAPON_SELECTOR_SCENE)


## Makes the next mission the active one (false when there's none). Used by CONTINUE
## and by the splash's end card.
func prepare_continue() -> bool:
	if _next.is_empty():
		return false
	GameLevelData.set_active_sub_level(int(_next.level.id), int(_next.data.id))
	return true


# --- Mission cards -----------------------------------------------------------------

func _fill_mission_cards() -> void:
	GameManager.reload_level_data()
	_show_mission_cards(GameLevelData.get_shared())


## Fills the cards from `data` (the campaign as loaded).
func _show_mission_cards(data: GameLevelData) -> void:
	if data == null or not data.ok:
		_set_text("Label_mission", text_no_mission)
		if button_continue:
			button_continue.disabled = true
		return
	var cleared := 0
	var total := 0
	var stars := 0
	var max_stars := 0
	for i in data.levels.size():
		var progress := data.get_stage_progress(i)
		cleared += int(progress.cleared)
		total += int(progress.total)
		stars += int(progress.stars)
		max_stars += int(progress.max_stars)
	_set_text("Label_campaign", text_campaign % [cleared, total])
	_set_text("Label_stars", text_stars % [stars, max_stars])
	var bar := find_child("ProgressBar_campaign", true, false) as Range
	if bar:
		bar.max_value = maxi(total, 1)
		bar.value = cleared
	_next = _next_mission(data)
	_star_gate = {}
	if not _next.is_empty() and not data.is_stage_unlocked(int(_next.stage)):
		# The first uncleared mission opens a stage the star count still locks.
		var stage := int(_next.stage)
		var previous_name := str(data.get_level(stage - 1).get("name", "")).strip_edges()
		_star_gate = {
			"missing": maxi(data.get_stars_to_unlock(stage) - int(data.get_stage_progress(stage - 1).stars), 0),
			"previous": previous_name.to_upper() if previous_name != "" else "STAGE %d" % stage,
		}
		_next = {}
	if button_continue:
		button_continue.text = text_continue if cleared > 0 else text_start
		button_continue.disabled = _next.is_empty() and _star_gate.is_empty()
	if not _star_gate.is_empty():
		_set_text("Label_mission", text_star_gate % [int(_star_gate.missing), str(_star_gate.previous)])
		_set_text("Label_brief", "")
		_set_text("Label_air", "")
	elif _next.is_empty():
		_set_text("Label_mission", text_no_mission)
		_set_text("Label_brief", "")
		_set_text("Label_air", "")
	else:
		var sub: Dictionary = _next.data
		_set_text("Label_mission", text_mission % [_next.stage + 1, _next.sub + 1, str(_next.level.name).to_upper()])
		_set_text("Label_brief", text_brief % [(sub.get("waves", []) as Array).size(), int(sub.get("total_enemies", 0))])
		_set_text("Label_air", text_air if _air_count(sub) > 0 else "")
	_fill_reward(data)


## The first uncleared mission (in JSON order) when it's playable, or {}.
func _next_mission(data: GameLevelData) -> Dictionary:
	for stage in data.levels.size():
		var subs: Array = data.levels[stage].get("sub_levels", [])
		for sub in subs.size():
			var entry: Dictionary = subs[sub]
			if not entry.get("is_completed", false):
				if not entry.get("valid", true):
					return {}
				return {"stage": stage, "sub": sub, "level": data.levels[stage], "data": entry}
	return {}


## Aircraft the mission's waves send (by the enemies' type).
func _air_count(sub: Dictionary) -> int:
	var air_ids := {}
	var air_scenes := {}
	for enemy in GameManager.get_enemies():
		if enemy is Dictionary and str(enemy.get("type", "")).to_lower() == "air":
			if enemy.get("EnemiesId") is int or enemy.get("EnemiesId") is float:
				air_ids[int(enemy.EnemiesId)] = true
			air_scenes[enemy.get("SceneName")] = true
	var count := 0
	var raw: Variant = sub.get("raw")
	var waves: Variant = raw.get("Waves") if raw is Dictionary else null
	if not waves is Array:
		return 0
	for wave in waves:
		var items: Variant = wave.get("Enemy") if wave is Dictionary else null
		if not items is Array:
			continue
		for item in items:
			if not item is Dictionary:
				continue
			var id: Variant = item.get("EnemiesId")
			if ((id is int or id is float) and air_ids.has(int(id))) or air_scenes.has(item.get("Name")):
				var amount: Variant = item.get("Count")
				count += int(amount) if (amount is int or amount is float) else 1
	return count


## The next locked defender a mission unlocks (the first such mission in JSON order).
func _fill_reward(data: GameLevelData) -> void:
	var defenders := {}
	for entry in GameManager.get_defenders():
		if entry is Dictionary and (entry.get("DefenderId") is int or entry.get("DefenderId") is float):
			defenders[int(entry.DefenderId)] = entry
	for stage in data.levels.size():
		var subs: Array = data.levels[stage].get("sub_levels", [])
		for sub in subs.size():
			var raw: Variant = subs[sub].get("raw")
			var unlock: Variant = raw.get("UnlockDefenderId") if raw is Dictionary else null
			if not (unlock is int or unlock is float) or not defenders.has(int(unlock)):
				continue
			var defender: Dictionary = defenders[int(unlock)]
			if defender.get("isEnabled") == true or subs[sub].get("is_completed", false):
				continue
			_set_text("Label_reward_name", str(defender.get("WeaponName", "?")))
			_set_text("Label_reward_hint", text_reward_hint % ("%d-%d" % [stage + 1, sub + 1]))
			var picture := find_child("TextureRect_reward", true, false) as TextureRect
			if picture:
				var image_name: Variant = defender.get("imageName")
				var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
				picture.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
			return
	var crate := find_child("PanelContainer_reward", true, false) as CanvasItem
	if crate:
		crate.visible = false


# --- Helpers -----------------------------------------------------------------------

## The title rises and fades in once (skipped with Reduce motion).
func _play_title_intro() -> void:
	if title_box == null or Settings.get_value("accessibility/reduce_motion"):
		return
	title_box.modulate.a = 0.0
	await get_tree().process_frame  # its container has placed it by now
	var rest := title_box.position
	title_box.position = rest + Vector2(0, intro_offset)
	title_box.modulate.a = 0.0
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(title_box, "position", rest, intro_time)
	tween.tween_property(title_box, "modulate:a", 1.0, intro_time * 0.8)


func _set_text(node_name: String, text: String) -> void:
	var label := find_child(node_name, true, false) as Label
	if label:
		label.text = text


static func _version() -> String:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	return version if version != "" else "dev"


# --- Screen safe area ---------------------------------------------------------

## The menu column and bottom bar keep their backgrounds to the screen edges; their
## content moves in by the device's safe-area insets (notch, rounded corners, home
## indicator) so the buttons and cards are never cropped on phones (as GameLevels).
var _menu_style: StyleBox
var _bar_style: StyleBox
var _menu_panel: Control
var _base := {}


func _keep_in_safe_area() -> void:
	_menu_panel = find_child("PanelContainer_menu", true, false) as Control
	var bar := find_child("PanelContainer_bar", true, false) as Control
	if _menu_panel == null or bar == null:
		return
	_menu_style = _menu_panel.get_theme_stylebox("panel").duplicate()
	_bar_style = bar.get_theme_stylebox("panel").duplicate()
	_menu_panel.add_theme_stylebox_override("panel", _menu_style)
	bar.add_theme_stylebox_override("panel", _bar_style)
	_base = {
		"menu_left": _menu_style.content_margin_left,
		"menu_bottom": _menu_style.content_margin_bottom,
		"menu_width": _menu_panel.custom_minimum_size.x,
		"bar_right": _bar_style.content_margin_right,
		"bar_bottom": _bar_style.content_margin_bottom,
	}
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func _apply_safe_area() -> void:
	apply_insets(ScreenFit.safe_margins(self))


## Insets as left / top / right / bottom in canvas units (a parameter for tests).
func apply_insets(inset: Vector4) -> void:
	if _menu_style == null:
		return
	_menu_style.content_margin_left = _base.menu_left + inset.x
	_menu_style.content_margin_bottom = _base.menu_bottom + inset.w
	_menu_panel.custom_minimum_size.x = _base.menu_width + inset.x
	_bar_style.content_margin_right = _base.bar_right + inset.z
	_bar_style.content_margin_bottom = _base.bar_bottom + inset.w
