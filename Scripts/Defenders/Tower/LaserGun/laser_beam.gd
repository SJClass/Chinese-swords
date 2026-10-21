extends Node2D
## Continuous laser beam (Laser.tscn), driven by the LaserGun. One instance per gun:
## fire(from, to) shows it / moves its ends every frame while firing, stop() hides it
## at once. Drawn in world space (top_level), so the gun's scale and rotation don't
## stretch it; its length is simply muzzle -> impact point.
##
## Look: a soft red glow (normal blend, so it stays red on light ground) and a bright
## additive core (both Line2D, soft across their width), a glow at the muzzle and at
## the impact point, a few sparks and a small light where it hits. The widths pulse slightly so the beam reads as live energy.

## Outer glow colour (the beam's colour).
@export var beam_color := Color(1.0, 0.12, 0.18, 0.8)
## Hot centre of the beam.
@export var core_color := Color(1.0, 0.9, 0.92)
@export_range(1.0, 40.0, 0.5, "suffix:px") var glow_width := 11.0
@export_range(0.5, 10.0, 0.5, "suffix:px") var core_width := 3.5
## Pulse of the beam width (cycles per second, and how much it swells).
@export_range(0.0, 40.0, 0.5) var pulse_speed := 22.0
@export_range(0.0, 0.6, 0.01) var pulse_amount := 0.22
@export_range(0.0, 3.0, 0.05) var impact_light_energy := 0.6

@onready var glow: Line2D = $Glow
@onready var core: Line2D = $Core
@onready var muzzle_glow: Sprite2D = $MuzzleGlow
@onready var impact_glow: Sprite2D = $ImpactGlow
@onready var impact_sparks: CPUParticles2D = $ImpactSparks
@onready var impact_light: PointLight2D = $ImpactLight

## True while the beam is shown.
var active := false

var _time := 0.0


func _ready() -> void:
	# World space: the beam's points are global positions.
	top_level = true
	global_transform = Transform2D.IDENTITY
	glow.default_color = beam_color
	core.default_color = core_color
	muzzle_glow.modulate = Color(beam_color.lightened(0.3), 1.0)
	impact_glow.modulate = Color(beam_color.lightened(0.2), 1.0)
	impact_light.color = Color(beam_color, 1.0)
	stop()


## Shows the beam from `from` to `to` (global positions); call every frame while firing.
func fire(from: Vector2, to: Vector2) -> void:
	if not active:
		active = true
		show()
		impact_sparks.emitting = true
		impact_light.energy = impact_light_energy
		set_process(true)
	glow.points = PackedVector2Array([from, to])
	core.points = PackedVector2Array([from, to])
	muzzle_glow.global_position = from
	impact_glow.global_position = to
	impact_light.global_position = to
	impact_sparks.global_position = to
	# Sparks fly back towards the gun, off the surface that is hit.
	impact_sparks.direction = (from - to).normalized() if from != to else Vector2.UP


## Hides the beam immediately.
func stop() -> void:
	active = false
	hide()
	set_process(false)
	impact_sparks.emitting = false
	impact_light.energy = 0.0
	glow.clear_points()
	core.clear_points()


func _process(delta: float) -> void:
	_time += delta
	var pulse := sin(_time * pulse_speed)
	var flicker := randf_range(-0.05, 0.05)
	glow.width = glow_width * (1.0 + pulse * pulse_amount + flicker)
	core.width = core_width * (1.0 + sin(_time * pulse_speed * 1.7) * pulse_amount * 0.5)
	var glow_scale := 1.0 + pulse * 0.15 + flicker
	muzzle_glow.scale = Vector2.ONE * 0.35 * glow_scale
	impact_glow.scale = Vector2.ONE * 0.45 * (glow_scale + 0.1)
	impact_light.energy = impact_light_energy * (0.85 + 0.15 * pulse)
