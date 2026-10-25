extends "res://Scripts/Defenders/GroundMissile/ground_missile.gd"
## Heavy ground missile strike (GroundMissileHeavy.tscn): the GroundMissile strike with
## three missiles. Placement, launch point, trajectory, trail, explosion and blast
## damage are all GroundMissile's; the three missiles leave one after another
## (missile_interval apart) on slightly different tracks (trajectory_variation: the 2nd
## starts lower with a flatter, faster arc, the 3rd higher with a taller, slower one, and
## they land a few px apart inside the blast), so they read as three independent
## missiles. Each explodes and damages on its own, once per target per missile. The
## marker stays until the third one lands.


func _init() -> void:
	# Defaults for this strike (values set on the scene still win).
	missile_count = 3
	missile_interval = 0.3
	trajectory_variation = 1.0
	strike_cost = 450.0
