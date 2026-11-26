class_name TutorialDirector
extends CanvasLayer
## Training in the first two Boot Camp missions (report U1). Made by Game (game.gd)
## like BattleVoice; does nothing outside missions 1-1 and 1-2, when Settings >
## Gameplay > Training is off, or once every order has been seen.
##
## Both missions open with a screen tour (TOUR): the deployment countdown waits while
## the sergeant shows each item on the screen, one tap each (on the slip or anywhere).
## Then he gives one order at a time on a radio slip, and a glove points at what to
## do (ORDERS below; wording lives only in TOUR and ORDERS):
##   1-1  1 after the tour: the countdown keeps waiting until the first gun is placed
##        2 first gun placed            3 first kill (Supply counter glows)
##        4 a preparing card is pressed, or the second card starts preparing
##   1-2  after the tour: TOUR_END_1_2, then the countdown runs
##        5 first captured (red) ground (the stars panel glows)
## Order 1 stays until it is done; the others stay `order_time` seconds or until the
## slip is tapped. "Skip training" switches it off for good (the setting). Each order
## seen is a bit in Settings "gameplay/tutorial_seen", so it never repeats; turning
## the setting back on clears them.

const SETTING := "gameplay/tutorial"
const SETTING_SEEN := "gameplay/tutorial_seen"
const GLOVE := preload("res://assets/UI/Tutorial/tutorial_glove.png")
const SERGEANT := preload("res://assets/UI/Tutorial/tutorial_sergeant.png")

## id -> mission index (0 = 1-1, 1 = 1-2) and the order. Max 8 words each.
const ORDERS := {
	1: {"mission": 0, "text": "Drag that gun into position!"},
	2: {"mission": 0, "text": "Good. It fires on its own."},
	3: {"mission": 0, "text": "Every kill earns Supply. Spend it!"},
	4: {"mission": 0, "text": "Hold on. The crew is still loading."},
	5: {"mission": 1, "text": "Red ground is lost ground. Costs stars!"},
}
## The screen tour at the start of 1-1 and of 1-2: [what it points at, the line].
## Targets: sector, hq, supply, cards, waves, captured, next, pause, speed.
const TOUR := [
	["sector", "Our sector. Hold it at all costs."],
	["hq", "HQ health. If it empties, we lose."],
	["supply", "Supply buys guns. Kills earn you more."],
	["cards", "Your guns. Each needs Supply and time."],
	["waves", "Four waves coming. Red is the boss."],
	["captured", "Ground captured. Keep it low for stars."],
	["next", "Start the next wave early for bonus Supply."],
	["pause", "Pause here for options and settings."],
	["speed", "Speed up the battle here."],
]
## Seen-bit of each mission's tour (TOUR_BIT + mission).
const TOUR_BIT := 10
const TOUR_END_1_2 := "Place your guns. Here they come!"
## _current while the tour runs, and while a closing line is up.
const TOURING := 100
const CLOSING := -2
const DONE_TEXT := "Training complete. Good luck, soldier."

@export var sender := "RADIO · SGT. MILLER"
## Seconds an order (other than the first) stays on screen.
@export var order_time := 4.5
@export var paper_color := Color(0.902, 0.847, 0.69)
@export var ink_color := Color(0.173, 0.141, 0.063)
@export var accent_color := Color(0.9098, 0.6039, 0.0353)

var game: Node
var war_scene: Node
var _mission := -1
var _current := 0
var _queue: Array[int] = []
var _cards_preparing := 0
var _slip: PanelContainer
var _order_label: Label
var _tap_label: Label
var _glove: TextureRect
var _ring: Panel
var _skip: Button
var _anim: Tween
var _ring_tween: Tween
var _hide_timer: SceneTreeTimer
var _catcher: Panel
var _tour_step := -1
var _started := false


func _ready() -> void:
	_build()
	visible = false


