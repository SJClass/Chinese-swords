class_name TutorialDirector
extends CanvasLayer
## Training (report U1). Made by Game (game.gd) like BattleVoice. The sergeant gives
## one order at a time on a radio slip, and a glove and an amber ring show what he
## means. Wording lives only in TOURS and ORDERS.
##
## Mission 1-1, "First position". The deployment countdown waits until the player has
## pushed the line once:
##   tour (TOURS[0], one tap each)  the HUD, then the blue ground and the red ground
##   FRONT_LINE    drag the first gun to the edge of the red ground (waits for it)
##   FIRES, TAKES_GROUND   two taps; the ground the gun won is ringed
##   STEP_FORWARD  a second gun that wins red ground (waits for it), then WON_GROUND
##                 and the countdown runs
##   SUPPLY (first kill)   LOADING (a preparing card is pressed)
##   NEXT_WAVE     the first countdown between two waves
## Mission 1-2, "Ground and stars":
##   tour (TOURS[1])  ground held, the star rule, speed, the shovel, pause; then the countdown runs
##   ENEMY_GROUND  the first ground the enemy takes within a gun's reach of the blue:
##                 the battle stops for one tap
##   TAKE_BACK     a gun beside the lost ground, then RETAKEN when one wins it back
##   STAR_LOST / STAR_BACK   the rating drops, and rises again
##   RESULT        on the result screen, then DONE_TEXT
## REFUSED_TEXT answers a drop on ground that isn't blue (twice a mission at most).
## Field tips (TIP_*, mission -1) show once each in whichever mission their moment
## first comes up.
##
## It does nothing when Settings > Gameplay > Training is off, or once nothing is left
## to show in this mission. "Skip training" switches it off for good (the setting).
## Each order seen is a bit in Settings "gameplay/tutorial_seen", so it never repeats;
## turning the setting back on clears them.

const SETTING := "gameplay/tutorial"
const SETTING_SEEN := "gameplay/tutorial_seen"
const GLOVE := preload("res://assets/UI/Tutorial/tutorial_glove.png")
const SERGEANT := preload("res://assets/UI/Tutorial/tutorial_sergeant.png")

## Order ids = bits of "gameplay/tutorial_seen".
const FRONT_LINE := 1
const FIRES := 2
const SUPPLY := 3
const LOADING := 4
const ENEMY_GROUND := 5
const TAKES_GROUND := 6
const STEP_FORWARD := 7
const WON_GROUND := 8
const NEXT_WAVE := 9
## Seen-bit of each mission's tour (TOUR_BIT + mission): 10 and 11.
const TOUR_BIT := 10
const TAKE_BACK := 12
const RETAKEN := 13
const STAR_LOST := 14
const STAR_BACK := 15
const RESULT := 16
const TIP_MINES := 20
const TIP_RANK := 21
const TIP_AIR := 22
const TIP_FIRE := 23
## Set once this version of the training has started. Without it the seen-bits belong
## to the earlier, shorter training (its ids meant other things) and are cleared.
const VERSION_BIT := 40

## id -> mission index (0 = 1-1, 1 = 1-2, -1 = a field tip for any mission) and the
## order. Max 8 words each.
const ORDERS := {
	FRONT_LINE: {"mission": 0, "text": "Drag that gun to the front line!"},
	FIRES: {"mission": 0, "text": "Good. It fires on its own."},
	TAKES_GROUND: {"mission": 0, "text": "A gun takes the ground around it."},
	STEP_FORWARD: {"mission": 0, "text": "Now one step forward. Push the line!"},
	WON_GROUND: {"mission": 0, "text": "That's how we win ground. Keep pushing!"},
	SUPPLY: {"mission": 0, "text": "Every kill earns Supply. Spend it!"},
	LOADING: {"mission": 0, "text": "Hold on. The crew is still loading."},
	NEXT_WAVE: {"mission": 0, "text": "Start the next wave early for bonus Supply."},
	ENEMY_GROUND: {"mission": 1, "text": "Where they walk, ground turns red."},
	TAKE_BACK: {"mission": 1, "text": "Take it back! Gun beside the red."},
	RETAKEN: {"mission": 1, "text": "Ground retaken. That's the job."},
	STAR_LOST: {"mission": 1, "text": "Star lost! Win that ground back."},
	STAR_BACK: {"mission": 1, "text": "Star's back. Hold that ground!"},
	RESULT: {"mission": 1, "text": "Stars come from ground held."},
	TIP_MINES: {"mission": -1, "text": "Mines go anywhere. Even red ground."},
	TIP_RANK: {"mission": -1, "text": "Bigger guns take more ground."},
	TIP_AIR: {"mission": -1, "text": "Aircraft take no ground."},
	TIP_FIRE: {"mission": -1, "text": "Ground's burning. Wait it out."},
}
## The screen tour at the start of 1-1 and of 1-2: [what it points at, the line].
## Targets: sector, hq, supply, cards, waves, blue, red, captured, stars, next, pause,
## speed, remove (_tour_rect).
const TOURS := [
	[
		["sector", "Our sector. Hold it at all costs."],
		["hq", "HQ health. If it empties, we lose."],
		["supply", "Supply buys guns. Kills earn you more."],
		["cards", "Your guns. Each needs Supply and time."],
		["waves", "Four waves coming. Red is the boss."],
		["blue", "Blue ground is ours. Guns go here."],
		["red", "Red ground is theirs. No guns there."],
	],
	[
		["captured", "Ground held. More blue, more stars."],
		["stars", "Over 70 percent blue: three stars."],
		["speed", "Speed up the battle here."],
		["remove", "Shovel removes a gun. Health refunds Supply."],
		["pause", "Pause here for options and settings."],
	],
]
const TOUR_END_1_2 := "Place your guns. Here they come!"
const REFUSED_TEXT := "Not there. Blue ground only!"
const DONE_TEXT := "Training complete. Good luck, soldier."
## WeaponPlacementManager's reasons for a drop on ground that isn't the defenders'.
const NOT_BLUE_REASONS := ["captured ground", "not your ground"]
const BURNING_REASON := "ground on fire"
## _current while the tour runs, while a line with no order behind it is up, and
## while the closing line is up.
const TOURING := 100
const CLOSING := -2
const DONE := -1

