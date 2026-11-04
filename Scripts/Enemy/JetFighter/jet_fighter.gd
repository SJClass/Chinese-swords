extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Jet fighter: an AIR enemy in WarSky that makes fly-by missile attacks.
##
## Built on HelicopterGunship (helicopter_gunship.gd): flight along its course with
## wrap-around at the screen edge, DetectionArea, enemy + air groups, air-layer
## hurtbox, health/ProgressBar, death, explosion and WarSky/wave integration. The
## jet differs in that it
##   - flies at a constant flying_speed, never slowing and never steering towards
##     targets (only a slight weave), its nose along its flight direction
##   - attacks only ANTI-AIR defenders (turrets whose target_domains include Air:
##     AntiAirCraftGun, AntiAirCraftMissile, AntiAirDefenceSystem and future ones)
##     and the sector (the defender with the sector_destroyed signal), and only
##     between min_attack_range and max_attack_range, inside its forward cone
##   - fires guided missiles (Missile.tscn, missile_flight.png) from
##     Sprite2D_Missile_1..4, all at once or one after another, then re-arms for
##     missile_reload_time
## The gunship's gun settings (Combat category, gun traverse, aim error,
## firing_range, attack_flying_speed) are not used by the jet.
##
## Cycle (the flight never changes):
##   SEARCHING  valid targets in the attack band are locked in priority order, one
##              missile each (allow_multiple_missiles_per_target: the other loaded
##              missiles go to them again)
##   LAUNCHING  Simultaneous: all loaded missiles leave in the same frame.
##              Sequential: at least missile_launch_interval apart; each new target
##              entering the band gets the next missile, and extra missiles only go
##              to engaged targets when no other valid target is coming up ahead,
##              so the salvo is spread over the fly-by
##   RELOADING  missile_reload_time, the pylons are re-armed, then SEARCHING again

enum JetState { SEARCHING, LAUNCHING, RELOADING }
enum FireMode { SIMULTANEOUS, SEQUENTIAL }
enum TargetPriority { AIR_DEFENCE_FIRST, SECTOR_FIRST, CLOSEST_FIRST }

signal jet_state_changed(state: JetState)
signal targets_locked(targets: Array[Node2D])
signal missile_launched(missile: Node2D, launch_point: int, target: Node2D)

const MISSILE_SCENE := preload("res://scenes/Enemy/Helicopter Missile launcher/Missile.tscn")
const MISSILE_FLIGHT_TEXTURE := preload("res://assets/Enemy/Helicopter Missile launcher/missile_flight.png")
const LAUNCH_POINT_NAMES := ["Sprite2D_Missile_1", "Sprite2D_Missile_2", "Sprite2D_Missile_3", "Sprite2D_Missile_4"]
## A turret's target_domains bit for aircraft (turret.gd TARGET_AIR).
const TARGET_AIR := 2

@export_category("Jet Targeting")
## Targets closer than this are not attacked (the jet is past them / too close).
@export_range(0.0, 2000.0, 1.0, "suffix:px") var min_attack_range := 140.0
## Targets farther than this are not attacked (detection_range should be larger).
@export_range(16.0, 3000.0, 1.0, "suffix:px") var max_attack_range := 480.0
@export var target_priority: TargetPriority = TargetPriority.AIR_DEFENCE_FIRST

