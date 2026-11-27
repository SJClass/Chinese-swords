@tool
extends "res://Scripts/Defenders/Tower/Rocket Launcher/rocket_launcher.gd"
## Artillery gun (ArtilleryGunSystem.tscn): the rocket launcher's targeting window
## (minimum..maximum firing range), damage, health, health bar and destruction, as a
## howitzer that:
##   - only engages the heavy vehicles listed in target_scenes (by scene file);
##   - only turns max_traverse_degrees either side of its resting direction, never
##     aims or fires outside that arc (so never backwards);
##   - fires to the beat of AnimationPlayer_base's "firing" animation: while it has a
##     target the animation loops, and a shell leaves the barrel on fire_frame (the
##     frame with the muzzle flash), so the shot interval is the animation's length;
##     once started, a cycle plays to its end (recoil and smoke included);
##   - lobs ArtilleryShell projectiles that draw their trajectory as they fly, aimed at
##     where the target is when it fires (no leading): a moving target dodges, a
##     stopped or slow one is hit;
##   - target_priority_tiers: heavy guns and missile launchers before other vehicles.

const DEFAULT_SHELL := preload("res://scenes/Defenders/Tower/ArtilleryGunSystem/artillery_shell.tscn")

@export_category("Artillery")
## Enemy scenes (file names) this gun fires at; every other enemy is ignored.
@export var target_scenes: PackedStringArray = [
	"TankInfantryFightingVehicle.tscn",
	"ParaTank.tscn",
	"TankHeavyVehicle.tscn",
	"FlameTank.tscn",
	"HowitzerGunTanker.tscn",
	"WheeledHowitzer.tscn",
	"RocketLaunchTruck.tscn",
	"RailBotGun.tscn",
	"RailBotHeavyGun.tscn",
	"BallisticMissiles.tscn",
	"ArmoredPersonnelCarrier.tscn",
]
## How far the gun may turn either way from its resting direction.
@export_range(0.0, 180.0, 1.0, "suffix:°") var max_traverse_degrees := 60.0
## Plays "firing" (one shot per loop).
@export var firing_animation_player: AnimationPlayer
@export var firing_animation: StringName = &"firing"
## Gun sprite-sheet frame with the muzzle flash: the shell leaves then.
@export_range(0, 39) var fire_frame := 8
## Barrel tip (child of the gun sprite).
@export var muzzle: Marker2D

var _cycle_running := false
var _last_frame := -1


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_gun
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


## No mounted rockets to reload: only the launcher's cooldown timer is used (unused
## here too: the animation sets the pace).
## Heavy guns and missile launchers first, then the other vehicles. No leading: a shell
## lands where the target was when it fired, so it only hits a target that has
## stopped or is moving slowly.
func _init() -> void:
	target_priority_tiers = [
		PackedStringArray(["TankHeavyVehicle.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn",
			"BallisticMissiles.tscn"]),
		PackedStringArray(["ParaTank.tscn", "FlameTank.tscn", "RocketLaunchTruck.tscn", "RailBotGun.tscn",
			"RailBotHeavyGun.tscn", "ArmoredPersonnelCarrier.tscn", "TankInfantryFightingVehicle.tscn"]),
	]
	lead_target = false


func _initialize_launcher() -> void:
	_cooldown_timer = Timer.new()
	_cooldown_timer.one_shot = true
	add_child(_cooldown_timer)
	if rocket_scene == DEFAULT_ROCKET:
		rocket_scene = DEFAULT_SHELL
	if shockwave:
		shockwave.hide()
	if fire_particles:
		fire_particles.emitting = false


# --- Targeting --------------------------------------------------------------

## The rocket launcher's checks, plus: one of target_scenes, and inside the arc.
func _is_valid_target(body: Variant) -> bool:
	if not super(body):
		return false
	if not String(body.scene_file_path).get_file() in target_scenes:
		return false
	return _within_traverse(_desired_launcher_rotation_for(body))


func _within_traverse(local_rotation: float) -> bool:
	return absf(angle_difference(_gun_rest_rotation, local_rotation)) <= deg_to_rad(max_traverse_degrees) + 0.001


## The gun rotation (local) that points straight at `body` (no lead).
func _desired_launcher_rotation_for(body: Node2D) -> float:
	var point := _find_aim_node(body).global_position
	return (point - gun.global_position).angle() - global_rotation - deg_to_rad(barrel_direction_degrees)


## Never turns past the arc: the aim is held at its edge instead.
func _aim_at_target(delta: float) -> void:
	super(delta)
	var limit := deg_to_rad(max_traverse_degrees)
	var offset := clampf(angle_difference(_gun_rest_rotation, _aim_rotation), -limit, limit)
	_aim_rotation = _gun_rest_rotation + offset


# --- Firing (paced by the animation) --------------------------------------------

func _can_fire() -> bool:
	return enabled and is_alive() and target != null and _is_valid_target(target) \
		and rocket_scene != null and _is_aimed()


func _update_firing(_delta: float) -> void:
	var sheet := gun as Sprite2D
	if not _cycle_running:
		if not _can_fire():
			if _is_firing:
				_stop_firing()
			return
		_start_cycle()
	var frame := sheet.frame
	if frame == _last_frame:
		return
	var wrapped := frame < _last_frame
	_last_frame = frame
	if frame == fire_frame and target != null and _is_valid_target(target):
		_fire_shell()
	# A cycle always plays to its end; the next one starts only with a target to hit.
	if wrapped and not _can_fire():
		_end_cycle()


func _start_cycle() -> void:
	if not _is_firing:
		_start_firing()
	_cycle_running = true
	_last_frame = -1
	if firing_animation_player:
		firing_animation_player.play(firing_animation)


func _end_cycle() -> void:
	_cycle_running = false
	_last_frame = -1
	if firing_animation_player:
		firing_animation_player.stop()
		if firing_animation_player.has_animation(&"RESET"):
			firing_animation_player.play(&"RESET")
	_stop_firing()


func _fire_shell() -> void:
	var from := muzzle.global_position if muzzle else gun.global_position
	var to := _predicted_target_position(from)
	var shell := _create_fired_rocket(0)
	if "speed" in shell:
		shell.set("speed", rocket_speed)
	if "damage" in shell:
		shell.set("damage", rocket_damage)
	if "shooter_group" in shell:
		shell.set("shooter_group", DEFENDER_GROUP)
	if shell.has_method("lob"):
		shell.lob(from, to, target)
	_play_fire_sound()
	fired.emit(from, (to - from).normalized())


# --- Destruction -----------------------------------------------------------------

func _stop_all_activity() -> void:
	super()
	_cycle_running = false
	if firing_animation_player:
		firing_animation_player.stop()


## The launcher's big explosion, without its mounted rockets.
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