## Off in test runs, so they never write the player's settings file.
static var persist := true

@export var sender := "RADIO · SGT. MILLER"
## Seconds an order that isn't waiting for the player stays on screen.
@export var order_time := 4.5
## Seconds TAKE_BACK stays (the battle runs meanwhile).
@export var take_back_time := 12.0
## REFUSED_TEXT at most this often in one mission.
@export var max_refusals := 2
## STEP_FORWARD gives up (and the battle starts) after this many guns that won nothing.
@export var max_push_misses := 2
@export var paper_color := Color(0.902, 0.847, 0.69)
@export var ink_color := Color(0.173, 0.141, 0.063)
@export var accent_color := Color(0.9098, 0.6039, 0.0353)

var game: Node
var war_scene: Node
var _manager: Node
var _mission := -1
var _current := 0
var _queue: Array[int] = []
var _cards_preparing := 0
var _slip: PanelContainer
var _order_label: Label
var _tap_label: Label
var _glove: TextureRect
var _ring: Panel
var _ring2: Panel
var _skip: Button
var _tweens: Array[Tween] = []
var _hide_timer: SceneTreeTimer
var _flash_timer: SceneTreeTimer
var _catcher: Panel
var _tour_step := -1
var _started := false
## The deployment countdown is waiting for the training.
var _holding := false
## The battle is stopped for one tap (ENEMY_GROUND); WarScene's process mode before.
var _frozen := false
var _war_mode := Node.PROCESS_MODE_INHERIT
## A defender is on the pointer (ENEMY_GROUND waits for the drop).
var _dragging := false
var _enemy_ground_due := false

# The ground (CapturedArea), compared on every change: who won what.
var _area: CapturedArea
var _have_ground := false
var _prev_red := {}
## Red tiles when the mission started.
var _start_red := {}
## Tiles the enemy has taken since the start and still holds.
var _lost := {}
## What the last defender placed won (red tiles turned blue), the part of it the enemy
## had taken, and the frame that happened in.
var _last_won: Array[Vector2i] = []
var _last_retaken: Array[Vector2i] = []
var _last_won_frame := -1
## Tiles each order rings.
var _first_gun_tiles: Array[Vector2i] = []
var _won_tiles: Array[Vector2i] = []
var _retaken_tiles: Array[Vector2i] = []
var _rank_tiles: Array[Vector2i] = []
var _first_gun_row := -1
var _refusals := 0
var _push_misses := 0
var _stars_prev := -1
var _star_dropped := false
var _awaiting_result := false


func _ready() -> void:
	_build()
	visible = false
	set_process(false)


