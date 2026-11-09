extends MarginContainer
## One stage card in the Game Admin Panel's Levels page (StageItem.tscn): shows one
## entry of GameLevels.json "Levels" (call setup(level)).
##
##   LevelName -> Label_titile
##   levelIcon -> TextureRect_image (a file in ICON_DIR)
## Clicking (or tapping) the card emits `pressed`; set_selected() dims the others.

signal pressed(item: Control)

## Look of a card that is not the selected stage.
const UNSELECTED_MODULATE := Color(1.0, 1.0, 1.0, 0.55)

const ICON_DIR := "res://assets/Icons-stages/"
const KEY_LEVEL_NAME := "LevelName"
const KEY_LEVEL_ICON := "levelIcon"

@onready var title_label: Label = find_child("Label_titile", true, false)
@onready var image: TextureRect = find_child("TextureRect_image", true, false)

var data: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gui_input.connect(_on_gui_input)


func set_selected(selected: bool) -> void:
	modulate = Color.WHITE if selected else UNSELECTED_MODULATE


func _on_gui_input(event: InputEvent) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		pressed.emit(self)


## Fills the card from one raw "Levels" entry.
func setup(level: Dictionary) -> void:
	data = level
	if not is_node_ready():
		await ready
	if title_label:
		var level_name := str(level.get(KEY_LEVEL_NAME, "")).strip_edges()
		title_label.text = level_name if level_name != "" else "(unnamed)"
	if image:
		image.texture = _load_icon(str(level.get(KEY_LEVEL_ICON, "")).strip_edges())


func _load_icon(file_name: String) -> Texture2D:
	if file_name == "":
		return null
	var path := ICON_DIR + file_name
	if not ResourceLoader.exists(path):
		push_warning("StageItem: level icon %s not found." % path)
		return null
	return load(path) as Texture2D
