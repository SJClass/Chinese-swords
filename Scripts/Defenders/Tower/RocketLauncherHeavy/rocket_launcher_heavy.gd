@tool
extends "res://Scripts/Defenders/Tower/turret.gd"
## Heavy rocket launcher: a defender that turns its launcher a full 360° and fires
## salvos of five rockets at enemies between minimum_firing_range and
## maximum_firing_range.
##
## It carries five rockets (rocket_one .. rocket_five). A salvo launches them one after
## another, salvo_interval apart; each launch hides that rocket and sends an
## independent copy of it from its exact position. Once all five are gone the launcher
## reloads for reload_time and then shows all five again. Nothing can fire while it
## reloads, and only one salvo / one reload ever runs at a time.
##
## Targets by priority: enemies from priority_one_scenes (heavy armour, missile and
## rail units) always come first; then priority_middle_scenes (the APC); enemies from
## priority_two_scenes (IFVs and infantry) are only engaged while neither is in range.
## A higher-priority enemy that appears mid-salvo takes over at once; rockets already
## in the air keep their target.
##
## Health, destruction and cleanup come from Turret (shared with the MG and SG); this
## script adds a big explosion and only accepts enemy damage, like the RocketLauncher.
##
## Launcher: ACTIVE -> FIRING (salvo) -> RELOADING -> ACTIVE; any -> DESTROYING -> DESTROYED
## Each rocket: READY -> FIRED -> (all fired) READY after the reload

signal salvo_started(target: Node2D)
signal salvo_finished
signal reload_started(duration: float)
signal reload_finished
signal target_priority_changed(target: Node2D, priority: int)

enum LauncherState { ACTIVE, FIRING, RELOADING, DESTROYING, DESTROYED }
enum RocketState { READY, FIRED }
enum TargetPriority { NONE, PRIORITY_ONE, PRIORITY_TWO, PRIORITY_MIDDLE }

## Enemies (soldiers, vehicles) join this group.
const ENEMY_GROUP := &"player"
const DEFAULT_ROCKET := preload("res://scenes/Defenders/Tower/Rocket Launcher/rocket.tscn")
const ROCKET_FLIGHT_TEXTURE := preload("res://assets/Defenders/Tower/Rocket Launcher/rocket_fire.png")

@export_category("Targeting")
## Enemies closer than this are never fired at (a rocket needs room).
@export_range(0.0, 2000.0, 1.0, "suffix:px") var minimum_firing_range := 200.0
## Enemies farther than this are ignored. Also the detection radius.
@export_range(16.0, 3000.0, 1.0, "suffix:px") var maximum_firing_range := 650.0:
	set(value):
		maximum_firing_range = value
		_configure_detection()
## Engaged first, whenever one is in range (scene file names).
@export var priority_one_scenes: PackedStringArray = [
	"BallisticMissiles.tscn",
	"RailBotGun.tscn",
	"RailBotHeavyGun.tscn",
	"RocketLaunchTruck.tscn",
	"TankHeavyVehicle.tscn",
	"FlameTank.tscn",
	"HowitzerGunTanker.tscn",
	"WheeledHowitzer.tscn",
]
## Engaged while no priority-one enemy is in range (scene file names).
@export var priority_middle_scenes: PackedStringArray = [
	"ArmoredPersonnelCarrier.tscn",
]
## Engaged only while no priority-one or middle enemy is in range (scene file names).
@export var priority_two_scenes: PackedStringArray = [
	"TankInfantryFightingVehicle.tscn",
	"ParaTank.tscn",
	"Soldier.tscn",
	"SoldierWithRocket.tscn",
]
## How often the priorities are re-checked (also while a target is locked, so a
## priority-one enemy takes over from a priority-two one).
@export_range(0.0, 2.0, 0.05, "suffix:s") var priority_check_interval := 0.15
## A salvo only starts on an enemy with at least this much health left.
@export_range(0.0, 5000.0, 1.0) var minimum_target_health := 1.0
## How fast the launcher turns.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var rotation_speed_degrees := 150.0
## Fire once the launcher points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var aim_tolerance := 6.0
## Aim where a moving target will be when the rocket arrives.
@export var lead_target := true

