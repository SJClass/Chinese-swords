@tool
extends "res://Scripts/Defenders/Tower/Rocket Launcher/rocket_launcher.gd"
## Rocket Launcher Mk II: upgraded RocketLauncher. Placement, detection, the
## minimum..maximum firing window, target choice and leading, aiming/turning of
## Sprite2D_Launcher, health, ProgressBar, enemy-only damage, destruction effects and
## sounds are rocket_launcher.gd's (unchanged). Only the firing is different: it works
## like RocketLaunchTruck (rocket_launch_truck.gd), as a SALVO.
##
##   READY      all 12 tubes loaded (launcher frame 0). Fires once a valid target is
##              inside the firing window and the launcher points at it.
##   FIRING     one rocket every launch_interval from Sprite2D_Launcher/Tubes/Tube_01..12
##              in order (the first at once); launcher frame = rockets fired (1..12).
##              Each rocket (rocket.gd, rocket_mk2.png at salvo_rocket_sprite_scale) is
##              aimed at the target (led like RocketLauncher's) with spread_degrees_salvo
##              of random spread, trails smoke, damages what it hits once
##              (salvo_rocket_damage) plus a splash (salvo_blast_radius /
##              salvo_blast_damage), and explodes on its own; a small flash + puff at the
##              tube, a small barrel kick (recoil_amount) per rocket. A target that dies
##              or leaves mid-salvo doesn't stop it: the rest go along the last aim.
##   RELOADING  the frame steps back 12 -> 0 over reload_time (tubes refill in reverse);
##              only at frame 0 can it fire again.
##
## Rockets are the RocketLauncher's (rocket.tscn: collision mask 1 = enemy bodies,
## shooter_group "defender", target_group "player"), so they hit enemies only, never
## defenders (the splash skips the shooter's group too).
##
## rocket_launcher.gd's two mounted rockets (rocket_one / rocket_two), their reload
## timers and firing_cooldown are not used here: _initialize_launcher, _can_fire,
## _update_firing, _fire and _play_massive_explosion are overridden so nothing touches
## them, and their Inspector entries are hidden.

enum SalvoState { READY, FIRING, RELOADING }

signal salvo_started(target: Node2D)
signal salvo_finished

## Rockets on the launcher sheet (frame 0 = all loaded ... 12 = all empty).
const SHEET_ROCKETS := 12

@export_category("Salvo")
@export_range(1, 12, 1) var rockets_per_salvo := 12
## Time between two launches in the salvo.
@export_range(0.02, 1.0, 0.01, "suffix:s") var launch_interval := 0.12
## Random spread either side of the aim, per rocket.
@export_range(0.0, 30.0, 0.5, "suffix:°") var spread_degrees_salvo := 5.0
## Damage to what a rocket hits (once).
@export_range(0.0, 1000.0, 0.5) var salvo_rocket_damage := 20.0
## Splash: salvo_blast_damage to every other enemy within salvo_blast_radius.
@export_range(0.0, 500.0, 1.0, "suffix:px") var salvo_blast_radius := 30.0
@export_range(0.0, 1000.0, 0.5) var salvo_blast_damage := 6.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var salvo_rocket_speed := 420.0
## Rockets land a little before or past the target (so a salvo scatters around it):
## up to this much short / long.
@export_range(0.0, 200.0, 1.0, "suffix:px") var salvo_scatter_short := 20.0
@export_range(0.0, 200.0, 1.0, "suffix:px") var salvo_scatter_long := 40.0
## Time the launcher takes to refill all its tubes after a salvo.
@export_range(0.5, 30.0, 0.1, "suffix:s") var reload_time := 4.0
@export var salvo_rocket_texture: Texture2D = preload("res://assets/Defenders/Tower/Rocket Launcher Mk II/rocket_mk2.png")
@export var salvo_rocket_sprite_scale := Vector2(0.12, 0.12)
## Launch sound every Nth rocket and explosion sound every Mth (not 12 at once).
@export_range(1, 12, 1) var launch_sound_every := 3
@export_range(1, 12, 1) var explosion_sound_every := 4

var salvo_state := SalvoState.READY
var _tubes: Array[Marker2D] = []
var _rockets_fired := 0
var _salvo_time := 0.0
var _reload_elapsed := 0.0
var _aim_direction := Vector2.UP
var _explosion_sound: SoundEffect


## rocket_launcher.gd's two-rocket settings don't apply to the salvo.
func _validate_property(property: Dictionary) -> void:
	if property.name in [&"rocket_one", &"rocket_two", &"rocket_reload_time", &"firing_cooldown", &"rocket_damage", &"rocket_flight_texture"]:
		property.usage = PROPERTY_USAGE_NONE


