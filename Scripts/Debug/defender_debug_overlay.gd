extends Node2D
## Debug overlay for defenders, toggled with F3 (off by default, no gameplay effect;
## F3 also shows / hides the war-area overlay with it; Ctrl+F3 or Shift+F3 toggles that
## overlay alone).
## For every defender it draws its detection reach, a line to its current target,
## and a label with the target and how many shots it has fired. Works the same in
## desktop and Web builds, so firing can be checked visually in the browser.

const TOGGLE_KEY := KEY_F3
const DEFENDER_GROUP := &"defender"

var _shots := {}


func _ready() -> void:
	z_index = 100
	visible = false
	set_process(false)


func _input(event: InputEvent) -> void:
	# Plain F3 only: Ctrl+F3 / Shift+F3 is the war-area overlay (war_area_debug_overlay.gd).
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY \
			and not event.ctrl_pressed and not event.shift_pressed:
		visible = not visible
		set_meta("handled_frame", Engine.get_process_frames())  # the war-area overlay follows this press
		set_process(visible)
		queue_redraw()
		print("[DefenderDebug] overlay %s" % ("ON" if visible else "OFF"))


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var defenders := get_tree().get_nodes_in_group(DEFENDER_GROUP)
	var shown := 0
	for defender in defenders:
		if not defender is Node2D or not defender.has_method("get_detection_reach"):
			continue  # e.g. the protected sector
		_watch(defender)
		shown += 1
		var at: Vector2 = to_local(defender.global_position)
		var reach: float = defender.get_detection_reach()
		draw_arc(at, reach, 0.0, TAU, 64, Color(0.3, 0.8, 1.0, 0.6), 2.0)
		var target = defender.get("target")
		var label := "%s  shots:%d" % [defender.name, _shots.get(defender.get_instance_id(), 0)]
		if is_instance_valid(target):
			var target_at := to_local(target.global_position)
			draw_line(at, target_at, Color(1.0, 0.3, 0.2, 0.9), 2.0)
			draw_circle(target_at, 6.0, Color(1.0, 0.3, 0.2, 0.9))
			label += "  target:%s %.0fpx" % [target.name, defender.global_position.distance_to(target.global_position)]
		else:
			label += "  target:-"
		draw_string(font, at + Vector2(-60, -reach - 6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	var enemies := get_tree().get_nodes_in_group(&"player").size()
	draw_string(font, Vector2(12, 24), "DEFENDER DEBUG (F3)  defenders:%d  enemies:%d" % [shown, enemies], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.YELLOW)


func _watch(defender: Node) -> void:
	var id := defender.get_instance_id()
	if _shots.has(id) or not defender.has_signal("fired"):
		return
	_shots[id] = 0
	defender.connect("fired", func(_p, _d): _shots[id] = _shots.get(id, 0) + 1)
