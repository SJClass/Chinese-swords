extends Node2D
## Game admin panel: shows the level configuration from GameLevels.json (through
## GameLevelData) using the panel's own designed blocks as templates.
##
## The scene is designed with one filled-in example of each block. At start the
## first of each is kept as a template and the example copies are removed, then the
## list is rebuilt from the JSON, so the number of levels, sub-levels, waves and
## units always follows the file:
##   VBoxContainer_Level          one per level        (Label_name)
##   VBoxContainer_subLevel       one per sub-level    ("Sub Level : N", total enemies)
##   PanelContainer_Wave          one per wave         (name, share of total, enemy count)
##   HBoxContainer4 (unit row)    one per unit entry   (unit name, count)
## Fields without a dedicated label (anything new in the JSON) are shown with the
## designed "label : value" row, nested for objects and lists.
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

const LEVEL_BLOCK := "VBoxContainer_Level"
const SUB_LEVEL_BLOCK := "MarginContainer/VBoxContainer/VBoxContainer_subLevel"
const WAVE_BLOCK := "PanelContainer_Wave"
const UNIT_ROW := "MarginContainer/VBoxContainer2/VBoxContainer/HBoxContainer4"
const PROPERTY_ROW := "MarginContainer/VBoxContainer2/HBoxContainer3"
const INDENT := "      "
## Where to go when there is no previous page (e.g. this scene was run on its own).
const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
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

## Friendly unit names (as the design labels them); others fall back to the file name.
const UNIT_DISPLAY_NAMES := {
	"Soldier.tscn": "Soldiers",
	"SoldierWithRocket.tscn": "Soldiers with rocket",
	"TankInfantryFightingVehicle.tscn": "Tank",
	"ParaTank.tscn": "Para Tank",
	"TankHeavyVehicle.tscn": "Heavy Tank",
	"HowitzerGunTanker.tscn": "Howitzer",
	"WheeledHowitzer.tscn": "Wheeled Howitzer",
}

@onready var scroll_container: ScrollContainer = find_child("ScrollContainer", true, false)
## The levels page; the level blocks are built in it.
@onready var level_list: VBoxContainer = find_child("VBoxContainer_levels", true, false)
@onready var panel_menu: Control = find_child("Panel_Menu", true, false)

var level_data: GameLevelData

var _level_template: Control
var _sub_level_template: Control
var _wave_template: Control
var _unit_row_template: Control
var _property_row_template: Control
var _status_label: Label
## Tab panel name -> [panel, page].
var _tabs := {}
var _active_tab := &""
var _tab_active_style: StyleBoxFlat
var _tab_inactive_style: StyleBoxFlat


func _ready() -> void:
	_setup_menu_button()
	_setup_tabs()
	_capture_templates()
	load_game_levels()


# --- Tabs ------------------------------------------------------------------------

func _setup_tabs() -> void:
	for tab_name in TAB_PAGES:
		var panel := find_child(tab_name, true, false) as Panel
		var page := find_child(TAB_PAGES[tab_name], true, false) as Control
		if panel == null or page == null:
			push_warning("GameAdminPanel: tab %s or its page %s is missing." % [tab_name, TAB_PAGES[tab_name]])
			continue
		_tabs[tab_name] = [panel, page]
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
		var page: Control = _tabs[tab][1]
		var active: bool = tab == tab_name
		panel.add_theme_stylebox_override(&"panel", _tab_active_style if active else _tab_inactive_style)
		page.visible = active
	if scroll_container:
		scroll_container.scroll_vertical = 0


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


## (Re)loads GameLevels.json and rebuilds the panel. Safe to call again at any time.
func load_game_levels(reload := true) -> void:
	level_data = GameLevelData.get_shared(reload)
	_clear_level_list()
	if not level_data.ok:
		handle_json_error(level_data.errors)
		return
	if level_data.levels.is_empty():
		_show_status(["%s contains no levels." % level_data.path], true)
		return
	populate_level_list(level_data.levels)
	# Validation errors (broken stages/sub-levels) first, then softer warnings.
	_show_status(level_data.validation_errors + level_data.warnings, not level_data.validation_errors.is_empty())


# --- Templates -------------------------------------------------------------

## Keeps detached copies of the designed blocks, each emptied of its example
## children, and removes the example content from the list.
func _capture_templates() -> void:
	var level := level_list.get_node(LEVEL_BLOCK) as Control
	var sub_level := level.get_node(SUB_LEVEL_BLOCK) as Control
	var wave := sub_level.get_node(WAVE_BLOCK) as Control
	_unit_row_template = wave.get_node(UNIT_ROW).duplicate() as Control
	_property_row_template = wave.get_node(PROPERTY_ROW).duplicate() as Control
	_wave_template = wave.duplicate() as Control
	_sub_level_template = sub_level.duplicate() as Control
	_level_template = level.duplicate() as Control
	_strip(_level_template.get_node("MarginContainer/VBoxContainer"), "VBoxContainer_subLevel")
	_strip(_sub_level_template, "PanelContainer_Wave")
	_strip(_wave_template.get_node("MarginContainer/VBoxContainer2/VBoxContainer"), "")
	# Status/error line, styled like the designed "Sub Level" heading.
	_status_label = sub_level.get_node("Label").duplicate() as Label
	_status_label.name = "Label_Status"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.hide()


## Removes children whose name starts with `prefix` ("" = all children).
func _strip(container: Node, prefix: String) -> void:
	for child in container.get_children():
		if prefix == "" or child.name.begins_with(prefix):
			container.remove_child(child)
			child.free()


