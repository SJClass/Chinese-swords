@tool
extends "res://Scripts/Defenders/Tower/MG/mg.gd"
## Power machine gun (MG-Power.tscn): the MG nest's detection, aiming, firing, health
## and destruction, with its own art. The recoil is drawn in the gun's sprite sheet:
## each shot plays AnimationPlayer_gun's "firing" animation (Turret's
## fire_animation_player / fire_animation) instead of the code recoil, which the scene
## turns off (recoil_amount and recoil_kick_degrees = 0).


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_gun
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D
