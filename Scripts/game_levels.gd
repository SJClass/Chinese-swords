extends Node2D
## Mission selection page, built from GameLevels.json (through GameLevelData, which
## loads and parses the file once and is shared with the rest of the game).
##
##   ScrollContainer_Stages     one ItemStageOrLevel per level in the JSON
##   selecting a stage       -> header labels + its sub-levels only
##   ScrollContainer_SubLevels  one ItemSubLevel per sub-level of the selected stage
##                              (the mission to play is scrolled to the middle)
##   selecting a sub-level   -> remembered (get_selected_sub_level()) for starting
##                              the game with that configuration later
##
## Clicking (or tapping) Panel_Menu ("‹ MENU") goes back to the page that opened
## this one, and Panel_Go_btn ("GO") opens the weapon selector (which then starts
## the game), both through the global
## SceneManager (animated scene change; repeated taps are ignored meanwhile).

## The user picked a sub-level; `data` is its normalised JSON configuration.
signal sub_level_selected(stage_index: int, sub_level_index: int, data: Dictionary)

const STAGE_ITEM_SCENE := preload("res://scenes/GameLevels/ItemStageOrLevel.tscn")
const SUB_LEVEL_ITEM_SCENE := preload("res://scenes/GameLevels/ItemSubLevel.tscn")
## Where to go when there is no previous page (e.g. this scene was run on its own).
const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
const WEAPON_SELECTOR_SCENE := "res://scenes/WeaponSelector/WeaponSelector.tscn"
const SETTINGS_SCENE := "res://scenes/Settings/Settings.tscn"

@onready var panel_menu: Control = find_child("Panel_Menu", true, false)
@onready var panel_go: Control = find_child("Panel_Go_btn", true, false)
@onready var stage_list: Container = (find_child("ScrollContainer_Stages", true, false) as ScrollContainer).get_child(0)
@onready var sub_level_scroll: ScrollContainer = find_child("ScrollContainer_SubLevels", true, false) as ScrollContainer
@onready var sub_level_list: Container = sub_level_scroll.get_child(0)
@onready var stage_name_label: Label = find_child("Label_Stage_1_Statge_name", true, false)
@onready var stage_status_label: Label = find_child("Label_Stage_1_status", true, false)

var level_data: GameLevelData
var selected_stage_index := -1
var selected_sub_level_index := -1
var _stage_items: Array[Control] = []
var _sub_level_items: Array[Control] = []


func _ready() -> void:
	_keep_in_safe_area()
	_style_header()
	_setup_menu_button()
	_setup_go_button()
	_setup_settings_button()
	_clear_design_placeholders()
	load_game_levels()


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
	populate_stages()


## The configuration of the chosen sub-level (empty if none), for starting the game.
func get_selected_sub_level() -> Dictionary:
	if level_data == null:
		return {}
	return level_data.get_sub_level(selected_stage_index, selected_sub_level_index)


# --- Stages --------------------------------------------------------------------

const StageItem := preload("res://Scripts/GameLevels/item_stage_or_level.gd")
const SubLevelItem := preload("res://Scripts/GameLevels/item_sub_level.gd")


func populate_stages() -> void:
	_clear(stage_list, _stage_items)
	if level_data.levels.is_empty():
		_show_error("No missions defined in %s." % level_data.path)
		clear_sub_levels()
		return
	for i in level_data.levels.size():
		create_stage_item(i, level_data.levels[i])
	_link_stage_cards()
	select_stage(_initial_stage_index())


func create_stage_item(index: int, stage: Dictionary) -> Control:
	var item := STAGE_ITEM_SCENE.instantiate()
	stage_list.add_child(item)
	item.set_stage(index, stage, level_data.get_stage_progress(index))
	item.set_state(get_stage_state(index))
	item.selected.connect(_on_stage_item_selected)
	_stage_items.append(item)
	return item


## Progression from IsCompleted: finished stages are COMPLETED, the first unfinished
## one is CURRENT, everything after it is LOCKED.
func get_stage_state(index: int) -> int:
	var progress := level_data.get_stage_progress(index)
	if progress.cleared >= progress.total:
		var current := level_data.get_current_stage_index()
		return StageItem.State.COMPLETED if current == -1 or index < current else StageItem.State.LOCKED
	return StageItem.State.CURRENT if index == level_data.get_current_stage_index() else StageItem.State.LOCKED


