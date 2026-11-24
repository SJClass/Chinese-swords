@tool
extends PanelContainer
## One line of the settings page (SettingRow.tscn). Set it up in the Inspector:
##   kind         SECTION (amber heading), SLIDER (0..100 %), TOGGLE (OFF / ON switch),
##                CHOICE (one of `options`), KEY (a key binding), INFO (text), ACTION
##                (a button)
##   title        the main label; description: the line under it
##   setting_key  the Settings key it edits ("audio/master" …), for SLIDER / TOGGLE / CHOICE
##   coming_soon  shown dimmed with a SOON tag; ignores input
##   desktop_only hidden on Web and phones (window settings)
## Every look (row card, heading, switch and choice segments, colours) is an exported
## value set in the scene. The row reads its value from the Settings autoload and
## writes it back on change.

signal action_pressed(row: Control)

enum Kind { SECTION, SLIDER, TOGGLE, CHOICE, KEY, INFO, ACTION }

@export var kind: Kind = Kind.TOGGLE:
	set(value):
		kind = value
		_refresh_layout()
@export var title := "Setting":
	set(value):
		title = value
		_refresh_layout()
## One short line under the title (rows only).
@export_multiline var description := "":
	set(value):
		description = value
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

@export_group("Styles")
## A setting line (a card).
@export var style_row: StyleBox
## A SECTION heading.
@export var style_heading: StyleBox
## OFF / ON and choice segments: not chosen, under the mouse, chosen.
@export var style_segment: StyleBox
@export var style_segment_hover: StyleBox
@export var style_segment_on: StyleBox

@export_group("Colours")
@export var heading_color := Color(0.9098, 0.6039, 0.0353, 1)
@export var title_color := Color(0.9529, 0.9176, 0.8235, 1)
@export var segment_color := Color(0.6627, 0.6392, 0.498, 1)
@export var segment_hover_color := Color(0.9529, 0.9176, 0.8235, 1)
@export var segment_on_color := Color(0.1098, 0.0902, 0.0392, 1)
## Rows marked coming_soon.
@export var coming_soon_modulate := Color(1, 1, 1, 0.55)

## Set by the page (not in the Inspector): the row still shows its value, dimmed, but
## can't be changed (a choice that only counts while another toggle is off).
var locked := false:
	set(value):
		if locked == value:
			return
		locked = value
		_refresh_layout()
		refresh()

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
	$HBox/Switch/Button_off.pressed.connect(_on_switch_pressed.bind(false))
	$HBox/Switch/Button_on.pressed.connect(_on_switch_pressed.bind(true))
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
			_show_switch(bool(value))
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
	var style := style_heading if heading else style_row
	if style:
		add_theme_stylebox_override("panel", style)
	var label := $HBox/Text/Title as Label
	label.text = title
	label.add_theme_color_override("font_color", heading_color if heading else title_color)
	label.add_theme_font_size_override("font_size", 16 if heading else 21)
	$HBox/Text.custom_minimum_size.x = 0.0 if heading else 520.0
	$HBox/Text/Description.text = description
	$HBox/Text/Description.visible = description != "" and not heading
	$HBox/Slider.visible = kind == Kind.SLIDER
	$HBox/Switch.visible = kind == Kind.TOGGLE
	$HBox/Choices.visible = kind == Kind.CHOICE
	$HBox/Key.visible = kind == Kind.KEY
	$HBox/Info.visible = kind == Kind.INFO
	$HBox/Action.visible = kind == Kind.ACTION
	$HBox/Value.visible = kind == Kind.SLIDER
	$HBox/Soon.visible = coming_soon and not heading
	$HBox/Key.text = text_value
	$HBox/Info.text = text_value
	$HBox/Action.text = text_value
	for button in [$HBox/Switch/Button_off, $HBox/Switch/Button_on]:
		_style_segment(button)
		button.disabled = coming_soon
	_build_choices()
	var blocked := coming_soon or locked
	modulate = coming_soon_modulate if blocked and not heading else Color.WHITE
	# A locked row keeps its buttons enabled (so the chosen one still looks chosen) and
	# only stops taking the mouse.
	var buttons: Array = [$HBox/Switch/Button_off, $HBox/Switch/Button_on, $HBox/Slider, $HBox/Action]
	buttons.append_array(_choices)
	for control: Control in buttons:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE if blocked else Control.MOUSE_FILTER_STOP
	$HBox/Slider.editable = not blocked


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
		button.custom_minimum_size = Vector2(0, 44)
		button.add_theme_font_size_override("font_size", 17)
		_style_segment(button)
		button.toggled.connect(func(on: bool) -> void:
			if on and not _updating:
				MenuButtonFX.play_click()
				_write(i))
		box.add_child(button)
		_choices.append(button)
	if not options.is_empty():
		_updating = true  # just a starting look; refresh() shows the real value
		_choices[0].button_pressed = true
		_updating = false


## The segment look (from the scene's styles) on a switch or choice button.
func _style_segment(button: Button) -> void:
	for state in ["normal", "focus", "disabled"]:
		if style_segment:
			button.add_theme_stylebox_override(state, style_segment)
	if style_segment_hover:
		button.add_theme_stylebox_override("hover", style_segment_hover)
	if style_segment_on:
		button.add_theme_stylebox_override("pressed", style_segment_on)
	button.add_theme_color_override("font_color", segment_color)
	button.add_theme_color_override("font_disabled_color", segment_color)
	button.add_theme_color_override("font_hover_color", segment_hover_color)
	button.add_theme_color_override("font_pressed_color", segment_on_color)
	button.add_theme_color_override("font_hover_pressed_color", segment_on_color)


func _show_switch(on: bool) -> void:
	$HBox/Switch/Button_on.button_pressed = on
	$HBox/Switch/Button_off.button_pressed = not on


func _on_slider_changed(value: float) -> void:
	$HBox/Value.text = "%d%%" % int(value)
	if not _updating:
		_write(int(value))


func _on_switch_pressed(on: bool) -> void:
	MenuButtonFX.play_click()
	_show_switch(on)
	if not _updating:
		_write(on)


func _write(value: Variant) -> void:
	var settings := _settings()
	if settings and setting_key != "" and not coming_soon and not locked:
		settings.call("set_value", setting_key, value)


func _settings() -> Node:
	return get_node_or_null(^"/root/Settings") if is_inside_tree() else null


static func _is_desktop() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web")
