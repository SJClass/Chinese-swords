extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Helicopter missile launcher: an AIR enemy in WarSky that locks several ground
## defenders at once and fires a four-missile salvo at them.
##
## Built on HelicopterGunship (helicopter_gunship.gd): flight (always moving, slower
## while engaged), DetectionArea for defender areas, enemy + air groups, air-layer
## hurtbox, health/ProgressBar, death, explosion and WarSky/wave integration are all
## the gunship's. The gunship's gun settings (Combat category, gun traverse, aim
## error, firing_range) are not used by this aircraft.
##
## Salvo cycle (the flight never stops):
##   SEARCHING  closest valid defenders inside attack_range and the forward cone are
##              locked, up to max_locked_targets; each gets its own LockReticle
##   PREPARING  launch_preparation_time
##   LAUNCHING  Sprite2D_missile_1 -> 2 -> 3 -> 4, one every missile_launch_interval;
##              launch point i fires at locked target i (or, with
##              allow_multiple_missiles_per_target, cycles through the targets)
##   RELOADING  salvo_reload_time; the pylons are re-armed, then a new lock cycle
## A lock ends (and its reticle goes) when its defender is destroyed, freed, becomes
## invalid or leaves detection_range; all locks end on death or a new lock cycle.

enum SalvoState { SEARCHING, PREPARING, LAUNCHING, RELOADING }

signal salvo_state_changed(state: SalvoState)
signal targets_locked(targets: Array[Node2D])
signal missile_launched(missile: Node2D, launch_point: int, target: Node2D)

const MISSILE_SCENE := preload("res://scenes/Enemy/Helicopter Missile launcher/Missile.tscn")
const RETICLE_SCENE := preload("res://scenes/Enemy/Helicopter Missile launcher/LockReticle.tscn")
const MISSILE_FLIGHT_TEXTURE := preload("res://assets/Enemy/Helicopter Missile launcher/missile_flight.png")
const LAUNCH_POINT_NAMES := ["Sprite2D_missile_1", "Sprite2D_missile_2", "Sprite2D_missile_3", "Sprite2D_missile_4"]

@export_category("Missile Targeting")
## Defenders closer than this are locked and fired at (detection_range is larger:
## locks are held until a defender leaves detection_range).
@export_range(16.0, 2000.0, 1.0, "suffix:px") var attack_range := 380.0
## How many defenders can be locked at the same time (one missile each).
@export_range(1, 16, 1) var max_locked_targets := 4
## Fire the launch points without a target of their own at the locked targets again.
@export var allow_multiple_missiles_per_target := false

@export_category("Missile Attack")
@export var missile_scene: PackedScene = MISSILE_SCENE
## Delay between two missiles of a salvo.
@export_range(0.02, 2.0, 0.01, "suffix:s") var missile_launch_interval := 0.18
## Time from locking the targets to the first launch.
@export_range(0.0, 5.0, 0.05, "suffix:s") var launch_preparation_time := 0.5
## Time after a salvo before the next lock cycle.
@export_range(0.1, 30.0, 0.1, "suffix:s") var salvo_reload_time := 4.0
@export_range(0.0, 1000.0, 1.0) var missile_damage := 40.0
## Speed off the rail.
@export_range(10.0, 2000.0, 5.0, "suffix:px/s") var missile_speed := 140.0
@export_range(0.0, 3000.0, 10.0, "suffix:px/s²") var missile_acceleration := 380.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var missile_max_speed := 480.0
## How fast a missile turns onto its target (it grows during the flight).
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var missile_turn_speed := 120.0
## Missiles leave angled this far outwards from the flight direction (left pylons to
## the left, right pylons to the right), so they curve in onto their targets.
@export_range(0.0, 90.0, 1.0, "suffix:°") var missile_launch_angle := 35.0
## A missile that hits nothing self-destructs after this long.
@export_range(0.5, 15.0, 0.1, "suffix:s") var missile_lifetime := 4.0