## The current stage (or the last one when all are done).
func _initial_stage_index() -> int:
	var current := level_data.get_current_stage_index()
	return current if current >= 0 else level_data.levels.size() - 1


## Solid connector towards reachable stages, dashed towards locked ones.
func _link_stage_cards() -> void:
	var gap := float(stage_list.get_theme_constant("separation"))
	for i in _stage_items.size():
		var kind := 0
		if i < _stage_items.size() - 1:
			kind = 2 if _stage_items[i + 1].state == StageItem.State.LOCKED else 1
		_stage_items[i].set_connector(kind, gap)


func _on_stage_item_selected(item: Control) -> void:
	if item.state == StageItem.State.LOCKED:
		item.deny()
		return
	select_stage(item.stage_index, true)


## `animate`: scroll smoothly to the mission to play (a tapped stage card) instead of
## jumping there (the page opening).
func select_stage(index: int, animate := false) -> void:
	if index < 0 or index >= level_data.levels.size():
		return
	selected_stage_index = index
	selected_sub_level_index = -1
	for item in _stage_items:
		item.set_selected(item.stage_index == index)
	var stage: Dictionary = level_data.levels[index]
	stage_name_label.text = "STAGE %02d · %s" % [index + 1, stage.name if stage.name != "" else "(unnamed)"]
	populate_sub_levels(index, stage, animate)


# --- Sub-levels ----------------------------------------------------------------

func populate_sub_levels(stage_index: int, stage: Dictionary, animate := false) -> void:
	clear_sub_levels()
	var sub_levels: Array = stage.get("sub_levels", [])
	if sub_levels.is_empty():
		_set_status("NO MISSIONS IN THIS STAGE YET", false)
		return
	var progress := level_data.get_stage_progress(stage_index)
	var next := _first_uncleared(sub_levels)
	var gap := float(sub_level_list.get_theme_constant("separation"))
	for i in sub_levels.size():
		var tile := create_sub_level_item(stage_index, i, sub_levels[i])
		tile.set_state(_sub_level_state(i, next, sub_levels.size(), sub_levels[i]))
		tile.set_connector(i < sub_levels.size() - 1, gap)
		tile.appear(0.05 * i)
	var broken := sub_levels.filter(func(sub): return not sub.get("valid", true)).size()
	if broken > 0:
		_set_status("%d / %d CLEARED · %d MISSION%s WITH DATA ERRORS" % [progress.cleared, progress.total, broken, "" if broken == 1 else "S"], true)
	else:
		_set_status("%d / %d CLEARED" % [progress.cleared, progress.total], false)
	# Ready to play: the next mission, or the last one when the stage is finished
	# (never one whose data is broken).
	var preferred := next if next >= 0 else sub_levels.size() - 1
	for i in [preferred] + range(sub_levels.size() - 1, -1, -1):
		if _sub_level_items[i].state != SubLevelItem.State.INVALID and _sub_level_items[i].state != SubLevelItem.State.SEALED \
				and _sub_level_items[i].state != SubLevelItem.State.BOSS:
			_choose_sub_level(_sub_level_items[i])
			_center_sub_level.call_deferred(_sub_level_items[i], animate)
			break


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


## Removes every sub-level tile of the previous stage (their signal connections go
## with them).
var _scroll_tween: Tween


## Scrolls the sub-level strip so `tile` (the mission to play) is in its middle, as
## far as the strip allows (the first / last tiles stay at its edge). Waits a frame
## for the new tiles to be laid out.
func _center_sub_level(tile: Control, animate: bool) -> void:
	await get_tree().process_frame
	if not is_instance_valid(tile) or sub_level_scroll == null:
		return
	var max_scroll := maxf(0.0, sub_level_list.size.x - sub_level_scroll.size.x)
	var target := clampf(tile.position.x + tile.size.x * 0.5 - sub_level_scroll.size.x * 0.5, 0.0, max_scroll)
	if _scroll_tween and _scroll_tween.is_valid():
		_scroll_tween.kill()
	if animate:
		_scroll_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_scroll_tween.tween_property(sub_level_scroll, "scroll_horizontal", int(target), 0.35)
	else:
		sub_level_scroll.scroll_horizontal = int(target)


