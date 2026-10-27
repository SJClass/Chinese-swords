class_name WeaponMenuItem
extends MarginContainer
## One weapon card in the bottom weapon menu (scenes/UI/weapon_menu_item.tscn).
##
## Displays the weapon and gates when it can be picked. Every card runs its own
## preparation cycle: a Timer counts creation_time (the defender's creationTime in
## GameLevels.json, given to setup()), and the 3px ProgressBorder around
## the card shows that timer's progress. The card can only be picked at 100%.
##
## Picking the weapon does not use it up: only a successful placement does. Invalid
## drops keep the card PLACING, and cancelling returns it straight to READY; only
## finish_placement() (a weapon was actually placed) restarts preparation from 0%.
##
##   PREPARING -> READY -> SELECTED -> PLACING -+-> placed    -> PREPARING -> READY
##                  ^                           +-> invalid   -> PLACING (try again)
##                  +---------------------------+-> cancelled -> READY
##   LOCKED: not available at this level / none left; no timer runs.
##   WAITING: the defender budget (WarScene.Total_destroyed_enemy_health) doesn't
##   cover health_cost yet: preparation hasn't started (0%, "Need N"); it starts as
##   soon as set_affordable(true) arrives. A preparation already running is never
##   stopped by the budget, but a READY card can only be picked while affordable.
##
## The card never creates weapons: it emits weapon_selected, and whoever handles
## placement (WeaponPlacementManager) calls start_placement() / on_invalid_placement()
## / finish_placement() / cancel_placement() back on it.

signal weapon_selected(weapon_data: WeaponData)
signal preparation_started(weapon_data: WeaponData)
signal weapon_ready(weapon_data: WeaponData)
signal weapon_placement_started(weapon_data: WeaponData)
signal weapon_placement_completed(weapon_data: WeaponData)
signal weapon_placement_cancelled(weapon_data: WeaponData)
## A drop was refused; the card is still PLACING and nothing was used up.
signal weapon_placement_invalid(weapon_data: WeaponData, reason: String)
## Pressed again while its weapon is being placed (lets touch players cancel).
signal placement_cancel_requested(weapon_data: WeaponData)

enum WeaponState { LOCKED, PREPARING, READY, SELECTED, PLACING, WAITING }

@export_category("Weapon")
## Primary source for everything the card shows.
@export var weapon_data: WeaponData:
	set(value):
		weapon_data = value
		_refresh()

@export_group("Overrides")
## The card picture. The game menu sets it from GameLevels.json Defenders[].imageName
## (res://assets/Icons-weapons/). Empty = weapon_data.weapon_icon, or failing that the
## weapon's own sprites.
@export var weapon_icon: Texture2D:
	set(value):
		weapon_icon = value
		_refresh()
## Leave empty to use weapon_data.weapon_name.
@export var weapon_name := "":
	set(value):
		weapon_name = value
		_refresh()
## 0 = use weapon_data.required_level.
@export_range(0, 99) var required_level := 0:
	set(value):
		required_level = value
		_refresh()
## Set false to lock the card regardless of the weapon data.
@export var unlocked := true:
	set(value):
		unlocked = value
		_refresh()

@export_category("Preparation")
## Start preparing as soon as the card appears. Off = the card starts ready.
@export var auto_start_preparation := true

## Seconds before the weapon can be picked, and again after every pick: the
## defender's creationTime from GameLevels.json, set by setup() (not an Inspector
## value). 0 = ready at once. The initial value is only the fallback for a
## missing/invalid creationTime (reported by the menu).
var creation_time := 5.0

@export_category("UI")
@export_range(1.0, 12.0, 0.5, "suffix:px") var border_width := 3.0:
	set(value):
		border_width = value
		if is_node_ready():
			_border.border_width = value