@export_category("Rocket")
@export var rocket_scene: PackedScene = DEFAULT_ROCKET
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var rocket_speed := 300.0
@export_range(0.0, 5000.0, 1.0) var rocket_damage := 75.0
## Time between two launches of a salvo.
@export_range(0.0, 5.0, 0.01, "suffix:s") var salvo_interval := 0.22
## Time to reload all five rockets after the last one of a salvo is fired.
@export_range(0.0, 60.0, 0.1, "suffix:s") var reload_time := 6.0
## Rockets fly a little past maximum_firing_range before giving up.
@export_range(0.0, 1000.0, 1.0, "suffix:px") var rocket_range_margin := 80.0
## Picture used for rockets in flight (the mounted rocket with an exhaust flame).
## Leave empty to copy the mounted rocket's texture as-is.
@export var rocket_flight_texture: Texture2D = ROCKET_FLIGHT_TEXTURE
## Launch order of a salvo: rocket_one first, rocket_five last.
@export var rocket_one: Sprite2D
@export var rocket_two: Sprite2D
@export var rocket_three: Sprite2D
@export var rocket_four: Sprite2D
@export var rocket_five: Sprite2D

@export_category("Nodes")
## The turning launcher (carries the rockets).
@export var launcher_sprite: Sprite2D
@export var base_sprite: Sprite2D

@export_category("Health")
## Accept damage from sources that don't say who fired them (e.g. future traps).
## Off = only enemy projectiles/nodes can hurt the launcher.
@export var accept_unowned_damage := false

@export_category("Effects")
@export var rocket_trail_enabled := true
@export var explosion_enabled := true
## Back-blast puff played at the launching rocket's position.
@export var launch_smoke: CPUParticles2D
@export var fire_particles: CPUParticles2D
@export var shockwave: Sprite2D

var launcher_state := LauncherState.ACTIVE
var target_priority := TargetPriority.NONE
var rocket_states: Array[RocketState] = []

var _rockets: Array[Sprite2D] = []
var _salvo_timer: Timer
var _reload_timer: Timer
var _next_priority_check_msec := 0
## The target's movement as actually seen (px/s, smoothed), used to lead it.
var _measured_velocity := Vector2.ZERO
var _measured_target: WeakRef
var _measured_last := Vector2.ZERO


# --- Setup (Turret hooks) --------------------------------------------------

func _bind_nodes() -> void:
	gun = launcher_sprite if launcher_sprite else $Sprite2D_base/Sprite2D_launcher
	base = base_sprite if base_sprite else $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	_initialize_launcher()


func _initialize_launcher() -> void:
	_rockets.clear()
	rocket_states.clear()
	for rocket in [rocket_one, rocket_two, rocket_three, rocket_four, rocket_five]:
		if rocket == null:
			push_warning("%s: a rocket sprite is not assigned." % name)
			continue
		_rockets.append(rocket)
		rocket_states.append(RocketState.READY)
		rocket.show()
	_salvo_timer = Timer.new()
	_salvo_timer.one_shot = true
	add_child(_salvo_timer)
	_reload_timer = Timer.new()
	_reload_timer.one_shot = true
	_reload_timer.timeout.connect(_finish_reload)
	add_child(_reload_timer)
	if shockwave:
		shockwave.hide()
	if fire_particles:
		fire_particles.emitting = false
	if launch_smoke:
		launch_smoke.emitting = false


## Detection circle = maximum_firing_range (world pixels; undoes this node's scale).
func _configure_detection() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	var node_scale := absf(global_scale.x if is_inside_tree() else scale.x)
	circle.radius = maximum_firing_range / maxf(node_scale, 0.001)


func get_detection_reach() -> float:
	return maximum_firing_range


func _target_reference_point() -> Vector2:
	return gun.global_position


# --- Targeting (priorities) ------------------------------------------------

