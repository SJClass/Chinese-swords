extends "res://Scripts/Enemy/Tank-Heavy/tank_heavy_vehicle.gd"
## Rail bot heavy gun (RailBotHeavyGun.tscn): the WWII "secret weapon" version of the
## rail bot. Its own copy of rail_bot_gun.gd (same behaviour); it hits harder and
## reaches further, set in RailBotHeavyGun.tscn (damage 84, firing_range 420 against
## the rail bot's 70 / 380). Art: assets/Enemy/RailBotHeavyGun/.
##
## Like the rail bot gun: an enemy vehicle that fights like the heavy tank
## (tank_heavy_vehicle.gd: drives forward, stops to fight a defender in range, turns
## its turret slowly through a full circle, holds its aim, fires, cools down, drives on
## when no target remains; health, damage rules, destruction) with an electromagnetic
## rail gun on top, styled like the ElectromagneticRailgun defender:
##
##   AnimationPlayer_gun plays "firing" once per shot (charge, discharge, recoil,
##   recharge): cyan energy gathers at the muzzle while it charges, and the shot leaves
##   exactly at the discharge frame (discharge_time into the animation, read from its
##   playback position), with the railgun's laser flash, muzzle burst and a cyan rail
##   slug (the tank shell: its flight, hit and damage, once per impact). The whole
##   Sprite2D_gun recoils and eases back. The cooldown starts when the animation ends.
##   A target lost while charging cancels the shot.
##   Sprite2D_base (the hull) never recoils; AnimationPlayer_vehicle plays
##   forwardMovement while it drives and idle while it stands still.

@export_category("Rail Gun")
## Time into the "firing" animation (at speed 1) of the discharge frame (frame 22).
@export_range(0.0, 10.0, 0.05, "suffix:s") var discharge_time := 2.2
## Playback speed of the firing animation (charge + shot + recharge).
@export_range(0.25, 5.0, 0.05) var firing_speed_scale := 1.5
@export var gun_firing_animation: StringName = &"firing"
@export var energy_color := Color(0.35, 0.9, 1.0)
@export_range(1.0, 60.0, 0.5, "suffix:px") var laser_width := 9.0
@export_range(0.02, 1.0, 0.01, "suffix:s") var laser_duration := 0.18
@export_range(4.0, 300.0, 1.0, "suffix:px") var slug_tracer_length := 90.0
## Energy gathering at the firing point while the shot charges. Off for the hammer giant:
## his hammer is over his head then, not at the point where it lands.
@export var charge_effect_enabled := false
## The strike seen on the ground: cracks and dust where the hammer lands and a wave of
## broken earth running to the target (hammer_shock.gd). Off: the rail gun's laser
## flash, muzzle burst and bright slug.
@export var ground_shock := true
## Arm swing of Sprite2D_gun while he walks (AnimationPlayer_gun), kept in step with the
## legs (AnimationPlayer_vehicle).
@export var gun_walk_animation: StringName = &"walk"

const HAMMER_SHOCK := preload("res://Scripts/Enemy/RailBotGun/hammer_shock.gd")
## Scene scale of the light giant: the ground effects are sized from it.
const SHOCK_BASE_SCALE := 0.27

var gun_animation_player: AnimationPlayer
var _shot_done := false
var _charge: CPUParticles2D
var _gun_rest_pos := Vector2.ZERO


func _init() -> void:
	movement_animation = &"forwardMovement"
	idle_animation = &"idle"
	muzzle_flash_enabled = false
	aim_angle = 360.0
	fire_cooldown = 1.2
	aim_lock_time = 0.3
	# Path check in the bot's own (unscaled) units, sized to its hull.
	obstacle_detection_distance = 90.0
	obstacle_detection_width = 140.0
	hull_front_offset = 135.0


func _find_base_sprite() -> Sprite2D:
	return find_child("Sprite2D_base", true, false) as Sprite2D


func _find_gun() -> Sprite2D:
	return find_child("Sprite2D_gun", true, false) as Sprite2D


func _find_animation_player() -> AnimationPlayer:
	return find_child("AnimationPlayer_vehicle", true, false) as AnimationPlayer


## No separate barrel: the whole Sprite2D_gun recoils (see _apply_recoil).
func _find_barrel() -> Sprite2D:
	return null


func _ready() -> void:
	gun_animation_player = gun.find_child("AnimationPlayer_gun", true, false) as AnimationPlayer
	if gun_animation_player == null:
		gun_animation_player = find_child("AnimationPlayer_gun", true, false) as AnimationPlayer
	_gun_rest_pos = gun.position
	movement_animation = _animation_named(animation_player, movement_animation)
	idle_animation = _animation_named(animation_player, idle_animation)
	gun_firing_animation = _animation_named(gun_animation_player, gun_firing_animation)
	if animation_player.has_animation(idle_animation):
		animation_player.get_animation(idle_animation).loop_mode = Animation.LOOP_LINEAR
	if health_bar and health_bar.size.y > health_bar.size.x:
		health_bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP  # vertical on the hull = left-to-right on screen
	if charge_effect_enabled:
		_charge = RailgunEffects.make_charge_effect(firing_point, energy_color)
	_rest_gun_animation()
	super._ready()


## The player's animation called `wanted`, ignoring case (e.g. ForwardMovement for
## the scene's forwardMovement); `wanted` itself when there is none.
static func _animation_named(player: AnimationPlayer, wanted: StringName) -> StringName:
	if player == null or player.has_animation(wanted):
		return wanted
	for anim in player.get_animation_list():
		if String(anim).to_lower() == String(wanted).to_lower():
			return anim
	return wanted


## firing_range is in world pixels; the detection circle lives in this (scaled) node.
func _apply_firing_range() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	circle.radius = firing_range / maxf(absf(scale.x), 0.001)


