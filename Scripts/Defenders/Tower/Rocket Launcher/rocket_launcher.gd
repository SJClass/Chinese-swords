@tool
extends "res://Scripts/Defenders/Tower/turret.gd"
## Rocket launcher: a defender that turns its launcher arm a full 360° and fires
## rockets at enemies between minimum_firing_range and maximum_firing_range.
##
## It carries exactly two rockets (Sprite2D_Rocket_One / _two) and uses them
## alternately. Firing one hides it and starts its own reload; after
## rocket_reload_time it reappears and can be fired again. A separate
## firing_cooldown spaces consecutive shots. Each shot is an independent copy of the
## mounted rocket, launched from that rocket's exact position with a smoke trail.
##
## Health, destruction and cleanup come from Turret (shared with the MG and SG);
## this script adds a much bigger explosion and only accepts enemy damage.
##
## Launcher: ACTIVE <-> FIRING -> DESTROYING -> DESTROYED
## Each rocket: READY -> FIRED -> RELOADING -> READY

enum LauncherState { ACTIVE, FIRING, DESTROYING, DESTROYED }
enum RocketSlot { ROCKET_ONE, ROCKET_TWO }
enum RocketState { READY, FIRED, RELOADING }

## Enemies (soldiers, vehicles) join this group.
const ENEMY_GROUP := &"player"
## Infantry fighting vehicles also join this group.
const VEHICLE_GROUP := &"vehicle"
const DEFAULT_ROCKET := preload("res://scenes/Defenders/Tower/Rocket Launcher/rocket.tscn")
const ROCKET_FLIGHT_TEXTURE := preload("res://assets/Defenders/Tower/Rocket Launcher/rocket_fire.png")

@export_category("Targeting")
## Enemies closer than this are never fired at (a rocket needs room).
@export_range(0.0, 2000.0, 1.0, "suffix:px") var minimum_firing_range := 100.0
## Enemies farther than this are ignored. Also the detection radius.
@export_range(16.0, 3000.0, 1.0, "suffix:px") var maximum_firing_range := 500.0:
	set(value):
		maximum_firing_range = value
		_configure_detection()
## How often a new target is searched for while none is locked.
@export_range(0.0, 2.0, 0.05, "suffix:s") var target_search_interval := 0.2
## Only engage vehicles (enemies in the "vehicle" group), not infantry.
@export var target_vehicles_only := false
## How fast the launcher arm turns.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var rotation_speed_degrees := 180.0
## Fire once the arm points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var aim_tolerance := 6.0
## Aim where a moving target will be when the rocket arrives.
@export var lead_target := true

@export_category("Rocket")
@export var rocket_scene: PackedScene = DEFAULT_ROCKET
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var rocket_speed := 300.0
@export_range(0.0, 5000.0, 1.0) var rocket_damage := 50.0
## How long a fired rocket stays missing from its slot.
@export_range(0.0, 60.0, 0.1, "suffix:s") var rocket_reload_time := 3.0
## Minimum time between two shots (independent of the reloads).
@export_range(0.0, 60.0, 0.1, "suffix:s") var firing_cooldown := 2.0
## Rockets fly a little past maximum_firing_range before giving up.
@export_range(0.0, 1000.0, 1.0, "suffix:px") var rocket_range_margin := 80.0
## Picture used for rockets in flight (the mounted rocket with an exhaust flame).
## Leave empty to copy the mounted rocket's texture as-is.
@export var rocket_flight_texture: Texture2D = ROCKET_FLIGHT_TEXTURE
@export var rocket_one: Sprite2D
@export var rocket_two: Sprite2D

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
var next_rocket_slot := RocketSlot.ROCKET_ONE
var rocket_states := {RocketSlot.ROCKET_ONE: RocketState.READY, RocketSlot.ROCKET_TWO: RocketState.READY}

var _reload_timers := {}
var _cooldown_timer: Timer
var _next_search_msec := 0
## The target's movement as actually seen (px/s, smoothed), used to lead it. An enemy's
## own `velocity` can be stale: a soldier that stops to shoot kept its marching velocity,
## so rockets were led past it.
var _measured_velocity := Vector2.ZERO
var _measured_target: WeakRef
var _measured_last := Vector2.ZERO


# --- Setup (Turret hooks) --------------------------------------------------

## Target priority: heavy armour, missile and rail units first; then anything not
## listed (ArmoredPersonnelCarrier); infantry and light vehicles last.
const HEAVY_TARGETS: PackedStringArray = [
	"BallisticMissiles.tscn", "RailBotGun.tscn", "RailBotHeavyGun.tscn", "RocketLaunchTruck.tscn",
	"TankHeavyVehicle.tscn", "FlameTank.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn",
]
const LIGHT_TARGETS: PackedStringArray = [
	"TankInfantryFightingVehicle.tscn", "ParaTank.tscn", "Soldier.tscn", "SoldierWithRocket.tscn",
]


