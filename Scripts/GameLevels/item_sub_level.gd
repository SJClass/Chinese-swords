extends PanelContainer
## One mission tile in the levels page's mission grid (ItemSubLevel.tscn). Shows the
## data and state it is given and reports taps; it keeps its JSON data so the page can
## hand it to the game. Every look (StyleBox per state, colours, texts) is an exported
## value set in the scene. Nodes are found by name:
##   Label_status   CLEARED / NEXT / SEALED / BOSS / DATA ERROR
##   Label_number   "2-7" (hidden while sealed; Lock shows in its place)
##   Lock           LevelIcon
##   Star1..Star3   LevelIcons: filled for the stars earned
##   GridContainer_stats  the saved victory debrief, one chip each (Icon + Value):
##                  EnemiesDestroyed, DefendersDeployed, DefendersLost, GroundCaptured
##                  (%); "-" while the mission isn't completed or has no saved stats
## States (decided by the page from IsCompleted):
##   CLEARED  done, with its stars
##   NEXT     the mission to play now
##   SEALED   not reached yet: lock instead of the number, taps only shake
##   BOSS     the stage's last mission while sealed
##   INVALID  its JSON failed validation: locked, can't be played
## The chosen tile uses style_selected, with a slow glow pulse on its shadow.

## Clicked or tapped (also when sealed: the page decides).
signal selected(item: Control)

const LevelIcon := preload("res://Scripts/GameLevels/level_icon.gd")

enum State { CLEARED, NEXT, SEALED, BOSS, INVALID }

@export_group("Styles")
@export var style_cleared: StyleBox
@export var style_next: StyleBox
@export var style_sealed: StyleBox
@export var style_boss: StyleBox
@export var style_invalid: StyleBox
## The chosen tile (the mission the dossier shows).
@export var style_selected: StyleBox

@export_group("Colours")
@export var cleared_color := Color(0.5922, 0.7686, 0.349, 1)
@export var next_color := Color(0.9098, 0.6039, 0.0353, 1)
@export var sealed_color := Color(0.6627, 0.6392, 0.498, 1)
@export var boss_color := Color(0.9098, 0.4196, 0.3412, 1)
@export var number_color := Color(0.9529, 0.9176, 0.8235, 1)
## Stars of sealed tiles.
@export var sealed_modulate := Color(1, 1, 1, 0.45)

@export_group("Texts")
@export var text_cleared := "CLEARED"
@export var text_next := "NEXT"
@export var text_sealed := "SEALED"
@export var text_boss := "BOSS"
@export var text_invalid := "DATA ERROR"

## Where this sub-level is in GameLevels.json (0-based) and its normalised data.
var stage_index := -1
var sub_level_index := -1
var sub_level_data: Dictionary = {}
var state := State.SEALED
var is_selected := false

@onready var status_label: Label = find_child("Label_status", true, false) as Label
@onready var number_label: Label = find_child("Label_number", true, false) as Label
@onready var lock_icon: CanvasItem = find_child("Lock", true, false) as CanvasItem
@onready var stars_row: CanvasItem = find_child("HBoxContainer_stars", true, false) as CanvasItem
@onready var stats_grid: CanvasItem = find_child("GridContainer_stats", true, false) as CanvasItem

var _stars: Array[Control] = []
var _selected_style: StyleBoxFlat
var _glow_tween: Tween
## style_selected's shadow alpha (the pulse goes between it and 40 % of it).
var _glow_alpha := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gui_input.connect(_on_gui_input)
	for i in 3:
		var star := find_child("Star%d" % (i + 1), true, false) as Control
		if star:
			_stars.append(star)
	if style_selected is StyleBoxFlat:
		_selected_style = style_selected.duplicate()
		_glow_alpha = _selected_style.shadow_color.a
	_apply()


