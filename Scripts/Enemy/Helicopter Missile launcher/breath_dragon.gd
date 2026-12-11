extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Warlord dragon (HelicopterMissileLauncher.tscn): breathes blue fire from its mouth at
## the defender it is attacking. Everything else is the gunship's (helicopter_gunship.gd):
## flight, target choice, aiming the mouth (the "guns"), one gout of fire every
## fire_interval, health and death.
##
## The breath comes in bursts: it burns for breath_time, stops for rest_time to draw
## breath, then burns again, for as long as a defender is in firing range.

signal breath_started
signal breath_stopped

@export_category("Fire Breath")
## Seconds of fire in one breath.
@export_range(0.2, 10.0, 0.1, "suffix:s") var breath_time := 1.6
## Seconds without fire between two breaths.
@export_range(0.0, 10.0, 0.1, "suffix:s") var rest_time := 1.2

## The game data (GameLevels.json, via UnitStats) still sets this unit's damage and reach
## through the missile helicopter's two property names, so both are kept:
##   missile_damage  the JSON damage figure; one full breath on a defender does
##                   breath_damage_factor times that, shared between its gouts of fire
##   attack_range    how far the fire reaches (firing_range)
@export_range(0.0, 10.0, 0.05) var breath_damage_factor := 2.0
@export_range(0.0, 1000.0, 1.0) var missile_damage := 60.0:
	set(value):
		missile_damage = value
		_apply_breath_damage()
@export_range(16.0, 2000.0, 1.0, "suffix:px") var attack_range := 550.0:
	set(value):
		attack_range = value
		firing_range = value

var breathing := false

var _breath_timer := 0.0


func _ready() -> void:
	firing_range = attack_range
	_apply_breath_damage()
	super._ready()


## Damage of one gout, so that a whole breath does missile_damage * breath_damage_factor.
func _apply_breath_damage() -> void:
	var gouts := maxf(breath_time / maxf(fire_interval, 0.01), 1.0)
	bullet_damage = missile_damage * breath_damage_factor / gouts


func _update_firing(delta: float) -> void:
	var in_range := state == State.ATTACKING and is_instance_valid(target)
	if not in_range:
		# Nothing to burn: the next defender gets a full breath straight away.
		if breathing:
			_set_breathing(false)
		_breath_timer = 0.0
		super._update_firing(delta)
		return
	_breath_timer -= delta
	if _breath_timer <= 0.0:
		_set_breathing(not breathing)
		_breath_timer = breath_time if breathing else rest_time
	if breathing:
		super._update_firing(delta)


func _set_breathing(on: bool) -> void:
	if breathing == on:
		return
	breathing = on
	if on:
		_fire_timer = 0.0
		breath_started.emit()
	else:
		breath_stopped.emit()


func _neutralize() -> void:
	_set_breathing(false)
	super._neutralize()