# --- Setup ---------------------------------------------------------------------------

## Replaces RocketLauncher's: no mounted rockets or per-rocket reload timers; the tubes
## come from the scene.
## ArmoredPersonnelCarrier, RocketLaunchTruck, FlameTank first; then the other heavy
## units; infantry and light vehicles last.
func _init() -> void:
	target_priority_tiers = [
		PackedStringArray(["ArmoredPersonnelCarrier.tscn", "RocketLaunchTruck.tscn", "FlameTank.tscn"]),
		PackedStringArray(["BallisticMissiles.tscn", "RailBotGun.tscn", "RailBotHeavyGun.tscn",
			"TankHeavyVehicle.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn"]),
		LIGHT_TARGETS,
	]


func _initialize_launcher() -> void:
	_build_tubes()
	# Lead targets for the salvo rockets' speed (rocket_launcher.gd leads with rocket_speed).
	rocket_speed = salvo_rocket_speed
	_explosion_sound = _read_rocket_explosion_sound()
	_set_launcher_frame(0)
	salvo_state = SalvoState.READY
	if shockwave:
		shockwave.hide()
	if fire_particles:
		fire_particles.emitting = false
	if launch_smoke:
		launch_smoke.emitting = false


## The Tube_xx markers under Sprite2D_Launcher/Tubes, in firing order (by name).
func _build_tubes() -> void:
	_tubes.clear()
	var holder := gun.get_node_or_null("Tubes")
	if holder:
		for child in holder.get_children():
			if child is Marker2D:
				_tubes.append(child)
	_tubes.sort_custom(func(a: Marker2D, b: Marker2D) -> bool: return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	if _tubes.is_empty():
		push_warning("%s: no Sprite2D_Launcher/Tubes/Tube_xx markers; rockets leave from the launcher centre." % name)


func _read_rocket_explosion_sound() -> SoundEffect:
	if rocket_scene == null:
		return null
	var probe := rocket_scene.instantiate()
	var sound: SoundEffect = probe.get("explosion_sound_effect")
	probe.free()
	return sound


# --- Firing --------------------------------------------------------------------------

func _update_firing(delta: float) -> void:
	match salvo_state:
		SalvoState.READY:
			if _can_fire():
				_start_salvo()
		SalvoState.FIRING:
			_update_salvo(delta)
		SalvoState.RELOADING:
			_update_reload(delta)


## Ready (frame 0, all tubes loaded), a valid target in the firing window, aimed.
func _can_fire() -> bool:
	return enabled \
		and is_alive() \
		and salvo_state == SalvoState.READY \
		and target != null \
		and _is_valid_target(target) \
		and rocket_scene != null \
		and _is_aimed()


## The turret's firing entry point: starts a salvo when one can start.
func _fire() -> void:
	if _can_fire():
		_start_salvo()


func _start_salvo() -> void:
	salvo_state = SalvoState.FIRING
	_rockets_fired = 0
	_salvo_time = 0.0
	_aim_direction = Vector2.from_angle(_shot_angle())
	if not _is_firing:
		_start_firing()
	salvo_started.emit(target)
	_update_salvo(0.0)


## Launches the rockets due by now: the first at once, then one every launch_interval.
func _update_salvo(delta: float) -> void:
	_salvo_time += delta
	var count := clampi(rockets_per_salvo, 1, SHEET_ROCKETS)
	while _rockets_fired < count and _salvo_time >= launch_interval * _rockets_fired:
		_fire_salvo_rocket(_rockets_fired)
		_rockets_fired += 1
	if _rockets_fired >= count:
		_finish_salvo()


## One rocket from the next tube, at the target (led) or along the last aim once the
## target is gone, with a little random spread.
func _fire_salvo_rocket(index: int) -> void:
	var tube: Marker2D = _tubes[index % _tubes.size()] if not _tubes.is_empty() else null
	var from: Vector2 = tube.global_position if tube else gun.global_position
	var reach := maximum_firing_range
	if target and is_instance_valid(target) and _is_valid_target(target):
		var to_target := _predicted_target_position(from) - from
		if to_target.length() > 1.0:
			_aim_direction = to_target.normalized()
		reach = to_target.length()
	var direction := _aim_direction.rotated(deg_to_rad(randf_range(-spread_degrees_salvo, spread_degrees_salvo)))
	var rocket := rocket_scene.instantiate() as Node2D
	if "speed" in rocket:
		rocket.set("speed", salvo_rocket_speed * randf_range(0.92, 1.08))
	if "damage" in rocket:
		rocket.set("damage", salvo_rocket_damage)
	if "shooter_group" in rocket:
		rocket.set("shooter_group", DEFENDER_GROUP)
	if "target_group" in rocket:
		rocket.set("target_group", ENEMY_GROUP)
	if "blast_radius" in rocket:
		rocket.set("blast_radius", salvo_blast_radius)
	if "blast_damage" in rocket:
		rocket.set("blast_damage", salvo_blast_damage)
	if "trail_enabled" in rocket:
		rocket.set("trail_enabled", rocket_trail_enabled)
	# Only every Nth rocket is heard (bang and whoosh), not all twelve at once.
	if index % explosion_sound_every != 0:
		rocket.set("explosion_sound_effect", null)
		rocket.set("flight_sound_effect", null)
	elif "explosion_sound_effect" in rocket:
		rocket.set("explosion_sound_effect", _explosion_sound)
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(rocket)
	_track_projectile(rocket)
	var max_range := minf(reach + randf_range(-salvo_scatter_short, salvo_scatter_long), maximum_firing_range + rocket_range_margin)
	rocket.launch_with_texture(salvo_rocket_texture, salvo_rocket_sprite_scale, from, direction, maxf(max_range, 40.0), null)
	_set_launcher_frame(index + 1)
	_play_launch_flash(from, direction)
	if index % launch_sound_every == 0:
		_play_fire_sound()
	_apply_recoil()
	fired.emit(from, direction)


## A small flash and puff at the tube (as RocketLaunchTruck's).
func _play_launch_flash(at: Vector2, direction: Vector2) -> void:
	var container := projectile_container if projectile_container else get_parent()
	var puff := BallisticEffects.particles(container, {
		"amount": 8, "lifetime": 0.5, "one_shot": true, "explosiveness": 0.9,
		"direction": -direction, "spread": 50.0,
		"initial_velocity_min": 20.0, "initial_velocity_max": 60.0,
		"damping_min": 40.0, "damping_max": 80.0,
		"scale_amount_min": 0.18, "scale_amount_max": 0.32,
		"color_ramp": BallisticEffects.ramp([0.0, 0.25, 1.0], [Color(1, 0.85, 0.45, 0.95), Color(0.75, 0.72, 0.68, 0.6), Color(0.6, 0.6, 0.6, 0)]),
	})
	puff.z_index = 36
	puff.global_position = at
	puff.emitting = true
	var tween := puff.create_tween()
	tween.tween_interval(0.6)
	tween.tween_callback(puff.queue_free)


## All rockets are out: reload (frame 12 -> 0 over reload_time).
func _finish_salvo() -> void:
	salvo_state = SalvoState.RELOADING
	_reload_elapsed = 0.0
	if _is_firing:
		_stop_firing()
	salvo_finished.emit()


func _update_reload(delta: float) -> void:
	_reload_elapsed += delta
	var loaded := clampf(_reload_elapsed / maxf(reload_time, 0.01), 0.0, 1.0)
	_set_launcher_frame(ceili(SHEET_ROCKETS * (1.0 - loaded)))
	if loaded >= 1.0:
		_set_launcher_frame(0)
		salvo_state = SalvoState.READY


func _set_launcher_frame(rockets_fired: int) -> void:
	var sprite := gun as Sprite2D
	if sprite and sprite.hframes > 1:
		sprite.frame = clampi(rockets_fired, 0, sprite.hframes - 1)


# --- Shutdown and destruction --------------------------------------------------------

func _stop_launcher_systems() -> void:
	super()
	if salvo_state == SalvoState.FIRING:
		# Destroyed mid-salvo: the remaining rockets never leave.
		salvo_state = SalvoState.READY
		_rockets_fired = 0


## RocketLauncher's fire, shockwave and stronger flash; there are no mounted rocket
## sprites to hide (the pods are part of the launcher sheet).
func _play_massive_explosion() -> float:
	var duration := 0.0
	if fire_particles:
		fire_particles.restart()
		duration = fire_particles.lifetime
	if shockwave:
		shockwave.show()
		shockwave.scale = Vector2.ONE * 0.2
		shockwave.modulate.a = 0.9
		var ring := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		ring.tween_property(shockwave, "scale", Vector2.ONE * 3.0, 0.5)
		ring.tween_property(shockwave, "modulate:a", 0.0, 0.5)
		duration = maxf(duration, 0.5)
	return duration
