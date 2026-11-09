extends MarginContainer
## One stage card in the Game Admin Panel's Levels page (StageItem.tscn): shows one
## entry of GameLevels.json "Levels" (call setup(level)).
##
##   LevelName -> Label_titile
##   levelIcon -> TextureRect_image (a file in ICON_DIR)
## Clicking (or tapping) the card plays a short zoom on its PanelContainer and emits
## `pressed`; set_selected(true) gives the card the selected_border_* border (the
## designed style otherwise). The content does not move when the border changes.

signal pressed(item: Control)

const ICON_DIR := "res://assets/Icons-stages/"
const KEY_LEVEL_NAME := "LevelName"
const KEY_LEVEL_ICON := "levelIcon"

@export_category("Selected")
@export_range(0, 10) var selected_border_width := 3
@export var selected_border_color := Color("e89a09")
@export_category("Zoom on click")
## Peak scale of the zoom; 1 turns it off.
@export_range(1.0, 1.5, 0.01) var zoom_scale := 1.08
@export_range(0.05, 1.0, 0.01) var zoom_duration := 0.22

@onready var panel: Control = get_node_or_null("PanelContainer")
@onready var title_label: Label = find_child("Label_titile", true, false)
@onready var image: TextureRect = find_child("TextureRect_image", true, false)

var data: Dictionary = {}
var selected := false

var _normal_style: StyleBox
var _selected_style: StyleBox
var _zoom_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gui_input.connect(_on_gui_input)
	# The whole card is one button: clicks go through every child (a PanelContainer
	# stops the mouse by default and would swallow them) straight to this root.
	_let_clicks_through(self)
	_build_styles()


func set_selected(value: bool) -> void:
	selected = value
	if panel and _normal_style:
		panel.add_theme_stylebox_override(&"panel", _selected_style if value else _normal_style)


func _let_clicks_through(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_let_clicks_through(child)


## Normal = the designed style; selected = the same with the selected border. Both
## keep the designed content margins, so the card's content stays put.
func _build_styles() -> void:
	if panel == null:
		return
	var base := panel.get_theme_stylebox(&"panel")
	if base == null:
		return
	_normal_style = base.duplicate()
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_normal_style.set_content_margin(side, base.get_margin(side))
	_selected_style = _normal_style.duplicate()
	if _selected_style is StyleBoxFlat:
		(_selected_style as StyleBoxFlat).set_border_width_all(selected_border_width)
		(_selected_style as StyleBoxFlat).border_color = selected_border_color
	set_selected(selected)


## Quick zoom in and back out, from the bottom centre so the strip doesn't cut it off.
func play_zoom() -> void:
	if panel == null or zoom_scale <= 1.0:
		return
	if _zoom_tween:
		_zoom_tween.kill()
	panel.pivot_offset = Vector2(panel.size.x * 0.5, panel.size.y)
	panel.scale = Vector2.ONE
	_zoom_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_zoom_tween.tween_property(panel, "scale", Vector2.ONE * zoom_scale, zoom_duration * 0.45).set_ease(Tween.EASE_OUT)
	_zoom_tween.tween_property(panel, "scale", Vector2.ONE, zoom_duration * 0.55).set_ease(Tween.EASE_IN_OUT)


func _on_gui_input(event: InputEvent) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		play_zoom()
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
