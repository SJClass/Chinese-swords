extends Node2D
## Small, short explosion for a drone a DronCatcher net has pulled down
## (CaptureBlast.tscn). Same effects as the rocket's impact (rpg_rocket.tscn:
## fireball, sparks, shockwave ring, light flash, smoke puff), scaled down to the
## drone's size and kept short. Plays once, then frees itself.

## Size of the whole effect (1 = the rocket impact's size).
@export_range(0.1, 3.0, 0.05) var blast_scale := 0.55
@export var play_sound := true
@export var explosion_sound_effect: SoundEffect
@export_range(0.1, 2.0, 0.05, "suffix:s") var ring_duration := 0.3
@export_range(0.0, 8.0, 0.1) var flash_energy := 1.6


## Plays the blast at `at` (global) and removes it when every effect has finished.
func play(at: Vector2) -> void:
	global_position = at
	scale = Vector2.ONE * blast_scale
	if play_sound and explosion_sound_effect:
		BattleAudio.play(explosion_sound_effect, self, at)
	var duration := ring_duration
	var fx := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for node in find_children("*", "", true, false):
		if node is CPUParticles2D:
			node.restart()
			duration = maxf(duration, node.lifetime)
		elif node is PointLight2D:
			node.energy = flash_energy
			fx.tween_property(node, "energy", 0.0, ring_duration)
		elif node is Sprite2D:
			node.show()
			node.scale = Vector2.ONE * 0.2
			node.modulate.a = 0.9
			fx.tween_property(node, "scale", Vector2.ONE, ring_duration)
			fx.tween_property(node, "modulate:a", 0.0, ring_duration)
	var cleanup := create_tween()
	cleanup.tween_interval(duration)
	cleanup.tween_callback(queue_free)
