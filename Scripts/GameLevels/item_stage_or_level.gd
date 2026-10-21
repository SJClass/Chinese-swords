extends Panel
## One stage card on the levels page. Shows the data and state it is given and
## reports taps; the page decides what they mean. Loads no data itself.
##
## The card keeps the scene's design (frame, gradient, inner border, labels, emblem)
## and restyles it per state:
##   COMPLETED  every sub-level cleared: amber frame, check badge, full bar, star total
##   CURRENT    the stage being played: amber frame, "x / y CLEARED"
##   LOCKED     later stages: grey, lock badge, "LOCKED", taps only shake the card
## The selected card glows and shows a pointer underneath. A connector line to the
## next card (solid amber, or dashed grey towards a locked stage) is drawn here too.

## Clicked or tapped (also when locked: the page decides).
signal selected(item: Control)

const LevelIcon := preload("res://Scripts/GameLevels/level_icon.gd")

enum State { COMPLETED, CURRENT, LOCKED }

const AMBER := Color(0.97, 0.66, 0.1)
const AMBER_DIM := Color(0.97, 0.66, 0.1, 0.35)
const GREY := Color(0.38, 0.38, 0.36)
const GREY_TEXT := Color(0.6, 0.6, 0.57)
const SEGMENT_OFF := Color(0.24, 0.23, 0.2)
const EMBLEM_ART := "stage_emblem_%d"

## Position of this stage in GameLevels.json (0-based) and its normalised data.
var stage_index := -1
var stage_data: Dictionary = {}
var state := State.CURRENT
var is_selected := false
## Connector to the next card: 0 none, 1 solid amber, 2 dashed grey.
var connector := 0
var connector_length := 40.0

@onready var title_label: Label = $Label
@onready var name_label: Label = $Label2
@onready var emblem: Sprite2D = $Sprite2D
@onready var footer_label: Label = $Label3
@onready var progress_bar: Control = get_node_or_null("ProgressBar")
@onready var gradient: CanvasItem = get_node_or_null("TextureRect")
@onready var inner_border: Panel = get_node_or_null("Panel_Inner_border")