func _init() -> void:
	target_priority_tiers = [HEAVY_TARGETS, PackedStringArray(["*"]), LIGHT_TARGETS]


func _bind_nodes() -> void:
	gun = $Sprite2D_Launcher
	base = $Sprite2D_Base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	_initialize_launcher()


func _initialize_launcher() -> void:
	for slot in [RocketSlot.ROCKET_ONE, RocketSlot.ROCKET_TWO]:
		var timer := Timer.new()
		timer.one_shot = true
		timer.timeout.connect(_finish_rocket_reload.bind(slot))
		add_child(timer)
		_reload_timers[slot] = timer
		_rocket_sprite(slot).show()
	_cooldown_timer = Timer.new()
	_cooldown_timer.one_shot = true
	add_child(_cooldown_timer)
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


# --- Targeting -------------------------------------------------------------

## Keeps the locked target while it stays valid; otherwise releases it and, at most
## every target_search_interval, looks for a new one.
func _update_target() -> void:
	if target and not (_is_valid_target(target) and target in _bodies_in_range):
		_release_target()
	if target and _target_rank(target) == 0:
		return
	var now := Time.get_ticks_msec()
	if now < _next_search_msec:
		return
	_next_search_msec = now + int(target_search_interval * 1000.0)
	if target:
		# Locked on a lower-priority layer (prioritize_target_layers): hand over to a
		# higher-priority enemy as soon as one is in the firing window.
		if _outranked(target):
			_release_target()
		else:
			return
	var found := _find_target()
	if found:
		_lock_target(found)


## Closest enemy inside the firing window (highest-priority layer first, see
## prioritize_target_layers); enemies too close or too far are skipped
## (so a nearer but too-close enemy never blocks a valid one).
func _find_target() -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	var best_rank := 1 << 30
	for enemy in _get_valid_enemies():
		var rank := _target_rank(enemy)
		var dist := _get_target_distance(enemy)
		if rank < best_rank or (rank == best_rank and dist < best_dist):
			best_rank = rank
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


## Enemy group only (never defenders), alive, optionally a vehicle, and inside the
## minimum..maximum firing window.
func _is_valid_target(body: Variant) -> bool:
	if not super(body) or body.is_in_group(DEFENDER_GROUP):
		return false
	if target_vehicles_only and not body.is_in_group(VEHICLE_GROUP):
		return false
	return _is_target_within_firing_range(body)


func _get_target_distance(body: Node2D) -> float:
	return gun.global_position.distance_to(_find_aim_node(body).global_position)


func _is_target_within_firing_range(body: Node2D) -> bool:
	var dist := _get_target_distance(body)
	return dist >= minimum_firing_range and dist <= maximum_firing_range


func _lock_target(body: Node2D) -> void:
	_set_target(body)
	target_acquired.emit(body)


func _release_target() -> void:
	_set_target(null)
	target_lost.emit()


# --- Aiming (full 360°) ----------------------------------------------------

func _update_aim(delta: float) -> void:
	_measure_target_motion(delta)
	if target:
		_aim_at_target(delta)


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


func _aim_at_target(delta: float) -> void:
	_aim_rotation = rotate_toward(_aim_rotation, _desired_launcher_rotation(), deg_to_rad(rotation_speed_degrees) * delta)
	_aim_rotation = wrapf(_aim_rotation, -PI, PI)


## Launcher arm rotation (local) that points it at the target's predicted position.
func _desired_launcher_rotation() -> float:
	var world_angle := (_predicted_target_position(gun.global_position) - gun.global_position).angle()
	return world_angle - global_rotation - deg_to_rad(barrel_direction_degrees)


## Where the target will be when a rocket launched from `from` reaches it.
func _predicted_target_position(from: Vector2) -> Vector2:
	var point := _target_aim_node.global_position
	if lead_target and rocket_speed > 0.0 and _measured_velocity.length() > 1.0:
		# Led by how the target really moves (stopped = aimed straight at it). Two passes
		# are plenty for slow ground targets.
		for i in 2:
			point = _target_aim_node.global_position + _measured_velocity * (from.distance_to(point) / rocket_speed)
	return point


func _is_aimed() -> bool:
	return target != null and absf(angle_difference(_aim_rotation, _desired_launcher_rotation())) <= deg_to_rad(aim_tolerance)


# --- Firing ----------------------------------------------------------------

