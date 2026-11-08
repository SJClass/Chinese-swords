extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Suicide light drone: an AIR enemy in WarSky that dives onto one defender and
## blows itself up on it (a kamikaze attack). It carries no guns, missiles or bombs.
##
## The same kamikaze attack as the SuicideHeavyDrone (suicide_heavy_drone.gd), in
## its own script so light-drone features can be added on their own: a smaller,
## faster, lighter drone with a smaller warhead that attacks almost every defender.
##
## Built on HelicopterGunship (helicopter_gunship.gd): flight along its course with
## wrap-around at the screen edge, DetectionArea, enemy + air groups, air-layer
## hurtbox (anti-air defenders can shoot it down), health/ProgressBar, death,
## explosion and WarSky/wave integration. While cruising it flies at a constant
## flying_speed with a slight weave, like the jet.
##
## Targets: defenders whose scene is in target_scenes (AntiAirDefenceSystem,
## RocketLauncher, HeavyArtilleryGunSystem, MG-heavy-artillery, MG-Power, MG,
## LaserGun, ElectromagneticRailgun, DronCatcher, ArtilleryGunSystem,
## AntiAirCraftMissile, AntiAirCraftGun) and the sector (WarScene's Area2D_sector:
## the defender with the sector_destroyed signal, aimed at its nearest point),
## noticed through the DetectionArea inside the forward cone, picked by
## target_priority. All of them are Area2Ds on the defender layer in the
## "defender" group with take_damage(amount, source); the launchers, artillery and
## the sector only take damage from enemies, so the blast is applied while the
## drone is still in the enemy group.
##
## Cycle:
##   CRUISING  normal flight; the first valid target ahead is locked
##   LOCKED    normal flight with the target locked (it is never swapped). After
##             lock_time the dive starts once the target is within dive_start_range
##             or is falling off to the side (the drone is passing it). A locked
##             target that dies or is lost before the dive (out of detection, or the
##             drone wrapped round the screen) is released: CRUISING again
##   DIVING    turns onto the target ever more tightly and accelerates to dive_speed,
##             nose down: the airframe shrinks and foreshortens as it drops, its
##             shadow closes in, the propeller spins up and a smoke trail follows.
##             A target lost now is replaced by the nearest valid one (within
##             retarget_range); with none it dives onto the last point it aimed at
##   DETONATED it touches the target (ImpactArea overlaps it, or within
##             impact_distance), reaches its aim point, or dives for max_dive_time:
##             one explosion, blast_damage to every defender within blast_radius
##             (the target included), once each, then the drone is removed. It is
##             not a kill: the wave counts it as gone, with no reward
## Shot down before it hits, it crashes like the other aircraft (a kill).

enum DroneState { CRUISING, LOCKED, DIVING, DETONATED }
enum TargetPriority { DEFENDERS_FIRST, SECTOR_FIRST, CLOSEST_FIRST }

signal drone_state_changed(state: DroneState)
signal target_locked(target: Node2D)
signal dive_started(target: Node2D)
signal detonated(position: Vector2, hits: Array[Node])

## The art faces right; the airframe's nose is up (-Y).
const ART_ROTATION := -PI * 0.5

@export_category("Suicide Targets")
## Defender scenes (file names) the drone attacks.
@export var target_scenes: Array[String] = [
	"AntiAirDefenceSystem.tscn",
	"RocketLauncher.tscn",
	"RocketLauncherMk2.tscn",
	"HeavyArtilleryGunSystem.tscn",
	"MG-heavy-artillery.tscn",
	"MG-Power.tscn",
	"MG.tscn",
	"LaserGun.tscn",
	"LaserDefenseTower.tscn",
	"ElectromagneticRailgun.tscn",
	"DronCatcher.tscn",
	"ArtilleryGunSystem.tscn",
	"AntiAirCraftMissile.tscn",
	"AntiAirCraftGun.tscn",
]
## The sector (WarScene's Area2D_sector) is a target as well.
@export var attack_sector := true
@export var target_priority: TargetPriority = TargetPriority.DEFENDERS_FIRST

