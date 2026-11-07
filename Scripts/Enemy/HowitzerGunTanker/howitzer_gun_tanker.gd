extends "res://Scripts/Enemy/Tank-Heavy/tank_heavy_vehicle.gd"
## Tracked self-propelled howitzer. Same behaviour and stats as TankHeavyVehicle
## (stops to fight, slow full-circle turret, guided shell, long cooldown, big
## explosion); only the art and the firing visuals differ:
##  - hull: sp_howitzer_vehicle_sheet.png (idle 0, run 1-4, fire_rock 5-8)
##  - gun:  sp_howitzer_gun_sheet.png, one sprite with the muzzle blast, recoil and
##          smoke drawn into its frames (AnimationPlayer_Gun "fire") instead of a
##          separate barrel tween + flash sprite
##  - remote weapon station: Sprite2D_Gun/Sprite2D_RWS is a small close-range gun.
##    It sweeps while idle and shoots defenders inside RWSDetectionArea on its own,
##    moving or standing, whatever the main gun is doing. A defender blocking the
##    hull's path (ObstacleCast) comes first, then the nearest one. Low damage: it
##    chips away at obstacles over many rounds. It leaves the sector to the main gun.

const RWS_BULLET := preload("res://scenes/Enemy/Soldier/rifle_bullet.tscn")
const RWS_FIRE_SOUND := preload("res://audio/effects/rifle_fire.tres")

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

@export_category("Big Gun Range")
## The big gun won't engage a defender closer than this (px from the gun to the target;
## 0 = no minimum). Those are left to the small gun, so keep rws_firing_radius large
## enough to reach anything blocking the hull. The sector is exempt. The maximum range
## is firing_range in the Combat category.
@export_range(0.0, 2000.0, 1.0, "suffix:px") var gun_min_range := 150.0

@export_category("Remote Weapon Station Gun")
## Firing radius from the hull centre. 110 px reaches about one tile past the nose.
@export_range(50.0, 400.0, 1.0, "suffix:px") var rws_firing_radius := 110.0
## Damage per bullet. Defenders have 150-400 health.
@export_range(0.1, 50.0, 0.1) var rws_damage := 2.0
## Seconds between bullets.
@export_range(0.05, 5.0, 0.01, "suffix:s") var rws_fire_interval := 0.25
@export_range(30.0, 720.0, 1.0, "suffix:°/s") var rws_aim_speed := 180.0
## It fires once it points this close to the target.
@export_range(0.5, 30.0, 0.5, "suffix:°") var rws_aim_tolerance := 4.0
@export_range(0.0, 15.0, 0.1, "suffix:°") var rws_spread_degrees := 1.5
@export var rws_bullet_scene: PackedScene = RWS_BULLET
@export var rws_bullet_speed := 700.0
@export var rws_fire_sound: SoundEffect = RWS_FIRE_SOUND
@export var rws_fire_volume_db := -8.0

@onready var gun_animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer_Gun") as AnimationPlayer
@onready var rws: Sprite2D = get_node_or_null("Sprite2D_Gun/Sprite2D_RWS") as Sprite2D
@onready var rws_firing_point: Marker2D = get_node_or_null("Sprite2D_Gun/Sprite2D_RWS/RWSFiringPoint") as Marker2D
@onready var rws_muzzle_flash: Sprite2D = get_node_or_null("Sprite2D_Gun/Sprite2D_RWS/RWSFiringPoint/RWSMuzzleFlash") as Sprite2D
@onready var rws_detection_area: Area2D = get_node_or_null("RWSDetectionArea") as Area2D

## What the small gun is shooting at (null = sweeping).
var rws_target: Node2D

var _rocking := false
var _rws_tween: Tween
var _rws_flash_tween: Tween
var _rws_candidates: Array[Node2D] = []
var _rws_reload := 0.0


## The barrel is part of the gun sprite sheet: no separate barrel node.
func _find_barrel() -> Sprite2D:
	return null


func _initialize_vehicle() -> void:
	super._initialize_vehicle()
	if animation_player and not animation_player.animation_finished.is_connected(_on_body_animation_finished):
		animation_player.animation_finished.connect(_on_body_animation_finished)
	if gun_animation_player and gun_animation_player.has_animation(gun_idle_animation):
		gun_animation_player.play(gun_idle_animation)
	_setup_rws_detection()
	_start_rws_sweep()


