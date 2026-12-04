extends "res://Scripts/Defenders/Tower/MG/mg_bullet.gd"
## Horse archer's arrow (rider_arrow.tscn): leaves the bow as one arrow and, after a
## short flight, splits into a small fan. This arrow carries on as the middle one; the
## others are new copies of the same scene, turned a little to each side. Hits, impact
## sound and removal are mg_bullet.gd's.

## Arrows after the split (1 = never splits).
@export_range(1, 9, 1) var split_count := 3
## Distance flown as a single arrow before it splits.
@export_range(0.0, 400.0, 1.0, "suffix:px") var split_after_distance := 40.0
## Angle between neighbouring arrows of the fan.
@export_range(0.0, 45.0, 0.5, "suffix:°") var split_spread_degrees := 7.0
## True: the shot's damage is divided between the arrows. False: full damage each.
@export var share_damage := true

var _split_done := false


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _split_done or _consumed or _removing:
		return
	if _travelled >= split_after_distance:
		_split()


func _split() -> void:
	_split_done = true
	if split_count <= 1 or scene_file_path == "" or get_parent() == null:
		return
	var scene := load(scene_file_path) as PackedScene
	if scene == null:
		return
	if share_damage:
		damage /= float(split_count)
	var middle := (split_count - 1) * 0.5
	var own_offset := 0.0
	for i in split_count:
		var offset := deg_to_rad((i - middle) * split_spread_degrees)
		if i == int(middle) and split_count % 2 == 1:
			continue  # this arrow is the middle one
		if split_count % 2 == 0 and i == 0:
			own_offset = offset  # even fan: this arrow takes the first slot
			continue
		var arrow := scene.instantiate() as Area2D
		arrow.set("_split_done", true)
		arrow.set("speed", speed)
		arrow.set("damage", damage)
		arrow.set("shooter_group", shooter_group)
		arrow.set("lifetime", maxf(lifetime - _age, 0.05))
		arrow.set("impact_sound_effect", impact_sound_effect)
		get_parent().add_child(arrow)
		arrow.global_position = global_position
		arrow.global_rotation = global_rotation + offset
		arrow.call("set_range_limit", _range_center, _max_range)
	rotation += own_offset