@export_category("Dive")
## Time between locking a target and the earliest dive.
@export_range(0.0, 5.0, 0.05, "suffix:s") var lock_time := 0.5
## The dive starts once the locked target is this close...
@export_range(50.0, 2000.0, 1.0, "suffix:px") var dive_start_range := 340.0
## ...or this far off the nose (the drone would pass it).
@export_range(10.0, 180.0, 1.0, "suffix:°") var dive_start_angle := 70.0
@export_range(10.0, 2000.0, 1.0, "suffix:px/s") var dive_speed := 600.0
@export_range(10.0, 5000.0, 1.0, "suffix:px/s²") var dive_acceleration := 520.0
## Turn rate at the start of the dive, and at its end (it tightens on the way down).
@export_range(5.0, 720.0, 1.0, "suffix:°/s") var dive_turn_rate_start := 75.0
@export_range(5.0, 1080.0, 1.0, "suffix:°/s") var dive_turn_rate_max := 340.0
## How long the drone takes to tip over from level flight into the dive.
@export_range(0.05, 3.0, 0.05, "suffix:s") var dive_transition_time := 0.5
## Size of the airframe at the ground (1 = cruising height).
@export_range(0.3, 1.0, 0.01) var dive_ground_scale := 0.72
## How much the airframe foreshortens nose-down (0 = not at all).
@export_range(0.0, 0.6, 0.01) var dive_pitch_squash := 0.18
## Lean into the dive's turns.
@export_range(0.0, 45.0, 0.5, "suffix:°") var dive_bank_degrees := 18.0
## Propeller (animation) speed in the dive.
@export_range(1.0, 5.0, 0.1) var dive_animation_speed := 2.5
## A lost target is replaced by a valid one this close; else it dives on regardless.
@export_range(0.0, 3000.0, 1.0, "suffix:px") var retarget_range := 600.0
## The drone hits when this close to its target's aim point (besides touching it).
@export_range(1.0, 300.0, 1.0, "suffix:px") var impact_distance := 24.0
## Explodes wherever it is after diving this long.
@export_range(0.5, 15.0, 0.1, "suffix:s") var max_dive_time := 3.5

@export_category("Warhead")
@export_range(0.0, 5000.0, 1.0) var blast_damage := 90.0
@export_range(8.0, 1000.0, 1.0, "suffix:px") var blast_radius := 80.0
@export var explosion_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
@export_range(0.0, 40.0, 0.5) var explosion_shake := 6.0

