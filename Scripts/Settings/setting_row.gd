@tool
extends PanelContainer
## One line of the settings page (SettingRow.tscn). Set it up in the Inspector:
##   kind         SECTION (amber heading), SLIDER (0..100 %), TOGGLE (ON / OFF), CHOICE
##                (one of `options`), KEY (a key binding), INFO (text), ACTION (a button)
##   title        the left label
##   setting_key  the Settings key it edits ("audio/master" …), for SLIDER / TOGGLE / CHOICE
##   coming_soon  shown greyed with a COMING SOON tag; ignores input
##   desktop_only hidden on Web and phones (window settings)
## The row reads its value from the Settings autoload and writes it back on change.

signal action_pressed(row: Control)

enum Kind { SECTION, SLIDER, TOGGLE, CHOICE, KEY, INFO, ACTION }

const AMBER := Color(0.96, 0.655, 0.102)
const TEXT := Color(0.91, 0.894, 0.847)
const GOLD := Color(0.91, 0.831, 0.541)
const DIM := Color(0.663, 0.643, 0.576)

@export var kind: Kind = Kind.TOGGLE:
	set(value):
		kind = value
		_refresh_layout()
@export var title := "Setting":
	set(value):
		title = value
		_refresh_layout()
@export var setting_key := ""
@export var options: PackedStringArray = []:
	set(value):
		options = value
		_refresh_layout()
## KEY: the binding shown; INFO: the text; ACTION: the button text.
@export var text_value := "":
	set(value):
		text_value = value
		_refresh_layout()
@export var coming_soon := false:
	set(value):
		coming_soon = value
		_refresh_layout()
@export var desktop_only := false

var _choices: Array[Button] = []
var _updating := false


func _ready() -> void:
	_refresh_layout()
	if Engine.is_editor_hint():
		return
	if desktop_only and not _is_desktop():
		visible = false
		return
	$HBox/Slider.value_changed.connect(_on_slider_changed)
	$HBox/Toggle.toggled.connect(_on_toggle_changed)
	$HBox/Action.pressed.connect(func() -> void: action_pressed.emit(self))
	refresh()


## Shows the current Settings value (after a reset, for example).
func refresh() -> void:
	var settings := _settings()
	if settings == null or setting_key == "" or coming_soon:
		return
	var value: Variant = settings.call("get_value", setting_key)
	_updating = true
	match kind:
		Kind.SLIDER:
			$HBox/Slider.value = float(value)
			$HBox/Value.text = "%d%%" % int(value)
		Kind.TOGGLE:
			$HBox/Toggle.button_pressed = bool(value)
			_style_toggle(bool(value))
		Kind.CHOICE:
			for i in _choices.size():
				_choices[i].button_pressed = i == int(value)
	_updating = false


## The ACTION button (for the page to change its text, e.g. "TAP AGAIN TO CONFIRM").
func set_action_text(value: String) -> void:
	$HBox/Action.text = value


func set_action_disabled(value: bool) -> void:
	$HBox/Action.disabled = value


func _refresh_layout() -> void:
	if not is_node_ready():
		return
	var heading := kind == Kind.SECTION
	add_theme_stylebox_override("panel", _row_style(heading))
	var label := $HBox/Title as Label
	label.text = title
	label.add_theme_color_override("font_color", AMBER if heading else TEXT)
	label.add_theme_font_size_override("font_size", 15 if heading else 20)
	label.custom_minimum_size.x = 0.0 if heading else 480.0
	$HBox/Slider.visible = kind == Kind.SLIDER
	$HBox/Toggle.visible = kind == Kind.TOGGLE
	$HBox/Choices.visible = kind == Kind.CHOICE
	$HBox/Key.visible = kind == Kind.KEY
	$HBox/Info.visible = kind == Kind.INFO
	$HBox/Action.visible = kind == Kind.ACTION
	$HBox/Value.visible = kind == Kind.SLIDER
	$HBox/Soon.visible = coming_soon and not heading
	$HBox/Key.text = text_value
	$HBox/Info.text = text_value
	$HBox/Action.text = text_value
	_build_choices()
	modulate.a = 0.45 if coming_soon and not heading else 1.0
	for control in [$HBox/Slider, $HBox/Toggle, $HBox/Action]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE if coming_soon else Control.MOUSE_FILTER_STOP
	$HBox/Slider.editable = not coming_soon
	$HBox/Toggle.disabled = coming_soon
	if kind == Kind.TOGGLE:
		_style_toggle($HBox/Toggle.button_pressed)


func _build_choices() -> void:
	var box := $HBox/Choices as HBoxContainer
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	_choices.clear()
	if kind != Kind.CHOICE:
		return
	var group := ButtonGroup.new()
	for i in options.size():
		var button := Button.new()
		button.text = options[i]
		button.toggle_mode = true
		button.button_group = group
		button.disabled = coming_soon
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 15)
		for state in ["normal", "hover", "focus", "disabled"]:
			button.add_theme_stylebox_override(state, _chip_style(false))
		for state in ["pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(state, _chip_style(true))
		button.add_theme_color_override("font_color", DIM)
		button.add_theme_color_override("font_hover_color", TEXT)
		button.add_theme_color_override("font_pressed_color", Color(0.11, 0.106, 0.078))
		button.add_theme_color_override("font_hover_pressed_color", Color(0.11, 0.106, 0.078))
		button.add_theme_color_override("font_disabled_color", DIM)
		button.toggled.connect(func(on: bool) -> void:
			if on and not _updating:
				_write(i))
		box.add_child(button)
		_choices.append(button)
	if not options.is_empty():
		_updating = true  # just a starting look; refresh() shows the real value
		_choices[0].button_pressed = true
		_updating = false


func _on_slider_changed(value: float) -> void:
	$HBox/Value.text = "%d%%" % int(value)
	if not _updating:
		_write(int(value))


func _on_toggle_changed(on: bool) -> void:
	_style_toggle(on)
	if not _updating:
		_write(on)


func _write(value: Variant) -> void:
	var settings := _settings()
	if settings and setting_key != "" and not coming_soon:
		settings.call("set_value", setting_key, value)


func _style_toggle(on: bool) -> void:
	var toggle := $HBox/Toggle as Button
	toggle.text = "ON" if on else "OFF"
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		toggle.add_theme_stylebox_override(state, _chip_style(on))
	var color := Color(0.11, 0.106, 0.078) if on else DIM
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		toggle.add_theme_color_override(state, color)


func _settings() -> Node:
	return get_node_or_null(^"/root/Settings") if is_inside_tree() else null


static func _is_desktop() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web")


static func _chip_style(on: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = AMBER if on else Color(0.15, 0.14, 0.106)
	style.border_color = AMBER if on else Color(0.353, 0.345, 0.298)
	style.set_border_width_all(2)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


static func _row_style(heading: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(0.18, 0.173, 0.137) if not heading else Color(0, 0, 0, 0)
	style.border_width_bottom = 0 if heading else 1
	style.content_margin_top = 14.0 if heading else 7.0
	style.content_margin_bottom = 4.0 if heading else 7.0
	return style
