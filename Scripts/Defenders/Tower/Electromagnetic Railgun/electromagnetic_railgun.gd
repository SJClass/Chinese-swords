@tool
extends "res://Scripts/Defenders/Tower/MG/mg.gd"
## Electromagnetic railgun (ElectromagneticRailgun.tscn): the MG nest's targeting and
## combat (mg.gd / turret.gd: circular detection, nearest ground target, turning and
## leading the target, one projectile per shot with the MG bullet's flight, hit and
## damage rules, health, destruction), but it fires one heavy shot at a time:
##
##   AnimationPlayer_gun plays "firing" once per shot: the rails charge (cyan energy
##   gathers at the muzzle), the gun discharges, kicks back and recharges. The shot
##   leaves exactly at the discharge frame (discharge_time into the animation, read
##   from the animation's own playback position, so they never drift apart): one
##   projectile (the MG bullet, fast, as a cyan slug with a long tracer) plus a laser
##   flash along the line of fire, a muzzle burst and recoil of Sprite2D_gun. The laser
##   is only light: the projectile alone does the damage, once, on impact.
##   No new shot can start until the animation has finished.
##   A target that is lost while charging cancels the shot (the charge fades out).
##
## The hull (Sprite2D_base with its own idle animation, and the Sprite2D_base_Lower
## layers under it) never moves; Sprite2D_gun turns to aim and recoils. The parts are
## found by name wherever they sit in the scene, so the layout can be rearranged.

@export_group("Railgun")
## Time into the "firing" animation (at speed 1) of the discharge frame (frame 22).
@export_range(0.0, 10.0, 0.05, "suffix:s") var discharge_time := 2.2
## Playback speed of the firing cycle (charge + shot + recharge); higher = faster shots.
@export_range(0.25, 5.0, 0.05) var firing_speed_scale := 1.5
@export var firing_animation: StringName = &"firing"
## Colours of the charge, laser and slug.
@export var energy_color := Color(0.35, 0.9, 1.0)
## Laser flash width and how long it lasts.
@export_range(1.0, 60.0, 0.5, "suffix:px") var laser_width := 9.0
@export_range(0.02, 1.0, 0.01, "suffix:s") var laser_duration := 0.18
## Length of the slug's tracer (px).
@export_range(4.0, 300.0, 1.0, "suffix:px") var slug_tracer_length := 90.0

var gun_animation_player: AnimationPlayer
var _cycle_active := false
var _shot_done := false
var _charge: CPUParticles2D


func _bind_nodes() -> void:
	base = find_child("Sprite2D_base", true, false) as Sprite2D
	gun = find_child("Sprite2D_gun", true, false) as Sprite2D
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D
	gun_animation_player = get_node_or_null("AnimationPlayer_gun") as AnimationPlayer
	if firing_point == null:
		firing_point = gun.get_node_or_null("FiringPoint") as Marker2D
	if health_bar == null:
		health_bar = get_node_or_null("ProgressBar") as ProgressBar


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	_charge = _make_charge_effect()
	_rest_gun_animation()


# --- One shot per firing cycle -----------------------------------------------------

## Starts a firing cycle when a target is in sight; the shot itself leaves at the
## animation's discharge point. The next cycle can only start once this one is over.
func _update_firing(_delta: float) -> void:
	if not _cycle_active:
		if _can_fire():
			_start_cycle()
		return
	var played := gun_animation_player.current_animation_position if gun_animation_player.is_playing() else INF
	if not _shot_done and played >= discharge_time:
		_shot_done = true
		if _is_valid_target(target):
			_discharge()
		else:
			_cancel_cycle()
			return
	elif not _shot_done and not _is_valid_target(target):
		_cancel_cycle()  # lost while charging: no shot
		return
	if not gun_animation_player.is_playing():
		_end_cycle()


func _start_cycle() -> void:
	_cycle_active = true
	_shot_done = false
	if not _is_firing:
		_start_firing()
	gun_animation_player.speed_scale = firing_speed_scale
	gun_animation_player.stop()
	gun_animation_player.play(firing_animation)
	if _charge:
		_charge.emitting = true