## Starts the training when it is switched on and this battle has something to teach.
func watch(game_node: Node, war: Node, placement_manager: Node) -> void:
	game = game_node
	war_scene = war
	_manager = placement_manager
	if not bool(Settings.get_value(SETTING)):
		queue_free()
		return
	if not _seen(VERSION_BIT):
		Settings.set_value(SETTING_SEEN, 1 << VERSION_BIT)
		_save()
	_mission = _mission_index()
	if _all_seen():
		queue_free()
		return
	var director: Node = war.get("wave_director")
	if placement_manager:
		if placement_manager.has_signal("placement_confirmed"):
			placement_manager.connect("placement_confirmed", _on_placed)
		if placement_manager.has_signal("placement_invalid"):
			placement_manager.connect("placement_invalid", func(_data, reason: String) -> void: _on_refused(reason))
		if placement_manager.has_signal("placement_started"):
			placement_manager.connect("placement_started", func(_data) -> void: _dragging = true)
		if placement_manager.has_signal("placement_cancelled"):
			placement_manager.connect("placement_cancelled", func(_data, _reason) -> void: _drag_ended())
		if placement_manager.has_signal("held_ratio_changed"):
			placement_manager.connect("held_ratio_changed", _on_ground_changed)
	if war.has_signal("enemy_reward"):
		war.connect("enemy_reward", func(_amount: float, _at: Vector2) -> void: _trigger(SUPPLY))
	if war.has_signal("game_finished"):
		war.connect("game_finished", _on_game_finished)
	var ground: Node = war.get("war_ground")
	if ground and ground.has_signal("enemy_spawned"):
		ground.connect("enemy_spawned", func(enemy: Node2D, _planned: bool) -> void:
			if is_instance_valid(enemy) and (enemy.get("is_air_unit") == true or enemy.is_in_group(CapturedArea.AIR_GROUP)):
				_trigger(TIP_AIR))
	if director:
		if director.has_signal("wave_started"):
			director.connect("wave_started", func(_index: int, _name: String) -> void: _on_wave_started())
		director.connect("countdown_started", func(kind: String, _s: float) -> void:
			if kind == "deploy":
				_start_mission()
			elif kind == "gap":
				_trigger(NEXT_WAVE))
		# The countdown may already be running (WarScene began before Game got here).
		if str(director.get_countdown().get("kind", "")) == "deploy":
			_start_mission.call_deferred()
	for card in _cards():
		if card.has_signal("weapon_ready"):
			# An order that drags a card waits for a ready one (cards start preparing).
			card.connect("weapon_ready", func(_data) -> void:
				if _current in [FRONT_LINE, STEP_FORWARD, TAKE_BACK] and not _glove.visible:
					_point_at(_current))
		if card.has_signal("preparing_pressed"):
			card.connect("preparing_pressed", func(_data) -> void: _trigger(LOADING))
		if card.has_signal("preparation_started"):
			card.connect("preparation_started", func(_data) -> void:
				_cards_preparing += 1
				if _cards_preparing >= 2 and not _holding:
					_trigger(LOADING))
	visible = true


# --- Screen tour -----------------------------------------------------------------

## The deployment countdown started: the tour (once per mission), then FRONT_LINE in
## 1-1; in any mission the tip about the squad.
func _start_mission() -> void:
	if _started or not is_inside_tree():
		return
	_started = true
	_read_ground()
	_stars_prev = _stars_now()
	if _has_tour() and not _seen(TOUR_BIT + _mission):
		_hold_countdown(true)
		_tour_step = 0
		_show_tour_step()
	elif _mission == 0 and not _seen(FRONT_LINE):
		_hold_countdown(true)
		_show(FRONT_LINE)
	if _mine_card():
		_trigger(TIP_MINES)


func _has_tour() -> bool:
	return _mission >= 0 and _mission < TOURS.size()


func _show_tour_step() -> void:
	_current = TOURING
	_catcher.visible = true
	var tour: Array = TOURS[_mission]
	var step: Array = tour[_tour_step]
	_show_slip(String(step[1]), "%d / %d   TAP ▸" % [_tour_step + 1, tour.size()])
	_stop_pointer()
	_point_rect(_tour_rect(String(step[0])))


func _next_tour_step() -> void:
	_tour_step += 1
	if _tour_step < TOURS[_mission].size():
		_show_tour_step()
		return
	_tour_step = -1
	_catcher.visible = false
	_mark_seen(TOUR_BIT + _mission)
	_current = 0
	_stop_pointer()
	_hide_slip()
	if _mission == 0 and not _seen(FRONT_LINE):
		_show(FRONT_LINE)  # the countdown keeps waiting
		return
	_hold_countdown(false)
	if _mission == 1:
		_say(TOUR_END_1_2, 3.0)
	elif not _queue.is_empty():
		_show(_queue.pop_front())


## Where tour target `key` is on screen (empty when it isn't shown).
func _tour_rect(key: String) -> Rect2:
	match key:
		"sector":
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
		"blue":
			return _tiles_rect(_ground().get_held_tiles()) if _ground() else Rect2()
		"red":
			return _tiles_rect(_ground().get_captured_tiles()) if _ground() else Rect2()
		"stars":
			var panel: Control = game.get("captured_panel")
			return _controls_rect(panel.get("stars")) if panel else Rect2()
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
		"remove": control = game.get("remove_button")
	if control == null or not control.is_visible_in_tree():
		return Rect2()
	return _screen_rect(control)


func _first_card() -> Control:
	var cards := _cards()
	return cards[0] if not cards.is_empty() else null


func _on_catcher_input(event: InputEvent) -> void:
	if not _is_press(event):
		return
	if _current == TOURING:
		_catcher.accept_event()
		_next_tour_step()
	elif _taps(_current):
		_catcher.accept_event()
		_done_current()


## A mouse press, or a touch press when touches aren't already turned into mouse
## events (else one tap would count twice), as WeaponMenuItem does.
func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if event is InputEventScreenTouch:
		return event.pressed and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	return false


# --- Orders --------------------------------------------------------------------

## Stays until the player has done it.
func _waits(id: int) -> bool:
	return id == FRONT_LINE or (id == STEP_FORWARD and _holding)


## Stays until a tap anywhere: nothing moves meanwhile (the countdown is waiting, or
## the battle is stopped).
func _taps(id: int) -> bool:
	return id == ENEMY_GROUND or ((id == FIRES or id == TAKES_GROUND) and _holding)


func _trigger(id: int) -> void:
	if not is_inside_tree() or not _wanted(id) or _awaiting_result:
		return
	if _current == id or id in _queue:
		return
	if _current != 0:
		if id == LOADING and _waits(_current):
			# He is waiting for a gun to be placed: said in passing, the order stays.
			_mark_seen(id)
			_flash(String(ORDERS[id].text))
		else:
			_queue.append(id)
		return
	_show(id)