func _update_firing(_delta: float) -> void:
	_update_firing_cooldown()
	if not _can_fire():
		if _is_firing:
			_stop_firing()
		return
	if not _is_firing:
		_start_firing()
	_fire()


func _start_firing() -> void:
	super()
	launcher_state = LauncherState.FIRING


func _stop_firing() -> void:
	super()
	if launcher_state == LauncherState.FIRING:
		launcher_state = LauncherState.ACTIVE


## The cooldown is a Timer; nothing to accumulate by hand.
func _update_firing_cooldown() -> void:
	pass


func _can_fire() -> bool:
	return enabled \
		and is_alive() \
		and target != null \
		and _is_valid_target(target) \
		and rocket_scene != null \
		and _get_available_rocket() != -1 \
		and _cooldown_timer.is_stopped() \
		and _is_aimed()


## The next slot in the alternation if it's ready, otherwise the other one if ready,
## otherwise -1 (both reloading: wait).
func _get_available_rocket() -> int:
	var other := RocketSlot.ROCKET_TWO if next_rocket_slot == RocketSlot.ROCKET_ONE else RocketSlot.ROCKET_ONE
	if rocket_states[next_rocket_slot] == RocketState.READY:
		return next_rocket_slot
	if rocket_states[other] == RocketState.READY:
		return other
	return -1


func _fire() -> void:
	var slot := _get_available_rocket()
	if slot == -1:
		return
	_fire_rocket(slot)


func _fire_rocket(slot: int) -> void:
	var mounted := _rocket_sprite(slot)
	var direction := (_predicted_target_position(mounted.global_position) - mounted.global_position).normalized()
	var rocket := _create_fired_rocket(slot)
	_hide_launcher_rocket(slot)
	_setup_fired_rocket(rocket, mounted, direction)

	rocket_states[slot] = RocketState.FIRED
	_start_rocket_reload(slot)
	next_rocket_slot = RocketSlot.ROCKET_TWO if slot == RocketSlot.ROCKET_ONE else RocketSlot.ROCKET_ONE
	if firing_cooldown > 0.0:
		_cooldown_timer.start(firing_cooldown)

	_play_launch_smoke(mounted.global_position, direction)
	_play_fire_sound()
	_apply_recoil()
	fired.emit(mounted.global_position, direction)


## An independent rocket node in the battlefield (not a child of the launcher).
func _create_fired_rocket(_slot: int) -> Node2D:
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


func _hide_launcher_rocket(slot: int) -> void:
	_rocket_sprite(slot).hide()


func _start_rocket_reload(slot: int) -> void:
	rocket_states[slot] = RocketState.RELOADING
	if rocket_reload_time <= 0.0:
		_finish_rocket_reload(slot)
	else:
		_reload_timers[slot].start(rocket_reload_time)


func _finish_rocket_reload(slot: int) -> void:
	if not is_alive():
		return
	rocket_states[slot] = RocketState.READY
	_rocket_sprite(slot).show()


func _rocket_sprite(slot: int) -> Sprite2D:
	return rocket_one if slot == RocketSlot.ROCKET_ONE else rocket_two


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
	_take_damage(amount, source)


func _take_damage(amount: float, source: Node) -> void:
	if not _is_valid_damage_source(source):
		return
	super.take_damage(amount, source)


## A projectile says who fired it through shooter_group; a node source counts by
## its own group. Defender fire (MG, SG, other launchers) is always ignored.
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


func _destroy_launcher() -> void:
	_destroy()


## Turret's shutdown plus the launcher's own timers and rockets.
func _stop_all_activity() -> void:
	super()
	_stop_launcher_systems()


func _stop_launcher_systems() -> void:
	for timer in _reload_timers.values():
		timer.stop()
	if _cooldown_timer:
		_cooldown_timer.stop()
	if launch_smoke:
		launch_smoke.emitting = false


## Turret's blast (scaled up in the scene) plus fire, a shockwave ring, a stronger
## flash, and the mounted rockets cooking off.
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
		ring.tween_property(shockwave, "scale", Vector2.ONE * 3.0, 0.5)
		ring.tween_property(shockwave, "modulate:a", 0.0, 0.5)
		duration = maxf(duration, 0.5)
	for slot in [RocketSlot.ROCKET_ONE, RocketSlot.ROCKET_TWO]:
		_rocket_sprite(slot).hide()
	return duration


func _cleanup_and_remove() -> void:
	launcher_state = LauncherState.DESTROYED
	_stop_launcher_systems()
	if fire_particles:
		fire_particles.emitting = false
	super()


func _cleanup_launcher() -> void:
	_stop_launcher_systems()


func _remove_launcher() -> void:
	_cleanup_and_remove()
