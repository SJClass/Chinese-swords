extends "res://Scripts/Defenders/Tower/MG/mg_bullet.gd"
## Fire bird's fire ball (fire_ball.tscn): flies and hits like any bullet, and where it
## hits it leaves a small fire burst. The burst is a picture only; the damage is the
## single hit mg_bullet.gd already applies.

## Burst picture: frames side by side, played once.
@export var blast_texture: Texture2D
@export_range(1, 12, 1) var blast_frames := 3
@export var blast_scale := Vector2(0.4, 0.4)
## How long the whole burst lasts.
@export_range(0.05, 2.0, 0.01, "suffix:s") var blast_duration := 0.3


func _play_impact_effect() -> void:
	_spawn_blast()
	super._play_impact_effect()


func _spawn_blast() -> void:
	var holder := get_parent()
	if blast_texture == null or holder == null:
		return
	var blast := Sprite2D.new()
	blast.texture = blast_texture
	blast.hframes = maxi(blast_frames, 1)
	blast.scale = blast_scale
	blast.z_index = z_index + 1
	holder.add_child(blast)
	blast.global_position = global_position
	# The tween belongs to the burst, so it plays on after the fire ball is removed.
	var tween := blast.create_tween()
	var step := blast_duration / float(blast.hframes)
	for i in range(1, blast.hframes):
		tween.tween_interval(step)
		tween.tween_callback(blast.set_frame.bind(i))
	tween.tween_property(blast, "modulate:a", 0.0, step)
	tween.tween_callback(blast.queue_free)
