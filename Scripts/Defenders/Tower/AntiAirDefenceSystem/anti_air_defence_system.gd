@tool
extends "res://Scripts/Defenders/Tower/AntiAirCraftMissile/anti_air_craft_missile.gd"
## Anti-air defence system: the heavy version of AntiAirCraftMissile. A ground
## defender (WarGround) that locks up to four air targets in WarSky (aircraft AND
## enemy missiles in flight) and fires its four missiles one after another.
##
## Reused from AntiAirCraftMissile (-> AntiAirCraftGun -> MG -> turret): air-only
## detection, detection_range / attack_range / aim_radius / aiming_speed, smooth
## turning of Sprite2D_launcher (faces up), health, ProgressBar, destruction and the
## guided missiles (InterceptorMissile.tscn inherits its AAMissile.tscn: same
## guidance, exhaust, impact and damage, and it can also hit air threats).
##
## Targets (all must be in attack_range to be locked):
##   aircraft        "air_enemy" group, hurtbox on the air layer (3)
##   enemy missiles  "air_enemy_projectile" group on layer 5 (marked by the aircraft
##                   that fire them), still flying at a target of theirs
## Priority (prioritize_enemy_missiles on): enemy missiles first, the one closest to
## its target first; then aircraft, closest first. The launcher aims at the first.
##
## Cycle:
##   IDLE        nothing to engage                Sprite2D_launcher idle
##   ENGAGED     aiming at the first target       Active_Launch (kept while engaged)
##   LAUNCHING   lock up to max_locked_targets (one per loaded slot), the loaded slots
##               fire in order 1..4, one every missile_launch_interval, slot -> its
##               locked target. A target that already has an interceptor flying at it
##               is not locked again (unless allow_multiple_missiles_per_target).
##   RELOADING   once all four slots are empty: Missile_Activation plays; its length
##               IS the reload time; nothing fires until the animation has finished
## Slots not needed in a salvo keep their missile, ready for the next threat (e.g.
## missiles fired by an aircraft that has just been engaged).

enum DefenceState { IDLE, ENGAGED, LAUNCHING, RELOADING }

signal defence_state_changed(state: DefenceState)
signal targets_locked(targets: Array[Node2D])
signal interceptor_fired(missile: Node2D, slot: int, target: Node2D)

const INTERCEPTOR_SCENE := preload("res://scenes/Defenders/Tower/AntiAirDefenceSystem/InterceptorMissile.tscn")
const SAM_FLIGHT_TEXTURE := preload("res://assets/Defenders/Tower/AntiAirDefenceSystem/sam_missile.png")
const SLOT_NAMES := ["Sprite2D_missile_1", "Sprite2D_missile_2", "Sprite2D_missile_3", "Sprite2D_missile_4"]
const ENGAGED_ANIMATION := &"Active_Launch"
const RELOAD_ANIMATION := &"Missile_Activation"
## Enemy missiles that can be shot down (see missile.gd mark_as_air_threat()).
const AIR_THREAT_GROUP := &"air_enemy_projectile"
const AIR_THREAT_LAYER := 1 << 4

@export_category("Defence System")
## How many different targets one salvo can lock (one missile each).
@export_range(1, 8, 1) var max_locked_targets := 4
## Slots without a target of their own fire at the locked targets again.
@export var allow_multiple_missiles_per_target := false
## Enemy missiles before aircraft (the one closest to its target first).
@export var prioritize_enemy_missiles := true
## Delay between the missiles of a salvo.
@export_range(0.02, 2.0, 0.01, "suffix:s") var missile_launch_interval := 0.2
## Plays Active_Launch on Sprite2D_launcher.
@export var launcher_animation_player: AnimationPlayer
## Plays Missile_Activation (the reload) on the four missile slots.
@export var reload_animation_player: AnimationPlayer

var defence_state := DefenceState.IDLE
var locked_targets: Array[Node2D] = []

## The current salvo: [slot index, target] pairs, fired in order.
var _salvo_plan: Array = []
var _plan_index := 0
var _loaded_frame := 0
var _loaded: Array[bool] = []
## Interceptors in the air: [missile, target].
var _in_flight: Array = []


func _init() -> void:
	super()  # the AA missile launcher's defaults (Air only, Inspector names -> turret)
	missile_scene = INTERCEPTOR_SCENE
	# Aircraft in SkyLevel_3 first, then SkyLevel_2 (enemy missiles in flight are
	# threats, not aircraft: no layer rule for them).
	target_layers = ["SkyLevel_3", "SkyLevel_2"]
	prioritize_target_layers = true
	detection_range = 560.0
	attack_range = 500.0
	aiming_speed = 160.0
	missile_speed = 160.0
	missile_acceleration = 700.0
	missile_max_speed = 640.0
	missile_turn_speed = 170.0
	missile_damage = 80.0
	missile_launch_spread = 10.0
	missile_max_distance = 1100.0
	max_health = 320.0


