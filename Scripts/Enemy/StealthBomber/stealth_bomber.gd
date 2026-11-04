extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Stealth bomber: an AIR enemy in WarSky that makes bombing runs over the defenders.
##
## Same behaviour as JetBomber (jet_bomber.gd), kept as its own script so the stealth
## bomber can get its own features later. Built on HelicopterGunship
## (helicopter_gunship.gd): flight with wrap-around at the screen edge, DetectionArea,
## enemy + air groups, air-layer hurtbox (anti-air defenders can shoot it),
## health/ProgressBar, death, explosion and WarSky/wave integration. It flies at a
## constant flying_speed on an almost straight course and never steers towards
## targets. It drops bombs (Bomb.tscn, jet_bomb.png) from Sprite2D_Bomb_1..4.
##
## Targeting: the DetectionArea (radius detection_range, small) sits under the
## flight path, ahead of the bomber, where its bombs land. A defender in it is
## locked when a bomb released now would land (on the bomber's track) within
## bomb_attack_radius of it.
## The bomb falls (bomb_release_height, bomb_fall_speed, bomb_gravity), keeping
## bomb_inherit_velocity of the bomber's speed, onto that point (moved onto the
## target by at most bomb_attack_radius), and its blast damages every defender
## within bomb_blast_radius.
##
## Cycle (the flight never changes):
##   SEARCHING  a target in reach -> lock it, drop the next bomb
##   BOMBING    Sequential: the next bomb every bomb_drop_interval while the locked
##              target (or another one) is still in reach; with nothing in reach
##              the remaining bombs are kept for the next target
##              Simultaneous: every loaded bomb in the same frame
##   RELOADING  all four bombs gone: bomb_reload_time, then re-armed

enum BomberState { SEARCHING, BOMBING, RELOADING }
enum DropMode { SEQUENTIAL, SIMULTANEOUS }
enum TargetPriority { AIR_DEFENCE_FIRST, CLOSEST_FIRST }

signal bomber_state_changed(state: BomberState)
signal target_locked(target: Node2D)
signal bomb_dropped(bomb: Node2D, slot: int, target: Node2D, impact_point: Vector2)

const BOMB_SCENE := preload("res://scenes/Enemy/JetBomber/Bomb.tscn")
const Bomb := preload("res://Scripts/Enemy/JetBomber/bomb.gd")
const BOMB_SLOT_NAMES := ["Sprite2D_Bomb_1", "Sprite2D_Bomb_2", "Sprite2D_Bomb_3", "Sprite2D_Bomb_4"]
## A turret's target_domains bit for aircraft (turret.gd TARGET_AIR).
const TARGET_AIR := 2

@export_category("Bomb Targeting")
## A bomb is dropped when it would land at most this far from a defender (it is
## then aimed onto that defender).
@export_range(4.0, 500.0, 1.0, "suffix:px") var bomb_attack_radius := 60.0
## Anti-air defenders first, or simply the closest defender to the landing point.
@export var target_priority: TargetPriority = TargetPriority.AIR_DEFENCE_FIRST

@export_category("Bombs")
@export var bomb_scene: PackedScene = BOMB_SCENE
@export var bomb_drop_mode: DropMode = DropMode.SEQUENTIAL
## Delay between bombs in Sequential mode.
@export_range(0.02, 3.0, 0.01, "suffix:s") var bomb_drop_interval := 0.25
## Re-arm time once all four bombs are gone. The bomber keeps flying meanwhile.
@export_range(0.5, 60.0, 0.1, "suffix:s") var bomb_reload_time := 10.0
## Damage to every defender in the blast.
@export_range(0.0, 2000.0, 1.0) var bomb_damage := 45.0
@export_range(4.0, 1000.0, 1.0, "suffix:px") var bomb_blast_radius := 90.0
## Height the bomb falls from (aircraft shadows are drawn about this far away).
@export_range(1.0, 1000.0, 1.0, "suffix:px") var bomb_release_height := 120.0
## Downward speed at release.
@export_range(0.0, 2000.0, 1.0, "suffix:px/s") var bomb_fall_speed := 60.0
@export_range(0.0, 5000.0, 1.0, "suffix:px/s²") var bomb_gravity := 420.0
## Share of the bomber's forward speed the bomb keeps while it falls.
@export_range(0.0, 1.0, 0.01) var bomb_inherit_velocity := 0.6
@export_range(0.2, 15.0, 0.1, "suffix:s") var bomb_lifetime := 3.0

