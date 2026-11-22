extends TextureRect
## Red glow around the screen edges while the HQ is badly damaged (game.tscn > Screen >
## HqDangerEdge, behind the HUD). Fades in from `from_percent` damage and pulses (steady
## with Reduce flashing). game.gd calls watch(sector). The look is its texture in the
## scene (a radial GradientTexture2D: clear middle, red edges). Ignores the mouse.

## Shows from this damage % on.
@export_range(0.0, 100.0) var from_percent := 75.0
## Strength at from_percent and at 100% damage.
@export_range(0.0, 1.0) var min_alpha := 0.3
@export_range(0.0, 1.0) var max_alpha := 0.6
## Pulses per second, and how much of the strength pulses.
@export var pulse_speed := 1.0
@export_range(0.0, 1.0) var pulse_amount := 0.35

var _percent := 0.0
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	visible = false


## Follow `sector` (Scripts/War/sector.gd: sector_damaged).
func watch(sector: Node) -> void:
	if sector and sector.has_signal("sector_damaged"):
		sector.connect("sector_damaged", func(current: float, max_damage: float) -> void:
			_percent = 100.0 * current / maxf(max_damage, 0.001))


func _process(delta: float) -> void:
	_time += delta
	if _percent < from_percent:
		visible = false
		return
	visible = true
	var t := clampf((_percent - from_percent) / maxf(100.0 - from_percent, 0.001), 0.0, 1.0)
	var strength := lerpf(min_alpha, max_alpha, t)
	var settings := get_node_or_null(^"/root/Settings")
	var steady: bool = settings != null and settings.has_method("reduce_flashing") and settings.call("reduce_flashing")
	if not steady:
		strength *= 1.0 - pulse_amount * 0.5 * (1.0 + sin(_time * TAU * pulse_speed))
	modulate.a = strength
