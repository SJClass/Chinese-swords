@tool
extends "res://Scripts/Defenders/Tower/AntiAirCraftGun/anti_air_craft_gun.gd"
## Anti-aircraft missile launcher: a ground defender (WarGround) that fires a pair of
## guided missiles at aircraft in WarSky.
##
## Reused from AntiAirCraftGun (anti_air_craft_gun.gd -> mg.gd -> turret.gd):
## air-only detection (DetectionArea on the air layer, hurtboxes mapped to their
## aircraft, target_domains = Air), closest-target choice, detection_range /
## attack_range / aiming_speed, smooth turning of the gun node (here
## Sprite2D_LaunchPad, which faces up), aiming ahead of a moving aircraft, health,
## ProgressBar and destruction. The missiles are the guided missiles of
## HelicopterMissileLauncher (Missile.tscn / missile.gd) in a defender variant
## (AAMissile.tscn: hits the air layer, counts as defender fire).
##
## Cycle (animations change only with the state):
##   IDLE       no aircraft                 base LauncherActive
##   AIMING     launch pad turns to it      until aimed within aim_radius and the
##                                          aircraft is inside attack_range
##   LAUNCHING  missile_launch_delay        launch pad LaunchMissile
##   (fire)     Sprite2D_missile_1 and _2 launch together, each a missile of its own
##   RELOADING  missile_reload_time         loaded missiles hidden, then re-armed
## A target that dies, leaves range or becomes invalid is dropped by the turret and
## the next aircraft is picked; a launch that loses its aim waits (no missile wasted).

enum LaunchState { IDLE, AIMING, LAUNCHING, RELOADING }

signal launch_state_changed(state: LaunchState)
signal missile_fired(missile: Node2D, launch_point: int, target: Node2D)

const AA_MISSILE_SCENE := preload("res://scenes/Defenders/Tower/AntiAirCraftMissile/AAMissile.tscn")
const FLIGHT_TEXTURE := preload("res://assets/Defenders/Tower/AntiAirCraftMissile/scud_missile.png")
const MISSILE_POINT_NAMES := ["Sprite2D_missile_1", "Sprite2D_missile_2"]
const LAUNCH_ANIMATION := &"LaunchMissile"
const ACTIVE_ANIMATION := &"LauncherActive"

@export_category("Launcher")
## The pair is only launched while the launch pad points within this angle of the
## aircraft (the launch pad keeps turning at aiming_speed).
@export_range(0.5, 45.0, 0.5, "suffix:°") var aim_radius := 6.0:
	set(value):
		aim_radius = value
		max_aim_error_degrees = value
## 1: both missiles at the selected aircraft. 2: the second missile goes to another
## aircraft inside attack_range when there is one.
@export_range(1, 2, 1) var max_targets := 1
## Plays the launch pad animations (the scene's AnimationPlayer keeps the base lights).
@export var launch_pad_animation_player: AnimationPlayer

@export_category("Missile")
@export var missile_scene: PackedScene = AA_MISSILE_SCENE
## Speed leaving the launcher.
@export_range(10.0, 2000.0, 5.0, "suffix:px/s") var missile_speed := 120.0
@export_range(0.0, 4000.0, 10.0, "suffix:px/s²") var missile_acceleration := 500.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var missile_max_speed := 520.0
## How fast a missile turns onto the aircraft (it grows during the flight).
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var missile_turn_speed := 100.0
@export_range(0.0, 2000.0, 1.0) var missile_damage := 60.0
## Time from "aimed" to the pair leaving (the launch pad animation plays meanwhile).
@export_range(0.0, 3.0, 0.05, "suffix:s") var missile_launch_delay := 0.4
## Time after a launch before the next pair can be fired.
@export_range(0.1, 30.0, 0.1, "suffix:s") var missile_reload_time := 4.0
## Each missile leaves this far off the launch pad's direction (missile 1 to the left,
## missile 2 to the right); guidance then curves both in onto the aircraft.
@export_range(0.0, 30.0, 0.5, "suffix:°") var missile_launch_spread := 15.0
## A missile self-destructs after flying this far or this long.
@export_range(50.0, 5000.0, 10.0, "suffix:px") var missile_max_distance := 950.0
@export_range(0.5, 15.0, 0.1, "suffix:s") var missile_lifetime := 3.5

var launch_state := LaunchState.IDLE

var _missile_points: Array[Sprite2D] = []
var _launch_timer := 0.0


func _init() -> void:
	super()  # the AA gun's setup: Air only, Inspector names -> turret properties
	detection_range = 480.0
	attack_range = 440.0
	aiming_speed = 140.0
	max_aim_error_degrees = aim_radius
	# SkyLevel_2 first, then SkyLevel_3.
	target_layers = ["SkyLevel_2", "SkyLevel_3"]
	prioritize_target_layers = true


