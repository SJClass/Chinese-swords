extends Node2D
## Game admin panel: shows the unit configuration from GameLevels.json (through
## GameLevelData's shared, already parsed document).
##
## Header (MarginContainer/VBoxContainer/HBoxContainer2): clicking (or tapping)
## Panel_Menu ("‹ MENU") goes back to the page that opened this one through the
## global SceneManager (LandingPage when there is none). The list itself is the
## ScrollContainer below the header; both are found by name, so the layout around
## them can change.
##
## Tabs (HBoxContainer2/Panel): Panel_Defender, Panel_Enemy and Panel_levels work as
## one tab group. Clicking (or tapping) a tab makes it the active one (tab_active_*
## look) and the others inactive (tab_inactive_* look), and shows only its page in
## the ScrollContainer: VBoxContainer_defenders, VBoxContainer_enemy or
## VBoxContainer_levels. The tab that starts active is default_tab.
##
## Levels page: one StageItem card per entry of the JSON "Levels" array, in file
## order, in HBoxContainer_stages (stage_item.gd binds LevelName and levelIcon).
## Clicking a stage card zooms it, selects it (bordered; the first one at start)
## and lists its "SubLevel" entries, one LevelsItem each (levels_item.gd binds
## StartingBudget, totalEneny and each of its Waves: WaveName, numberOfEnemy), in
## the VBoxContainer_levels inside the scroll
## area. The scene has two VBoxContainer_levels (the stage strip above the scroll
## area and that list); the Levels tab shows and hides both. Design-time example
## cards are removed first.
##
## Defender / Enemy pages: one DefenderItem card per entry of the JSON "Defenders"
## (VBoxContainer_defenders) and "enemies" (VBoxContainer_enemy) arrays, in file
## order (defender_item.gd binds the values and bars). The design-time example cards
## are removed first. Each card sits in a holder Control as tall as the card, since
## the card's root is a Node2D.

## Where to go when there is no previous page (e.g. this scene was run on its own).
const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
const UNIT_ITEM_SCENE := preload("res://scenes/Game Admin Panel/DefenderItem.tscn")
const DEFENDER_PAGE := &"VBoxContainer_defenders"
const ENEMY_PAGE := &"VBoxContainer_enemy"
const KEY_DEFENDERS := "Defenders"
const KEY_ENEMIES := "enemies"
const STAGE_ITEM_SCENE := preload("res://scenes/Game Admin Panel/StageItem.tscn")
const STAGE_LIST := &"HBoxContainer_stages"
const KEY_LEVELS := "Levels"
const SUB_LEVEL_ITEM_SCENE := preload("res://scenes/Game Admin Panel/LevelsItem.tscn")
const LEVELS_PAGE := &"VBoxContainer_levels"
const KEY_SUB_LEVELS := "SubLevel"
## Tab panel -> the page (in ScrollContainer/VBoxContainer) it shows.
const TAB_PAGES := {
	&"Panel_Defender": &"VBoxContainer_defenders",
	&"Panel_Enemy": &"VBoxContainer_enemy",
	&"Panel_levels": &"VBoxContainer_levels",
}

@export_category("Tabs")
## The tab that is active when the panel opens.
@export_enum("Panel_Defender", "Panel_Enemy", "Panel_levels") var default_tab := "Panel_Defender"
@export var tab_active_color := Color("e89a09")
@export_range(0, 20) var tab_active_border_width := 0
@export var tab_active_border_color := Color("cccccc")
@export var tab_inactive_color := Color("1c170a")
@export_range(0, 20) var tab_inactive_border_width := 2
@export var tab_inactive_border_color := Color("778c8f92")

## The scroll area holding the pages (the one around VBoxContainer_defenders).
@onready var scroll_container: ScrollContainer = _find_page_scroll()
@onready var panel_menu: Control = find_child("Panel_Menu", true, false)

var level_data: GameLevelData

## Tab panel name -> [panel, pages].
var _tabs := {}
var _active_tab := &""
var _tab_active_style: StyleBoxFlat
var _tab_inactive_style: StyleBoxFlat
var _selected_stage: Control


