extends Control
## Wave announcement (WaveBanner.tscn), bottom centre above the wave bar, in the HQ
## bar's spot (the HQ bar steps aside while it shows): "WAVE 2 / 4" and "INCOMING ·
## 8 ENEMIES" between amber rules, for show_time seconds. For arrow_time seconds after a
## wave starts, every enemy entering puts a blinking red arrow on the left edge at its
## row (one per row). game.gd calls show_wave() and add_entry_arrow(). Full-rect, but
## ignores the mouse; it sits on its own in the Screen layer.
##
## Everything is laid out in the scene (edit it in the Inspector):
##   Banner                 the box (PanelContainer: position, size, style), shown in
##                          the editor with sample texts; hidden at runtime until a wave
##     VBox/Title           "WAVE 2 / 4"
##     VBox/Subtitle        "INCOMING · 8 ENEMIES"
##   Arrows/ArrowTemplate   the entry arrow (Polygon2D: shape, colour, scale and its x =
##                          the distance from the left edge); each arrow is a copy of it
##                          on an entering enemy's row. Hidden at runtime.
## Timings are real seconds: the same at every battle speed.

@export_range(0.5, 5.0, 0.1, "suffix:s") var show_time := 1.8
@export_range(0.5, 10.0, 0.5, "suffix:s") var arrow_time := 4.0
## Arrows closer than this vertically are the same row.
@export_range(4.0, 64.0, 1.0, "suffix:px") var arrow_row_gap := 28.0

@onready var banner: Control = $Banner
@onready var title_label: Label = $Banner/VBox/Title
@onready var subtitle_label: Label = $Banner/VBox/Subtitle
@onready var arrows: Control = $Arrows
@onready var arrow_template: Node2D = $Arrows/ArrowTemplate

var _arrows_until := 0.0
var _arrow_rows: Array[float] = []
var _banner_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in find_children("*", "Control", true, false):
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	arrow_template.visible = false


## Wave `index` (0-based) of `total` starts with `enemies` enemies.
func show_wave(index: int, total: int, enemies: int) -> void:
	_show_banner("WAVE %d / %d" % [index + 1, maxi(total, index + 1)],
		("INCOMING · %d ENEMIES" % enemies) if enemies > 0 else "INCOMING")
	# Entry arrows for the enemies that come in now.
	_clear_arrows()
	_arrows_until = Time.get_ticks_msec() / 1000.0 + arrow_time


## Any other two-line announcement in the same box (e.g. the deployment phase before
## the first wave); no entry arrows.
func show_message(title: String, subtitle: String) -> void:
	_show_banner(title, subtitle)


func _show_banner(title: String, subtitle: String) -> void:
	title_label.text = title
	subtitle_label.text = subtitle
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	banner.visible = true
	banner.modulate.a = 0.0
	banner.pivot_offset = banner.size * 0.5
	banner.scale = Vector2(1.15, 1.15)
	_banner_tween = create_tween().set_ignore_time_scale(true)
	_banner_tween.tween_property(banner, "modulate:a", 1.0, 0.2)
	_banner_tween.parallel().tween_property(banner, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(show_time)
	_banner_tween.tween_property(banner, "modulate:a", 0.0, 0.3)
	_banner_tween.tween_callback(func() -> void: banner.visible = false)


## Total time the banner is up (the HQ bar hides this long).
func banner_time() -> float:
	return show_time + 0.5


## An enemy entering at `screen_y` (Screen-layer coordinates) while the wave's arrows
## are on: a blinking arrow at the left edge on that row.
func add_entry_arrow(screen_y: float) -> void:
	if Time.get_ticks_msec() / 1000.0 > _arrows_until:
		return
	for y in _arrow_rows:
		if absf(y - screen_y) < arrow_row_gap:
			return
	_arrow_rows.append(screen_y)
	var arrow := arrow_template.duplicate() as Node2D
	arrow.name = "Arrow"
	arrow.visible = true
	arrow.position = Vector2(arrow_template.position.x, screen_y)
	arrows.add_child(arrow)
	var blink := arrow.create_tween().set_loops().set_ignore_time_scale(true)
	blink.tween_property(arrow, "modulate:a", 0.25, 0.4)
	blink.tween_property(arrow, "modulate:a", 1.0, 0.4)
	var remaining := maxf(_arrows_until - Time.get_ticks_msec() / 1000.0, 0.2)
	get_tree().create_timer(remaining, true, false, true).timeout.connect(func() -> void:
		if is_instance_valid(arrow):
			_arrow_rows.erase(screen_y)
			arrow.queue_free())


func _clear_arrows() -> void:
	for child in arrows.get_children():
		if child != arrow_template:
			child.queue_free()
	_arrow_rows.clear()