## An order of this mission (or a field tip) that hasn't been shown yet.
func _wanted(id: int) -> bool:
	if not ORDERS.has(id) or _seen(id):
		return false
	var mission := int(ORDERS[id].mission)
	return mission < 0 or mission == _mission


func _show(id: int) -> void:
	_current = id
	_mark_seen(id)
	if id == ENEMY_GROUND:
		_freeze(true)
	elif id == WON_GROUND:
		_hold_countdown(false)  # the line is pushed: the battle begins
	_catcher.visible = _taps(id)
	_show_slip(String(ORDERS[id].text), "" if _waits(id) else "TAP ▸")
	_point_at(id)
	if not _waits(id) and not _taps(id):
		_hide_after(take_back_time if id == TAKE_BACK else order_time)


## A line with no order behind it (not remembered): REFUSED_TEXT, TOUR_END_1_2.
func _say(text: String, seconds: float) -> void:
	_current = CLOSING
	_stop_pointer()
	_place_slip(Rect2())
	_show_slip(text, "TAP ▸")
	_hide_after(seconds)


## Replaces the order on the slip for a moment, then puts it back.
func _flash(text: String, seconds := 2.5) -> void:
	var shown := _current
	_order_label.text = text.to_upper()
	var timer := get_tree().create_timer(seconds, false, false, true)
	_flash_timer = timer
	timer.timeout.connect(func() -> void:
		if _flash_timer == timer and _current == shown and ORDERS.has(shown):
			_order_label.text = String(ORDERS[shown].text).to_upper())


func _done_current() -> void:
	var finished := _current
	_current = 0
	_stop_pointer()
	_hide_slip()
	_catcher.visible = false
	if finished == ENEMY_GROUND:
		_freeze(false)
		if _wanted(TAKE_BACK):
			_queue.push_front(TAKE_BACK)
	while not _queue.is_empty() and _current == 0:
		var next: int = _queue.pop_front()
		if _wanted(next):
			_show(next)
	if _current != 0:
		return
	if _holding:
		_hold_countdown(false)  # nothing left that the battle has to wait for
	if finished == RESULT:
		_current = DONE
		_show_slip(DONE_TEXT, "")
		_hide_after(3.0)
	elif _all_seen() and not _awaiting_result:
		queue_free()


func _hide_after(seconds: float) -> void:
	# Real seconds: a line stays readable at 2x and 3x battle speed.
	var timer := get_tree().create_timer(seconds, false, false, true)
	_hide_timer = timer
	timer.timeout.connect(func() -> void:
		if _hide_timer != timer or _current == TOURING or _waits(_current) or _taps(_current):
			return
		if _current == DONE:
			queue_free()
		elif _current != 0:
			_done_current())


## A defender of `data` was placed on `tile`.
func _on_placed(_weapon: Node2D, data: Resource, tile: Vector2i) -> void:
	_drag_ended()
	var won: Array[Vector2i] = _last_won if _last_won_frame == Engine.get_process_frames() else ([] as Array[Vector2i])
	var retaken: Array[Vector2i] = _last_retaken if not won.is_empty() else ([] as Array[Vector2i])
	if _rank_of(data) >= 2 and not _is_mine(data) and _wanted(TIP_RANK):
		_rank_tiles = _reach_tiles(data, tile)
		_trigger(TIP_RANK)
	if _mission == 0:
		_placed_in_first_mission(data, tile, won)
	elif _mission == 1 and not retaken.is_empty() and _seen(ENEMY_GROUND) and _wanted(RETAKEN):
		_retaken_tiles = retaken
		if _current == TAKE_BACK:
			_queue.push_front(RETAKEN)
			_done_current()
		else:
			_trigger(RETAKEN)


func _placed_in_first_mission(data: Resource, tile: Vector2i, won: Array[Vector2i]) -> void:
	if _current == FRONT_LINE or (_wanted(FIRES) and _current == 0):
		# The first gun: what it does, the ground it took, then the next one.
		_first_gun_tiles = won if not won.is_empty() else _reach_tiles(data, tile)
		_first_gun_row = tile.y
		for id: int in [STEP_FORWARD, TAKES_GROUND, FIRES]:
			if _wanted(id) and not id in _queue:
				_queue.push_front(id)  # ahead of anything else that is waiting
		_done_current()
	elif _current == STEP_FORWARD and _waits(STEP_FORWARD):
		if not won.is_empty():
			_won_tiles = won
			if _wanted(WON_GROUND):
				_queue.push_front(WON_GROUND)
			_done_current()
		else:
			_push_misses += 1
			if _push_misses >= max_push_misses or not _any_affordable():
				_done_current()  # the battle starts; WON_GROUND waits for a gun that wins ground
			else:
				_point_at(STEP_FORWARD)
	elif not won.is_empty() and _seen(STEP_FORWARD) and _wanted(WON_GROUND):
		_won_tiles = won
		if _current == STEP_FORWARD:
			_queue.push_front(WON_GROUND)
			_done_current()
		else:
			_trigger(WON_GROUND)


