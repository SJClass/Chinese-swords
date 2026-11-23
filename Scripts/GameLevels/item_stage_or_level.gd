extends PanelContainer
## One stage tab in the levels page's stage list (ItemStageOrLevel.tscn). Shows the
## data and state it is given and reports taps; the page decides what they mean.
## Every look (StyleBox per state, colours, texts) is an exported value set in the
## scene, so it can be tuned in the Inspector. Nodes are found by name:
##   TextureRect_emblem   the stage picture: GameLevels.json Levels[].levelIcon, a file
##                        in STAGE_ICON_DIR (the scene's picture stays when it's missing)
##   Lock                 LevelIcon shown on locked stages
##   Label_stage          "STAGE 01"
##   Label_name           LevelName
##   ProgressBar          missions cleared
##   Star                 LevelIcon before the footer on finished stages
##   Label_footer         "41 / 45" (stars) when finished, "6 / 15 CLEARED", or LOCKED
## States: COMPLETED (every sub-level cleared), CURRENT (the stage being played),
## LOCKED (later stages; taps only shake the tab). The selected tab uses
## style_selected, with a slow glow pulse on its shadow.

## Clicked or tapped (also when locked: the page decides).
signal selected(item: Control)

enum State { COMPLETED, CURRENT, LOCKED }

## The game's amber (#E89A09), for callers that still use it.
const AMBER := Color(0.91, 0.604, 0.035)
const KEY_LEVEL_ICON := "levelIcon"
const STAGE_ICON_DIR := "res://assets/Icons-stages/"

@export_group("Styles")
@export var style_completed: StyleBox
@export var style_current: StyleBox
@export var style_locked: StyleBox
## The tab whose missions are shown.
@export var style_selected: StyleBox

@export_group("Colours")
@export var title_color := Color(0.7608, 0.6588, 0.4196, 1)
@export var title_selected_color := Color(0.9098, 0.6039, 0.0353, 1)
@export var name_color := Color(0.9529, 0.9176, 0.8235, 1)
@export var locked_text_color := Color(0.6627, 0.6392, 0.498, 1)
@export var footer_done_color := Color(0.5922, 0.7686, 0.349, 1)
@export var footer_progress_color := Color(0.9098, 0.6039, 0.0353, 1)
@export var emblem_locked_modulate := Color(0.45, 0.45, 0.42, 0.8)

@export_group("Texts")
## %02d: the stage's position (1-based).
@export var text_stage := "STAGE %02d"
## cleared, total
@export var text_progress := "%d / %d CLEARED"
## stars, max stars
@export var text_stars := "%d / %d"
@export var text_locked := "LOCKED"
## A stage locked only by the star count: stars the player has in the stage before,
## stars needed (progress keys star_gate_have / star_gate_need, set by game_levels.gd).
@export var text_locked_stars := "%d / %d STARS"
@export var text_no_missions := "NO MISSIONS"
@export var text_unnamed := "(unnamed)"

## Position of this stage in GameLevels.json (0-based) and its normalised data.
var stage_index := -1
var stage_data: Dictionary = {}
var state := State.CURRENT
var is_selected := false

@onready var title_label: Label = find_child("Label_stage", true, false) as Label
@onready var name_label: Label = find_child("Label_name", true, false) as Label
@onready var footer_label: Label = find_child("Label_footer", true, false) as Label
@onready var emblem: TextureRect = find_child("TextureRect_emblem", true, false) as TextureRect
@onready var lock_icon: CanvasItem = find_child("Lock", true, false) as CanvasItem
@onready var star_icon: CanvasItem = find_child("Star", true, false) as CanvasItem
@onready var progress_bar: Range = find_child("ProgressBar", true, false) as Range

var _progress := {}
## This tab's own copy of style_selected (its shadow pulses).
var _selected_style: StyleBoxFlat
var _glow_tween: Tween
## style_selected's shadow alpha (the pulse goes between it and 40 % of it).
var _glow_alpha := 0.0
var _hover_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	if style_selected is StyleBoxFlat:
		_selected_style = style_selected.duplicate()
		_glow_alpha = _selected_style.shadow_color.a
	_apply()


func set_stage(index: int, data: Dictionary, progress: Dictionary) -> void:
	stage_index = index
	stage_data = data
	_progress = progress
	if is_node_ready():
		_apply()


func set_state(new_state: State) -> void:
	state = new_state
	if is_node_ready():
		_apply()