func set_sub_level(stage: int, index: int, data: Dictionary) -> void:
	stage_index = stage
	sub_level_index = index
	sub_level_data = data
	if is_node_ready():
		_apply()


func set_state(new_state: State) -> void:
	state = new_state
	if is_node_ready():
		_apply()


func set_selected(value: bool) -> void:
	is_selected = value
	if is_node_ready():
		_apply_style()


## SublevelId from the JSON (-1 if missing).
func get_sub_level_id() -> int:
	return int(sub_level_data.get("id", -1))


## Display position of this sub-level, e.g. "2-3" (stage 2, sub-level 3).
func get_id() -> String:
	return "%d-%d" % [stage_index + 1, sub_level_index + 1]


## Whether it can't be played (sealed, boss while sealed, or broken data).
func is_sealed() -> bool:
	return state in [State.SEALED, State.BOSS, State.INVALID]


## Stars earned (0 while not completed).
func earned_stars() -> int:
	return clampi(int(sub_level_data.get("stars", 0)), 0, 3) if sub_level_data.get("is_completed", false) else 0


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


func _apply() -> void:
	var sealed := is_sealed()
	mouse_default_cursor_shape = Control.CURSOR_ARROW if sealed else Control.CURSOR_POINTING_HAND
	if number_label:
		number_label.text = get_id()
		number_label.visible = not sealed
		number_label.add_theme_color_override("font_color", number_color)
	if lock_icon:
		lock_icon.visible = sealed
	if status_label:
		var texts := {State.CLEARED: text_cleared, State.NEXT: text_next, State.SEALED: text_sealed,
				State.BOSS: text_boss, State.INVALID: text_invalid}
		var colors := {State.CLEARED: cleared_color, State.NEXT: next_color, State.SEALED: sealed_color,
				State.BOSS: boss_color, State.INVALID: boss_color}
		status_label.text = texts[state]
		status_label.add_theme_color_override("font_color", colors[state])
	var earned := earned_stars()
	for i in _stars.size():
		_stars[i].set("kind", LevelIcon.Kind.STAR_FILLED if i < earned else LevelIcon.Kind.STAR_EMPTY)
	if stars_row:
		stars_row.modulate = sealed_modulate if sealed else Color.WHITE
	if stats_grid:
		stats_grid.modulate = sealed_modulate if sealed else Color.WHITE
	_show_victory_stats()
	_apply_style()


## The four debrief chips: the saved values, or "-" when there is nothing to show
## (not completed, or all four 0: cleared before stats were saved).
func _show_victory_stats() -> void:
	if stats_grid == null:
		return
	var stats: Dictionary = sub_level_data.get("victory_stats", {})
	var has_stats: bool = sub_level_data.get("is_completed", false) and stats.values().any(func(v): return int(v) > 0)
	for key in GameLevelData.VICTORY_STAT_KEYS:
		var chip := stats_grid.find_child(key, false, false)
		var value := chip.find_child("Value", true, false) as Label if chip else null
		if value:
			value.text = (str(int(stats.get(key, 0))) + ("%" if key == GameLevelData.KEY_GROUND_CAPTURED else "")) if has_stats else "-"


func _apply_style() -> void:
	if _glow_tween:
		_glow_tween.kill()
	var style: StyleBox
	if is_selected and _selected_style:
		style = _selected_style
		_selected_style.shadow_color.a = _glow_alpha
		_glow_tween = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		_glow_tween.tween_property(_selected_style, "shadow_color:a", _glow_alpha * 0.4, 1.0)
		_glow_tween.tween_property(_selected_style, "shadow_color:a", _glow_alpha, 1.0)
	else:
		style = {State.CLEARED: style_cleared, State.NEXT: style_next, State.BOSS: style_boss,
				State.INVALID: style_invalid}.get(state, style_sealed)
	if style:
		add_theme_stylebox_override("panel", style)


func _on_gui_input(event: InputEvent) -> void:
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		accept_event()
		selected.emit(self)