## Eases back to the sweep from wherever the gun was last aiming.
func _start_rws_sweep() -> void:
	if rws == null:
		return
	if _rws_tween:
		_rws_tween.kill()
	rws.rotation = wrapf(rws.rotation, -PI, PI)
	_rws_tween = create_tween()
	_rws_tween.tween_property(rws, "rotation", deg_to_rad(rws_sweep_left), rws_sweep_period * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_rws_tween.tween_callback(_loop_rws_sweep)


func _loop_rws_sweep() -> void:
	_rws_tween = create_tween().set_loops()
	_rws_tween.tween_property(rws, "rotation", deg_to_rad(rws_sweep_right), rws_sweep_period * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_rws_tween.tween_property(rws, "rotation", deg_to_rad(rws_sweep_left), rws_sweep_period * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Between gun_min_range and firing_range.
func _is_target_in_range(node: Node2D) -> bool:
	if not super._is_target_in_range(node):
		return false
	if _is_sector(node):
		return true
	return gun.global_position.distance_to(_target_point(node)) >= gun_min_range


func _is_sector(node: Node) -> bool:
	return node.has_signal("sector_destroyed")


# --- Remote weapon station gun -----------------------------------------------

func _setup_rws_detection() -> void:
	if rws_detection_area == null:
		return
	var shape_node := rws_detection_area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node and shape_node.shape is CircleShape2D:
		(shape_node.shape as CircleShape2D).radius = rws_firing_radius
	rws_detection_area.area_entered.connect(_on_rws_candidate_entered)
	rws_detection_area.area_exited.connect(_on_rws_candidate_exited)
	rws_detection_area.body_entered.connect(_on_rws_candidate_entered)
	rws_detection_area.body_exited.connect(_on_rws_candidate_exited)


func _on_rws_candidate_entered(node: Node2D) -> void:
	if node.is_in_group(DEFENDER_GROUP) and node not in _rws_candidates:
		_rws_candidates.append(node)


func _on_rws_candidate_exited(node: Node2D) -> void:
	_rws_candidates.erase(node)


func _update_combat(delta: float) -> void:
	super._update_combat(delta)
	_update_rws(delta)


func _update_rws(delta: float) -> void:
	if rws == null or rws_firing_point == null or life_state != LifeState.ALIVE:
		return
	_rws_reload = maxf(_rws_reload - delta, 0.0)
	var next_target := _pick_rws_target()
	if next_target != rws_target:
		var was_idle := rws_target == null
		rws_target = next_target
		if rws_target == null:
			_start_rws_sweep()
		elif was_idle and _rws_tween:
			_rws_tween.kill()
	if rws_target == null:
		return
	var to_target := _target_point(rws_target) - rws.global_position
	# The gun sprite points up (-Y) and rides on the turret.
	var desired := to_target.angle() + PI * 0.5 - gun.global_rotation
	rws.rotation = rotate_toward(rws.rotation, desired, deg_to_rad(rws_aim_speed) * delta)
	if _rws_reload <= 0.0 and absf(angle_difference(rws.rotation, desired)) <= deg_to_rad(rws_aim_tolerance):
		_fire_rws()


## A defender blocking the path first, then the current target, then the nearest.
func _pick_rws_target() -> Node2D:
	for i in range(_rws_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_rws_candidates[i]):
			_rws_candidates.remove_at(i)
	var blocking: Array[Node2D] = []
	for i in obstacle_cast.get_collision_count():
		var collider := obstacle_cast.get_collider(i) as Node2D
		if collider and collider in _rws_candidates and _is_rws_target_valid(collider):
			blocking.append(collider)
	if not blocking.is_empty():
		return rws_target if rws_target in blocking else blocking[0]
	if _is_rws_target_valid(rws_target):
		return rws_target
	var best: Node2D = null
	var best_dist := INF
	for node in _rws_candidates:
		if not _is_rws_target_valid(node):
			continue
		var dist := global_position.distance_squared_to(node.global_position)
		if dist < best_dist:
			best_dist = dist
			best = node
	return best


## Live defenders placed on the battlefield, not the sector (it is no obstacle to clear).
func _is_rws_target_valid(node: Variant) -> bool:
	if not is_instance_valid(node) or node not in _rws_candidates or _is_sector(node):
		return false
	return not node.has_method("is_alive") or node.is_alive()


func _fire_rws() -> void:
	_rws_reload = rws_fire_interval
	var angle := rws.global_rotation - PI * 0.5 + deg_to_rad(randf_range(-rws_spread_degrees, rws_spread_degrees))
	var muzzle := rws_firing_point.global_position
	var bullet := rws_bullet_scene.instantiate() as Node2D
	if "damage" in bullet:
		bullet.set("damage", rws_damage)
	if "speed" in bullet:
		bullet.set("speed", rws_bullet_speed)
	if "shooter_group" in bullet:
		bullet.set("shooter_group", ENEMY_GROUP)
	get_parent().add_child(bullet)
	bullet.global_position = muzzle
	bullet.global_rotation = angle
	if bullet.has_method("set_range_limit"):
		# Just past the target's centre, so a miss doesn't fly on across the field.
		bullet.set_range_limit(muzzle, muzzle.distance_to(_target_point(rws_target)) + 32.0)
	_active_projectiles.append(bullet)
	bullet.tree_exiting.connect(_forget_projectile.bind(bullet))
	_play_rws_flash()
	BattleAudio.play(rws_fire_sound, self, muzzle, rws_fire_volume_db)


func _play_rws_flash() -> void:
	if rws_muzzle_flash == null:
		return
	if _rws_flash_tween:
		_rws_flash_tween.kill()
	rws_muzzle_flash.show()
	rws_muzzle_flash.modulate.a = 1.0
	_rws_flash_tween = create_tween()
	_rws_flash_tween.tween_property(rws_muzzle_flash, "modulate:a", 0.0, muzzle_flash_duration)
	_rws_flash_tween.tween_callback(rws_muzzle_flash.hide)


func _stop_rws() -> void:
	if _rws_tween:
		_rws_tween.kill()
	if _rws_flash_tween:
		_rws_flash_tween.kill()
	if rws_muzzle_flash:
		rws_muzzle_flash.hide()
	rws_target = null
	_rws_candidates.clear()
	if rws_detection_area:
		# Deferred: damage usually arrives from a physics callback.
		rws_detection_area.set_deferred("monitoring", false)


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
	_stop_rws()
	if gun_animation_player:
		gun_animation_player.pause()
	_rocking = false
	super._destroy_vehicle()
