extends Panel
## One sub-level tile on the levels page. Shows the data and state it is given and
## reports taps; it keeps its JSON data so the page can later hand it to the game.
##
## States (decided by the page from IsCompleted):
##   CLEARED  amber "CLEARED", its number and earned stars
##   NEXT     the mission to play now: amber "NEXT"
##   SEALED   not reached yet: grey, lock instead of the number, taps only shake
##   BOSS     the stage's last mission while sealed: red "BOSS" (when reached it is NEXT)
##   INVALID  its JSON failed validation: red "DATA ERROR", locked, can't be played
## The chosen tile glows. A dashed connector to the next tile is drawn here too.
##
## Under the stars, the Stats grid shows the saved victory debrief (GameLevels.json
## EnemiesDestroyed, DefendersDeployed, DefendersLost, GroundCaptured %): "-" while the
## mission isn't completed or has no saved stats yet; dimmed on sealed tiles.

## Clicked or tapped (also when sealed: the page decides).
signal selected(item: Control)

const LevelIcon := preload("res://Scripts/GameLevels/level_icon.gd")

enum State { CLEARED, NEXT, SEALED, BOSS, INVALID }

const AMBER := Color(0.97, 0.66, 0.1)
const RED := Color(0.86, 0.33, 0.25)
const GREY_TEXT := Color(0.55, 0.55, 0.52)
const FRAME_GREY :=  Color(0.45, 0.44, 0.4)
const CONNECTOR := Color(0.42, 0.41, 0.38)

## Where this sub-level is in GameLevels.json (0-based) and its normalised data.
var stage_index := -1
var sub_level_index := -1
var sub_level_data: Dictionary = {}
var state := State.SEALED
var is_selected := false
var has_connector := false
var connector_length := 40.0

@onready var status_label: Label = $Panel_SubLevel_1/VBoxContainer/Label
@onready var number_label: Label = $Panel_SubLevel_1/VBoxContainer/Label2
## The scene's stars area; its "***" text labels are replaced by star icons.
@onready var stars_area: Control = number_label.get_parent().get_node_or_null("Panel")
@onready var inner: Control = $Panel_SubLevel_1
## Victory debrief chips (optional: a tile scene without them just skips this).
@onready var stats_grid: Control = get_node_or_null("Panel_SubLevel_1/VBoxContainer/Stats")
@onready var stat_values := {
	GameLevelData.KEY_ENEMIES_DESTROYED: get_node_or_null("Panel_SubLevel_1/VBoxContainer/Stats/EnemiesDestroyed/HBox/Value"),
	GameLevelData.KEY_DEFENDERS_DEPLOYED: get_node_or_null("Panel_SubLevel_1/VBoxContainer/Stats/DefendersDeployed/HBox/Value"),
	GameLevelData.KEY_DEFENDERS_LOST: get_node_or_null("Panel_SubLevel_1/VBoxContainer/Stats/DefendersLost/HBox/Value"),
	GameLevelData.KEY_GROUND_CAPTURED: get_node_or_null("Panel_SubLevel_1/VBoxContainer/Stats/GroundCaptured/HBox/Value"),
}