@export_category("Flight Sound")
## Rotor chop, heard the whole time the helicopter flies (none = silent).
@export var flight_sound: AudioStream = preload("res://audio/vehicles/heli_missile_rotor_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var flight_volume_db := -8.0
## Distance (world pixels) at which the helicopter can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var flight_sound_max_distance := 1800.0

const SILENT_DB := -60.0

var salvo_state := SalvoState.SEARCHING
var locked_targets: Array[Node2D] = []

var _reticles := {}  # target instance id -> reticle
var _launch_points: Array[Sprite2D] = []
var _salvo_targets: Array[Node2D] = []
var _salvo_index := 0
var _salvo_timer := 0.0
var _flight_player: AudioStreamPlayer2D
var _flight_tween: Tween


func _init() -> void:
	# A wider forward cone than the gunship: missiles curve in from the sides.
	forward_detection_angle = 70.0
	detection_range = 450.0


func _ready() -> void:
	super._ready()
	_start_flight_sound()


## No guns: the launch points are the four missile pylons.
func _find_guns() -> void:
	_launch_points.clear()
	for point_name in LAUNCH_POINT_NAMES:
		var point := get_node_or_null(point_name) as Sprite2D
		if point == null:
			push_warning("%s: missile launch point %s is missing." % [name, point_name])
			continue
		_launch_points.append(point)


# --- Locks -----------------------------------------------------------------------

## Drops locks that are no longer valid (each with its reticle). New locks are only
## made when a salvo cycle starts (_update_firing).
func _update_target() -> void:
	for i in range(locked_targets.size() - 1, -1, -1):
		var locked := locked_targets[i]
		if not _is_valid_target(locked) or locked not in _candidates \
				or global_position.distance_to(_aim_point(locked)) > detection_range:
			_unlock(i)


## Closest valid defenders in the forward cone and inside attack_range, nearest first.
func _select_targets() -> Array[Node2D]:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var found: Array[Node2D] = []
	for candidate in _candidates:
		if _is_valid_target(candidate) and _distance_to(candidate) <= attack_range \
				and _off_nose_angle(candidate) <= deg_to_rad(forward_detection_angle):
			found.append(candidate)
	found.sort_custom(func(a: Node2D, b: Node2D) -> bool: return _distance_to(a) < _distance_to(b))
	return found.slice(0, max_locked_targets)


func _lock(targets: Array[Node2D]) -> void:
	_clear_locks()
	for node in targets:
		locked_targets.append(node)
		var reticle: Node2D = RETICLE_SCENE.instantiate()
		reticle.lock_onto(node)
		add_child(reticle)
		_reticles[node.get_instance_id()] = reticle
	targets_locked.emit(locked_targets.duplicate())


func _unlock(index: int) -> void:
	var node := locked_targets[index]
	locked_targets.remove_at(index)
	var id := node.get_instance_id() if is_instance_valid(node) else -1
	for key in _reticles.keys():
		if key == id or not is_instance_valid(_reticles[key]) or not is_instance_valid(instance_from_id(key)):
			if is_instance_valid(_reticles[key]):
				_reticles[key].queue_free()
			_reticles.erase(key)


func _clear_locks() -> void:
	locked_targets.clear()
	for reticle in _reticles.values():
		if is_instance_valid(reticle):
			reticle.queue_free()
	_reticles.clear()


# --- Flight while engaged -------------------------------------------------------------

## Engaged (slower flight) while targets are locked or a salvo is being fired.
func _update_state() -> void:
	var engaged := not locked_targets.is_empty() or salvo_state == SalvoState.PREPARING or salvo_state == SalvoState.LAUNCHING
	state = State.ATTACKING if engaged else State.FLYING


## Leans towards the middle of the locked defenders (not towards each in turn).
func _flight_focus() -> Variant:
	if locked_targets.is_empty():
		return null
	var sum := Vector2.ZERO
	for node in locked_targets:
		sum += _aim_point(node)
	return sum / locked_targets.size()


## aiming_speed sets how fast it turns towards its locked targets.
func _turn_rate() -> float:
	return aiming_speed if not locked_targets.is_empty() else turn_speed


func _update_guns(_delta: float) -> void:
	pass


# --- Salvo -----------------------------------------------------------------------------

func _update_firing(delta: float) -> void:
	_salvo_timer -= delta
	match salvo_state:
		SalvoState.SEARCHING:
			var targets := _select_targets()
			if not targets.is_empty():
				_lock(targets)
				_salvo_targets = _assign_targets()
				_salvo_index = 0
				_salvo_timer = launch_preparation_time
				_set_salvo_state(SalvoState.PREPARING)
		SalvoState.PREPARING:
			if _salvo_timer <= 0.0:
				_salvo_timer = 0.0
				_set_salvo_state(SalvoState.LAUNCHING)
		SalvoState.LAUNCHING:
			while _salvo_timer <= 0.0 and _salvo_index < _launch_points.size():
				_launch_from(_salvo_index)
				_salvo_index += 1
				_salvo_timer += missile_launch_interval
			if _salvo_index >= _launch_points.size():
				_salvo_timer = salvo_reload_time
				_set_salvo_state(SalvoState.RELOADING)
		SalvoState.RELOADING:
			if _salvo_timer <= 0.0:
				_rearm()
				_clear_locks()
				_set_salvo_state(SalvoState.SEARCHING)


## The salvo's plan, fixed when it starts: launch point i -> locked target i.
func _assign_targets() -> Array[Node2D]:
	var plan: Array[Node2D] = []
	for i in _launch_points.size():
		if i < locked_targets.size():
			plan.append(locked_targets[i])
		elif allow_multiple_missiles_per_target and not locked_targets.is_empty():
			plan.append(locked_targets[i % locked_targets.size()])
		else:
			plan.append(null)
	return plan


## Fires launch point `index` at its planned target. If that target is gone, another
## locked target is used when allowed; otherwise the point keeps its missile.
func _launch_from(index: int) -> void:
	var target: Node2D = _salvo_targets[index] if index < _salvo_targets.size() else null
	if not _is_valid_target(target) or target not in locked_targets:
		target = null
		if allow_multiple_missiles_per_target and not locked_targets.is_empty():
			target = locked_targets[index % locked_targets.size()]
	if target == null or missile_scene == null:
		return
	var point := _launch_points[index]
	var missile: Node2D = missile_scene.instantiate()
	if missile.has_method("configure"):
		missile.configure(missile_damage, missile_speed, missile_acceleration, missile_max_speed, missile_turn_speed, missile_lifetime)
	# Interceptors (AntiAirDefenceSystem) may shoot it down.
	if missile.has_method("mark_as_air_threat"):
		missile.mark_as_air_threat()
	# Same draw level as the aircraft, added after it: visible as it leaves the pylon.
	missile.z_index = z_index
	get_parent().add_child(missile)
	# Left pylons send their missile out to the left of the flight path, right ones to the right.
	var side := signf(point.position.x) if point.position.x != 0.0 else 1.0
	var direction := Vector2.from_angle(heading + side * deg_to_rad(missile_launch_angle))
	missile.launch(point, direction, 0.0, target, MISSILE_FLIGHT_TEXTURE)
	_play_launch_animation(point)
	missile_launched.emit(missile, index, target)


## The pylon kicks back and empties (it is re-armed after the reload).
func _play_launch_animation(point: Sprite2D) -> void:
	var rest := point.position
	var kick := create_tween()
	kick.tween_property(point, "position", rest + Vector2(0.0, 10.0), 0.06)
	kick.tween_callback(point.hide)
	kick.tween_property(point, "position", rest, 0.0)


func _rearm() -> void:
	for point in _launch_points:
		if not point.visible:
			point.show()
			point.modulate.a = 0.0
			create_tween().tween_property(point, "modulate:a", 1.0, 0.35)


func _set_salvo_state(new_state: SalvoState) -> void:
	if new_state != salvo_state:
		salvo_state = new_state
		salvo_state_changed.emit(salvo_state)


# --- Death -------------------------------------------------------------------------

## The gunship's death (stop, leave groups, report once, explode), plus: every lock
## and reticle goes and no further missile is launched. Missiles already in the air
## fly on by themselves.
func _die() -> void:
	if state == State.DESTROYED:
		return
	_clear_locks()
	_salvo_targets.clear()
	super._die()


# --- Flight sound --------------------------------------------------------------

func _start_flight_sound() -> void:
	if flight_sound == null:
		return
	_flight_player = AudioStreamPlayer2D.new()
	_flight_player.name = "FlightSound"
	_flight_player.stream = flight_sound
	_flight_player.max_distance = flight_sound_max_distance
	_flight_player.volume_db = SILENT_DB
	# Two helicopters never chop in step.
	_flight_player.pitch_scale = randf_range(0.93, 1.07)
	add_child(_flight_player)
	_flight_player.play(randf() * flight_sound.get_length())
	_fade_flight_sound(flight_volume_db, 0.6)


func _fade_flight_sound(volume_db: float, duration: float, on_done := Callable()) -> void:
	if _flight_player == null:
		return
	if _flight_tween:
		_flight_tween.kill()
	_flight_tween = create_tween()
	_flight_tween.tween_property(_flight_player, "volume_db", volume_db, duration)
	if on_done.is_valid():
		_flight_tween.tween_callback(on_done)


## Out of play (shot down, or caught by a DroneCatcher's net): the rotor dies away.
func _neutralize() -> void:
	super._neutralize()
	if _flight_player:
		_fade_flight_sound(SILENT_DB, minf(death_duration, 0.8), _flight_player.stop)