var _frame_style: StyleBoxFlat
var _inner_style: StyleBoxFlat
var _segments: HBoxContainer
var _footer_star: LevelIcon
var _badge: LevelIcon
var _glow_tween: Tween
var _hover_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Clip the children to the card's shape and still draw the card itself (its
	# frame, glow, pointer and connector).
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_style = (get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
	add_theme_stylebox_override("panel", _frame_style)
	if inner_border:
		_inner_style = (inner_border.get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
		inner_border.add_theme_stylebox_override("panel", _inner_style)
	_space_letters(title_label, 5)
	_build_segments()
	_build_footer()
	_badge = LevelIcon.create(LevelIcon.Kind.CHECK, 44)
	add_child(_badge)


func set_stage(index: int, data: Dictionary, progress: Dictionary) -> void:
	stage_index = index
	stage_data = data
	title_label.text = "STAGE %02d" % (index + 1)
	name_label.text = data.get("name", "") if data.get("name", "") != "" else "(unnamed)"
	var art := LevelIcon.find_art(EMBLEM_ART % (index + 1))
	if art:
		emblem.texture = art
		emblem.scale = Vector2.ONE * (160.0 / maxf(art.get_width(), art.get_height()))
	_fill_segments(progress)
	_set_footer_progress(progress)


func set_state(new_state: State) -> void:
	state = new_state
	var locked := state == State.LOCKED
	mouse_default_cursor_shape = Control.CURSOR_ARROW if locked else Control.CURSOR_POINTING_HAND
	_frame_style.border_color = GREY if locked else AMBER
	if _inner_style:
		_inner_style.border_color = Color(GREY, 0.6) if locked else Color(AMBER, 0.55)
	if gradient:
		# The scene's olive gradient marks finished stages; others are darker.
		gradient.modulate = Color.WHITE if state == State.COMPLETED else (Color(0.3, 0.3, 0.3) if locked else Color(0.55, 0.5, 0.42))
	title_label.add_theme_color_override("font_color", GREY_TEXT if locked else AMBER)
	name_label.add_theme_color_override("font_color", GREY_TEXT if locked else Color.WHITE)
	emblem.modulate = Color(0.42, 0.42, 0.42, 0.85) if locked else Color.WHITE
	# Badge: check on finished stages (top-right), lock on locked ones (on the emblem).
	_badge.visible = state != State.CURRENT
	if state == State.COMPLETED:
		_badge.kind = LevelIcon.Kind.CHECK
		_badge.position = Vector2(size.x - 62, 14)
	elif locked:
		_badge.kind = LevelIcon.Kind.LOCK
		_badge.position = emblem.position + Vector2(22, 18)
	if locked:
		_footer_star.hide()
		footer_label.text = "LOCKED"
		footer_label.add_theme_color_override("font_color", GREY_TEXT)
	queue_redraw()


func set_selected(value: bool) -> void:
	is_selected = value
	if _glow_tween:
		_glow_tween.kill()
	_frame_style.shadow_size = 14 if value else 0
	_frame_style.set_border_width_all(4 if value else 3)
	_frame_style.shadow_color = Color(AMBER, 0.55)
	if value:
		_glow_tween = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		_glow_tween.tween_property(_frame_style, "shadow_color:a", 0.25, 1.1)
		_glow_tween.tween_property(_frame_style, "shadow_color:a", 0.6, 1.1)
	queue_redraw()


func set_connector(kind: int, length: float) -> void:
	connector = kind
	connector_length = length
	queue_redraw()


## Shake used when a locked stage is tapped.
func deny() -> void:
	var start := position
	var shake := create_tween()
	for offset in [8.0, -7.0, 5.0, -3.0, 0.0]:
		shake.tween_property(self, "position:x", start.x + offset, 0.04)


# --- Drawing: pointer and connector -------------------------------------------

func _draw() -> void:
	if is_selected:
		var tip := Vector2(size.x * 0.5, size.y + 16)
		draw_colored_polygon(PackedVector2Array([tip + Vector2(-13, -12), tip + Vector2(13, -12), tip]), AMBER)
	if connector > 0:
		var y := size.y * 0.55
		var from := Vector2(size.x + 2, y)
		var to := Vector2(size.x + connector_length - 2, y)
		if connector == 1:
			draw_line(from, to, AMBER, 4.0)
		else:
			draw_dashed_line(from, to, GREY, 3.0, 8.0)


# --- Progress segments and footer ----------------------------------------------

## One segment per sub-level, in the place of the scene's progress bar.
func _build_segments() -> void:
	_segments = HBoxContainer.new()
	_segments.add_theme_constant_override("separation", 6)
	_segments.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if progress_bar:
		_segments.position = progress_bar.position
		_segments.size = Vector2(progress_bar.size.x, 7)
		progress_bar.hide()
	else:
		_segments.position = Vector2(30, 300)
		_segments.size = Vector2(size.x - 60, 7)
	add_child(_segments)


func _fill_segments(progress: Dictionary) -> void:
	for child in _segments.get_children():
		child.free()
	for i in int(progress.get("total", 0)):
		var segment := Panel.new()
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		segment.custom_minimum_size = Vector2(0, 7)
		segment.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = AMBER if i < int(progress.cleared) else SEGMENT_OFF
		segment.add_theme_stylebox_override("panel", style)
		_segments.add_child(segment)


## Footer: "★ 14 / 15" when finished, "2 / 5 CLEARED" while in progress.
func _build_footer() -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.position = footer_label.position
	row.size = footer_label.size
	add_child(row)
	_footer_star = LevelIcon.create(LevelIcon.Kind.STAR_FILLED, 22)
	_footer_star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_footer_star)
	footer_label.reparent(row)
	_space_letters(footer_label, 3)


func _set_footer_progress(progress: Dictionary) -> void:
	var finished: bool = progress.total > 0 and progress.cleared >= progress.total
	_footer_star.visible = finished
	footer_label.add_theme_color_override("font_color", AMBER)
	if finished:
		footer_label.text = "%d / %d" % [progress.stars, progress.max_stars]
	elif progress.total == 0:
		footer_label.text = "NO MISSIONS"
	else:
		footer_label.text = "%d / %d CLEARED" % [progress.cleared, progress.total]
	_segments.visible = progress.total > 0


# --- Feel ------------------------------------------------------------------------

func _on_hover(inside: bool) -> void:
	if state == State.LOCKED:
		return
	pivot_offset = size * 0.5
	if _hover_tween:
		_hover_tween.kill()
	_hover_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(self, "scale", Vector2.ONE * (1.03 if inside else 1.0), 0.12)


func _on_gui_input(event: InputEvent) -> void:
	# Touch arrives as an emulated left click; raw touch only when emulation is off.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		selected.emit(self)


## Letter-spaced version of the label's own font.
static func _space_letters(label: Label, spacing: int) -> void:
	var spaced := FontVariation.new()
	spaced.base_font = label.get_theme_font("font")
	spaced.spacing_glyph = spacing
	label.add_theme_font_override("font", spaced)