## Starts the training if this battle is 1-1 or 1-2 and it is switched on.
func watch(game_node: Node, war: Node, placement_manager: Node) -> void:
	game = game_node
	war_scene = war
	_mission = _mission_index()
	if _mission < 0 or not bool(Settings.get_value(SETTING)) or _all_seen():
		queue_free()
		return
	var director: Node = war.get("wave_director")
	if placement_manager and placement_manager.has_signal("placement_confirmed"):
		placement_manager.connect("placement_confirmed", func(_w, _d, _t) -> void: _on_placed())
	if placement_manager and placement_manager.has_signal("captured_ratio_changed"):
		placement_manager.connect("captured_ratio_changed", func(ratio: float) -> void:
			if ratio > 0.0:
				_trigger(5))
	if war.has_signal("enemy_reward"):
		war.connect("enemy_reward", func(_amount: float, _at: Vector2) -> void: _trigger(3))
	if war.has_signal("game_finished"):
		war.connect("game_finished", func(_won: bool) -> void: queue_free())
	if director:
		director.connect("countdown_started", func(kind: String, _s: float) -> void:
			if kind == "deploy":
				_start_mission())
		# The countdown may already be running (WarScene began before Game got here).
		if str(director.get_countdown().get("kind", "")) == "deploy":
			_start_mission.call_deferred()
	for card in _cards():
		if card.has_signal("weapon_ready"):
			# Order 1 waits for a ready card to point at (cards start preparing).
			card.connect("weapon_ready", func(_data) -> void:
				if _current == 1 and not _glove.visible:
					_point_at(1))
		if card.has_signal("preparing_pressed"):
			card.connect("preparing_pressed", func(_data) -> void: _trigger(4))
		if card.has_signal("preparation_started"):
			card.connect("preparation_started", func(_data) -> void:
				_cards_preparing += 1
				if _cards_preparing >= 2:
					_trigger(4))
	visible = true


# --- Screen tour -----------------------------------------------------------------

## The deployment countdown started: the tour (once per mission), then order 1 in 1-1.
func _start_mission() -> void:
	if _started or not is_inside_tree():
		return
	_started = true
	if not _seen(TOUR_BIT + _mission):
		_hold_countdown(true)
		_tour_step = 0
		_show_tour_step()
	elif _mission == 0 and not _seen(1):
		_hold_countdown(true)
		_trigger(1)


func _show_tour_step() -> void:
	_current = TOURING
	_catcher.visible = true
	var step: Array = TOUR[_tour_step]
	_order_label.text = String(step[1]).to_upper()
	_tap_label.text = "%d / %d   TAP ▸" % [_tour_step + 1, TOUR.size()]
	_tap_label.visible = true
	_slip.visible = true
	_stop_pointer()
	_point_rect(_tour_rect(String(step[0])))


func _next_tour_step() -> void:
	_tour_step += 1
	if _tour_step < TOUR.size():
		_show_tour_step()
		return
	_tour_step = -1
	_catcher.visible = false
	_tap_label.text = "TAP ▸"
	_mark_seen(TOUR_BIT + _mission)
	_current = 0
	_stop_pointer()
	_slip.visible = false
	if _mission == 0 and not _seen(1):
		_show(1)  # the countdown keeps waiting for the first gun
		return
	_hold_countdown(false)
	if _mission == 1:
		_current = CLOSING
		_order_label.text = TOUR_END_1_2.to_upper()
		_slip.visible = true
		_hide_after(3.0)


## Where tour target `key` is on screen (empty when it isn't shown).
func _tour_rect(key: String) -> Rect2:
	if key == "sector":
		# The HQ building is the sector's Panel (a Control on the battlefield layer);
		# else its collision shape.
		var sector: Node2D = war_scene.get("sector") if is_instance_valid(war_scene) else null
		if sector == null:
			return Rect2()
		var panel := sector.get_node_or_null(^"Panel") as Control
		if panel and panel.is_visible_in_tree():
			return _screen_rect(panel)
		for child in sector.get_children():
			if child is CollisionShape2D and child.shape:
				var xf: Transform2D = child.get_global_transform_with_canvas()
				var r: Rect2 = child.shape.get_rect()
				var a := xf * r.position
				var b := xf * r.end
				return Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
		return Rect2()
	var control: Control = null
	match key:
		"hq": control = game.get("hq_bar")
		"supply": control = game.get("budget_panel")
		"cards":
			var card := _first_card()
			control = card.get_parent() as Control if card else null
		"waves": control = game.get("wave_segments")
		"captured": control = game.get("captured_panel")
		"next": control = game.get("next_wave_button")
		"pause": control = game.get("close_button")
		"speed": control = game.get("speed_button")
	if control == null or not control.is_visible_in_tree():
		return Rect2()
	return _screen_rect(control)