@export_category("Jet Missiles")
@export var missile_scene: PackedScene = MISSILE_SCENE
@export var missile_fire_mode: FireMode = FireMode.SEQUENTIAL
## Delay between missiles in Sequential mode.
@export_range(0.02, 2.0, 0.01, "suffix:s") var missile_launch_interval := 0.12
## Re-arm time after all four missiles have left. The jet keeps flying meanwhile.
@export_range(0.5, 60.0, 0.1, "suffix:s") var missile_reload_time := 9.0
## Missiles without a target of their own go to the locked targets again (each
## target first gets one missile before any gets a second).
@export var allow_multiple_missiles_per_target := true
@export_range(0.0, 1000.0, 1.0) var missile_damage := 25.0
## Speed off the rail.
@export_range(10.0, 3000.0, 5.0, "suffix:px/s") var missile_speed := 240.0
@export_range(0.0, 4000.0, 10.0, "suffix:px/s²") var missile_acceleration := 600.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var missile_max_speed := 600.0
## How fast a missile turns onto its target (it grows during the flight).
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var missile_turn_speed := 150.0
## Missiles leave angled this far outwards from the flight direction (left wing to
## the left, right wing to the right), so they curve in onto their targets.
@export_range(0.0, 90.0, 1.0, "suffix:°") var missile_launch_angle := 25.0
@export_range(0.5, 15.0, 0.1, "suffix:s") var missile_lifetime := 4.0
@export_range(50.0, 5000.0, 10.0, "suffix:px") var missile_max_distance := 1300.0