## Hide the progress border (the preparation time still applies).
@export var show_preparation_progress := true
@export var style_normal: StyleBox
@export var style_hover: StyleBox
@export var style_selected: StyleBox
@export var style_locked: StyleBox
@export var preparing_border_color := Color(0.6, 0.52, 0.32)
@export var ready_border_color := Color(0.76, 0.66, 0.42)
@export var hover_border_color := Color(0.92, 0.82, 0.56)
@export var selected_border_color := Color(0.98, 0.8, 0.3)
@export var preparing_modulate := Color(0.78, 0.78, 0.74, 0.9)
@export var locked_modulate := Color(0.6, 0.6, 0.6, 0.75)
@export var hover_scale := 1.05
@export var selected_scale := 1.08
@export_range(0.0, 0.5, 0.01, "suffix:s") var transition_time := 0.1

@onready var _card: PanelContainer = %Card
@onready var _border: ProgressBorder = %ProgressBorder
@onready var _icon: TextureRect = %WeaponIcon
@onready var _preview_holder: Control = %PreviewHolder
@onready var _name_label: Label = %WeaponName
@onready var _status_label: Label = %StatusLabel
@onready var _lock_icon: Control = %LockIcon
@onready var _count_label: Label = %CountLabel

var state := WeaponState.PREPARING
## The defender's cost from the defender budget (its max_health); shown as "Need N".
var health_cost := 0.0

var _prep_timer: Timer
var _prep_complete := false
var _progress := 0.0
var _hovered := false
## Locked by the menu (e.g. the weapon needs a higher level than the current one).
var _level_locked := false
var _remaining := -1
var _look_tween: Tween
var _preview: Node2D
## Whether the defender budget covers health_cost (set by the menu).
var _affordable := true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	resized.connect(func(): pivot_offset = size * 0.5)
	_lock_icon.draw.connect(_draw_lock_icon)
	_border.border_width = border_width

	_prep_timer = Timer.new()
	_prep_timer.one_shot = true
	_prep_timer.timeout.connect(_complete_preparation)
	add_child(_prep_timer)
	set_process(false)

	_refresh()
	if is_locked():
		_set_weapon_state(WeaponState.LOCKED)
	elif auto_start_preparation:
		_start_preparation()
	else:
		_prep_complete = true
		_set_progress(1.0)
		_set_weapon_state(WeaponState.READY)


## Convenience for code-built menus. Call before adding the card to the tree (the
## preparation starts then, with `ready_time`). ready_time < 0 = keep the fallback.
func setup(data: WeaponData, remaining := -1, locked := false, ready_time := -1.0) -> void:
	_remaining = remaining
	_level_locked = locked
	if ready_time >= 0.0:
		creation_time = ready_time
	weapon_data = data


func is_locked() -> bool:
	return _level_locked or not unlocked or _remaining == 0 \
		or (weapon_data != null and not weapon_data.unlocked)


## The menu tells the card whether the defender budget covers its health_cost.
## Affordable: a WAITING card starts preparing (creation_time). Not affordable: a card
## that hasn't started waits; running preparations continue; READY can't be picked.
func set_affordable(value: bool) -> void:
	_affordable = value
	if not is_node_ready():
		return
	if value and state == WeaponState.WAITING:
		_start_preparation()
	else:
		_update_visual_state()


func is_affordable() -> bool:
	return _affordable


## -1 hides the count (unlimited). 0 locks the card (none left).
func set_remaining(remaining: int) -> void:
	_remaining = remaining
	_refresh()
	if is_locked() and state != WeaponState.PLACING:
		_prep_timer.stop()
		_set_weapon_state(WeaponState.LOCKED)


# --- Preparation -----------------------------------------------------------

func _start_preparation() -> void:
	if not _affordable:
		_wait_for_budget()
		return
	_reset_preparation()
	if creation_time <= 0.0 or not is_finite(creation_time):
		_complete_preparation()
		return
	_prep_timer.start(creation_time)
	set_process(true)
	_update_status_text()
	preparation_started.emit(weapon_data)


## Not started: no timer, 0%, until the budget covers health_cost.
func _wait_for_budget() -> void:
	_prep_timer.stop()
	set_process(false)
	_prep_complete = false
	_set_progress(0.0)
	_set_weapon_state(WeaponState.WAITING)