## A wave is on the field. If the countdown was still waiting for the training (the
## player sent the wave with the Next Wave button), nothing waits any more: the order
## on screen stops taking every tap and goes after its time.
func _on_wave_started() -> void:
	if not _holding:
		return
	var waited := _waits(_current) or _taps(_current)
	_hold_countdown(false)  # also un-freezes the timer the next countdown runs on
	if waited and not _waits(_current) and not _taps(_current):
		_catcher.visible = false
		_tap_label.text = "TAP ▸"
		_tap_label.visible = true
		_hide_after(order_time)


## A drop was refused.
func _on_refused(reason: String) -> void:
	if reason == BURNING_REASON:
		_trigger(TIP_FIRE)
		return
	if not reason in NOT_BLUE_REASONS or _mission < 0 or _refusals >= max_refusals:
		return
	if _current == 0:
		_refusals += 1
		_say(REFUSED_TEXT, 2.5)
	elif _waits(_current):
		_refusals += 1
		_flash(REFUSED_TEXT)


func _drag_ended() -> void:
	_dragging = false
	if _enemy_ground_due:
		_enemy_ground_due = false
		_trigger.call_deferred(ENEMY_GROUND)


func _on_slip_input(event: InputEvent) -> void:
	if not _is_press(event) or _waits(_current):
		return
	_slip.accept_event()
	if _current == TOURING:
		_next_tour_step()
	elif _current == DONE:
		queue_free()
	elif _current != 0:
		_done_current()


func _on_skip() -> void:
	Settings.set_value(SETTING, false)
	_save()
	queue_free()  # _exit_tree lets the countdown and the battle go on


## The mission ended. 1-2: RESULT on the result screen once its figures are up, then
## DONE_TEXT. Elsewhere there is nothing more to say.
func _on_game_finished(_won: bool) -> void:
	_queue.clear()
	if not _wanted(RESULT):
		queue_free()
		return
	_current = 0
	_stop_pointer()
	_hide_slip()
	_catcher.visible = false
	_freeze(false)
	_hold_countdown(false)
	_awaiting_result = true
	set_process(true)


func _process(_delta: float) -> void:
	if not _awaiting_result:
		set_process(false)
		return
	var screen: Control = game.get("result_screen") if is_instance_valid(game) else null
	if screen == null:
		queue_free()
		return
	var unlock: Control = game.get("panel_unlock")
	if unlock and unlock.visible:
		return  # the unlock card first
	var figures: Control = screen.get("stats_box")
	if figures and figures.is_visible_in_tree() and figures.modulate.a > 0.95:
		_awaiting_result = false
		set_process(false)
		_show(RESULT)


# --- The ground ------------------------------------------------------------------

func _ground() -> CapturedArea:
	if not is_instance_valid(_area) and is_instance_valid(war_scene):
		_area = war_scene.find_child("CapturedArea", true, false) as CapturedArea
	return _area


## WeaponPlacementManager reports every change of the ground: `ratio` = the blue share.
func _on_ground_changed(ratio: float) -> void:
	if not _has_tour():
		return  # the field tips don't need it
	_read_ground()
	if not _started:
		return
	var stars := _stars_for(ratio)
	if _mission == 1 and _stars_prev >= 0:
		if stars < _stars_prev:
			_star_dropped = true
			_trigger(STAR_LOST)
		elif stars > _stars_prev and _star_dropped:
			_trigger(STAR_BACK)
	_stars_prev = stars
	if _mission == 1 and _wanted(ENEMY_GROUND) and _can_take_back():
		if _dragging:
			_enemy_ground_due = true  # not in the middle of a drop
		else:
			_trigger(ENEMY_GROUND)


## Compares the ground with the last time: what the defenders won (_last_won, the part
## of it that the enemy had taken in _last_retaken) and what the enemy took (_lost).
func _read_ground() -> void:
	var area := _ground()
	if area == null or area.field.size.x <= 0:
		return
	var red := {}
	for tile: Vector2i in area.get_captured_tiles():
		red[tile] = true
	if not _have_ground:
		_have_ground = true
		_start_red = red.duplicate()
		_prev_red = red
		return
	var won: Array[Vector2i] = []
	var retaken: Array[Vector2i] = []
	for tile: Vector2i in _prev_red:
		if not red.has(tile) and area.is_held(tile):
			won.append(tile)
			if _lost.erase(tile):
				retaken.append(tile)
	for tile: Vector2i in red:
		if not _prev_red.has(tile):
			_lost[tile] = true
	if not won.is_empty():
		_last_won = won
		_last_retaken = retaken
		_last_won_frame = Engine.get_process_frames()
	_prev_red = red


func _stars_now() -> int:
	if _manager and _manager.has_method("get_held_ratio"):
		return _stars_for(float(_manager.call("get_held_ratio")))
	return -1


## The rating WinnigOrDefeat would give this blue share (its thresholds).
func _stars_for(ratio: float) -> int:
	var screen: Variant = game.get("result_screen") if is_instance_valid(game) else null
	if screen is Node and (screen as Node).has_method("stars_for"):
		return int((screen as Node).call("stars_for", ratio))
	return -1