func _clear_level_list() -> void:
	for child in level_list.get_children():
		if child != _status_label:
			level_list.remove_child(child)
			child.queue_free()
	if _status_label.get_parent() == null:
		level_list.add_child(_status_label)
	level_list.move_child(_status_label, 0)
	_status_label.hide()


# --- Population ------------------------------------------------------------

func populate_level_list(levels: Array[Dictionary]) -> void:
	for i in levels.size():
		var item := _level_template.duplicate() as Control
		item.name = "VBoxContainer_Level%d" % (i + 1)
		item.show()  # the designed example may be hidden in the editor
		level_list.add_child(item)
		populate_level_item(item, levels[i])


func populate_level_item(item: Control, level: Dictionary) -> void:
	_set_text(item, "MarginContainer/VBoxContainer/HBoxContainer2/Label_name", level.name if level.name != "" else "(unnamed)")
	var body := item.get_node("MarginContainer/VBoxContainer")
	populate_property_fields(body, level.extra, 0)
	var sub_levels: Array = level.sub_levels
	for i in sub_levels.size():
		var block := _sub_level_template.duplicate() as Control
		block.name = "VBoxContainer_subLevel%d" % (i + 1)
		body.add_child(block)
		_populate_sub_level(block, sub_levels[i], i)


func _populate_sub_level(block: Control, sub_level: Dictionary, index: int) -> void:
	_set_text(block, "Label", "Sub Level : %d" % (index + 1))
	_set_text(block, "HBoxContainer/Label2_count", _format_value(sub_level.total_enemies))
	populate_property_fields(block, sub_level.extra, 0)
	var waves: Array = sub_level.waves
	for i in waves.size():
		var panel := _wave_template.duplicate() as Control
		panel.name = "PanelContainer_Wave%d" % (i + 1)
		block.add_child(panel)
		_populate_wave(panel, waves[i], sub_level.total_enemies)


func _populate_wave(panel: Control, wave: Dictionary, total_enemies: Variant) -> void:
	var rows := "MarginContainer/VBoxContainer2/"
	_set_text(panel, rows + "HBoxContainer2/Label_WaveName", "%s :  " % (wave.name if wave.name != "" else "(unnamed wave)"))
	# Share of the sub-level's enemies, as the design shows it ("40%").
	var share := ""
	if float(total_enemies) > 0.0:
		share = "%d%%" % roundi(float(wave.number_of_enemies) / float(total_enemies) * 100.0)
	_set_text(panel, rows + "HBoxContainer2/Label_Name", share)
	_set_text(panel, rows + "HBoxContainer3/Label2", _format_value(wave.number_of_enemies))
	var unit_list := panel.get_node(rows + "VBoxContainer")
	for unit: Dictionary in wave.units:
		var row := _unit_row_template.duplicate() as Control
		unit_list.add_child(row)
		_set_text(row, "Label_WeponName", "%s :  " % _unit_display_name(unit.scene))
		_set_text(row, "Label_WeponCount", _format_value(unit.count))
		populate_property_fields(unit_list, unit.extra, 1)
	populate_property_fields(panel.get_node(rows.trim_suffix("/")), wave.extra, 0)


## Shows every entry of `fields` with the designed "label : value" row. Objects and
## lists are shown as a heading row followed by their entries, indented.
func populate_property_fields(container: Node, fields: Variant, depth: int) -> void:
	if fields is Dictionary:
		for key in fields:
			_add_property(container, str(key), fields[key], depth)
	elif fields is Array:
		for i in fields.size():
			_add_property(container, "[%d]" % (i + 1), fields[i], depth)


func _add_property(container: Node, key: String, value: Variant, depth: int) -> void:
	var row := _property_row_template.duplicate() as Control
	container.add_child(row)
	var labels := row.get_children().filter(func(n): return n is Label)
	labels[0].text = "%s%s :  " % [INDENT.repeat(depth), key.capitalize() if not key.begins_with("[") else key]
	labels[1].text = "" if value is Dictionary or value is Array else _format_value(value)
	if value is Dictionary or value is Array:
		populate_property_fields(container, value, depth + 1)


# --- Errors / status ---------------------------------------------------------

## Missing file, invalid JSON or an unexpected structure: the panel stays usable and
## says what is wrong.
func handle_json_error(messages: PackedStringArray) -> void:
	for message in messages:
		push_error("GameAdminPanel: %s" % message)
	_show_status(messages, true)


func _show_status(messages: Variant, is_error: bool) -> void:
	if messages.is_empty():
		_status_label.hide()
		return
	var heading := "Can't show the level configuration:" if is_error else "Level data notes:"
	_status_label.text = heading + "\n• " + "\n• ".join(messages)
	_status_label.modulate = Color(1.0, 0.45, 0.4) if is_error else Color(1.0, 0.85, 0.45)
	_status_label.show()


# --- Formatting --------------------------------------------------------------

func _set_text(root: Node, path: String, text: String) -> void:
	var label := root.get_node_or_null(path) as Label
	if label:
		label.text = text


func _format_value(value: Variant) -> String:
	match typeof(value):
		TYPE_BOOL:
			return "true" if value else "false"
		TYPE_FLOAT:
			return str(int(value)) if is_equal_approx(value, roundf(value)) else str(value)
		TYPE_NIL:
			return "null"
		TYPE_ARRAY, TYPE_DICTIONARY:
			return JSON.stringify(value)
	return str(value)


func _unit_display_name(scene_name: String) -> String:
	if UNIT_DISPLAY_NAMES.has(scene_name):
		return UNIT_DISPLAY_NAMES[scene_name]
	return scene_name.get_basename().capitalize() if scene_name != "" else "(unnamed)"
