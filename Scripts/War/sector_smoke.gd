class_name SectorSmoke
extends CPUParticles2D
## Smoke over one HQ building (SectorFx > Smoke > Smoke_*): off while the building is
## intact, then thicker and darker with each damage stage of its AnimationPlayer
## (`stage_player`, see sector.gd DAMAGE_STAGES). Its child "Embers" (a CPUParticles2D)
## rises with it from stage `embers_from`.
## Everything about the look is in the scene (texture, lifetime, direction = the wind,
## velocity, scale curve, emission area); per stage this only sets amount, puff size and
## colour from the arrays below. SectorFx calls set_stage() on sector.stage_changed.

## The building's AnimationPlayer name in the sector (e.g. "AnimationPlayer_fuel").
@export var stage_player := ""
## Puffs alive at once at stage 1, 2, 3.
@export var stage_amounts: Array[int] = [4, 7, 11]
## Smoke colour at stage 1, 2, 3 (alpha = how thick).
@export var stage_colors: Array[Color] = [Color(0.62, 0.62, 0.6, 0.38), Color(0.42, 0.41, 0.39, 0.42), Color(0.2, 0.19, 0.18, 0.45)]
## Puff size (scale of the texture) at stage 1, 2, 3: (min, max) each.
@export var stage_scales: Array[Vector2] = [Vector2(0.48, 0.77), Vector2(0.6, 0.91), Vector2(0.72, 1.06)]
## Embers from this stage on (0 = never).
@export_range(0, 3) var embers_from := 2

var stage := 0
@onready var _embers: CPUParticles2D = get_node_or_null(^"Embers") as CPUParticles2D


func _ready() -> void:
	emitting = false
	if _embers:
		_embers.emitting = false


## The building reached damage stage `rank` (1..3; 0 = off).
func set_stage(rank: int) -> void:
	rank = clampi(rank, 0, 3)
	if rank == stage:
		return
	stage = rank
	if rank == 0:
		emitting = false
		if _embers:
			_embers.emitting = false
		return
	var i := rank - 1
	# Follow the Particles / Quality setting (Settings scales emitters entering the tree;
	# this one sets its own amount per stage).
	var settings := get_node_or_null(^"/root/Settings")
	var factor := float(settings.call("_particle_factor")) if settings and settings.has_method("_particle_factor") else 1.0
	if factor <= 0.0:
		return
	amount = maxi(1, roundi(stage_amounts[mini(i, stage_amounts.size() - 1)] * factor))
	var size: Vector2 = stage_scales[mini(i, stage_scales.size() - 1)]
	scale_amount_min = size.x
	scale_amount_max = size.y
	var c: Color = stage_colors[mini(i, stage_colors.size() - 1)]
	color_ramp = BallisticEffects.ramp([0.0, 0.15, 0.7, 1.0], [Color(c, 0.0), c, Color(c, c.a * 0.6), Color(c, 0.0)])
	emitting = visible
	if _embers:
		_embers.emitting = visible and embers_from > 0 and rank >= embers_from