func _first_card() -> Control:
	var cards := _cards()
	return cards[0] if not cards.is_empty() else null


func _on_catcher_input(event: InputEvent) -> void:
	var pressed: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed)
	if pressed and _current == TOURING:
		_catcher.accept_event()
		_next_tour_step()


# --- Orders --------------------------------------------------------------------

func _trigger(id: int) -> void:
	if not is_inside_tree() or not ORDERS.has(id) or int(ORDERS[id].mission) != _mission or _seen(id):
		return
	if _current == id or id in _queue:
		return
	if _current != 0:
		_queue.append(id)
		return
	_show(id)


func _show(id: int) -> void:
	_current = id
	_mark_seen(id)
	_order_label.text = String(ORDERS[id].text).to_upper()
	_tap_label.visible = id != 1
	_slip.visible = true
	_point_at(id)
	if id != 1:
		_hide_after(order_time)


func _done_current() -> void:
	_current = 0
	_stop_pointer()
	_slip.visible = false
	if not _queue.is_empty():
		_show(_queue.pop_front())
	elif _all_seen():
		_order_label.text = DONE_TEXT.to_upper()
		_tap_label.visible = false
		_slip.visible = true
		_current = -1
		_hide_after(3.0)


func _hide_after(seconds: float) -> void:
	var timer := get_tree().create_timer(seconds, false)
	_hide_timer = timer
	timer.timeout.connect(func() -> void:
		if _hide_timer == timer and _current != 1 and _current != TOURING:
			if _current == -1:
				queue_free()
			else:
				_done_current())


func _on_placed() -> void:
	if _current == 1:
		_hold_countdown(false)
		_done_current()
	_trigger(2)


func _on_slip_input(event: InputEvent) -> void:
	var pressed: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed)
	if pressed and _current != 1:
		_slip.accept_event()
		if _current == TOURING:
			_next_tour_step()
		elif _current == -1:
			queue_free()
		else:
			_done_current()


func _on_skip() -> void:
	Settings.set_value(SETTING, false)
	Settings.save()
	_hold_countdown(false)
	queue_free()


# --- Pointing ------------------------------------------------------------------

func _point_at(id: int) -> void:
	_stop_pointer()
	match id:
		1:
			var card := _first_ready_card()
			if card:
				_drag_glove(_centre_of(card), get_viewport().get_visible_rect().size * Vector2(0.75, 0.5))  # on the blue (own) ground
				_ring_around(card)
		3:
			_tap_glove(game.get("budget_panel") if game else null)
		4:
			_tap_glove(_first_preparing_card())
		5:
			_tap_glove(game.get("captured_panel") if game else null)


func _tap_glove(target: Control) -> void:
	if target == null or not target.is_visible_in_tree():
		return
	_point_rect(_screen_rect(target))


## Ring around `rect` (screen) and the glove pointing at it: from below, from above
## for things in the lower half, from the left for things at the right edge. The slip
## moves up when the target sits low on the screen.
func _point_rect(rect: Rect2) -> void:
	var screen := get_viewport().get_visible_rect().size
	_slip.offset_bottom = -screen.y * 0.42 if rect.has_area() and rect.position.y > screen.y * 0.6 else -150.0
	if not rect.has_area():
		return
	var ring := rect.grow(6.0)
	_ring.position = ring.position
	_ring.size = ring.size
	_ring.visible = true
	_ring_tween = create_tween().set_loops()
	_ring_tween.tween_property(_ring, "modulate:a", 0.35, 0.5)
	_ring_tween.tween_property(_ring, "modulate:a", 1.0, 0.5)
	_glove.pivot_offset = _glove.size * 0.5
	var spot: Vector2
	var bob: Vector2
	if rect.position.x > screen.x * 0.85 and rect.size.y > screen.y * 0.3:
		_glove.flip_v = false
		_glove.rotation = PI * 0.5
		spot = Vector2(rect.position.x - _glove.size.x - 4.0, rect.get_center().y - _glove.size.y * 0.5)
		bob = Vector2(12.0, 0.0)
	elif rect.end.x < screen.x * 0.15 and rect.size.y > rect.size.x:
		# Tall item on the left edge (the Next Wave button stands on its side): from
		# its right, pointing left.
		_glove.flip_v = false
		_glove.rotation = -PI * 0.5
		spot = Vector2(rect.end.x + 4.0, rect.get_center().y - _glove.size.y * 0.5)
		bob = Vector2(-12.0, 0.0)
	else:
		_glove.rotation = 0.0
		var below := rect.get_center().y < screen.y * 0.5
		_glove.flip_v = not below
		spot = Vector2(clampf(rect.get_center().x - 18.0, 0.0, screen.x - _glove.size.x),
				rect.end.y - 6.0 if below else rect.position.y - _glove.size.y + 6.0)
		bob = Vector2(0.0, 12.0 if below else -12.0)
	_glove.position = spot
	_glove.visible = true
	_anim = create_tween().set_loops()
	_anim.tween_property(_glove, "position", spot + bob, 0.45).set_trans(Tween.TRANS_SINE)
	_anim.tween_property(_glove, "position", spot, 0.45).set_trans(Tween.TRANS_SINE)