## The shot: the MG's one-projectile shot (bullet, sound, recoil, signal) at the
## discharge frame, with the railgun's laser flash and muzzle burst.
func _discharge() -> void:
	if _charge:
		_charge.emitting = false
	_fire()
	var muzzle := _muzzle_position()
	var direction := Vector2.from_angle(_shot_angle())
	var end := muzzle + direction * get_effective_range()
	if _target_aim_node and is_instance_valid(_target_aim_node):
		var to_target := _target_aim_node.global_position - muzzle
		if to_target.dot(direction) > 0.0:
			end = muzzle + direction * minf(to_target.length(), get_effective_range())
	_play_laser(muzzle, end)
	_play_discharge_burst(muzzle, direction)


func _cancel_cycle() -> void:
	if _charge:
		_charge.emitting = false
	_rest_gun_animation()
	_end_cycle()


func _end_cycle() -> void:
	_cycle_active = false
	_shot_done = false
	if _is_firing:
		_stop_firing()


## The gun's firing animation is driven by the cycle, not restarted per shot.
func _play_fire_animation() -> void:
	pass


## Its muzzle flash is the discharge burst; the turret's flash sprite/light are optional
## here (none in the scene: nothing to animate).
func _play_muzzle_flash() -> void:
	if muzzle_flash or muzzle_light:
		super._play_muzzle_flash()


func _stop_firing() -> void:
	super._stop_firing()
	if _charge:
		_charge.emitting = false


func _stop_all_activity() -> void:
	_cycle_active = false
	_rest_gun_animation()
	super._stop_all_activity()


func _rest_gun_animation() -> void:
	if gun_animation_player:
		gun_animation_player.stop()
		gun_animation_player.speed_scale = 1.0
		if gun_animation_player.has_animation(&"RESET"):
			gun_animation_player.play(&"RESET")
			gun_animation_player.advance(0.0)
			gun_animation_player.stop()


# --- The slug ----------------------------------------------------------------------

## The MG's projectile, dressed as a railgun slug: brighter, cyan, long tracer.
func _spawn_projectile() -> Vector2:
	var direction := super._spawn_projectile()
	if not _active_projectiles.is_empty():
		RailgunEffects.style_slug(_active_projectiles.back(), energy_color, slug_tracer_length)
	return direction


# --- Effects (shared with the other rail weapons: RailgunEffects) --------------------

func _make_charge_effect() -> CPUParticles2D:
	return RailgunEffects.make_charge_effect(firing_point, energy_color)


func _play_laser(from: Vector2, to: Vector2) -> void:
	RailgunEffects.play_laser(_effects_container(), from, to, energy_color, laser_width, laser_duration)


func _play_discharge_burst(at: Vector2, direction: Vector2) -> void:
	RailgunEffects.play_discharge_burst(_effects_container(), at, direction, energy_color)


func _effects_container() -> Node:
	return projectile_container if projectile_container else get_parent()


## The MG's charred wreck, plus a blast (the railgun has no blast particles of its own).
func _play_destruction_effect() -> float:
	if get_parent():
		BallisticEffects.play_explosion(get_parent(), global_position, 60.0, 2.0)
	var duration := super._play_destruction_effect()
	# The lower hull layers are charred with the rest of the hull.
	for part in _lower_hull():
		part.modulate = Color.WHITE
		create_tween().tween_property(part, "modulate", destroyed_tint, 0.25)
	return duration


## The base's hit flash on the whole hull (the lower layers too).
func _play_hit_flash() -> void:
	super._play_hit_flash()
	for part in _lower_hull():
		part.modulate = hit_flash_color
		_hit_tween.tween_property(part, "modulate", Color.WHITE, hit_flash_duration)


## Hull layers other than Sprite2D_base and the gun (e.g. Sprite2D_base_Lower): the
## top-level ones, their children follow their tint.
func _lower_hull() -> Array[CanvasItem]:
	var parts: Array[CanvasItem] = []
	for child in get_children():
		if child is Sprite2D and child != base and child != gun and String(child.name).begins_with("Sprite2D_base"):
			parts.append(child)
	return parts