func _ready() -> void:
	_setup_menu_button()
	_setup_tabs()
	load_game_levels()


# --- Tabs ------------------------------------------------------------------------

func _setup_tabs() -> void:
	for tab_name in TAB_PAGES:
		var panel := find_child(tab_name, true, false) as Panel
		# Every node with the page's name (the levels page has two parts).
		var pages := find_children(TAB_PAGES[tab_name], "Control", true, false)
		if panel == null or pages.is_empty():
			push_warning("GameAdminPanel: tab %s or its page %s is missing." % [tab_name, TAB_PAGES[tab_name]])
			continue
		_tabs[tab_name] = [panel, pages]
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.gui_input.connect(_on_tab_gui_input.bind(tab_name))
	if _tabs.is_empty():
		return
	# Both looks keep the designed shape (corner radius etc.) of the tabs' style.
	var base := (_tabs.values()[0][0] as Panel).get_theme_stylebox(&"panel") as StyleBoxFlat
	_tab_active_style = _make_tab_style(base, tab_active_color, tab_active_border_width, tab_active_border_color)
	_tab_inactive_style = _make_tab_style(base, tab_inactive_color, tab_inactive_border_width, tab_inactive_border_color)
	select_tab(StringName(default_tab) if _tabs.has(StringName(default_tab)) else _tabs.keys()[0])


func _make_tab_style(base: StyleBoxFlat, color: Color, border_width: int, border_color: Color) -> StyleBoxFlat:
	var style := base.duplicate() as StyleBoxFlat if base else StyleBoxFlat.new()
	style.bg_color = color
	style.set_border_width_all(border_width)
	style.border_color = border_color
	return style


func _on_tab_gui_input(event: InputEvent, tab_name: StringName) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		(_tabs[tab_name][0] as Control).accept_event()
		select_tab(tab_name)


## Makes `tab_name` the active tab: its look and its page; the others inactive and hidden.
func select_tab(tab_name: StringName) -> void:
	if not _tabs.has(tab_name):
		return
	_active_tab = tab_name
	for tab in _tabs:
		var panel: Panel = _tabs[tab][0]
		var active: bool = tab == tab_name
		panel.add_theme_stylebox_override(&"panel", _tab_active_style if active else _tab_inactive_style)
		for page: Control in _tabs[tab][1]:
			page.visible = active
	if scroll_container:
		scroll_container.scroll_vertical = 0


func _find_page_scroll() -> ScrollContainer:
	var node := find_child(DEFENDER_PAGE, true, false)
	while node and not node is ScrollContainer:
		node = node.get_parent()
	return node as ScrollContainer


func get_active_tab() -> StringName:
	return _active_tab


# --- Back navigation -----------------------------------------------------------

func _setup_menu_button() -> void:
	if panel_menu == null:
		push_warning("GameAdminPanel: no Panel_Menu node found; back navigation is unavailable.")
		return
	# Only the menu panel reacts; its label lets clicks through to it.
	panel_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel_menu.gui_input.connect(_on_panel_menu_gui_input)


func _on_panel_menu_gui_input(event: InputEvent) -> void:
	# Touch arrives as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
	# raw touch is handled only when that emulation is off, so a tap triggers once.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		panel_menu.accept_event()
		go_back()


func go_back() -> void:
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


## (Re)loads GameLevels.json and rebuilds the Defender / Enemy pages. Safe to call again.
func load_game_levels(reload := true) -> void:
	level_data = GameLevelData.get_shared(reload)
	if not level_data.ok:
		handle_json_error(level_data.errors)
	_populate_unit_pages()
	populate_stage_list(find_child(STAGE_LIST, true, false), _document().get(KEY_LEVELS, []))


# --- Defender / Enemy pages ---------------------------------------------------

func _document() -> Dictionary:
	return level_data.raw if level_data and level_data.raw is Dictionary else {}


