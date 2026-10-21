extends Node2D
## Landing page menu. Clicking (or tapping) a menu entry opens its scene through the
## global SceneManager, which animates the change and ignores repeated clicks
## during the transition.

const GAME_SCENE := "res://scenes/game.tscn"
const LEVELS_SCENE := "res://scenes/GameLevels/GameLevels.tscn"
const UNITS_SCENE := "res://scenes/UnitsList/UnitsList.tscn"

@onready var label_new_game: Label = $UI/Panel/VBoxContainer/HBoxContainer/Label_NewGame
@onready var label_levels: Label = $UI/Panel/VBoxContainer/HBoxContainer3/Label2
@onready var label_units: Label = $"UI/Panel/VBoxContainer/HBoxContainer2/Label2_Unit&Towers"


func _ready() -> void:
	_make_menu_entry(label_new_game, GAME_SCENE)
	_make_menu_entry(label_levels, LEVELS_SCENE)
	_make_menu_entry(label_units, UNITS_SCENE)


## Labels ignore the mouse by default; this one opens `scene_path` when clicked.
func _make_menu_entry(label: Label, scene_path: String) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	label.gui_input.connect(_on_menu_entry_gui_input.bind(label, scene_path))


func _on_menu_entry_gui_input(event: InputEvent, label: Label, scene_path: String) -> void:
	# Touch arrives here as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
	# raw touch is handled only when that emulation is off, so a tap triggers once.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		label.accept_event()
		if scene_path == GAME_SCENE:
			# New Game plays the first mission of GameLevels.json (no stale selection).
			GameLevelData.select_first_sub_level()
		SceneManager.change_scene(scene_path)
