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
	var slug: Node = _active_projectiles.back() if not _active_projectiles.is_empty() else null
	var tracer := slug.get_node_or_null("Tracer") as Line2D if slug else null
	if tracer:
		tracer.points = PackedVector2Array([Vector2.ZERO, Vector2(-slug_tracer_length, 0.0)])
		tracer.width = 5.0
		tracer.gradient = BallisticEffects.ramp([0.0, 0.25, 1.0], [Color.WHITE, energy_color, Color(energy_color, 0.0)])
	return direction


# --- Effects -----------------------------------------------------------------------

## Energy gathering at the muzzle while the rails charge.
func _make_charge_effect() -> CPUParticles2D:
	if firing_point == null:
		return null
	var charge := BallisticEffects.particles(firing_point, {
		"amount": 26, "lifetime": 0.45, "local_coords": true,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE, "emission_sphere_radius": 70.0,
		"spread": 180.0, "initial_velocity_min": 0.0, "initial_velocity_max": 10.0,
		"radial_accel_min": -320.0, "radial_accel_max": -220.0,
		"scale_amount_min": 0.12, "scale_amount_max": 0.3,
		"color_ramp": BallisticEffects.ramp([0.0, 0.3, 1.0], [Color(energy_color, 0.0), Color(energy_color, 0.9), Color(1, 1, 1, 0.0)]),
	})
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	charge.material = additive
	return charge


## The laser flash along the line of fire: a wide glow and a white-hot core, gone in
## laser_duration. Light only, no damage.
func _play_laser(from: Vector2, to: Vector2) -> void:
	var holder := Node2D.new()
	holder.z_index = 40
	var container: Node = projectile_container if projectile_container else get_parent()
	container.add_child(holder)
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var beams: Array[Line2D] = []
	# Line2D points are in the holder's own space (the battlefield may be offset/scaled).
	var local_from := holder.to_local(from)
	var local_to := holder.to_local(to)
	for layer in [[laser_width * 2.4, Color(energy_color, 0.45)], [laser_width, Color(energy_color, 0.95)], [laser_width * 0.35, Color.WHITE]]:
		var beam := Line2D.new()
		beam.points = PackedVector2Array([local_from, local_to])
		beam.width = layer[0]
		beam.default_color = layer[1]
		beam.begin_cap_mode = Line2D.LINE_CAP_ROUND
		beam.end_cap_mode = Line2D.LINE_CAP_ROUND
		beam.material = additive
		holder.add_child(beam)
		beams.append(beam)
	var fade := holder.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for beam in beams:
		fade.tween_property(beam, "width", beam.width * 0.15, laser_duration)
	fade.tween_property(holder, "modulate:a", 0.0, laser_duration)
	fade.chain().tween_callback(holder.queue_free)


## Muzzle burst at the discharge: a cyan-white flash, sparks thrown forward and an
## electric crackle around the muzzle.
func _play_discharge_burst(at: Vector2, direction: Vector2) -> void:
	var container: Node = projectile_container if projectile_container else get_parent()
	var holder := Node2D.new()
	holder.z_index = 41
	container.add_child(holder)
	holder.global_position = at
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var sparks := BallisticEffects.particles(holder, {
		"amount": 22, "lifetime": 0.35, "one_shot": true, "explosiveness": 1.0,
		"direction": direction, "spread": 28.0,
		"initial_velocity_min": 160.0, "initial_velocity_max": 420.0,
		"damping_min": 300.0, "damping_max": 600.0,
		"scale_amount_min": 0.06, "scale_amount_max": 0.16,
		"color_ramp": BallisticEffects.ramp([0.0, 0.5, 1.0], [Color.WHITE, energy_color, Color(energy_color, 0.0)]),
	})
	var crackle := BallisticEffects.particles(holder, {
		"amount": 14, "lifetime": 0.25, "one_shot": true, "explosiveness": 0.9,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 10.0,
		"spread": 180.0, "initial_velocity_min": 40.0, "initial_velocity_max": 120.0,
		"scale_amount_min": 0.15, "scale_amount_max": 0.35,
		"color_ramp": BallisticEffects.ramp([0.0, 1.0], [Color(energy_color, 0.9), Color(energy_color, 0.0)]),
	})
	for emitter in [sparks, crackle]:
		emitter.material = additive
		emitter.emitting = true
	var glow := Sprite2D.new()
	glow.texture = BallisticEffects.soft_texture()
	glow.material = additive
	glow.modulate = Color(energy_color.lightened(0.5), 1.0)
	glow.scale = Vector2.ONE * 0.5
	holder.add_child(glow)
	var light := PointLight2D.new()
	light.texture = BallisticEffects.soft_texture()
	light.texture_scale = 3.0
	light.color = energy_color
	light.energy = 1.6
	holder.add_child(light)
	var tween := holder.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(glow, "scale", Vector2.ONE * 1.3, 0.16)
	tween.tween_property(glow, "modulate:a", 0.0, 0.2)
	tween.tween_property(light, "energy", 0.0, 0.3)
	tween.chain().tween_interval(0.3)
	tween.chain().tween_callback(holder.queue_free)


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