@export_category("Flight Sound")
## Distant jet rumble, heard the whole time the bomber flies (none = silent).
@export var flight_sound: AudioStream = preload("res://audio/vehicles/stealth_bomber_flight_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var flight_volume_db := -10.0
## Distance (world pixels) at which the bomber can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var flight_sound_max_distance := 2400.0

var bomber_state := BomberState.SEARCHING
var locked_target: Node2D

var _slots: Array[Sprite2D] = []
var _timer := 0.0
var _flight_player: AudioStreamPlayer2D
var _flight_tween: Tween

const SILENT_DB := -60.0


func _init() -> void:
	flying_speed = 170.0
	weave_degrees = 1.0
	weave_period = 10.0
	max_heading_deviation = 4.0
	bank_degrees = 3.0
	hover_bob_pixels = 0.0
	turn_speed = 20.0
	detection_range = 150.0
	max_health = 360.0


func _find_guns() -> void:
	_slots.clear()
	for slot_name in BOMB_SLOT_NAMES:
		var slot := find_child(slot_name, true, false) as Sprite2D
		if slot == null:
			push_warning("%s: bomb slot %s is missing." % [name, slot_name])
			continue
		_slots.append(slot)


func _ready() -> void:
	super._ready()
	_place_detection_area()
	_start_flight_sound()


## The target area lies under the flight path, ahead by the distance a bomb travels
## forward while it falls.
func _place_detection_area() -> void:
	# The airframe's nose is up (-Y) in this node's space.
	detection_area.position = Vector2(0.0, -_bomb_travel() / maxf(absf(scale.y), 0.001))


# --- Flight: constant speed, straight (as JetFighter) ----------------------------------

func _update_state() -> void:
	state = State.FLYING


func _flight_focus() -> Variant:
	return null


func _update_guns(_delta: float) -> void:
	pass


# --- Targets ---------------------------------------------------------------------------

func _is_air_defence(node: Node) -> bool:
	return "target_domains" in node and (int(node.get("target_domains")) & TARGET_AIR) != 0


## Forward distance a bomb covers while falling.
func _bomb_travel() -> float:
	return flying_speed * bomb_inherit_velocity * Bomb.time_to_ground(bomb_release_height, bomb_fall_speed, bomb_gravity)


## Where a bomb released from `slot` now would land.
func _predicted_impact(slot: Sprite2D) -> Vector2:
	return slot.global_position + Vector2.from_angle(heading) * _bomb_travel()


## Where a bomb released now would land on the bomber's own track (its centre).
func _track_impact() -> Vector2:
	return global_position + Vector2.from_angle(heading) * _bomb_travel()


## Valid defender in the target area within bomb_attack_radius of the bomber's
## landing track, best first.
func _find_bomb_target() -> Node2D:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var landing := _track_impact()
	var best: Node2D = null
	for candidate in _candidates:
		if not _is_valid_target(candidate) or _aim_point_from(candidate, landing).distance_to(landing) > bomb_attack_radius:
			continue
		if best == null or _better(candidate, best, landing):
			best = candidate
	return best


func _better(a: Node2D, b: Node2D, landing: Vector2) -> bool:
	if target_priority == TargetPriority.AIR_DEFENCE_FIRST and _is_air_defence(a) != _is_air_defence(b):
		return _is_air_defence(a)
	return _aim_point_from(a, landing).distance_to(landing) < _aim_point_from(b, landing).distance_to(landing)


func _aim_point_from(node: Node2D, from: Vector2) -> Vector2:
	return node.get_aim_point_for(from) if node.has_method("get_aim_point_for") else node.global_position


## The lock is kept until its bomb has gone, or until the target becomes invalid or
## leaves the target area.
func _update_target() -> void:
	if locked_target != null and (not _is_valid_target(locked_target) or locked_target not in _candidates):
		locked_target = null
	target = locked_target


# --- Bombing ---------------------------------------------------------------------------

func _update_firing(delta: float) -> void:
	_timer -= delta
	match bomber_state:
		BomberState.SEARCHING:
			var slot := _next_slot()
			if slot == null:
				_start_reload()
				return
			var found := _find_bomb_target()
			if found:
				locked_target = found
				target_locked.emit(found)
				if bomb_drop_mode == DropMode.SIMULTANEOUS:
					for each in _slots:
						if each.visible:
							_drop(each, found)
				else:
					_drop(slot, found)
				_timer = bomb_drop_interval
				_set_bomber_state(BomberState.BOMBING)
		BomberState.BOMBING:
			if _next_slot() == null:
				_start_reload()
			elif _timer <= 0.0:
				var slot := _next_slot()
				var aim_at: Node2D = locked_target
				var landing := _track_impact()
				if aim_at == null or not _is_valid_target(aim_at) \
						or _aim_point_from(aim_at, landing).distance_to(landing) > bomb_attack_radius:
					aim_at = _find_bomb_target()
				if aim_at:
					locked_target = aim_at
					_drop(slot, aim_at)
					_timer = bomb_drop_interval
				else:
					# Nothing in reach: keep the remaining bombs for the next target.
					locked_target = null
					_set_bomber_state(BomberState.SEARCHING)
		BomberState.RELOADING:
			if _timer <= 0.0:
				_rearm()
				_set_bomber_state(BomberState.SEARCHING)


func _next_slot() -> Sprite2D:
	for slot in _slots:
		if slot.visible:
			return slot
	return null


## Releases the bomb on `slot`: it falls onto the point it would reach anyway,
## moved onto `aim_at` by at most bomb_attack_radius plus the slot's offset from the
## bomber's centre line (so wing bombs land on a target under the track too).
func _drop(slot: Sprite2D, aim_at: Node2D) -> void:
	if bomb_scene == null:
		return
	var landing := _predicted_impact(slot)
	var reach := bomb_attack_radius + landing.distance_to(_track_impact())
	var impact_point := landing + (_aim_point_from(aim_at, landing) - landing).limit_length(reach)
	var bomb: Node2D = bomb_scene.instantiate()
	bomb.set("damage", bomb_damage)
	bomb.set("blast_radius", bomb_blast_radius)
	bomb.set("release_height", bomb_release_height)
	bomb.set("fall_speed", bomb_fall_speed)
	bomb.set("gravity", bomb_gravity)
	bomb.set("lifetime", bomb_lifetime)
	get_parent().add_child(bomb)
	bomb.drop(slot, impact_point)
	slot.hide()
	bomb_dropped.emit(bomb, _slots.find(slot), aim_at, impact_point)


func _start_reload() -> void:
	locked_target = null
	_timer = bomb_reload_time
	_set_bomber_state(BomberState.RELOADING)


func _rearm() -> void:
	for slot in _slots:
		if not slot.visible:
			slot.show()
			slot.modulate.a = 0.0
			create_tween().tween_property(slot, "modulate:a", 1.0, 0.4)


func _set_bomber_state(new_state: BomberState) -> void:
	if new_state != bomber_state:
		bomber_state = new_state
		bomber_state_changed.emit(bomber_state)


# --- Flight sound --------------------------------------------------------------

func _start_flight_sound() -> void:
	if flight_sound == null:
		return
	_flight_player = AudioStreamPlayer2D.new()
	_flight_player.name = "FlightSound"
	_flight_player.stream = flight_sound
	_flight_player.max_distance = flight_sound_max_distance
	_flight_player.volume_db = SILENT_DB
	# Two bombers never rumble in step.
	_flight_player.pitch_scale = randf_range(0.95, 1.05)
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


## Out of play (shot down, or caught by a DroneCatcher's net): the engines die away.
func _neutralize() -> void:
	super._neutralize()
	if _flight_player:
		_fade_flight_sound(SILENT_DB, minf(death_duration, 0.8), _flight_player.stop)


## The gunship's death (stop, leave groups, report once, explode), plus: no lock and
## no further bomb. Bombs already falling land on their own.
func _die() -> void:
	if state == State.DESTROYED:
		return
	locked_target = null
	super._die()