func _reset_preparation() -> void:
	_prep_timer.stop()
	_prep_complete = false
	_set_progress(0.0)
	if state == WeaponState.READY or state == WeaponState.LOCKED or state == WeaponState.WAITING:
		_set_weapon_state(WeaponState.PREPARING)


## Visual follow-up of the real timer; only runs while a preparation is in progress.
func _process(_delta: float) -> void:
	_update_preparation()


func _update_preparation() -> void:
	if _prep_timer.is_stopped():
		set_process(false)
		return
	_set_progress(1.0 - _prep_timer.time_left / _prep_timer.wait_time)
	_update_status_text()


func _complete_preparation() -> void:
	set_process(false)
	_prep_complete = true
	_set_progress(1.0)
	# While the weapon is still being placed the card stays selected; it becomes
	# ready when placement ends.
	if state == WeaponState.PREPARING:
		_set_weapon_state(WeaponState.READY)
		weapon_ready.emit(weapon_data)
	_update_status_text()


func _is_weapon_ready() -> bool:
	return _prep_complete and state == WeaponState.READY


func get_preparation_progress() -> float:
	return _progress


# --- Selection & placement -------------------------------------------------

func _can_select_weapon() -> bool:
	return weapon_data != null and not is_locked() and _is_weapon_ready() and _affordable


func _gui_input(event: InputEvent) -> void:
	if not _is_press(event):
		return
	accept_event()
	if state == WeaponState.PLACING:
		placement_cancel_requested.emit(weapon_data)
		return
	_select_weapon()


## Mouse press, or a touch press when touches aren't already turned into mouse events.
func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	if event is InputEventScreenTouch:
		return event.pressed and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	return false


func _select_weapon() -> void:
	if not _can_select_weapon():
		return
	_set_weapon_state(WeaponState.SELECTED)
	weapon_selected.emit(weapon_data)


## Called by the placement system once it has taken the weapon. The card stays
## highlighted with its full border: nothing is used up yet.
func start_placement() -> void:
	_start_placement()


func _start_placement() -> void:
	if state != WeaponState.SELECTED:
		return
	_set_weapon_state(WeaponState.PLACING)
	weapon_placement_started.emit(weapon_data)


## A drop was refused (bad tile, occupied, outside the battlefield...). The card
## stays PLACING and ready: no reset, no waiting.
func on_invalid_placement(reason := "") -> void:
	_on_invalid_placement(reason)


func _on_invalid_placement(reason: String) -> void:
	if state != WeaponState.PLACING:
		return
	weapon_placement_invalid.emit(weapon_data, reason)


## The weapon was actually placed: only now is it used up, and preparation
## restarts from 0%.
func finish_placement() -> void:
	_on_successful_placement()


func _on_successful_placement() -> void:
	if state != WeaponState.SELECTED and state != WeaponState.PLACING:
		return
	weapon_placement_completed.emit(weapon_data)
	if is_locked():
		_prep_timer.stop()
		_set_weapon_state(WeaponState.LOCKED)
	else:
		_reset_preparation_after_success()


func _reset_preparation_after_success() -> void:
	_set_weapon_state(WeaponState.PREPARING)
	_start_preparation()


## Placement abandoned: nothing was used up, so the card is immediately READY again.
func cancel_placement() -> void:
	_cancel_placement()


func _cancel_placement() -> void:
	if state != WeaponState.SELECTED and state != WeaponState.PLACING:
		return
	if is_locked():
		_prep_timer.stop()
		_set_weapon_state(WeaponState.LOCKED)
	elif _prep_complete:
		_set_weapon_state(WeaponState.READY)
		weapon_ready.emit(weapon_data)
	else:
		_set_weapon_state(WeaponState.PREPARING)
	weapon_placement_cancelled.emit(weapon_data)


func _on_hover_changed(hovered: bool) -> void:
	_hovered = hovered
	_update_visual_state()


# --- Display ---------------------------------------------------------------

func _set_weapon_state(new_state: WeaponState) -> void:
	state = new_state
	_update_visual_state()


func _set_progress(value: float) -> void:
	_progress = clampf(value, 0.0, 1.0)
	_update_progress_border()