## The AA missile launcher's two-missile settings are replaced here: the reload is
## the Missile_Activation animation, targets come from max_locked_targets.
func _validate_property(property: Dictionary) -> void:
	super(property)
	if property.name in [&"max_targets", &"missile_launch_delay", &"missile_reload_time", &"launch_pad_animation_player"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	gun = $Sprite2D_Base/Sprite2D_launcher
	base = $Sprite2D_Base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _missile_point_names() -> Array:
	return SLOT_NAMES


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	# Air threats too (aircraft hurtboxes are already on the mask).
	detection_area.collision_mask |= AIR_THREAT_LAYER
	# Slots start loaded: the last frame of their sheet (where Missile_Activation ends).
	for point in _missile_points:
		_loaded_frame = point.hframes * point.vframes - 1
		point.frame = _loaded_frame
		_loaded.append(true)
	if reload_animation_player:
		reload_animation_player.animation_finished.connect(_on_reload_animation_finished)
	gun.frame = 0


## Seconds a reload takes: Missile_Activation's length at its playback speed.
func get_reload_time() -> float:
	if reload_animation_player == null or not reload_animation_player.has_animation(RELOAD_ANIMATION):
		return 0.0
	var speed := absf(reload_animation_player.speed_scale) if reload_animation_player.speed_scale != 0.0 else 1.0
	return reload_animation_player.get_animation(RELOAD_ANIMATION).length / speed


# --- Targets: aircraft and enemy missiles ---------------------------------------------

## An air-layer area's aircraft (AntiAirCraftGun), or the enemy missile itself.
func _aircraft_of(area: Area2D) -> Node2D:
	if area.is_in_group(AIR_THREAT_GROUP):
		return area
	return super(area)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(AIR_THREAT_GROUP):
		if body not in _bodies_in_range:
			_bodies_in_range.append(body)
		return
	super(body)


func _is_valid_target(body: Variant) -> bool:
	if is_instance_valid(body) and body.is_in_group(AIR_THREAT_GROUP):
		return _is_live_threat(body)
	return super(body)


## An enemy missile still in flight towards a target of its own.
func _is_live_threat(missile: Node2D) -> bool:
	if not missile.is_inside_tree() or missile.is_queued_for_deletion():
		return false
	if missile.has_method("is_alive") and not missile.is_alive():
		return false
	return not missile.has_method("get_target") or missile.get_target() != null


## Valid targets in priority order (see the header).
func _priority_targets() -> Array[Node2D]:
	for i in range(_bodies_in_range.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_in_range[i]):
			_bodies_in_range.remove_at(i)
	var threats: Array[Node2D] = []
	var aircraft: Array[Node2D] = []
	for body in _bodies_in_range:
		if not _is_valid_target(body):
			continue
		if body.is_in_group(AIR_THREAT_GROUP):
			threats.append(body)
		else:
			aircraft.append(body)
	threats.sort_custom(func(a: Node2D, b: Node2D) -> bool: return _threat_distance(a) < _threat_distance(b))
	aircraft.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		var ra := _target_rank(a)
		var rb := _target_rank(b)
		return ra < rb if ra != rb else _distance(a) < _distance(b))
	var ordered: Array[Node2D] = []
	if prioritize_enemy_missiles:
		ordered.append_array(threats)
		ordered.append_array(aircraft)
	else:
		ordered.append_array(threats + aircraft)
		ordered.sort_custom(func(a: Node2D, b: Node2D) -> bool:
			var ra := _target_rank(a)
			var rb := _target_rank(b)
			return ra < rb if ra != rb else _distance(a) < _distance(b))
	return ordered


func _distance(node: Node2D) -> float:
	return gun.global_position.distance_to(node.global_position)


## How close an enemy missile is to hitting its own target.
func _threat_distance(missile: Node2D) -> float:
	var aimed_at: Node2D = missile.get_target() if missile.has_method("get_target") else null
	return missile.global_position.distance_to(aimed_at.global_position) if is_instance_valid(aimed_at) else INF


## The launcher aims at the most important target; during a salvo it stays on it.
func _find_target() -> Node2D:
	var ordered := _priority_targets()
	return ordered[0] if not ordered.is_empty() else null


func _update_target() -> void:
	if defence_state == DefenceState.LAUNCHING and _is_valid_target(target):
		return
	var best := _find_target()
	if best != target:
		var had := target != null
		_set_target(best)
		if best:
			target_acquired.emit(best)
		elif had:
			target_lost.emit()


# --- Salvo and reload ----------------------------------------------------------------

func _update_firing(delta: float) -> void:
	_launch_timer -= delta
	match defence_state:
		DefenceState.RELOADING:
			pass  # ends when Missile_Activation finishes (_on_reload_animation_finished)
		DefenceState.LAUNCHING:
			while _launch_timer <= 0.0 and _plan_index < _salvo_plan.size():
				_launch_slot(_salvo_plan[_plan_index][0], _salvo_plan[_plan_index][1])
				_plan_index += 1
				_launch_timer += missile_launch_interval
			if _plan_index >= _salvo_plan.size():
				if _loaded.has(true):
					_set_defence_state(DefenceState.ENGAGED if target else DefenceState.IDLE)
				else:
					_start_reload()
		_:
			if _ready_to_launch() and _lock_targets():
				_plan_index = 0
				_launch_timer = 0.0
				_set_defence_state(DefenceState.LAUNCHING)
			else:
				_set_defence_state(DefenceState.ENGAGED if target else DefenceState.IDLE)
	_update_engaged_animation()


