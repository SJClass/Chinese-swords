extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## A-10 jet bomber: an AIR enemy in WarSky that carpet-bombs its own flight path.
##
## Built like JetBomber on HelicopterGunship (helicopter_gunship.gd): flight with
## wrap-around at the screen edge, enemy + air groups, air-layer hurtbox (anti-air
## defenders can shoot it), health/ProgressBar, death, explosion and WarSky/wave
## integration. It flies at a constant flying_speed on an almost straight course and
## never steers towards targets. It drops bombs (Bomb.tscn, jet_bomb.png) from
## Sprite2D_Bomb_1..6.
##
## Unlike JetBomber it never looks for, picks or locks a defender: bombs fall on the
## point under its track that each bomb reaches (the bomber's forward motion it
## keeps while falling), and the blast damages every defender within
## bomb_blast_radius of where it lands.
##
## Cycle (the flight never changes; only while the bomber is over the battlefield):
##   WAITING    a random delay (initial_delay_min..max), then the run starts
##   BOMBING    the next bomb (DROP_ORDER: alternating sides, inner to outer) after a
##              random interval (drop_interval_min..max), up to bombs_per_run;
##              out over the edge of the field the run pauses, keeping its bombs
##   RELOADING  every bomb gone: bomb_reload_time, re-armed, then WAITING again

enum BomberState { WAITING, BOMBING, RELOADING }

signal bomber_state_changed(state: BomberState)
signal bomb_dropped(bomb: Node2D, slot: int, impact_point: Vector2)

const BOMB_SCENE := preload("res://scenes/Enemy/JetBomber/Bomb.tscn")
const Bomb := preload("res://Scripts/Enemy/JetBomber/bomb.gd")
const BOMB_SLOT_NAMES := [
	"Sprite2D_Bomb_1", "Sprite2D_Bomb_2", "Sprite2D_Bomb_3",
	"Sprite2D_Bomb_4", "Sprite2D_Bomb_5", "Sprite2D_Bomb_6",
]
## Release order (slot indexes): left and right wing in turn, inner bombs first.
const DROP_ORDER := [0, 3, 1, 4, 2, 5]

@export_category("Bomb Run")
## Random wait before a run starts (on reaching the battlefield and after each reload).
@export_range(0.0, 20.0, 0.1, "suffix:s") var initial_delay_min := 0.5
@export_range(0.0, 20.0, 0.1, "suffix:s") var initial_delay_max := 3.0
## Random time between two bombs of a run.
@export_range(0.02, 5.0, 0.01, "suffix:s") var drop_interval_min := 0.2
@export_range(0.02, 5.0, 0.01, "suffix:s") var drop_interval_max := 0.8
## Bombs released in one run (the bomber carries six).
@export_range(1, 6, 1) var bombs_per_run := 6

@export_category("Bombs")
@export var bomb_scene: PackedScene = BOMB_SCENE
## Re-arm time once all bombs are gone. The bomber keeps flying meanwhile.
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

var bomber_state := BomberState.WAITING

var _slots: Array[Sprite2D] = []
var _timer := 0.0
var _dropped_this_run := 0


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
	_timer = _random_delay()


# --- Flight: constant speed, straight (as JetBomber) ----------------------------------

func _update_state() -> void:
	state = State.FLYING


func _flight_focus() -> Variant:
	return null


func _update_guns(_delta: float) -> void:
	pass


## No targets: the A-10 bombs its path, not defenders.
func _update_target() -> void:
	target = null


# --- Bombing ---------------------------------------------------------------------------

## Forward distance a bomb covers while falling.
func _bomb_travel() -> float:
	return flying_speed * bomb_inherit_velocity * Bomb.time_to_ground(bomb_release_height, bomb_fall_speed, bomb_gravity)


## Where a bomb released from `slot` now lands.
func _predicted_impact(slot: Sprite2D) -> Vector2:
	return slot.global_position + Vector2.from_angle(heading) * _bomb_travel()


## Whether the bomber is over the battlefield and its bombs would land on it.
func _over_battlefield() -> bool:
	var field := _sky_rect()
	return field.has_point(global_position) and field.has_point(global_position + Vector2.from_angle(heading) * _bomb_travel())


func _update_firing(delta: float) -> void:
	var over_field := _over_battlefield()
	match bomber_state:
		BomberState.WAITING:
			if not over_field:
				return
			_timer -= delta
			if _timer <= 0.0:
				_dropped_this_run = 0
				_set_bomber_state(BomberState.BOMBING)
				_drop_next()
		BomberState.BOMBING:
			if not over_field:
				return
			_timer -= delta
			if _timer <= 0.0:
				_drop_next()
		BomberState.RELOADING:
			_timer -= delta
			if _timer <= 0.0:
				_rearm()
				_timer = _random_delay()
				_set_bomber_state(BomberState.WAITING)


## Releases the next loaded bomb, then waits a random interval; ends the run after
## bombs_per_run bombs or when the racks are empty.
func _drop_next() -> void:
	var slot := _next_slot()
	if slot == null:
		_start_reload()
		return
	_drop(slot)
	_dropped_this_run += 1
	if _next_slot() == null:
		_start_reload()
	elif _dropped_this_run >= bombs_per_run:
		_timer = _random_delay()
		_set_bomber_state(BomberState.WAITING)
	else:
		_timer = randf_range(drop_interval_min, maxf(drop_interval_min, drop_interval_max))


func _next_slot() -> Sprite2D:
	for index in DROP_ORDER:
		if index < _slots.size() and _slots[index].visible:
			return _slots[index]
	return null


## Releases the bomb on `slot` onto the point under the track it reaches.
func _drop(slot: Sprite2D) -> void:
	if bomb_scene == null:
		return
	var impact_point := _predicted_impact(slot)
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
	bomb_dropped.emit(bomb, _slots.find(slot), impact_point)


func _random_delay() -> float:
	return randf_range(initial_delay_min, maxf(initial_delay_min, initial_delay_max))


func _start_reload() -> void:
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


## The gunship's death (stop, leave groups, report once, explode), plus no further
## bomb. Bombs already falling land on their own.
func _die() -> void:
	if state == State.DESTROYED:
		return
	super._die()