@export_category("Flight Sound")
## Propeller/motor loop, heard the whole time the drone flies (none = silent).
@export var flight_sound: AudioStream = preload("res://audio/vehicles/light_drone_flight_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var flight_volume_db := -8.0
## Distance (world pixels) at which the drone can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var flight_sound_max_distance := 1600.0
## The motors scream as it dives: pitch and loudness rise over the dive transition.
@export_range(1.0, 2.0, 0.01) var dive_pitch_scale := 1.25
@export_range(0.0, 12.0, 0.5, "suffix:dB") var dive_volume_boost_db := 3.0

var drone_state := DroneState.CRUISING
var locked_target: Node2D

@onready var impact_area: Area2D = get_node_or_null("ImpactArea") as Area2D

var _lock_timer := 0.0
var _dive_time := 0.0
var _dive_from_distance := 1.0
## 1 at cruising height, 0 on the ground.
var _altitude := 1.0
var _aim := Vector2.ZERO
var _sprite_scale := Vector2.ONE
var _shadow_scale := Vector2.ONE
var _trail: CPUParticles2D
var _flight_player: AudioStreamPlayer2D
var _flight_tween: Tween
var _flight_pitch := 1.0

const SILENT_DB := -60.0


func _init() -> void:
	flying_speed = 150.0
	weave_degrees = 2.0
	weave_period = 8.0
	max_heading_deviation = 4.0
	bank_degrees = 3.0
	hover_bob_pixels = 0.0
	turn_speed = 20.0
	forward_detection_angle = 60.0
	detection_range = 700.0
	max_health = 120.0


func _find_body_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D_drone") as Sprite2D


## No guns.
func _find_guns() -> void:
	pass


func _ready() -> void:
	super._ready()
	_sprite_scale = sprite.scale
	if shadow:
		_shadow_scale = shadow.scale
	if impact_area:
		impact_area.collision_layer = 0
		impact_area.collision_mask = DEFENDER_LAYER
		impact_area.monitorable = false
		impact_area.monitoring = false
	_start_flight_sound()


# --- Flight ------------------------------------------------------------------------

func _update_state() -> void:
	state = State.FLYING


## Cruising never steers towards the target; the dive does its own steering.
func _flight_focus() -> Variant:
	return null


func _update_guns(_delta: float) -> void:
	pass


func _update_flight(delta: float) -> void:
	if drone_state == DroneState.DIVING:
		_update_dive(delta)
	else:
		super._update_flight(delta)


## Pursuit of the aim point with a turn rate that tightens as the dive goes on and the
## drone gets lower, accelerating to dive_speed.
func _update_dive(delta: float) -> void:
	_dive_time += delta
	if is_instance_valid(locked_target):
		_aim = _aim_point(locked_target)
	var to_aim := _aim - global_position
	var tighten := maxf(smoothstep(0.0, dive_transition_time * 2.0, _dive_time), 1.0 - _altitude)
	var turn_rate := deg_to_rad(lerpf(dive_turn_rate_start, dive_turn_rate_max, tighten))
	var previous := heading
	if to_aim.length() > 1.0:
		heading = rotate_toward(heading, to_aim.angle(), turn_rate * delta)
	speed = move_toward(speed, dive_speed, dive_acceleration * delta)
	velocity = Vector2.from_angle(heading) * speed
	global_position += velocity * delta
	rotation = heading + PI * 0.5
	_altitude = minf(_altitude, clampf(global_position.distance_to(_aim) / _dive_from_distance, 0.0, 1.0))
	_animate_airframe(angle_difference(previous, heading) / maxf(delta, 0.0001))


## The gunship's lean and shadow, for art that faces right; in the dive the airframe
## also tips nose-down, shrinks as it drops and its shadow closes in on it.
func _animate_airframe(turn_rate: float) -> void:
	var diving := drone_state == DroneState.DIVING
	var bank := dive_bank_degrees if diving else bank_degrees
	var rate_limit := dive_turn_rate_max if diving else turn_speed
	var lean := clampf(turn_rate / deg_to_rad(maxf(rate_limit, 1.0)), -1.0, 1.0) * deg_to_rad(bank)
	sprite.rotation = lerp_angle(sprite.rotation, ART_ROTATION + lean, 0.1)
	var tip := smoothstep(0.0, dive_transition_time, _dive_time) if diving else 0.0
	var height := smoothstep(0.0, 1.0, _altitude)
	var size := lerpf(dive_ground_scale, 1.0, height)
	# The art's nose is along its x axis.
	sprite.scale = _sprite_scale * Vector2(1.0 - dive_pitch_squash * tip, 1.0) * size
	if shadow:
		shadow.global_position = global_position + _shadow_offset * height
		shadow.global_rotation = global_rotation + ART_ROTATION
		shadow.scale = _shadow_scale * Vector2(1.0 - dive_pitch_squash * tip, 1.0)
		shadow.modulate.a = lerpf(0.75, 0.45, height)


# --- Targets -----------------------------------------------------------------------

func _is_valid_target(node: Variant) -> bool:
	if not super(node):
		return false
	return _is_sector(node) or _is_listed_defender(node)


func _is_sector(node: Node) -> bool:
	return attack_sector and node.has_signal(&"sector_destroyed")


func _is_listed_defender(node: Node) -> bool:
	return String(node.scene_file_path).get_file() in target_scenes


func _compare_priority(a: Node2D, b: Node2D) -> bool:
	if target_priority != TargetPriority.CLOSEST_FIRST:
		var a_first := _is_sector(a) if target_priority == TargetPriority.SECTOR_FIRST else not _is_sector(a)
		var b_first := _is_sector(b) if target_priority == TargetPriority.SECTOR_FIRST else not _is_sector(b)
		if a_first != b_first:
			return a_first
	return _distance_to(a) < _distance_to(b)


## Best valid target: detected and inside the forward cone, or (`anywhere`) any
## valid detected one within retarget_range.
func _pick_target(anywhere: bool) -> Node2D:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var found: Array[Node2D] = []
	for candidate in _candidates:
		if not _is_valid_target(candidate):
			continue
		if anywhere:
			if _distance_to(candidate) <= retarget_range:
				found.append(candidate)
		elif _off_nose_angle(candidate) <= deg_to_rad(forward_detection_angle):
			found.append(candidate)
	if found.is_empty():
		return null
	found.sort_custom(_compare_priority)
	return found[0]


## One target at a time: locked while cruising, kept through the dive.
func _update_target() -> void:
	match drone_state:
		DroneState.CRUISING:
			var found := _pick_target(false)
			if found:
				_lock(found)
		DroneState.LOCKED:
			# `target` is dropped by the gunship when the target leaves detection or
			# the drone wraps round the screen.
			if not _is_valid_target(locked_target) or target != locked_target:
				_unlock()
		DroneState.DIVING:
			if not _is_valid_target(locked_target):
				var replacement := _pick_target(true)
				locked_target = replacement
				target = replacement
				if replacement:
					target_locked.emit(replacement)


func _lock(node: Node2D) -> void:
	locked_target = node
	target = node
	_lock_timer = lock_time
	_set_drone_state(DroneState.LOCKED)
	target_acquired.emit(node)
	target_locked.emit(node)


func _unlock() -> void:
	locked_target = null
	_drop_target()
	_set_drone_state(DroneState.CRUISING)


# --- Attack ------------------------------------------------------------------------

func _update_firing(delta: float) -> void:
	match drone_state:
		DroneState.LOCKED:
			_lock_timer -= delta
			if _lock_timer <= 0.0 and _is_valid_target(locked_target) and (
					_distance_to(locked_target) <= dive_start_range
					or _off_nose_angle(locked_target) >= deg_to_rad(dive_start_angle)):
				_begin_dive()
		DroneState.DIVING:
			if _has_hit() or _dive_time >= max_dive_time:
				_detonate()


func _begin_dive() -> void:
	_aim = _aim_point(locked_target)
	_dive_from_distance = maxf(global_position.distance_to(_aim), 1.0)
	_dive_time = 0.0
	_altitude = 1.0
	_set_drone_state(DroneState.DIVING)
	if impact_area:
		impact_area.set_deferred("monitoring", true)
	if animation_player:
		create_tween().tween_property(animation_player, "speed_scale", dive_animation_speed, dive_transition_time)
	_start_trail()
	_dive_flight_sound()
	dive_started.emit(locked_target)


## Touching the target, or at the point it is diving onto.
func _has_hit() -> bool:
	if _is_valid_target(locked_target):
		if impact_area and impact_area.monitoring and locked_target is Area2D \
				and impact_area.overlaps_area(locked_target as Area2D):
			return true
		return _distance_to(locked_target) <= impact_distance
	return global_position.distance_to(_aim) <= impact_distance


## The warhead goes off: one blast, every defender in it damaged once, then the
## drone is gone (not a kill: out of the groups without enemy_destroyed).
func _detonate() -> void:
	if drone_state == DroneState.DETONATED or state == State.DESTROYED:
		return
	_set_drone_state(DroneState.DETONATED)
	var at := global_position
	# Damage first, while the drone is still an enemy (the sector only takes enemy fire).
	var hits := _apply_blast_damage(at)
	state = State.DESTROYED
	death_processed = true
	velocity = Vector2.ZERO
	locked_target = null
	_drop_target()
	_candidates.clear()
	remove_from_group(ENEMY_GROUP)
	remove_from_group(AIR_GROUP)
	set_physics_process(false)
	_release_trail()
	_stop_flight_sound(0.0)
	if get_parent():
		BallisticEffects.play_explosion(get_parent(), at, blast_radius, explosion_shake)
	BattleAudio.play(explosion_sound_effect, self, at, 4.0)
	detonated.emit(at, hits)
	queue_free()


## Every defender whose shape is inside the blast circle, once each; the locked
## target always (it was hit).
func _apply_blast_damage(at: Vector2) -> Array[Node]:
	var hits: Array[Node] = []
	var circle := CircleShape2D.new()
	circle.radius = blast_radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, at)
	query.collision_mask = DEFENDER_LAYER
	query.collide_with_areas = true
	query.collide_with_bodies = true
	var victims: Array[Node] = []
	if _is_valid_target(locked_target):
		victims.append(locked_target)
	for result in get_world_2d().direct_space_state.intersect_shape(query, 64):
		var unit := _damageable_of(result.collider)
		if unit and unit not in victims:
			victims.append(unit)
	for unit in victims:
		if is_instance_valid(unit) and (not unit.has_method("is_alive") or unit.is_alive()):
			unit.take_damage(blast_damage, self)
			hits.append(unit)
	return hits


