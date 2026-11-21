extends Button
## One stage tab on the Units & Towers page's Missions tab (StageItem.tscn): a toggle
## Button showing one GameLevels.json "Levels" entry (call setup(level)): LevelName as
## its text, levelIcon (a file in ICON_DIR) as its icon. Its looks per state (normal,
## hover, pressed = selected) are in the scene. Emits stage_pressed when tapped.

signal stage_pressed(item: Control)

const ICON_DIR := "res://assets/Icons-stages/"

var data: Dictionary = {}


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_NONE
	pressed.connect(func() -> void: stage_pressed.emit(self))


func setup(level: Dictionary) -> void:
	data = level
	text = str(level.get("LevelName", "-")).to_upper()
	var icon_name: Variant = level.get("levelIcon")
	var path := ICON_DIR.path_join(icon_name) if icon_name is String and icon_name != "" else ""
	icon = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null


func set_selected(value: bool) -> void:
	set_pressed_no_signal(value)