@export_category("Flight Sound")
## Jet roar, heard the whole time the fighter flies (none = silent).
@export var flight_sound: AudioStream = preload("res://audio/vehicles/jet_fighter_flight_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var flight_volume_db := -8.0
## Distance (world pixels) at which the fighter can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var flight_sound_max_distance := 2400.0

var jet_state := JetState.SEARCHING
var locked_targets: Array[Node2D] = []

var _launch_points: Array[Sprite2D] = []
var _salvo_plan: Array = []  # [launch point index, target]
var _plan_index := 0
var _timer := 0.0
## target instance id -> missiles fired at it since the last reload.
var _engaged := {}
var _flight_player: AudioStreamPlayer2D
var _flight_tween: Tween

const SILENT_DB := -60.0


func _init() -> void:
	flying_speed = 230.0
	weave_degrees = 1.5
	weave_period = 9.0
	max_heading_deviation = 4.0
	bank_degrees = 3.0
	hover_bob_pixels = 0.0
	turn_speed = 20.0
	forward_detection_angle = 80.0
	detection_range = 760.0  # sees well beyond max_attack_range: targets coming up are waited for
	max_health = 260.0


func _find_body_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D_jet") as Sprite2D


## No guns: the launch points are the four missiles under the wings.
func _find_guns() -> void:
	_launch_points.clear()
	for point_name in LAUNCH_POINT_NAMES:
		var point := find_child(point_name, true, false) as Sprite2D
		if point == null:
			push_warning("%s: missile point %s is missing." % [name, point_name])
			continue
		_launch_points.append(point)


# --- Flight: constant speed, straight ------------------------------------------------

## Always cruising: the speed never drops while attacking or reloading.
func _update_state() -> void:
	state = State.FLYING


## The jet never steers towards its targets (the missiles do the steering).
func _flight_focus() -> Variant:
	return null


func _update_guns(_delta: float) -> void:
	pass


# --- Targets -------------------------------------------------------------------------

## Valid jet targets: anti-air defenders and the sector.
func _is_valid_target(node: Variant) -> bool:
	if not super(node):
		return false
	return _is_sector(node) or _is_air_defence(node)


func _is_air_defence(node: Node) -> bool:
	return "target_domains" in node and (int(node.get("target_domains")) & TARGET_AIR) != 0


func _is_sector(node: Node) -> bool:
	return node.has_signal(&"sector_destroyed")


## Inside the attack band (min..max) and the forward cone.
func _in_attack_window(node: Node2D) -> bool:
	var distance := _distance_to(node)
	return distance >= min_attack_range and distance <= max_attack_range \
		and _off_nose_angle(node) <= deg_to_rad(forward_detection_angle)


## Valid targets in the attack window, in target_priority order.
func _attackable_targets() -> Array[Node2D]:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var found: Array[Node2D] = []
	for candidate in _candidates:
		if _is_valid_target(candidate) and _in_attack_window(candidate):
			found.append(candidate)
	found.sort_custom(_compare_priority)
	return found


func _compare_priority(a: Node2D, b: Node2D) -> bool:
	if target_priority != TargetPriority.CLOSEST_FIRST:
		var a_first := _is_sector(a) if target_priority == TargetPriority.SECTOR_FIRST else _is_air_defence(a)
		var b_first := _is_sector(b) if target_priority == TargetPriority.SECTOR_FIRST else _is_air_defence(b)
		if a_first != b_first:
			return a_first
	return _distance_to(a) < _distance_to(b)


## Locks are re-checked every frame: a target that died, became invalid or left the
## attack window is dropped (missiles already in flight keep guiding themselves).
func _update_target() -> void:
	for i in range(locked_targets.size() - 1, -1, -1):
		if not _is_valid_target(locked_targets[i]) or not _in_attack_window(locked_targets[i]):
			locked_targets.remove_at(i)
	target = locked_targets[0] if not locked_targets.is_empty() else null


# --- Missiles --------------------------------------------------------------------------

func _update_firing(delta: float) -> void:
	_timer -= delta
	match jet_state:
		JetState.SEARCHING:
			if _lock_targets():
				_plan_index = 0
				_timer = maxf(_timer, 0.0)  # never sooner than the interval after the last missile
				_set_jet_state(JetState.LAUNCHING)
		JetState.LAUNCHING:
			while _plan_index < _salvo_plan.size() and (_timer <= 0.0 or missile_fire_mode == FireMode.SIMULTANEOUS):
				_launch(_salvo_plan[_plan_index][0], _salvo_plan[_plan_index][1])
				_plan_index += 1
				_timer += missile_launch_interval
			if _plan_index >= _salvo_plan.size():
				if _launch_points.any(func(p: Sprite2D) -> bool: return p.visible):
					_set_jet_state(JetState.SEARCHING)  # missiles left for the next targets
				else:
					_timer = missile_reload_time
					_set_jet_state(JetState.RELOADING)
		JetState.RELOADING:
			if _timer <= 0.0:
				_rearm()
				_engaged.clear()
				_set_jet_state(JetState.SEARCHING)


## Locks attackable targets and plans the launches: first every target not yet
## engaged since the last reload gets one missile (priority order); the remaining
## loaded missiles go to the attackable targets again only with
## allow_multiple_missiles_per_target and when no other valid target is coming up
## ahead (detected, in the forward cone, not yet in the attack band).
func _lock_targets() -> bool:
	var loaded: Array[int] = []
	for i in _launch_points.size():
		if _launch_points[i].visible:
			loaded.append(i)
	if loaded.is_empty():
		return false
	var found := _attackable_targets()
	var fresh: Array[Node2D] = found.filter(func(n: Node2D) -> bool: return not _engaged.has(n.get_instance_id()))
	locked_targets = fresh.slice(0, loaded.size())
	var wait_for_more := missile_fire_mode == FireMode.SEQUENTIAL and _targets_coming_up()
	if locked_targets.size() < loaded.size() and allow_multiple_missiles_per_target and not found.is_empty() \
			and not wait_for_more:
		var repeat := found.duplicate()
		repeat.sort_custom(func(a: Node2D, b: Node2D) -> bool: return _engaged.get(a.get_instance_id(), 0) < _engaged.get(b.get_instance_id(), 0))
		var n := 0
		while locked_targets.size() < loaded.size():
			locked_targets.append(repeat[n % repeat.size()])
			n += 1
	_salvo_plan.clear()
	if locked_targets.is_empty():
		return false
	for n in mini(loaded.size(), locked_targets.size()):
		_salvo_plan.append([loaded[n], locked_targets[n]])
	target = locked_targets[0]
	targets_locked.emit(locked_targets.duplicate())
	return true


## Valid targets detected ahead that are still beyond max_attack_range.
func _targets_coming_up() -> bool:
	for candidate in _candidates:
		if is_instance_valid(candidate) and _is_valid_target(candidate) \
				and _off_nose_angle(candidate) <= deg_to_rad(forward_detection_angle) \
				and _distance_to(candidate) > max_attack_range:
			return true
	return false


## One missile from launch point `index`. A target that is no longer attackable is
## replaced by another locked one; with none left the missile stays on the wing.
func _launch(index: int, planned: Node2D) -> void:
	var aim_at: Node2D = planned if _is_valid_target(planned) and _in_attack_window(planned) else null
	if aim_at == null and not locked_targets.is_empty() and allow_multiple_missiles_per_target:
		aim_at = locked_targets[0]
	if aim_at == null or missile_scene == null:
		return
	var point := _launch_points[index]
	var missile: Node2D = missile_scene.instantiate()
	if missile.has_method("configure"):
		missile.configure(missile_damage, missile_speed, missile_acceleration, missile_max_speed, missile_turn_speed, missile_lifetime)
	if missile.has_method("mark_as_air_threat"):
		missile.mark_as_air_threat()  # anti-air defence systems may intercept it
	missile.z_index = z_index
	get_parent().add_child(missile)
	var side := signf(point.position.x) if point.position.x != 0.0 else 1.0
	var direction := Vector2.from_angle(heading + side * deg_to_rad(missile_launch_angle))
	# The flying missile is as long on screen as the one on the wing.
	var length := point.texture.get_height() * absf(point.global_scale.y) if point.texture else 50.0
	var flight_scale := Vector2.ONE * (length / MISSILE_FLIGHT_TEXTURE.get_height())
	missile.launch_with_texture(MISSILE_FLIGHT_TEXTURE, flight_scale, point.global_position, direction, missile_max_distance, aim_at)
	point.hide()
	_engaged[aim_at.get_instance_id()] = _engaged.get(aim_at.get_instance_id(), 0) + 1
	missile_launched.emit(missile, index, aim_at)


func _rearm() -> void:
	for point in _launch_points:
		if not point.visible:
			point.show()
			point.modulate.a = 0.0
			create_tween().tween_property(point, "modulate:a", 1.0, 0.4)


func _set_jet_state(new_state: JetState) -> void:
	if new_state != jet_state:
		jet_state = new_state
		jet_state_changed.emit(jet_state)


func _ready() -> void:
	super._ready()
	_start_flight_sound()


# --- Flight sound --------------------------------------------------------------

func _start_flight_sound() -> void:
	if flight_sound == null:
		return
	_flight_player = AudioStreamPlayer2D.new()
	_flight_player.name = "FlightSound"
	_flight_player.stream = flight_sound
	_flight_player.max_distance = flight_sound_max_distance
	_flight_player.volume_db = SILENT_DB
	# Two fighters never roar in step.
	_flight_player.pitch_scale = randf_range(0.95, 1.05)
	add_child(_flight_player)
	_flight_player.play(randf() * flight_sound.get_length())
	_fade_flight_sound(flight_volume_db, 0.5)


func _fade_flight_sound(volume_db: float, duration: float, on_done := Callable()) -> void:
	if _flight_player == null:
		return
	if _flight_tween:
		_flight_tween.kill()
	_flight_tween = create_tween()
	_flight_tween.tween_property(_flight_player, "volume_db", volume_db, duration)
	if on_done.is_valid():
		_flight_tween.tween_callback(on_done)


## Out of play (shot down, or caught by a DroneCatcher's net): the engine dies away.
func _neutralize() -> void:
	super._neutralize()
	if _flight_player:
		_fade_flight_sound(SILENT_DB, minf(death_duration, 0.8), _flight_player.stop)


## The gunship's death (stop, leave groups, report once, explode), plus: no lock and
## no further launch. Missiles already in flight continue on their own.
func _die() -> void:
	if state == State.DESTROYED:
		return
	locked_targets.clear()
	_salvo_plan.clear()
	super._die()