func _rank_of(data: Resource) -> int:
	var rank: Variant = GameManager.get_unit_entry(_scene_file(data)).get("Rank")
	return int(rank) if rank is int or rank is float else 1


func _scene_file(data: Resource) -> String:
	var scene: Variant = data.get("weapon_scene") if data else null
	return String((scene as PackedScene).resource_path).get_file() if scene is PackedScene else ""


## A defender that goes on any ground and takes none (mines, traps, missile strikes).
func _is_mine(data: Resource) -> bool:
	return _scene_file(data) in WeaponPlacementManager.CAPTURED_GROUND_DEFENDERS


## The tiles a defender of `data` placed on `tile` reaches (its Rank reach, inside the
## game area).
func _reach_tiles(data: Resource, tile: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	var area := _ground()
	var reach := CapturedArea.tiles_for_rank(GameManager.get_unit_entry(_scene_file(data)).get("Rank"))
	for dx in range(-reach, reach + 1):
		for dy in range(-reach, reach + 1):
			var t := tile + Vector2i(dx, dy)
			if area == null or not area.field.has_area() or area.field.has_point(t):
				tiles.append(t)
	return tiles


## The best blue tile for a gun of `data` that the game would accept: the one with the
## most of `wanted` (tile -> true) within its reach, among equals the one nearest
## `row`. With `prefer_won`, a tile that was red when the mission began comes first
## (the nearest to `row`): a step forward from the gun that won it. (-1, -1): none.
func _target_tile(data: Resource, wanted: Dictionary, row: int, prefer_won := false) -> Vector2i:
	var area := _ground()
	if area == null or data == null or _manager == null or not _manager.has_method("_validate_placement"):
		return Vector2i(-1, -1)
	var reach := CapturedArea.tiles_for_rank(GameManager.get_unit_entry(_scene_file(data)).get("Rank"))
	var scored: Array = []
	for tile: Vector2i in area.get_held_tiles():
		var count := 0
		for dx in range(-reach, reach + 1):
			for dy in range(-reach, reach + 1):
				if wanted.has(tile + Vector2i(dx, dy)):
					count += 1
		if count > 0:
			var score := count * 1000 - absi(tile.y - row) * 10
			if prefer_won and _start_red.has(tile):
				score = 1000000 - absi(tile.y - row) * 1000 + count
			scored.append([score, tile])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(scored.size(), 40):
		# The game's own placement rules (roads, units in the way, ...).
		var verdict: Variant = _manager.call("_validate_placement", data, scored[i][1])
		if verdict is Dictionary and bool((verdict as Dictionary).get("ok", false)):
			return scored[i][1]
	return Vector2i(-1, -1)


## The enemy has taken ground that a gun could win back now: lost tiles within reach
## of a blue tile (the first tiles it takes in 1-2 are no man's land, out of reach).
func _can_take_back() -> bool:
	return not _lost.is_empty() and _target_tile(_gun_data(), _lost, _middle_row()).x >= 0


## The connected patch of lost tiles nearest the tile TAKE_BACK will point at (the
## enemy may have taken ground in several places; one box around all of it would ring
## ground that is still free).
func _lost_patch() -> Array[Vector2i]:
	var patch: Array[Vector2i] = []
	if _lost.is_empty():
		return patch
	var target := _target_tile(_gun_data(), _lost, _middle_row())
	var first: Vector2i = _lost.keys()[0]
	if target.x >= 0:
		for tile: Vector2i in _lost:
			if (tile - target).length_squared() < (first - target).length_squared():
				first = tile
	var seen := {first: true}
	var open: Array[Vector2i] = [first]
	while not open.is_empty():
		var tile: Vector2i = open.pop_back()
		patch.append(tile)
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := tile + step
			if _lost.has(next) and not seen.has(next):
				seen[next] = true
				open.append(next)
	return patch


func _red_now() -> Dictionary:
	var red := {}
	var area := _ground()
	if area:
		for tile: Vector2i in area.get_captured_tiles():
			red[tile] = true
	return red


func _middle_row() -> int:
	var area := _ground()
	return area.field.position.y + area.field.size.y / 2 if area else 0


# --- Pointing ------------------------------------------------------------------

func _point_at(id: int) -> void:
	_stop_pointer()
	match id:
		FRONT_LINE:
			_drag_to_ground(_red_now(), _middle_row(), false)
		STEP_FORWARD:
			_drag_to_ground(_red_now(), _first_gun_row if _first_gun_row >= 0 else _middle_row(), true)
		TAKE_BACK:
			_drag_to_ground(_lost if not _lost.is_empty() else _red_now(), _middle_row(), false)
		TAKES_GROUND:
			_point_rect(_tiles_rect(_first_gun_tiles))
		WON_GROUND:
			_point_rect(_tiles_rect(_won_tiles))
		ENEMY_GROUND:
			_point_rect(_tiles_rect(_lost_patch()))
		RETAKEN:
			_point_rect(_tiles_rect(_retaken_tiles))
		TIP_RANK:
			_point_rect(_tiles_rect(_rank_tiles))
		SUPPLY:
			_tap_glove(game.get("budget_panel") if game else null)
		LOADING:
			_tap_glove(_first_preparing_card())
		NEXT_WAVE:
			_tap_glove(game.get("next_wave_button") if game else null)
		STAR_LOST, STAR_BACK:
			_tap_glove(game.get("captured_panel") if game else null)
		TIP_MINES:
			_tap_glove(_mine_card())
		RESULT:
			_point_at_result()


## The glove drags the first ready gun card to the best tile beside `wanted` ground
## (tile -> true); the card and the tile are ringed. No ready card yet: the tile only
## (weapon_ready calls this again).
func _drag_to_ground(wanted: Dictionary, row: int, prefer_won: bool) -> void:
	var card := _first_ready_card()
	var data: Resource = card.get("weapon_data") if card else _gun_data()
	var tile := _target_tile(data, wanted, row, prefer_won)
	var screen := get_viewport().get_visible_rect().size
	var spot := _tile_rect(tile) if tile.x >= 0 else Rect2()
	_place_slip(spot)
	if spot.has_area():
		_ring_rect(_ring2, spot)
	if card:
		_ring_rect(_ring, _screen_rect(card))
		_drag_glove(_centre_of(card), spot.get_center() if spot.has_area() else screen * Vector2(0.75, 0.5))


func _tap_glove(target: Control) -> void:
	if target == null or not target.is_visible_in_tree():
		_place_slip(Rect2())
		return
	_point_rect(_screen_rect(target))


## The result screen: the GROUND HELD figure and the stars are ringed. The result is
## drawn on a layer above the battle HUD (game.gd's Overlays), so this layer goes over
## it; the slip keeps its place at the bottom, below the result's buttons.
func _point_at_result() -> void:
	var screen: Control = game.get("result_screen") if is_instance_valid(game) else null
	if screen == null:
		return
	var above: Node = screen
	while above and not above is CanvasLayer:
		above = above.get_parent()
	if above:
		layer = maxi(layer, (above as CanvasLayer).layer + 1)
	_place_slip(Rect2())
	var figure: Variant = screen.get("stat_captured")
	if figure is Control:
		var box := (figure as Control).get_parent().get_parent() as Control
		_ring_rect(_ring, _screen_rect(box if box else figure as Control))
	var stars := _controls_rect(screen.get("stars")) if bool(screen.get("won")) else Rect2()
	if stars.has_area():
		_ring_rect(_ring2, stars)


## Ring around `rect` (screen) and the glove pointing at it: from below, from above
## for things in the lower half, from the left for things at the right edge. The slip
## moves up when the target sits low on the screen. A rect as big as half the
## battlefield is ringed only.
func _point_rect(rect: Rect2) -> void:
	var screen := get_viewport().get_visible_rect().size
	_place_slip(rect)
	if not rect.has_area():
		return
	_ring_rect(_ring, rect)
	if rect.get_area() > screen.x * screen.y * 0.2:
		return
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
	var tween := create_tween().set_loops()
	tween.tween_property(_glove, "position", spot + bob, 0.45).set_trans(Tween.TRANS_SINE)
	tween.tween_property(_glove, "position", spot, 0.45).set_trans(Tween.TRANS_SINE)
	_tweens.append(tween)


## The slip sits at the bottom, and higher up when `target` is low on the screen.
func _place_slip(target: Rect2) -> void:
	var screen := get_viewport().get_visible_rect().size
	_slip.offset_bottom = -screen.y * 0.42 if target.has_area() and target.position.y > screen.y * 0.6 else -150.0


func _drag_glove(from: Vector2, to: Vector2) -> void:
	_glove.flip_v = false
	_glove.rotation = 0.0
	_glove.visible = true
	_glove.position = from
	var tween := create_tween().set_loops()
	tween.tween_property(_glove, "position", from, 0.0)
	tween.tween_property(_glove, "modulate:a", 1.0, 0.15)
	tween.tween_interval(0.25)
	tween.tween_property(_glove, "position", to, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_interval(0.4)
	tween.tween_property(_glove, "modulate:a", 0.0, 0.25)
	_tweens.append(tween)


## Shows `ring` (the first or the second amber ring) pulsing around `rect` (screen).
func _ring_rect(ring: Panel, rect: Rect2) -> void:
	var grown := rect.grow(6.0)
	ring.position = grown.position
	ring.size = grown.size
	ring.visible = true
	var tween := create_tween().set_loops()
	tween.tween_property(ring, "modulate:a", 0.35, 0.5)
	tween.tween_property(ring, "modulate:a", 1.0, 0.5)
	_tweens.append(tween)


func _stop_pointer() -> void:
	for tween in _tweens:
		if tween:
			tween.kill()
	_tweens.clear()
	_glove.visible = false
	_glove.modulate.a = 1.0
	for ring: Panel in [_ring, _ring2]:
		ring.visible = false
		ring.modulate.a = 1.0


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


## The screen area around the visible controls in `controls` (an Array, e.g. the three
## stars of a panel); empty when there are none.
func _controls_rect(controls: Variant) -> Rect2:
	var box := Rect2()
	if controls is Array:
		for control: Variant in controls:
			if control is Control and (control as Control).is_visible_in_tree():
				box = _screen_rect(control) if not box.has_area() else box.merge(_screen_rect(control))
	return box


func _centre_of(control: Control) -> Vector2:
	return _screen_rect(control).get_center()


## The screen area of one battlefield tile.
func _tile_rect(tile: Vector2i) -> Rect2:
	var grid: TileMapLayer = _manager.get("grid_layer") if _manager else null
	if grid == null or grid.tile_set == null:
		return Rect2()
	var xf: Transform2D = grid.get_global_transform_with_canvas()
	var centre := grid.map_to_local(tile)
	var half := Vector2(grid.tile_set.tile_size) * 0.5
	var a := _to_screen(grid, xf * (centre - half))
	var b := _to_screen(grid, xf * (centre + half))
	return Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())


## The screen area around `tiles` (empty when there are none).
func _tiles_rect(tiles: Array) -> Rect2:
	var box := Rect2()
	for tile: Vector2i in tiles:
		var rect := _tile_rect(tile)
		if rect.has_area():
			box = rect if not box.has_area() else box.merge(rect)
	return box


## A point in the battlefield's own viewport -> the screen, through every
## SubViewportContainer in between (none today).
func _to_screen(item: CanvasItem, point: Vector2) -> Vector2:
	var viewport := item.get_viewport()
	var root := get_tree().root
	while viewport and viewport != root:
		var container := viewport.get_parent() as SubViewportContainer
		if container == null:
			break
		if container.stretch:
			point *= float(container.stretch_shrink)
		point = container.get_global_transform_with_canvas() * point
		viewport = container.get_viewport()
	return point


# --- Game hooks ----------------------------------------------------------------

func _hold_countdown(hold: bool) -> void:
	_holding = hold
	var director: Node = war_scene.get("wave_director") if is_instance_valid(war_scene) else null
	if director and director.has_method("hold_countdown"):
		director.hold_countdown(hold)


## Stops the battle where it is (as the result screen does), or lets it go on.
func _freeze(on: bool) -> void:
	if on == _frozen or not is_instance_valid(war_scene):
		return
	_frozen = on
	if on:
		_war_mode = war_scene.process_mode
		war_scene.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		war_scene.process_mode = _war_mode


func _cards() -> Array[Node]:
	var cards: Array[Node] = []
	if game:
		for node in game.find_children("*", "", true, false):
			if node is WeaponMenuItem:
				cards.append(node)
	return cards


func _first_ready_card() -> Control:
	for card in _cards():
		if card.state == WeaponMenuItem.WeaponState.READY and card.is_affordable() \
				and not _is_mine(card.get("weapon_data")):
			return card
	return null


func _first_preparing_card() -> Control:
	for card in _cards():
		if card.state == WeaponMenuItem.WeaponState.PREPARING:
			return card
	return null


## The first gun of the squad that takes ground (for a target tile before any card is
## ready).
func _gun_data() -> Resource:
	for card in _cards():
		var data: Resource = card.get("weapon_data")
		if data and not card.is_locked() and not _is_mine(data):
			return data
	return null


## The squad's first mine, trap or missile strike card (null: none).
func _mine_card() -> Control:
	for card in _cards():
		if not card.is_locked() and (card as Control).is_visible_in_tree() and _is_mine(card.get("weapon_data")):
			return card
	return null


func _any_affordable() -> bool:
	for card in _cards():
		if not card.is_locked() and card.is_affordable() and not _is_mine(card.get("weapon_data")):
			return true
	return false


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
	_save()


func _save() -> void:
	if persist:
		Settings.save()


## Nothing left to show in this mission: its tour and its orders are seen, and so is
## every field tip.
func _all_seen() -> bool:
	if _has_tour() and not _seen(TOUR_BIT + _mission):
		return false
	for id: int in ORDERS:
		if _wanted(id):
			return false
	return true


func _exit_tree() -> void:
	_hold_countdown(false)
	_freeze(false)


# --- Building the overlay ------------------------------------------------------

func _show_slip(text: String, tap_text: String) -> void:
	_order_label.text = text.to_upper()
	_tap_label.text = tap_text
	_tap_label.visible = tap_text != ""
	_slip.visible = true
	# Skipping is offered while he is talking (not on the result screen).
	_skip.visible = _current != RESULT and _current != DONE


func _hide_slip() -> void:
	_slip.visible = false
	_skip.visible = false


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# While the tour runs, or an order waits for a tap: dims the battlefield a little
	# and takes every tap (nothing moves, so nothing can be placed by accident); a tap
	# moves on.
	_catcher = Panel.new()
	var dim := StyleBoxFlat.new()
	dim.bg_color = Color(0.04, 0.03, 0.01, 0.3)
	_catcher.add_theme_stylebox_override("panel", dim)
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_on_catcher_input)
	_catcher.visible = false
	root.add_child(_catcher)

	_ring = _new_ring()
	root.add_child(_ring)
	_ring2 = _new_ring()
	root.add_child(_ring2)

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
	_skip.visible = false
	MenuButtonFX.attach(_skip)
	root.add_child(_skip)


func _new_ring() -> Panel:
	var ring := Panel.new()
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.set_border_width_all(4)
	style.border_color = accent_color
	style.set_corner_radius_all(8)
	ring.add_theme_stylebox_override("panel", style)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.visible = false
	return ring
