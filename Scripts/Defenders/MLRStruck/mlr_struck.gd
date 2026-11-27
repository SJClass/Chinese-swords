@tool
extends "res://Scripts/Defenders/Tower/AntiAirDefenceSystem/anti_air_defence_system.gd"
## MLRS truck (MLRStruck.tscn): a heavy two-tile defender built on the AntiAirDefenceSystem
## (anti_air_defence_system.gd -> AA missile launcher -> AA gun -> MG -> turret). Reused
## unchanged: detection_range / attack_range, target priority (closest first), locking
## several targets at once (max_locked_targets) and firing at them one missile after
## another (missile_launch_interval), smooth turning of the launcher, health,
## ProgressBar, enemy-only damage, destruction (the turret's: charred wreck, blast,
## fade, removal) and the guided missiles' flight and damage.
##
## What is MLRS-specific:
##   Targets   enemy ballistic missiles in flight first (never the BallisticMissiles
##             vehicle itself), then aircraft in SkyLevel_4, then SkyLevel_3
##             (target_layers). Helicopter missiles in flight are never targeted.
##   Set-up    once placed, AnimationPlayer_truck plays InitialSetUp (stabiliser legs
##             out) at setup_speed_scale; nothing is detected, aimed or fired before it
##             has finished.
##   Missiles  12 loaded rockets (Sprite2D_launch/Sprite2D_rocket_1..12), fired one by
##             one in that order: each leaves as an MLRS missile (MLRSMissile.tscn,
##             sam_missile.png, smoke + flame exhaust, a lasting contrail and a curved
##             path: launch spread away from the launcher's line, alternating side,
##             plus the missile's own side-swing) at its locked target. With
##             allow_multiple_missiles_per_target the salvo spreads all loaded rockets
##             over the locked targets.
##   Reload    once all 12 are gone: reload_time, the rockets sliding back into their
##             tubes one by one (rocket_1 first), each fading in; it fires again only
##             when all are loaded.
##   Idle      Sprite2D_launch sweeps slowly left and right (idle_sweep_degrees around
##             its rest angle) while there is nothing to engage.

const MLRS_MISSILE_SCENE := preload("res://scenes/Defenders/Multiple Launch Rocket System truck/MLRSMissile.tscn")
const ROCKET_NAMES := [
	"Sprite2D_rocket_1", "Sprite2D_rocket_2", "Sprite2D_rocket_3", "Sprite2D_rocket_4",
	"Sprite2D_rocket_5", "Sprite2D_rocket_6", "Sprite2D_rocket_7", "Sprite2D_rocket_8",
	"Sprite2D_rocket_9", "Sprite2D_rocket_10", "Sprite2D_rocket_11", "Sprite2D_rocket_12",
]
## Ground enemies' bodies (layer 1) and aircraft hurtboxes (layer 3).
const GROUND_LAYER := 1 << 0
const AIR_LAYER_MASK := 1 << 2
## Enemy ballistic missiles in flight (ballistic_missile_flight.gd). They have no
## hurtbox, so they are found by distance (within detection_range) every frame.
const BALLISTIC_FLIGHT_GROUP := &"ballistic_missile_flight"

@export_category("MLRS")
## Enemy scenes (file names) this launcher attacks; used only while target_layers is empty.
@export var allowed_target_scenes: PackedStringArray = [
	"A10JetBomber.tscn",
	"AirDropFlight.tscn",
	"BallisticMissiles.tscn",
	"HeavyLiftTiltrotor.tscn",
	"JetBomber.tscn",
	"JetFighter.tscn",
	"StealthBomber.tscn",
]
## Plays InitialSetUp once the truck is placed.
@export var truck_animation_player: AnimationPlayer
@export var setup_animation: StringName = &"InitialSetUp"
## Playback speed of the set-up (below 1 = slower).
@export_range(0.1, 2.0, 0.05) var setup_speed_scale := 0.5
## Time to reload all 12 rockets after the last one has left.
@export_range(0.5, 60.0, 0.1, "suffix:s") var reload_time := 6.0
## How far back along its tube a reloading rocket starts (launcher pixels).
@export_range(0.0, 200.0, 1.0, "suffix:px") var reload_slide_distance := 60.0
## Idle: the launcher sweeps this far left and right of its rest angle...
@export_range(0.0, 60.0, 0.5, "suffix:°") var idle_sweep_degrees := 12.0
## ...one sweep (left -> right -> left) every this many seconds...
@export_range(0.5, 30.0, 0.1, "suffix:s") var idle_sweep_period := 5.0
## ...turning no faster than this.
@export_range(1.0, 360.0, 1.0, "suffix:°/s") var idle_sweep_speed := 30.0