## Drops a target that is gone, out of range or dead (and picks a new one straight
## away); otherwise re-checks the priorities every priority_check_interval, so a
## priority-one enemy replaces a priority-two target the moment it shows up.
func _update_target() -> void:
	var lost := target != null and not (_is_valid_target(target) and target in _bodies_in_range)
	if lost:
		_release_target()
	if target and _target_rank(target) == 0:
		# Already on a top-priority enemy: stay on it until it's invalid.
		return
	var now := Time.get_ticks_msec()
	if not lost and now < _next_priority_check_msec:
		return
	_next_priority_check_msec = now + int(priority_check_interval * 1000.0)
	var found := _find_target()
	if found and found != target:
		_lock_target(found)


## The closest enemy of the highest priority in the firing window (one, then middle,
## then two). The current target is kept unless a higher-priority enemy is available
## (no hopping between equal targets).
func _find_target() -> Node2D:
	var enemies := _get_valid_enemies()
	for priority in [TargetPriority.PRIORITY_ONE, TargetPriority.PRIORITY_MIDDLE, TargetPriority.PRIORITY_TWO]:
		if target and target_priority == priority and _is_valid_target(target):
			return target
		var best := _closest_of_priority(enemies, priority)
		if best:
			return best
	return null


## Rank used by the shared targeting code: one 0, middle 1, two 2, other 3.
func _target_rank(body: Node) -> int:
	match get_target_priority(body):
		TargetPriority.PRIORITY_ONE:
			return 0
		TargetPriority.PRIORITY_MIDDLE:
			return 1
		TargetPriority.PRIORITY_TWO:
			return 2
	return 3


func _closest_of_priority(enemies: Array[Node2D], priority: TargetPriority) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for enemy in enemies:
		if get_target_priority(enemy) != priority:
			continue
		var dist := _get_target_distance(enemy)
		if dist < best_dist:
			best_dist = dist
			best = enemy
	return best


func _get_valid_enemies() -> Array[Node2D]:
	for i in range(_bodies_in_range.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_in_range[i]):
			_bodies_in_range.remove_at(i)
	var valid: Array[Node2D] = []
	for body in _bodies_in_range:
		if _is_valid_target(body):
			valid.append(body)
	return valid


## Which list an enemy belongs to, by its scene file (NONE = not a target).
func get_target_priority(body: Node) -> TargetPriority:
	if body == null or not is_instance_valid(body):
		return TargetPriority.NONE
	var scene_file := String(body.scene_file_path).get_file()
	if scene_file in priority_one_scenes:
		return TargetPriority.PRIORITY_ONE
	if scene_file in priority_middle_scenes:
		return TargetPriority.PRIORITY_MIDDLE
	if scene_file in priority_two_scenes:
		return TargetPriority.PRIORITY_TWO
	return TargetPriority.NONE


## Enemy group only (never defenders), alive, on one of the priority lists, and inside
## the minimum..maximum firing window.
func _is_valid_target(body: Variant) -> bool:
	if not super(body) or body.is_in_group(DEFENDER_GROUP):
		return false
	if get_target_priority(body) == TargetPriority.NONE:
		return false
	return _is_target_within_firing_range(body)


## Health left on an enemy (enemies call it health or current_health); INF if unknown.
func _get_target_health(body: Node) -> float:
	for property in [&"health", &"current_health"]:
		if property in body:
			return float(body.get(property))
	return INF


func _has_sufficient_health(body: Node) -> bool:
	return _get_target_health(body) >= minimum_target_health


func _get_target_distance(body: Node2D) -> float:
	return gun.global_position.distance_to(_find_aim_node(body).global_position)


func _is_target_within_firing_range(body: Node2D) -> bool:
	var dist := _get_target_distance(body)
	return dist >= minimum_firing_range and dist <= maximum_firing_range


func _lock_target(body: Node2D) -> void:
	_set_target(body)
	target_priority = get_target_priority(body)
	target_acquired.emit(body)
	target_priority_changed.emit(body, target_priority)


func _release_target() -> void:
	_set_target(null)
	target_priority = TargetPriority.NONE
	target_lost.emit()


## Turret drops a target that leaves the detection area; keep the priority in step.
func _on_body_exited(body: Node2D) -> void:
	super(body)
	if target == null:
		target_priority = TargetPriority.NONE


# --- Aiming (full 360°) ----------------------------------------------------

