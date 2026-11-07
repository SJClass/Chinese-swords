extends "res://Scripts/Enemy/Tank-Heavy/tank_heavy_vehicle.gd"
## Tracked self-propelled howitzer. Same behaviour and stats as TankHeavyVehicle
## (stops to fight, slow full-circle turret, guided shell, long cooldown, big
## explosion); only the art and the firing visuals differ:
##  - hull: sp_howitzer_vehicle_sheet.png (idle 0, run 1-4, fire_rock 5-8)
##  - gun:  sp_howitzer_gun_sheet.png, one sprite with the muzzle blast, recoil and
##          smoke drawn into its frames (AnimationPlayer_Gun "fire") instead of a
##          separate barrel tween + flash sprite
##  - remote weapon station: Sprite2D_Gun/Sprite2D_RWS sweeps on its own.

@export_category("Howitzer")
## Body animation played with every shot (recoil squat + dust).
@export var fire_rock_animation: StringName = &"fire_rock"
## Gun animation played with every shot.
@export var gun_fire_animation: StringName = &"fire"
@export var gun_idle_animation: StringName = &"idle"
## Remote weapon station sweep (degrees left / right of the turret, seconds per cycle).
@export var rws_sweep_left := -20.0
@export var rws_sweep_right := 25.0
@export_range(0.5, 10.0, 0.1, "suffix:s") var rws_sweep_period := 3.0

@onready var gun_animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer_Gun") as AnimationPlayer
@onready var rws: Sprite2D = get_node_or_null("Sprite2D_Gun/Sprite2D_RWS") as Sprite2D

var _rocking := false
var _rws_tween: Tween


## The barrel is part of the gun sprite sheet: no separate barrel node.
func _find_barrel() -> Sprite2D:
	return null


func _initialize_vehicle() -> void:
	super._initialize_vehicle()
	if animation_player and not animation_player.animation_finished.is_connected(_on_body_animation_finished):
		animation_player.animation_finished.connect(_on_body_animation_finished)
	if gun_animation_player and gun_animation_player.has_animation(gun_idle_animation):
		gun_animation_player.play(gun_idle_animation)
	_start_rws_sweep()


func _start_rws_sweep() -> void:
	if rws == null:
		return
	if _rws_tween:
		_rws_tween.kill()
	rws.rotation = deg_to_rad(rws_sweep_left)
	_rws_tween = create_tween().set_loops()
	_rws_tween.tween_property(rws, "rotation", deg_to_rad(rws_sweep_right), rws_sweep_period * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_rws_tween.tween_property(rws, "rotation", deg_to_rad(rws_sweep_left), rws_sweep_period * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Recoil = the gun sheet's fire frames + the hull's recoil squat.
func _apply_recoil() -> void:
	if gun_animation_player and gun_animation_player.has_animation(gun_fire_animation):
		gun_animation_player.stop()
		gun_animation_player.play(gun_fire_animation)
	if muzzle_smoke:
		muzzle_smoke.restart()
	if animation_player and animation_player.has_animation(fire_rock_animation):
		_rocking = true
		animation_player.play(fire_rock_animation)


func _on_body_animation_finished(animation_name: StringName) -> void:
	if animation_name == fire_rock_animation:
		_rocking = false


## Lets the fire_rock squat finish before idle/run take over again.
func _update_movement_animation() -> void:
	if _rocking and life_state == LifeState.ALIVE:
		return
	super._update_movement_animation()


func _destroy_vehicle() -> void:
	if life_state != LifeState.ALIVE:
		return
	if _rws_tween:
		_rws_tween.kill()
	if gun_animation_player:
		gun_animation_player.pause()
	_rocking = false
	super._destroy_vehicle()