var setup_done := false
var _rocket_rest: Array[Vector2] = []
var _reload_tween: Tween
var _sweep_time := 0.0
var _next_side := 1.0


func _init() -> void:
	super()  # the defence system's defaults
	target_domains = TARGET_GROUND | TARGET_AIR
	# Aircraft in SkyLevel_4 first, then SkyLevel_3 (allowed_target_scenes is only
	# used when target_layers is empty).
	target_layers = ["SkyLevel_4", "SkyLevel_3"]
	prioritize_target_layers = true
	missile_scene = MLRS_MISSILE_SCENE
	max_locked_targets = 4
	allow_multiple_missiles_per_target = true
	prioritize_enemy_missiles = false
	missile_launch_interval = 0.3
	detection_range = 640.0
	attack_range = 600.0
	aiming_speed = 120.0
	missile_speed = 140.0
	missile_acceleration = 420.0
	missile_max_speed = 520.0
	missile_turn_speed = 110.0
	missile_damage = 45.0
	missile_launch_spread = 30.0
	missile_max_distance = 1400.0
	missile_lifetime = 5.0
	max_health = 900.0


## The defence system's reload animation, launcher animation and missile-first
## priority don't apply to the MLRS.
func _validate_property(property: Dictionary) -> void:
	super(property)
	if property.name in [&"launcher_animation_player", &"reload_animation_player", &"prioritize_enemy_missiles"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	base = $Sprite2D_base
	gun = $Sprite2D_base/Sprite2D_launch
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D
	if truck_animation_player == null:
		truck_animation_player = get_node_or_null("AnimationPlayer_truck") as AnimationPlayer


func _missile_point_names() -> Array:
	return ROCKET_NAMES


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	# Ground bodies (BallisticMissiles) and aircraft only - not the enemy-missile layer.
	detection_area.collision_mask = GROUND_LAYER | AIR_LAYER_MASK
	for point in _missile_points:
		_rocket_rest.append(point.position)
		point.show()
		point.modulate.a = 1.0
	_start_setup()


# --- Set-up ----------------------------------------------------------------------------

func _start_setup() -> void:
	setup_done = false
	if truck_animation_player == null or not truck_animation_player.has_animation(setup_animation):
		setup_done = true
		return
	truck_animation_player.animation_finished.connect(_on_truck_animation_finished)
	truck_animation_player.speed_scale = setup_speed_scale
	truck_animation_player.play(setup_animation)


func _on_truck_animation_finished(animation: StringName) -> void:
	if animation == setup_animation:
		truck_animation_player.speed_scale = 1.0
		setup_done = true


## Nothing is detected, aimed or fired until the set-up has finished.
func _physics_process(delta: float) -> void:
	if not Engine.is_editor_hint() and not setup_done:
		return
	if not Engine.is_editor_hint():
		_track_ballistic_flights()
	super(delta)


## Adds enemy ballistic missiles in flight within detection_range to the detected
## bodies and drops those that left it.
func _track_ballistic_flights() -> void:
	var center := gun.global_position if gun else global_position
	for flight in get_tree().get_nodes_in_group(BALLISTIC_FLIGHT_GROUP):
		if not flight is Node2D:
			continue
		var inside := (flight as Node2D).global_position.distance_to(center) <= detection_range
		if inside and flight not in _bodies_in_range:
			_bodies_in_range.append(flight)
		elif not inside and flight in _bodies_in_range:
			_on_body_exited(flight)


# --- Targets -----------------------------------------------------------------------------

## Only the listed scenes (never enemy missiles in flight).
func _is_valid_target(body: Variant) -> bool:
	if not is_instance_valid(body) or body.is_in_group(AIR_THREAT_GROUP):
		return false
	# Ballistic missiles in flight (never the launcher vehicle on the ground).
	if body.is_in_group(BALLISTIC_FLIGHT_GROUP):
		return body.has_method("is_alive") and body.is_alive()
	if not super(body):
		return false
	if not target_layers.is_empty():
		return true
	return (body as Node).scene_file_path.get_file() in allowed_target_scenes


## Ballistic missiles in flight come before every aircraft.
func _target_rank(body: Node) -> int:
	if body.is_in_group(BALLISTIC_FLIGHT_GROUP):
		return -1
	return super(body)


# --- Idle sweep --------------------------------------------------------------------------

## Aims at the target like the defence system; with nothing to engage, the launcher
## sweeps slowly left and right around its rest angle.
func _update_aim(delta: float) -> void:
	if target != null or defence_state == DefenceState.LAUNCHING:
		super(delta)
		return
	_sweep_time += delta
	var desired := _gun_rest_rotation + deg_to_rad(idle_sweep_degrees) * sin(_sweep_time * TAU / maxf(idle_sweep_period, 0.1))
	_aim_rotation = rotate_toward(_aim_rotation, desired, deg_to_rad(idle_sweep_speed) * delta)


# --- Firing ------------------------------------------------------------------------------

## One rocket at its planned target (or another live locked one): an MLRS missile on a
## curved path, the tube emptied.
func _launch_slot(index: int, planned: Variant) -> void:
	var aim_at: Node2D = planned if _is_valid_target(planned) else null
	if aim_at == null and allow_multiple_missiles_per_target:
		for node in locked_targets:
			if _is_valid_target(node):
				aim_at = node
				break
	if aim_at == null or missile_scene == null:
		return
	var point := _missile_points[index]
	var missile: Node2D = missile_scene.instantiate()
	if missile.has_method("configure"):
		missile.configure(missile_damage, missile_speed, missile_acceleration, missile_max_speed, missile_turn_speed, missile_lifetime)
	# Alternate sides, so the salvo fans out left and right and curves back in.
	var side := _next_side
	_next_side = -_next_side
	if "curve_side" in missile:
		missile.set("curve_side", side)
	missile.z_as_relative = false
	missile.z_index = 40
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(missile)
	var spread := deg_to_rad(missile_launch_spread) * side * randf_range(0.6, 1.0)
	var direction := Vector2.from_angle(_shot_angle() + spread)
	missile.launch(point, direction, missile_max_distance, aim_at, SAM_FLIGHT_TEXTURE)
	point.hide()
	_loaded[index] = false
	_in_flight.append([missile, aim_at])
	_apply_recoil()
	_play_fire_sound()
	interceptor_fired.emit(missile, index, aim_at)
	fired.emit(point.global_position, direction)


# --- Reload: the rockets slide back in one by one ---------------------------------------

func get_reload_time() -> float:
	return reload_time


func _start_reload() -> void:
	_set_defence_state(DefenceState.RELOADING)
	if _reload_tween:
		_reload_tween.kill()
	var count := _missile_points.size()
	if count == 0:
		_finish_reload()
		return
	var step := reload_time / count
	_reload_tween = create_tween()
	for i in count:
		_reload_tween.tween_callback(_begin_rocket_reload.bind(i))
		_reload_tween.tween_interval(step)
	_reload_tween.tween_callback(_finish_reload)


## Rocket i appears at the back of its tube and slides forward into place.
func _begin_rocket_reload(index: int) -> void:
	var point := _missile_points[index]
	var rest := _rocket_rest[index]
	# The tubes point along the launcher's +X (the rockets' noses).
	point.position = rest - Vector2(reload_slide_distance, 0.0)
	point.modulate.a = 0.0
	point.show()
	var slide := create_tween().set_parallel()
	var duration := maxf(reload_time / maxf(_missile_points.size(), 1) * 0.9, 0.05)
	slide.tween_property(point, "position", rest, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	slide.tween_property(point, "modulate:a", 1.0, duration * 0.6)
	slide.chain().tween_callback(func() -> void: _loaded[index] = true)


func _finish_reload() -> void:
	for i in _missile_points.size():
		_missile_points[i].position = _rocket_rest[i]
		_missile_points[i].modulate.a = 1.0
		_missile_points[i].show()
	super()


func _stop_all_activity() -> void:
	if _reload_tween:
		_reload_tween.kill()
	if truck_animation_player:
		truck_animation_player.stop()
	super()