func _populate_unit_pages() -> void:
	var document := _document()
	populate_unit_page(find_child(DEFENDER_PAGE, true, false), document.get(KEY_DEFENDERS, []))
	populate_unit_page(find_child(ENEMY_PAGE, true, false), document.get(KEY_ENEMIES, []))


## Rebuilds `page` with one DefenderItem card per entry of `entries`.
func populate_unit_page(page: Node, entries: Variant) -> void:
	if page == null:
		return
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()
	if not entries is Array:
		return
	for entry in entries:
		if not entry is Dictionary:
			continue
		var holder := Control.new()
		holder.name = "Item_%s" % str(entry.get("SceneName", "unit")).get_basename().validate_node_name()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.add_child(holder)
		var item := UNIT_ITEM_SCENE.instantiate()
		holder.add_child(item)
		# Height only: a card a few pixels wider than the page is clipped, not scrolled.
		item.content_size_changed.connect(func(size: Vector2) -> void: holder.custom_minimum_size = Vector2(0.0, size.y))
		item.setup(entry)


# --- Levels page ----------------------------------------------------------------

## Rebuilds `list` with one StageItem card per entry of `levels`.
func populate_stage_list(list: Node, levels: Variant) -> void:
	if list == null:
		push_warning("GameAdminPanel: no %s node found; the levels are not listed." % STAGE_LIST)
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	if not levels is Array:
		return
	for level in levels:
		if not level is Dictionary:
			continue
		var item := STAGE_ITEM_SCENE.instantiate()
		item.name = "StageItem_%d" % int(level.get("LevelId", list.get_child_count() + 1))
		list.add_child(item)
		item.setup(level)
		item.pressed.connect(select_stage)
	select_stage(list.get_child(0) if list.get_child_count() > 0 else null)


## Makes `item` (a StageItem card) the selected stage and lists its sub-levels.
func select_stage(item: Control) -> void:
	_selected_stage = item
	var list := item.get_parent() if item else find_child(STAGE_LIST, true, false)
	if list:
		for card in list.get_children():
			if card.has_method("set_selected"):
				card.set_selected(card == item)
	var sub_levels: Variant = item.data.get(KEY_SUB_LEVELS, []) if item else []
	populate_sub_level_list(_find_sub_level_list(), sub_levels)
	if scroll_container and _active_tab == &"Panel_levels":
		scroll_container.scroll_vertical = 0


func get_selected_stage() -> Control:
	return _selected_stage


## The VBoxContainer_levels inside the scroll area (not the stage strip above it).
func _find_sub_level_list() -> Node:
	return scroll_container.find_child(LEVELS_PAGE, true, false) if scroll_container else null


## Rebuilds `list` with one LevelsItem per entry of `sub_levels`.
func populate_sub_level_list(list: Node, sub_levels: Variant) -> void:
	if list == null:
		push_warning("GameAdminPanel: no %s in the scroll area; the sub-levels are not listed." % LEVELS_PAGE)
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	if not sub_levels is Array:
		return
	var enemies_by_id := _enemies_by_id()
	for i in sub_levels.size():
		if not sub_levels[i] is Dictionary:
			continue
		var item := SUB_LEVEL_ITEM_SCENE.instantiate()
		item.name = "LevelsItem_%d" % int(sub_levels[i].get("SublevelId", i + 1))
		list.add_child(item)
		item.setup(sub_levels[i], i, enemies_by_id)


## EnemiesId (int) -> entry of the JSON "enemies" list.
func _enemies_by_id() -> Dictionary:
	var by_id := {}
	var enemies: Variant = _document().get(KEY_ENEMIES, [])
	if enemies is Array:
		for enemy in enemies:
			if enemy is Dictionary and (enemy.get("EnemiesId") is int or enemy.get("EnemiesId") is float):
				by_id[int(enemy.EnemiesId)] = enemy
	return by_id


# --- Errors -------------------------------------------------------------------

## Missing file or invalid JSON: the pages stay empty and the reason is logged.
func handle_json_error(messages: PackedStringArray) -> void:
	for message in messages:
		push_error("GameAdminPanel: %s" % message)