# --- Walking: the arms (and the hammer in the right hand) swing in step with the legs ---

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if life_state == LifeState.ALIVE:
		_update_walk_swing()


func _update_walk_swing() -> void:
	if gun_animation_player == null or heavy_state == HeavyState.FIRING \
			or not gun_animation_player.has_animation(gun_walk_animation):
		return
	if heavy_state == HeavyState.MOVING and move_state == MoveState.MOVING:
		if gun_animation_player.current_animation != gun_walk_animation:
			gun_animation_player.speed_scale = 1.0
			gun_animation_player.play(gun_walk_animation)
		var stride := gun_animation_player.get_animation(gun_walk_animation).length
		gun_animation_player.seek(fmod(animation_player.current_animation_position, stride), true)
	elif gun_animation_player.current_animation == gun_walk_animation:
		_rest_gun_animation()


# --- Firing cycle: one shot per firing animation -----------------------------------

## Aim held: the firing animation starts (charge); the shot leaves at its discharge frame.
func _fire_sequence() -> void:
	if not _is_target_valid(target) or projectile_scene == null:
		_start_aiming()
		return
	_set_heavy_state(HeavyState.FIRING)
	_shot_done = false
	if gun_animation_player and gun_animation_player.has_animation(gun_firing_animation):
		gun_animation_player.speed_scale = firing_speed_scale
		gun_animation_player.stop()
		gun_animation_player.play(gun_firing_animation)
	if _charge:
		_charge.emitting = true


func _update_combat(delta: float) -> void:
	if heavy_state != HeavyState.FIRING:
		super._update_combat(delta)
		return
	_update_target()
	if target:
		_aim_at_target(delta)
	var playing := gun_animation_player != null and gun_animation_player.is_playing()
	var played := gun_animation_player.current_animation_position if playing else INF
	if not _shot_done:
		if not _is_target_valid(target):
			_cancel_shot()  # lost while charging: no shot
			return
		if played >= discharge_time:
			_shot_done = true
			_discharge()
	if not playing:
		_start_cooldown()


## The shot at the discharge frame: the vehicle's shot (rail slug, sound, recoil,
## signal) with the railgun's laser flash and muzzle burst.
func _discharge() -> void:
	if _charge:
		_charge.emitting = false
	_fire()
	var muzzle := firing_point.global_position
	if ground_shock:
		HAMMER_SHOCK.strike(get_parent(), muzzle, _shock_size())
		return
	var direction := Vector2.from_angle(gun.global_rotation - PI * 0.5)
	var end := muzzle + direction * firing_range
	var to_target := _target_point(target) - muzzle
	if to_target.dot(direction) > 0.0:
		end = muzzle + direction * minf(to_target.length(), firing_range)
	RailgunEffects.play_laser(get_parent(), muzzle, end, energy_color, laser_width, laser_duration)
	RailgunEffects.play_discharge_burst(get_parent(), muzzle, direction, energy_color)


func _shock_size() -> float:
	return absf(global_scale.x) / SHOCK_BASE_SCALE


func _cancel_shot() -> void:
	if _charge:
		_charge.emitting = false
	_rest_gun_animation()
	if target:
		_start_aiming()
	else:
		_resume_moving()


func _rest_gun_animation() -> void:
	if gun_animation_player == null:
		return
	gun_animation_player.stop()
	gun_animation_player.speed_scale = 1.0
	if gun_animation_player.has_animation(&"RESET"):
		gun_animation_player.play(&"RESET")
		gun_animation_player.advance(0.0)
		gun_animation_player.stop()


## One rail slug (the tank shell: its flight, hit and once-per-impact damage) from the
## muzzle along the barrel, dressed in the railgun's cyan.
func _spawn_projectile() -> Vector2:
	var angle := gun.global_rotation - PI * 0.5 + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var slug := projectile_scene.instantiate() as Node2D
	if "damage" in slug:
		slug.set("damage", damage)
	if "speed" in slug:
		slug.set("speed", projectile_speed)
	if "shooter_group" in slug:
		slug.set("shooter_group", ENEMY_GROUP)
	get_parent().add_child(slug)
	slug.global_position = firing_point.global_position
	slug.global_rotation = angle
	if slug.has_method("set_range_limit"):
		# A little past firing_range so slugs reach the far side of a target's hit box.
		slug.set_range_limit(gun.global_position, firing_range + 40.0)
	if ground_shock:
		HAMMER_SHOCK.follow(get_parent(), slug, _shock_size())
	else:
		RailgunEffects.style_slug(slug, energy_color, slug_tracer_length)
	_active_projectiles.append(slug)
	slug.tree_exiting.connect(_forget_projectile.bind(slug))
	return Vector2.from_angle(angle)


## The whole gun kicks back along its barrel, holds a moment and eases home; the hull
## stays put.
func _apply_recoil() -> void:
	if _recoil_tween:
		_recoil_tween.kill()
	# recoil_distance is in world pixels; the gun lives in the hull's (scaled) space.
	var parent_scale := absf((gun.get_parent() as Node2D).global_scale.y) if gun.get_parent() is Node2D else 1.0
	var back := Vector2.DOWN.rotated(gun.rotation) * recoil_distance / maxf(parent_scale, 0.001)
	gun.position = _gun_rest_pos
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(gun, "position", _gun_rest_pos + back, recoil_duration * 0.2) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_interval(recoil_hold)
	_recoil_tween.tween_property(gun, "position", _gun_rest_pos, recoil_duration * 0.8) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_everything() -> void:
	if _charge:
		_charge.emitting = false
	if gun_animation_player:
		gun_animation_player.stop()
	super._stop_everything()