var _frame_style: StyleBoxFlat
var _stars: Array[LevelIcon] = []
var _lock: LevelIcon
var _glow_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Clip the children to the tile's shape and still draw the tile (frame, glow).
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	gui_input.connect(_on_gui_input)
	# The inner panel and labels cover the tile; let taps through to this one.
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_style = (get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
	add_theme_stylebox_override("panel", _frame_style)
	_spaced(status_label, 4)
	_build_stars()
	_lock = LevelIcon.create(LevelIcon.Kind.LOCK, 46)
	_lock.hide()
	add_child(_lock)


func set_sub_level(stage: int, index: int, data: Dictionary) -> void:
	stage_index = stage
	sub_level_index = index
	sub_level_data = data
	number_label.text = "%d-%d" % [stage + 1, index + 1]
	var earned: int = clampi(int(data.get("stars", 0)), 0, 3) if data.get("is_completed", false) else 0
	for i in _stars.size():
		_stars[i].kind = LevelIcon.Kind.STAR_FILLED if i < earned else LevelIcon.Kind.STAR_EMPTY
	_show_victory_stats(data)


## The four debrief chips: the saved values, or "-" when there is nothing to show
## (not completed, or all four 0: cleared before stats were saved).
func _show_victory_stats(data: Dictionary) -> void:
	var stats: Dictionary = data.get("victory_stats", {})
	var has_stats: bool = data.get("is_completed", false) and stats.values().any(func(v): return int(v) > 0)
	for key in stat_values:
		var label := stat_values[key] as Label
		if label == null:
			continue
		if not has_stats:
			label.text = "-"
		else:
			label.text = str(int(stats.get(key, 0))) + ("%" if key == GameLevelData.KEY_GROUND_CAPTURED else "")


func set_state(new_state: State) -> void:
	state = new_state
	var sealed := state == State.SEALED or state == State.BOSS or state == State.INVALID
	mouse_default_cursor_shape = Control.CURSOR_ARROW if sealed else Control.CURSOR_POINTING_HAND
	match state:
		State.CLEARED: status_label.text = "CLEARED"
		State.NEXT: status_label.text = "NEXT"
		State.SEALED: status_label.text = "SEALED"
		State.BOSS: status_label.text = "BOSS"
		State.INVALID: status_label.text = "DATA ERROR"
	var label_color := AMBER
	if state == State.BOSS or state == State.INVALID:
		label_color = RED
	elif sealed:
		label_color = GREY_TEXT
	elif state == State.NEXT:
		label_color = Color.WHITE  # readable on the bright NEXT fill
	status_label.add_theme_color_override("font_color", label_color)
	# Transparent rather than hidden, so the layout keeps its place for the lock.
	number_label.modulate.a = 0.0 if sealed else 1.0
	_lock.visible = sealed
	_place_lock.call_deferred()  # after the tile's own layout has settled
	# Only the mission to play keeps the bright amber fill; the rest are dark.
	# (self_modulate: only the gradient fill changes, not the labels on it.)
	match state:
		State.NEXT: inner.self_modulate = Color.WHITE
		State.CLEARED: inner.self_modulate = Color(0.32, 0.3, 0.26)
		_: inner.self_modulate = Color(0.2, 0.2, 0.19)
	number_label.add_theme_color_override("font_color", Color.WHITE)
	for star in _stars:
		star.modulate.a = 0.5 if sealed else 1.0
	if stats_grid:
		stats_grid.modulate.a = 0.5 if sealed else 1.0
	_update_frame()


func set_selected(value: bool) -> void:
	is_selected = value
	if _glow_tween:
		_glow_tween.kill()
	_frame_style.shadow_size = 10 if value else 0
	_frame_style.shadow_color = Color(AMBER, 0.5)
	if value:
		_glow_tween = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		_glow_tween.tween_property(_frame_style, "shadow_color:a", 0.2, 1.0)
		_glow_tween.tween_property(_frame_style, "shadow_color:a", 0.55, 1.0)
	_update_frame()


func set_connector(enabled: bool, length: float) -> void:
	has_connector = enabled
	connector_length = length
	queue_redraw()


## SublevelId from the JSON (-1 if missing).
func get_sub_level_id() -> int:
	return int(sub_level_data.get("id", -1))


## Display position of this sub-level, e.g. "2-3" (stage 2, sub-level 3).
func get_id() -> String:
	return "%d-%d" % [stage_index + 1, sub_level_index + 1]


## Shake used when a sealed mission is tapped.
func deny() -> void:
	var start := position
	var shake := create_tween()
	for offset in [7.0, -6.0, 4.0, -2.0, 0.0]:
		shake.tween_property(self, "position:x", start.x + offset, 0.04)


## Fades the tile in (used when a stage's tiles appear).
func appear(delay: float) -> void:
	modulate.a = 0.0
	var fade := create_tween()
	fade.tween_interval(delay)
	fade.tween_property(self, "modulate:a", 1.0, 0.18)


## The lock takes the number's place.
func _place_lock() -> void:
	var number_rect := Rect2(number_label.get_global_position() - get_global_position(), number_label.size)
	_lock.position = number_rect.get_center() - _lock.size * 0.5


func _update_frame() -> void:
	_frame_style.border_color = AMBER if is_selected or state == State.NEXT else FRAME_GREY


func _draw() -> void:
	if has_connector:
		var y := size.y * 0.42
		draw_dashed_line(Vector2(size.x + 4, y), Vector2(size.x + connector_length - 4, y), CONNECTOR, 3.0, 7.0)


## Three star icons centred in the scene's stars area.
func _build_stars() -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if stars_area:
		for label in stars_area.get_children():
			if label is Label:
				label.hide()
		stars_area.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		add_child(row)
		row.position = Vector2(0, size.y - 60)
		row.size = Vector2(size.x, 40)
	for i in 3:
		var star := LevelIcon.create(LevelIcon.Kind.STAR_EMPTY, 30)
		star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(star)
		_stars.append(star)


func _on_gui_input(event: InputEvent) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		selected.emit(self)


static func _spaced(label: Label, spacing: int) -> void:
	var font := FontVariation.new()
	font.base_font = label.get_theme_font("font")
	font.spacing_glyph = spacing
	label.add_theme_font_override("font", font)