func _drag_glove(from: Vector2, to: Vector2) -> void:
	_glove.flip_v = false
	_glove.rotation = 0.0
	_slip.offset_bottom = -150.0
	_glove.visible = true
	_glove.position = from
	_anim = create_tween().set_loops()
	_anim.tween_property(_glove, "position", from, 0.0)
	_anim.tween_property(_glove, "modulate:a", 1.0, 0.15)
	_anim.tween_interval(0.25)
	_anim.tween_property(_glove, "position", to, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_anim.tween_interval(0.4)
	_anim.tween_property(_glove, "modulate:a", 0.0, 0.25)


func _ring_around(target: Control) -> void:
	var rect := _screen_rect(target).grow(6.0)
	_ring.position = rect.position
	_ring.size = rect.size
	_ring.visible = true
	_ring_tween = create_tween().set_loops()
	_ring_tween.tween_property(_ring, "modulate:a", 0.35, 0.5)
	_ring_tween.tween_property(_ring, "modulate:a", 1.0, 0.5)


func _stop_pointer() -> void:
	for tween in [_anim, _ring_tween]:
		if tween:
			tween.kill()
	_glove.visible = false
	_glove.modulate.a = 1.0
	_ring.visible = false
	_ring.modulate.a = 1.0


## The screen area `control` covers: the box around its four transformed corners, so
## rotated controls (the Next Wave button stands on its side) are framed correctly.
func _screen_rect(control: Control) -> Rect2:
	var xf: Transform2D = control.get_global_transform_with_canvas()
	var size: Vector2 = control.size
	var a: Vector2 = xf * Vector2.ZERO
	var b: Vector2 = xf * Vector2(size.x, 0.0)
	var c: Vector2 = xf * size
	var d: Vector2 = xf * Vector2(0.0, size.y)
	var top_left := Vector2(minf(minf(a.x, b.x), minf(c.x, d.x)), minf(minf(a.y, b.y), minf(c.y, d.y)))
	var bottom_right := Vector2(maxf(maxf(a.x, b.x), maxf(c.x, d.x)), maxf(maxf(a.y, b.y), maxf(c.y, d.y)))
	return Rect2(top_left, bottom_right - top_left)


func _centre_of(control: Control) -> Vector2:
	return _screen_rect(control).get_center()


# --- Game hooks ----------------------------------------------------------------

func _hold_countdown(hold: bool) -> void:
	var director: Node = war_scene.get("wave_director") if is_instance_valid(war_scene) else null
	if director and director.has_method("hold_countdown"):
		director.hold_countdown(hold)


func _cards() -> Array[Node]:
	var cards: Array[Node] = []
	if game:
		for node in game.find_children("*", "", true, false):
			if node is WeaponMenuItem:
				cards.append(node)
	return cards


func _first_ready_card() -> Control:
	for card in _cards():
		if card.state == WeaponMenuItem.WeaponState.READY:
			return card
	return null


func _first_preparing_card() -> Control:
	for card in _cards():
		if card.state == WeaponMenuItem.WeaponState.PREPARING:
			return card
	return null


## 0 for mission 1-1, 1 for 1-2 (the first two sub-levels of the first stage), else -1.
func _mission_index() -> int:
	var active := GameLevelData.get_active_sub_level()
	var data := GameLevelData.get_shared()
	if active.is_empty() or data == null or data.levels.is_empty():
		return -1
	var subs: Array = data.levels[0].get("sub_levels", [])
	for i in mini(2, subs.size()):
		if subs[i].id == active.id and data.levels[0].id == active.level_id:
			return i
	return -1


func _seen(id: int) -> bool:
	return int(Settings.get_value(SETTING_SEEN)) & (1 << id) != 0


func _mark_seen(id: int) -> void:
	Settings.set_value(SETTING_SEEN, int(Settings.get_value(SETTING_SEEN)) | (1 << id))
	Settings.save()


func _all_seen() -> bool:
	if not _seen(TOUR_BIT + _mission):
		return false
	for id in ORDERS:
		if int(ORDERS[id].mission) == _mission and not _seen(id):
			return false
	return true


func _exit_tree() -> void:
	_hold_countdown(false)


# --- Building the overlay ------------------------------------------------------

func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# While the tour runs: dims the battlefield a little and takes every tap (the
	# battle waits, so nothing can be placed by accident); a tap moves the tour on.
	_catcher = Panel.new()
	var dim := StyleBoxFlat.new()
	dim.bg_color = Color(0.04, 0.03, 0.01, 0.3)
	_catcher.add_theme_stylebox_override("panel", dim)
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_on_catcher_input)
	_catcher.visible = false
	root.add_child(_catcher)

	_ring = Panel.new()
	var ring_style := StyleBoxFlat.new()
	ring_style.draw_center = false
	ring_style.set_border_width_all(4)
	ring_style.border_color = accent_color
	ring_style.set_corner_radius_all(8)
	_ring.add_theme_stylebox_override("panel", ring_style)
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.visible = false
	root.add_child(_ring)

	_slip = PanelContainer.new()
	_slip.name = "RadioSlip"
	var paper := StyleBoxFlat.new()
	paper.bg_color = paper_color
	paper.set_border_width_all(3)
	paper.border_color = ink_color
	paper.shadow_color = Color(0, 0, 0, 0.45)
	paper.shadow_offset = Vector2(5, 5)
	paper.shadow_size = 1
	paper.set_content_margin_all(10)
	paper.content_margin_right = 18
	_slip.add_theme_stylebox_override("panel", paper)
	_slip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_slip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_slip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_slip.offset_bottom = -150.0
	_slip.rotation_degrees = -0.6
	_slip.custom_minimum_size = Vector2(760, 0)
	_slip.gui_input.connect(_on_slip_input)
	_slip.visible = false
	root.add_child(_slip)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slip.add_child(row)
	var face := TextureRect.new()
	face.texture = SERGEANT
	face.custom_minimum_size = Vector2(84, 92)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(face)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	var from := Label.new()
	from.text = sender
	from.add_theme_color_override("font_color", Color(0.478, 0.365, 0.11))
	from.add_theme_font_size_override("font_size", 18)
	column.add_child(from)
	_order_label = Label.new()
	_order_label.add_theme_color_override("font_color", ink_color)
	_order_label.add_theme_font_size_override("font_size", 34)
	column.add_child(_order_label)
	_tap_label = Label.new()
	_tap_label.text = "TAP ▸"
	_tap_label.size_flags_vertical = Control.SIZE_SHRINK_END
	_tap_label.add_theme_color_override("font_color", Color(0.478, 0.365, 0.11))
	_tap_label.add_theme_font_size_override("font_size", 16)
	row.add_child(_tap_label)

	_glove = TextureRect.new()
	_glove.texture = GLOVE
	_glove.size = Vector2(88, 96)
	_glove.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glove.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_glove.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glove.visible = false
	root.add_child(_glove)

	_skip = Button.new()
	_skip.text = "SKIP TRAINING"
	_skip.add_theme_font_size_override("font_size", 18)
	# Top right, under the weapon cards and next to the pause button.
	_skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_skip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip.offset_right = -120.0
	_skip.offset_top = 150.0
	_skip.pressed.connect(_on_skip)
	MenuButtonFX.attach(_skip)
	root.add_child(_skip)