func _update_aim(delta: float) -> void:
	_measure_target_motion(delta)
	if target:
		_aim_rotation = rotate_toward(_aim_rotation, _desired_launcher_rotation(), deg_to_rad(rotation_speed_degrees) * delta)
		_aim_rotation = wrapf(_aim_rotation, -PI, PI)


## Tracks how fast the target really moves (from its aim point's positions), smoothed
## over a few frames; resets when the target changes.
func _measure_target_motion(delta: float) -> void:
	if target == null or not is_instance_valid(target) or _target_aim_node == null:
		_measured_target = null
		_measured_velocity = Vector2.ZERO
		return
	var point := _target_aim_node.global_position
	if _measured_target == null or _measured_target.get_ref() != target:
		_measured_target = weakref(target)
		_measured_velocity = Vector2.ZERO
	elif delta > 0.0:
		_measured_velocity = _measured_velocity.lerp((point - _measured_last) / delta, 0.25)
	_measured_last = point


## Launcher rotation (local to the base) that points it at the target's predicted position.
func _desired_launcher_rotation() -> float:
	var world_angle := (_predicted_target_position(gun.global_position) - gun.global_position).angle()
	return world_angle - gun.get_parent().global_rotation - deg_to_rad(barrel_direction_degrees)


## Where the target will be when a rocket launched from `from` reaches it.
func _predicted_target_position(from: Vector2) -> Vector2:
	var point := _target_aim_node.global_position
	if lead_target and rocket_speed > 0.0 and _measured_velocity.length() > 1.0:
		for i in 2:
			point = _target_aim_node.global_position + _measured_velocity * (from.distance_to(point) / rocket_speed)
	return point


func _is_aimed() -> bool:
	return target != null and absf(angle_difference(_aim_rotation, _desired_launcher_rotation())) <= deg_to_rad(aim_tolerance)


# --- Salvo firing ----------------------------------------------------------

## A salvo starts on a valid, healthy enough target and then launches the remaining
## rockets salvo_interval apart, each at the current (possibly switched) target. If
## no target is left mid-salvo, it waits with the rockets it still has; the reload
## starts once the last one is gone.
func _update_firing(_delta: float) -> void:
	if launcher_state == LauncherState.RELOADING:
		return
	if launcher_state == LauncherState.ACTIVE:
		if _can_start_salvo():
			_start_salvo()
		else:
			return
	if _can_fire():
		_fire()


func _can_start_salvo() -> bool:
	return _can_fire() and _has_sufficient_health(target)


func _start_salvo() -> void:
	launcher_state = LauncherState.FIRING
	_start_firing()
	salvo_started.emit(target)


func _can_fire() -> bool:
	return enabled \
		and is_alive() \
		and launcher_state != LauncherState.RELOADING \
		and target != null \
		and _is_valid_target(target) \
		and rocket_scene != null \
		and _get_next_rocket() != -1 \
		and _salvo_timer.is_stopped() \
		and _is_aimed()


## The first rocket still on the launcher (in launch order), or -1.
func _get_next_rocket() -> int:
	return rocket_states.find(RocketState.READY)


func _fire() -> void:
	var index := _get_next_rocket()
	# Validate the enemy right before the launch: it may have died this frame.
	if index == -1 or not is_instance_valid(target) or not _is_valid_target(target):
		return
	_fire_rocket(index)
	if _get_next_rocket() == -1:
		_finish_salvo()
	elif salvo_interval > 0.0:
		_salvo_timer.start(salvo_interval)


func _fire_rocket(index: int) -> void:
	var mounted := _rockets[index]
	var direction := (_predicted_target_position(mounted.global_position) - mounted.global_position).normalized()
	var rocket := _create_fired_rocket()
	mounted.hide()
	_setup_fired_rocket(rocket, mounted, direction)
	rocket_states[index] = RocketState.FIRED

	_play_launch_smoke(mounted.global_position, direction)
	_play_fire_sound()
	_apply_recoil()
	fired.emit(mounted.global_position, direction)


## An independent rocket node in the battlefield (not a child of the launcher), so a
## later target switch never affects it.
func _create_fired_rocket() -> Node2D:
	var rocket := rocket_scene.instantiate() as Node2D
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(rocket)
	_track_projectile(rocket)
	return rocket