func _update_progress_border() -> void:
	if not is_node_ready():
		return
	_border.visible = show_preparation_progress or state == WeaponState.READY
	_border.progress = _progress if show_preparation_progress else 1.0
	match state:
		WeaponState.SELECTED, WeaponState.PLACING:
			_border.progress_color = selected_border_color
		WeaponState.READY:
			_border.progress_color = hover_border_color if _hovered else ready_border_color
		_:
			_border.progress_color = preparing_border_color


func _update_visual_state() -> void:
	if not is_node_ready():
		return
	var style: StyleBox = style_normal
	var target_scale := 1.0
	var target_modulate := Color.WHITE
	match state:
		WeaponState.LOCKED:
			style = style_locked
			target_modulate = locked_modulate
		WeaponState.PREPARING, WeaponState.WAITING:
			target_modulate = preparing_modulate
		WeaponState.READY:
			if not _affordable:
				target_modulate = preparing_modulate
			elif _hovered:
				style = style_hover
				target_scale = hover_scale
		WeaponState.SELECTED, WeaponState.PLACING:
			style = style_selected
			target_scale = selected_scale
	if style:
		_card.add_theme_stylebox_override("panel", style)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if state == WeaponState.READY and _affordable else Control.CURSOR_ARROW
	_update_progress_border()
	_update_status_text()

	if _look_tween:
		_look_tween.kill()
	_look_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_look_tween.tween_property(self, "scale", Vector2.ONE * target_scale, transition_time)
	_look_tween.tween_property(self, "modulate", target_modulate, transition_time)


func _update_status_text() -> void:
	if not is_node_ready():
		return
	var level := required_level if required_level > 0 else (weapon_data.required_level if weapon_data else 1)
	_lock_icon.visible = state == WeaponState.LOCKED
	if _remaining == 0:
		_status_label.text = "None left"
	elif state == WeaponState.LOCKED:
		_status_label.text = "Level %d" % level
	elif state == WeaponState.WAITING or (state == WeaponState.READY and not _affordable):
		_status_label.text = "Need %d" % ceili(health_cost)
	elif not _prep_complete and not _prep_timer.is_stopped():
		_status_label.text = "Ready in %ds" % ceili(_prep_timer.time_left)
	else:
		_status_label.text = "Level %d" % level


func _refresh() -> void:
	if not is_node_ready():
		return
	var data := weapon_data
	if data:
		name = "Weapon_%s" % data.weapon_id
	_name_label.text = weapon_name if weapon_name != "" else (data.weapon_name if data else "")
	tooltip_text = _name_label.text
	_count_label.visible = _remaining > 0
	_count_label.text = "x%d" % _remaining
	_update_image()
	_update_visual_state()


func _update_image() -> void:
	if is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null

	var texture := weapon_icon if weapon_icon else (weapon_data.weapon_icon if weapon_data else null)
	_icon.texture = texture
	_icon.visible = texture != null
	if texture != null or weapon_data == null:
		return

	# No image configured: draw the weapon's own sprites, fitted and centred.
	_preview = WeaponVisuals.build_visual_copy(weapon_data.weapon_scene)
	var box := _preview_holder.custom_minimum_size
	var bounds := WeaponVisuals.get_visual_bounds(_preview)
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		var fit := minf(box.x / bounds.size.x, box.y / bounds.size.y) * 0.95
		_preview.scale *= fit
		_preview.position = box * 0.5 - bounds.get_center() * fit
	_preview_holder.add_child(_preview)


## A small padlock, drawn so it works with any font.
func _draw_lock_icon() -> void:
	var s := _lock_icon.size
	var color := _status_label.get_theme_color("font_color")
	var body := Rect2(Vector2(0.0, s.y * 0.45), Vector2(s.x, s.y * 0.55))
	_lock_icon.draw_rect(body, color, true)
	var center := Vector2(s.x * 0.5, s.y * 0.45)
	_lock_icon.draw_arc(center, s.x * 0.32, PI, TAU, 12, color, 2.0, true)
