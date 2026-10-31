@tool
extends "res://Scripts/Defenders/Tower/MG/mg.gd"
## Heavy twin-barrel artillery (MG-heavy-artillery.tscn): the MG nest's detection,
## aiming, health and destruction, with two barrels whose firing and recoil are drawn
## in the gun's sprite sheet.
##
## While it can fire, AnimationPlayer_gun loops "firing", and the animation sets the
## pace: a shot leaves a barrel on the frame where that barrel's flash is drawn
## (left_barrel_frame / right_barrel_frame), from that barrel's firing point. The code
## recoil is off (recoil_amount and recoil_kick_degrees = 0 in the scene); fire_rate
## isn't used.

## Sprite-sheet frame showing the left barrel's muzzle flash: a shot leaves it then.
@export_range(0, 27) var left_barrel_frame := 2
## Sprite-sheet frame showing the right barrel's muzzle flash.
@export_range(0, 27) var right_barrel_frame := 16
## Muzzle of the right barrel (the left one is firing_point).
@export var right_firing_point: Marker2D

var _last_frame := -1


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_gun
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _update_firing(_delta: float) -> void:
	if not _can_fire():
		if _is_firing:
			_stop_firing()
		return
	if not _is_firing:
		_start_firing()
		_last_frame = -1
		fire_animation_player.play(fire_animation)
	var frame: int = (gun as Sprite2D).frame
	if frame == _last_frame:
		return
	_last_frame = frame
	if frame == left_barrel_frame:
		_fire_barrel(firing_point)
	elif frame == right_barrel_frame:
		_fire_barrel(right_firing_point if right_firing_point else firing_point)


## Turret's _fire from one barrel: bullet, smoke and sound at that muzzle.
func _fire_barrel(muzzle: Marker2D) -> void:
	var main_muzzle := firing_point
	firing_point = muzzle
	for effect: Node2D in [muzzle_smoke, muzzle_light]:
		if effect:
			effect.global_position = muzzle.global_position
	var direction := _spawn_projectile()
	_play_muzzle_flash()
	_play_fire_sound()
	fired.emit(_muzzle_position(), direction)
	firing_point = main_muzzle


func _stop_firing() -> void:
	super._stop_firing()
	# Back to the resting frame (both barrels forward).
	(gun as Sprite2D).frame = 0
	_last_frame = -1