## The defender owning a collider (it or a parent), or null.
func _damageable_of(collider: Object) -> Node:
	var node := collider as Node
	while node:
		if node.is_in_group(DEFENDER_GROUP) and node.has_method("take_damage"):
			return node
		node = node.get_parent()
	return null


## Smoke trailing behind the diving drone (left in the world).
func _start_trail() -> void:
	if _trail or get_parent() == null:
		return
	_trail = BallisticEffects.particles(self, {
		"amount": 120, "lifetime": 1.2, "local_coords": false,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 4.0,
		"direction": Vector2.DOWN, "spread": 20.0,
		"initial_velocity_min": 10.0, "initial_velocity_max": 30.0,
		"damping_min": 6.0, "damping_max": 14.0,
		"scale_amount_min": 0.25, "scale_amount_max": 0.45,
		"scale_amount_curve": BallisticEffects.curve([Vector2(0, 0.4), Vector2(0.3, 1.0), Vector2(1, 1.5)]),
		"angle_min": -180.0, "angle_max": 180.0,
		"color_ramp": BallisticEffects.ramp([0.0, 0.1, 1.0], [Color(1.0, 0.7, 0.35, 0.8), Color(0.45, 0.42, 0.4, 0.6), Color(0.5, 0.5, 0.5, 0.0)]),
	})
	_trail.z_index = -1
	# Behind the airframe (its tail is down, +Y, before the art rotation).
	_trail.position = Vector2(0.0, 140.0)
	_trail.emitting = true