## Locks up to max_locked_targets (in attack_range, priority order, one per loaded
## slot) and fixes the salvo's plan: the n-th loaded slot -> the n-th locked target
## (with allow_multiple_missiles_per_target the remaining loaded slots cycle through
## the locked targets). Returns false when there is nothing to lock.
func _lock_targets() -> bool:
	var slots: Array[int] = []
	for i in _loaded.size():
		if _loaded[i]:
			slots.append(i)
	locked_targets.clear()
	for node in _priority_targets():
		if locked_targets.size() >= mini(max_locked_targets, slots.size()):
			break
		if _distance(node) <= attack_range and (allow_multiple_missiles_per_target or not _has_interceptor_on(node)):
			locked_targets.append(node)
	_salvo_plan.clear()
	if locked_targets.is_empty():
		return false
	for n in slots.size():
		if n < locked_targets.size():
			_salvo_plan.append([slots[n], locked_targets[n]])
		elif allow_multiple_missiles_per_target:
			_salvo_plan.append([slots[n], locked_targets[n % locked_targets.size()]])
	targets_locked.emit(locked_targets.duplicate())
	return true


## Whether one of this system's interceptors is still flying at `node`.
func _has_interceptor_on(node: Node2D) -> bool:
	for i in range(_in_flight.size() - 1, -1, -1):
		var missile = _in_flight[i][0]
		if not is_instance_valid(missile) or missile._exploded:
			_in_flight.remove_at(i)
		elif _in_flight[i][1] == node:
			return true
	return false


## Fires slot `index` at its planned target. A target that is gone by then is
## replaced by another live locked one when allowed; otherwise the slot stays loaded.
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
	missile.z_as_relative = false
	missile.z_index = 40
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(missile)
	# Outer slots leave a little more off the launcher's direction than inner ones.
	var outer := absf(_missile_points[-1].position.x) if _missile_points[-1].position.x != 0.0 else 1.0
	var offset := clampf(point.position.x / outer, -1.0, 1.0) * deg_to_rad(missile_launch_spread)
	var direction := Vector2.from_angle(_shot_angle() + offset)
	missile.launch(point, direction, missile_max_distance, aim_at, SAM_FLIGHT_TEXTURE)
	point.frame = 0  # empty tube
	_loaded[index] = false
	_in_flight.append([missile, aim_at])
	_apply_recoil()
	_play_fire_sound()
	interceptor_fired.emit(missile, index, aim_at)
	fired.emit(point.global_position, direction)


## Missile_Activation reloads the slots; nothing fires until it has finished.
func _start_reload() -> void:
	_set_defence_state(DefenceState.RELOADING)
	if reload_animation_player and reload_animation_player.has_animation(RELOAD_ANIMATION):
		reload_animation_player.stop()
		reload_animation_player.play(RELOAD_ANIMATION)
	else:
		push_warning("%s: no %s animation; reloading at once." % [name, RELOAD_ANIMATION])
		_finish_reload()


func _on_reload_animation_finished(animation: StringName) -> void:
	if animation == RELOAD_ANIMATION and defence_state == DefenceState.RELOADING:
		_finish_reload()


func _finish_reload() -> void:
	for i in _missile_points.size():
		_missile_points[i].frame = _loaded_frame
		_loaded[i] = true
	locked_targets.clear()
	_salvo_plan.clear()
	_set_defence_state(DefenceState.ENGAGED if target else DefenceState.IDLE)


func _set_defence_state(new_state: DefenceState) -> void:
	if new_state != defence_state:
		defence_state = new_state
		defence_state_changed.emit(defence_state)


## Active_Launch runs while there is something to engage (also while launching or
## reloading); with nothing left the launcher returns to its idle frame.
func _update_engaged_animation() -> void:
	if launcher_animation_player == null or not launcher_animation_player.has_animation(ENGAGED_ANIMATION):
		return
	var engaged := target != null
	var playing := launcher_animation_player.is_playing() and launcher_animation_player.current_animation == ENGAGED_ANIMATION
	if engaged and not playing:
		launcher_animation_player.play(ENGAGED_ANIMATION)
	elif not engaged and playing:
		launcher_animation_player.stop()
		gun.frame = 0


## Destroyed: no more launches, the reload and launcher animations stop.
func _stop_all_activity() -> void:
	super()
	for player in [launcher_animation_player, reload_animation_player]:
		if player:
			player.stop()
	locked_targets.clear()
	_salvo_plan.clear()
	_set_defence_state(DefenceState.IDLE)