## Gun settings of the AA gun this script builds on that a missile launcher doesn't
## use are hidden, as are MG's properties driven by the names above.
func _validate_property(property: Dictionary) -> void:
	super(property)
	if property.name in [&"max_aim_error_degrees", &"damage", &"bullet_speed", &"recoil_duration", &"recoil_delay",
			&"barrel_recoil_distance", &"fire_rate", &"bullet_scene", &"spread_degrees"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_LaunchPad
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


## The loaded missiles on the launch pad, in launch order.
func _missile_point_names() -> Array:
	return MISSILE_POINT_NAMES


## No recoiling barrels: the launch points are the two loaded missiles.
func _barrel_names() -> Array:
	return []


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	for point_name in _missile_point_names():
		var point := gun.get_node_or_null(point_name) as Sprite2D
		if point == null:
			push_warning("%s: missile point %s is missing." % [name, point_name])
			continue
		_missile_points.append(point)
	# Aim ahead of a moving aircraft by the missiles' top speed.
	_projectile_speed = missile_max_speed


# --- Launch cycle (replaces the gun's bullet firing) ----------------------------------

func _update_firing(delta: float) -> void:
	_launch_timer -= delta
	match launch_state:
		LaunchState.RELOADING:
			if _launch_timer <= 0.0:
				_rearm()
				_set_launch_state(LaunchState.AIMING if target else LaunchState.IDLE)
		LaunchState.LAUNCHING:
			if not _ready_to_launch():
				_set_launch_state(LaunchState.AIMING if target else LaunchState.IDLE)
			elif _launch_timer <= 0.0:
				_fire_salvo()
				_launch_timer = missile_reload_time
				_set_launch_state(LaunchState.RELOADING)
		_:
			if _ready_to_launch():
				_launch_timer = missile_launch_delay
				_set_launch_state(LaunchState.LAUNCHING)
			else:
				_set_launch_state(LaunchState.AIMING if target else LaunchState.IDLE)


## A valid aircraft inside attack_range, launch pad aimed within aim_radius, missiles loaded.
func _ready_to_launch() -> bool:
	return enabled and _is_valid_target(target) and _is_aimed() and not _missile_points.is_empty() \
		and _target_aim_node.global_position.distance_to(gun.global_position) <= attack_range


## Both loaded missiles leave in the same frame, each as its own guided missile.
func _fire_salvo() -> void:
	var targets := _salvo_targets()
	for i in _missile_points.size():
		var point := _missile_points[i]
		var missile: Node2D = missile_scene.instantiate()
		if missile.has_method("configure"):
			missile.configure(missile_damage, missile_speed, missile_acceleration, missile_max_speed, missile_turn_speed, missile_lifetime)
		# Above the aircraft layer while it flies up to them.
		missile.z_as_relative = false
		missile.z_index = 40
		var container := projectile_container if projectile_container else get_parent()
		container.add_child(missile)
		var side := signf(point.position.x) if point.position.x != 0.0 else 1.0
		var direction := Vector2.from_angle(_shot_angle() + side * deg_to_rad(missile_launch_spread))
		missile.launch(point, direction, missile_max_distance, targets[i % targets.size()], FLIGHT_TEXTURE)
		point.hide()
		missile_fired.emit(missile, i, targets[i % targets.size()])
		fired.emit(point.global_position, direction)
	_apply_recoil()
	_play_fire_sound()


## The selected aircraft for every missile, or with max_targets 2 the next closest
## aircraft in attack_range for the second missile.
func _salvo_targets() -> Array[Node2D]:
	var targets: Array[Node2D] = [target]
	if max_targets >= 2:
		var best: Node2D = null
		var best_dist := INF
		for body in _bodies_in_range:
			if body == target or not _is_valid_target(body):
				continue
			var dist := gun.global_position.distance_to(body.global_position)
			if dist <= attack_range and dist < best_dist:
				best_dist = dist
				best = body
		if best:
			targets.append(best)
	return targets


func _rearm() -> void:
	for point in _missile_points:
		if not point.visible:
			point.show()
			point.modulate.a = 0.0
			create_tween().tween_property(point, "modulate:a", 1.0, 0.3)


func _set_launch_state(new_state: LaunchState) -> void:
	if new_state == launch_state:
		return
	launch_state = new_state
	if launch_pad_animation_player:
		if new_state == LaunchState.LAUNCHING and launch_pad_animation_player.has_animation(LAUNCH_ANIMATION):
			launch_pad_animation_player.play(LAUNCH_ANIMATION)
		elif launch_pad_animation_player.current_animation == LAUNCH_ANIMATION:
			launch_pad_animation_player.stop()
			gun.frame = 0
	launch_state_changed.emit(new_state)


## Destroyed: no more launches, animations stop (the turret stops detection and
## targeting, and plays the destruction).
func _stop_all_activity() -> void:
	super()
	_set_launch_state(LaunchState.IDLE)
	var players: Array = [launch_pad_animation_player, get_node_or_null("AnimationPlayer")]
	for player in players:
		if player:
			player.stop()