func clear_sub_levels() -> void:
	_clear(sub_level_list, _sub_level_items)


func _on_sub_level_item_selected(item: Control) -> void:
	if item.state in [SubLevelItem.State.SEALED, SubLevelItem.State.BOSS, SubLevelItem.State.INVALID]:
		item.deny()
		return
	_choose_sub_level(item)


func _choose_sub_level(item: Control) -> void:
	selected_sub_level_index = item.sub_level_index
	for tile in _sub_level_items:
		tile.set_selected(tile == item)
	print_verbose("GameLevels: selected sub-level ", item.get_id())
	sub_level_selected.emit(item.stage_index, item.sub_level_index, item.sub_level_data)


# --- Helpers -------------------------------------------------------------------

## The scene shows example cards for designing; the real ones come from the JSON.
func _clear_design_placeholders() -> void:
	for container in [stage_list, sub_level_list]:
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
	stage_status_label.text = text
	stage_status_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if is_error else StageItem.AMBER)


## Letter-spaced header like the cards ("STAGE 02 · DUSTLINE" / "2 / 5 CLEARED").
func _style_header() -> void:
	StageItem._space_letters(stage_name_label, 5)
	StageItem._space_letters(stage_status_label, 4)


func _show_error(message: String) -> void:
	push_error("GameLevels: %s" % message)
	stage_name_label.text = "MISSIONS UNAVAILABLE"
	_set_status(message, true)


# --- Settings ----------------------------------------------------------------------

## The header's SETTINGS button opens the settings page (Back returns here).
func _setup_settings_button() -> void:
	var button := find_child("Button_Settings", true, false) as BaseButton
	if button == null:
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(SceneManager.change_scene.bind(SETTINGS_SCENE))
	MenuButtonFX.attach(button)


# --- Back navigation -----------------------------------------------------------

func _setup_menu_button() -> void:
	if panel_menu == null:
		push_warning("GameLevels: no Panel_Menu node found; back navigation is unavailable.")
		return
	# Only the menu panel reacts; its label lets clicks through to it.
	panel_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel_menu.gui_input.connect(_on_panel_menu_gui_input)


func _on_panel_menu_gui_input(event: InputEvent) -> void:
	# Touch arrives here as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
	# raw touch is handled only when that emulation is off, so a tap triggers once.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		panel_menu.accept_event()
		go_back()


# --- GO -----------------------------------------------------------------------

func _setup_go_button() -> void:
	if panel_go == null:
		push_warning("GameLevels: no Panel_Go_btn node found; the GO button is unavailable.")
		return
	panel_go.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_go.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Its decorative panels and label would catch taps first; let them through.
	for child in panel_go.find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel_go.gui_input.connect(_on_panel_go_gui_input)


func _on_panel_go_gui_input(event: InputEvent) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		panel_go.accept_event()
		start_game()


## Hands the chosen mission over and opens the weapon selector: a quick press pulse
## on GO, then the animated scene change.
## (The chosen sub-level is available from get_selected_sub_level() for when the
## game starts reading its configuration.)
func start_game() -> void:
	if SceneManager.is_transitioning:
		return
	# Hand the chosen mission to the game (by id); refuse to start a broken one.
	var mission := get_selected_sub_level()
	if mission.is_empty() or not mission.get("valid", false):
		push_warning("GameLevels: no playable mission selected.")
		return
	GameLevelData.set_active_sub_level(int(mission.level_id), int(mission.id))
	panel_go.pivot_offset = panel_go.size * 0.5
	var pulse := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pulse.tween_property(panel_go, "scale", Vector2(0.93, 0.93), 0.06)
	pulse.tween_property(panel_go, "scale", Vector2.ONE, 0.12)
	SceneManager.change_scene(WEAPON_SELECTOR_SCENE)


func go_back() -> void:
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


# --- Screen safe area ---------------------------------------------------------

## The page's side margins grow by the device's safe-area insets (notch, rounded
## corners) so the MENU button and the GO button stay fully visible on phones.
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
