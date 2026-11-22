extends Control
## HQ health bar (HqBar.tscn), bottom centre just above the wave bar: the share of the
## sector (HQ) still standing, 1 - sector_damage / sector_max_damage. When the HQ is
## hit the bar flashes red and "HQ UNDER ATTACK" shows above it (at most once every
## toast_interval seconds); Settings "Reduce flashing" keeps the toast, drops the flash.
## game.gd calls watch(sector). It sits on its own in the Screen layer, outside every
## container, so nothing else in the HUD moves. hide_for() lets the wave banner use
## the same spot.

@export var bar_color := Color("e24b4a")
@export var flash_color := Color(0.35, 0.08, 0.06, 0.95)
@export_range(0.5, 10.0, 0.5, "suffix:s") var toast_interval := 3.0
@export_range(0.5, 5.0, 0.1, "suffix:s") var toast_time := 1.5

@onready var bar: ProgressBar = $Panel/HBox/Bar
@onready var percent_label: Label = $Panel/HBox/Percent
@onready var toast: Label = $Toast
@onready var flash: ColorRect = $Panel/Flash

var _last_toast := -1000.0
var _hidden_until := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in find_children("*", "Control", true, false):
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.visible = false
	flash.color.a = 0.0
	set_health(1.0)


## Follows `sector` (Scripts/War/sector.gd): sector_damaged and sector_hit.
func watch(sector: Node) -> void:
	if sector == null:
		visible = false
		return
	if sector.has_signal("sector_damaged"):
		sector.connect("sector_damaged", func(current: float, maximum: float) -> void:
			set_health(1.0 - current / maxf(maximum, 0.001)))
	if sector.has_signal("sector_hit"):
		sector.connect("sector_hit", func(_point: Vector2, _upper: bool) -> void: _on_hit())
	var maximum := float(sector.get("sector_max_damage")) if "sector_max_damage" in sector else 100.0
	var current := float(sector.get("sector_damage")) if "sector_damage" in sector else 0.0
	set_health(1.0 - current / maxf(maximum, 0.001))


## `share` of the HQ left, 0..1.
func set_health(share: float) -> void:
	share = clampf(share, 0.0, 1.0)
	bar.value = share * 100.0
	percent_label.text = "%d%%" % roundi(share * 100.0)


## Steps aside for `seconds` (the wave banner shows in the same place).
func hide_for(seconds: float) -> void:
	modulate.a = 0.0
	_hidden_until = Time.get_ticks_msec() / 1000.0 + seconds
	var back := create_tween().set_ignore_time_scale(true)  # real seconds, like the banner
	back.tween_interval(seconds)
	back.tween_property(self, "modulate:a", 1.0, 0.25)


func _on_hit() -> void:
	var settings := get_node_or_null(^"/root/Settings")
	if not (settings and settings.call("reduce_flashing")):
		flash.color = flash_color
		var fade := create_tween()
		fade.tween_property(flash, "color:a", 0.0, 0.5)
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_toast < toast_interval:
		return
	_last_toast = now
	toast.visible = true
	toast.modulate.a = 1.0
	var out := create_tween()
	out.tween_interval(toast_time)
	out.tween_property(toast, "modulate:a", 0.0, 0.3)
	out.tween_callback(func() -> void: toast.visible = false)