func set_selected(value: bool) -> void:
	is_selected = value
	if is_node_ready():
		_apply()


## Shake used when a locked stage is tapped.
func deny() -> void:
	var start := position
	var shake := create_tween()
	for offset in [8.0, -7.0, 5.0, -3.0, 0.0]:
		shake.tween_property(self, "position:x", start.x + offset, 0.04)


func _apply() -> void:
	var locked := state == State.LOCKED
	mouse_default_cursor_shape = Control.CURSOR_ARROW if locked else Control.CURSOR_POINTING_HAND
	if title_label:
		title_label.text = text_stage % (stage_index + 1)
		title_label.add_theme_color_override("font_color",
				locked_text_color if locked else (title_selected_color if is_selected else title_color))
	if name_label:
		var stage_name := str(stage_data.get("name", ""))
		name_label.text = stage_name.to_upper() if stage_name != "" else text_unnamed
		name_label.add_theme_color_override("font_color", locked_text_color if locked else name_color)
	var art := _stage_icon(stage_data)
	if emblem:
		if art:
			emblem.texture = art
		emblem.modulate = emblem_locked_modulate if locked else Color.WHITE
	if lock_icon:
		lock_icon.visible = locked
	_apply_progress(locked)
	_apply_style()


func _apply_progress(locked: bool) -> void:
	var total := int(_progress.get("total", 0))
	var cleared := int(_progress.get("cleared", 0))
	var finished := total > 0 and cleared >= total
	if progress_bar:
		progress_bar.max_value = maxi(total, 1)
		progress_bar.value = cleared
		progress_bar.visible = total > 0
	if star_icon:
		star_icon.visible = finished and not locked
	if footer_label == null:
		return
	var color := footer_progress_color
	if locked:
		footer_label.text = text_locked
		if _progress.has("star_gate_need"):
			footer_label.text = text_locked_stars % [int(_progress.get("star_gate_have", 0)), int(_progress.get("star_gate_need", 0))]
		color = locked_text_color
	elif total == 0:
		footer_label.text = text_no_missions
	elif finished:
		footer_label.text = text_stars % [int(_progress.get("stars", 0)), int(_progress.get("max_stars", 0))]
		color = footer_done_color
	else:
		footer_label.text = text_progress % [cleared, total]
	footer_label.add_theme_color_override("font_color", color)


func _apply_style() -> void:
	if _glow_tween:
		_glow_tween.kill()
	var style: StyleBox
	if is_selected and _selected_style:
		style = _selected_style
		_selected_style.shadow_color.a = _glow_alpha
		_glow_tween = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		_glow_tween.tween_property(_selected_style, "shadow_color:a", _glow_alpha * 0.4, 1.1)
		_glow_tween.tween_property(_selected_style, "shadow_color:a", _glow_alpha, 1.1)
	else:
		style = {State.COMPLETED: style_completed, State.CURRENT: style_current}.get(state, style_locked)
	if style:
		add_theme_stylebox_override("panel", style)


## The stage's picture (levelIcon in STAGE_ICON_DIR), or null (with a warning when
## the key is set but the file isn't there).
func _stage_icon(data: Dictionary) -> Texture2D:
	var raw: Dictionary = data.get("raw", {}) if data.get("raw") is Dictionary else {}
	var icon_name: Variant = raw.get(KEY_LEVEL_ICON, data.get(KEY_LEVEL_ICON))
	if not icon_name is String or (icon_name as String).strip_edges() == "":
		return null
	var path := STAGE_ICON_DIR.path_join((icon_name as String).strip_edges())
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	push_warning("ItemStageOrLevel: stage \"%s\": %s \"%s\" not found at %s." % [data.get("name", "?"), KEY_LEVEL_ICON, icon_name, path])
	return null


func _on_hover(inside: bool) -> void:
	if state == State.LOCKED:
		return
	pivot_offset = size * 0.5
	if _hover_tween:
		_hover_tween.kill()
	_hover_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(self, "scale", Vector2.ONE * (1.02 if inside else 1.0), 0.12)


func _on_gui_input(event: InputEvent) -> void:
	# Touch arrives as an emulated left click; raw touch only when emulation is off.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		selected.emit(self)


## Letter-spaced version of the label's own font (kept for other callers).
static func _space_letters(label: Label, spacing: int) -> void:
	var spaced := FontVariation.new()
	spaced.base_font = label.get_theme_font("font")
	spaced.spacing_glyph = spacing
	label.add_theme_font_override("font", spaced)