## The trail stays where it was drawn and fades after the drone is gone.
func _release_trail() -> void:
	if _trail == null or get_parent() == null:
		return
	var trail := _trail
	_trail = null
	var at := trail.global_position
	trail.reparent(get_parent())
	trail.global_position = at
	trail.emitting = false
	get_tree().create_timer(trail.lifetime + 0.2).timeout.connect(trail.queue_free)


func _set_drone_state(new_state: DroneState) -> void:
	if new_state != drone_state:
		drone_state = new_state
		drone_state_changed.emit(drone_state)


## Out of play (shot down, or caught by a DroneCatcher's net): the motors die away.
func _neutralize() -> void:
	super._neutralize()
	_stop_flight_sound(minf(death_duration, 0.6))


# --- Flight sound --------------------------------------------------------------

func _start_flight_sound() -> void:
	if flight_sound == null:
		return
	_flight_player = AudioStreamPlayer2D.new()
	_flight_player.name = "FlightSound"
	_flight_player.stream = flight_sound
	_flight_player.max_distance = flight_sound_max_distance
	_flight_player.volume_db = SILENT_DB
	# Every drone sounds a little different and none buzz in step with another.
	_flight_pitch = randf_range(0.93, 1.07)
	_flight_player.pitch_scale = _flight_pitch
	add_child(_flight_player)
	_flight_player.play(randf() * flight_sound.get_length())
	_tween_flight_sound().tween_property(_flight_player, "volume_db", flight_volume_db, 0.3)


func _dive_flight_sound() -> void:
	if _flight_player == null:
		return
	var tween := _tween_flight_sound().set_parallel()
	tween.tween_property(_flight_player, "pitch_scale", _flight_pitch * dive_pitch_scale, dive_transition_time)
	tween.tween_property(_flight_player, "volume_db", flight_volume_db + dive_volume_boost_db, dive_transition_time)


func _stop_flight_sound(fade_time: float) -> void:
	if _flight_player == null:
		return
	if fade_time <= 0.0:
		if _flight_tween:
			_flight_tween.kill()
		_flight_player.stop()
		return
	var tween := _tween_flight_sound()
	tween.tween_property(_flight_player, "volume_db", SILENT_DB, fade_time)
	tween.tween_callback(_flight_player.stop)


func _tween_flight_sound() -> Tween:
	if _flight_tween:
		_flight_tween.kill()
	_flight_tween = create_tween()
	return _flight_tween


## Shot down: the gunship's crash (a kill). No dive or blast afterwards.
func _die() -> void:
	if state == State.DESTROYED:
		return
	locked_target = null
	if impact_area:
		impact_area.set_deferred("monitoring", false)
	if _trail:
		_trail.emitting = false
	super._die()