func _setup_fired_rocket(rocket: Node2D, mounted: Sprite2D, direction: Vector2) -> void:
	if "speed" in rocket:
		rocket.set("speed", rocket_speed)
	if "damage" in rocket:
		rocket.set("damage", rocket_damage)
	if "shooter_group" in rocket:
		rocket.set("shooter_group", DEFENDER_GROUP)
	if "trail_enabled" in rocket:
		rocket.set("trail_enabled", rocket_trail_enabled)
	if rocket.has_method("launch"):
		var reach := gun.global_position.distance_to(mounted.global_position) + maximum_firing_range + rocket_range_margin
		rocket.launch(mounted, direction, reach, target, rocket_flight_texture)


func _finish_salvo() -> void:
	_salvo_timer.stop()
	_stop_firing()
	salvo_finished.emit()
	_start_reload()


# --- Reload ----------------------------------------------------------------

func _start_reload() -> void:
	if launcher_state == LauncherState.RELOADING:
		return
	launcher_state = LauncherState.RELOADING
	reload_started.emit(reload_time)
	if reload_time <= 0.0:
		_finish_reload()
	else:
		_reload_timer.start(reload_time)


func _finish_reload() -> void:
	if not is_alive() or launcher_state != LauncherState.RELOADING:
		return
	for i in _rockets.size():
		rocket_states[i] = RocketState.READY
		_rockets[i].show()
	launcher_state = LauncherState.ACTIVE
	reload_finished.emit()


func is_reloading() -> bool:
	return launcher_state == LauncherState.RELOADING


func get_ready_rocket_count() -> int:
	return rocket_states.count(RocketState.READY)


func _play_launch_smoke(at: Vector2, direction: Vector2) -> void:
	if launch_smoke == null:
		return
	launch_smoke.global_position = at
	# Back-blast: out of the rear of the tube.
	launch_smoke.global_rotation = (-direction).angle() - PI * 0.5
	launch_smoke.restart()


# --- Damage ----------------------------------------------------------------

## Bullets and rockets call this. Only enemy damage counts.
func take_damage(amount: float, source: Node = null) -> void:
	if not _is_valid_damage_source(source):
		return
	super.take_damage(amount, source)


## A projectile says who fired it through shooter_group; a node source counts by
## its own group. Defender fire is always ignored.
func _is_valid_damage_source(source: Node) -> bool:
	if source == null or not is_instance_valid(source):
		return accept_unowned_damage
	var shooter_group: StringName = source.get("shooter_group") if "shooter_group" in source else &""
	if shooter_group != &"":
		return shooter_group == ENEMY_GROUP
	if source.is_in_group(DEFENDER_GROUP):
		return false
	if source.is_in_group(ENEMY_GROUP):
		return true
	return accept_unowned_damage


## The bar shows health as a percentage (100 = full).
func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar:
		health_bar.max_value = 100.0
		health_bar.value = clampf(health, 0.0, max_health) / max_health * 100.0


# --- Destruction -----------------------------------------------------------

func _destroy() -> void:
	if state != State.ACTIVE:
		return
	launcher_state = LauncherState.DESTROYING
	super()


## Turret's shutdown plus the launcher's own timers.
func _stop_all_activity() -> void:
	super()
	_stop_launcher_systems()


func _stop_launcher_systems() -> void:
	if _salvo_timer:
		_salvo_timer.stop()
	if _reload_timer:
		_reload_timer.stop()
	if launch_smoke:
		launch_smoke.emitting = false


## Turret's blast (scaled up in the scene) plus fire, a shockwave ring, and the
## mounted rockets cooking off.
func _play_destruction_effect() -> float:
	if not explosion_enabled:
		return 0.0
	var duration := super()
	return maxf(duration, _play_massive_explosion())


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
		ring.tween_property(shockwave, "scale", Vector2.ONE * 3.5, 0.55)
		ring.tween_property(shockwave, "modulate:a", 0.0, 0.55)
		duration = maxf(duration, 0.55)
	for rocket in _rockets:
		rocket.hide()
	return duration


func _cleanup_and_remove() -> void:
	launcher_state = LauncherState.DESTROYED
	_stop_launcher_systems()
	if fire_particles:
		fire_particles.emitting = false
	super()
