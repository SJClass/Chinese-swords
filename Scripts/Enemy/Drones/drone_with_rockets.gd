extends "res://Scripts/Enemy/Drones/drone_with_gun.gd"
## Drone with rockets: DroneWithGun with SoldierWithRocket's rocket instead of the gun.
##
## Everything a drone does comes from drone_with_gun.gd unchanged: WarSky aircraft,
## enemy groups, flight along the facing, hover/propeller animation, closest-defender
## targeting, the whole body turning to the target (drone_aiming_speed), attack
## passes (min_attack_distance), health bar, defender-only damage, death/counters.
##
## The weapon is SoldierWithRocket's: rpg_rocket.tscn (rocket.gd), shooter_group
## "player", target_group "defender", its speed, damage, lifetime and range margin.
## The two rockets on the rail (Sprite2D_rocket_1 / _2) are the ammunition: they are
## FIXED to the body and never rotated by code. Each launch takes the next loaded one;
## the rocket leaves from that pylon with its picture (scud_missile.png, the same
## rocket with its exhaust lit, when set), nose along the drone's forward direction,
## then homes on the target (rocket.gd homing). Its explosion damages the hit
## defender (rocket_damage) and every other defender within rocket_blast_radius
## (rocket_explosion_damage). An emptied pylon is reloaded after rocket_fire_interval.
##   target -> body turns -> fixed launcher follows -> rocket launched forward
##   -> rocket homes -> explodes -> splash damage; the drone keeps flying.

const DEFAULT_RPG_ROCKET := preload("res://scenes/Enemy/SoldierWithRocket/rpg_rocket.tscn")
const ROCKET_FLIGHT_TEXTURE := preload("res://assets/Defenders/Tower/AntiAirCraftMissile/scud_missile.png")
const ROCKET_SLOT_NAMES := ["Sprite2D_rocket_1", "Sprite2D_rocket_2"]
const DEFENDER_TARGET_GROUP := &"defender"

@export_category("Rocket")
## SoldierWithRocket's rocket.
@export var rocket_scene: PackedScene = DEFAULT_RPG_ROCKET
## Picture of the flying rocket (empty = the pylon's own picture).
@export var rocket_flight_texture: Texture2D = ROCKET_FLIGHT_TEXTURE
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var rocket_speed := 300.0
## Speed gained per second in flight (0 = constant, like SoldierWithRocket).
@export_range(0.0, 5000.0, 1.0, "suffix:px/s²") var rocket_acceleration := 0.0
## Speed cap while accelerating (0 = none).
@export_range(0.0, 5000.0, 1.0, "suffix:px/s") var rocket_max_speed := 0.0
## The rocket leaves along the drone's nose, then steers to the target this fast.
@export var rocket_homing := true
@export_range(0.0, 720.0, 1.0, "suffix:°/s") var rocket_turn_speed := 90.0
## Damage to the defender the rocket hits.
@export_range(0.0, 5000.0, 1.0) var rocket_damage := 30.0
@export_range(0.1, 15.0, 0.1, "suffix:s") var rocket_lifetime := 3.0
## Time between launches; an emptied pylon is reloaded after the same time.
@export_range(0.1, 60.0, 0.1, "suffix:s") var rocket_fire_interval := 2.0
## Rockets fly this far past firing_range before giving up.
@export_range(0.0, 2000.0, 1.0, "suffix:px") var rocket_range_margin := 400.0

@export_category("Explosion")
## Other defenders this close to the explosion take rocket_explosion_damage (0 = off).
@export_range(0.0, 1000.0, 1.0, "suffix:px") var rocket_blast_radius := 60.0
@export_range(0.0, 5000.0, 1.0) var rocket_explosion_damage := 15.0

signal rocket_launched(rocket: Node2D, slot: int, target: Node2D)

var rocket_slots: Array[Sprite2D] = []
## Seconds until each pylon is loaded again (0 = loaded).
var _slot_reload: Array[float] = []
var _next_slot := 0
var _launch_timer := 0.0


func _init() -> void:
	super()
	fire_sound_effect = preload("res://audio/effects/rpg_launch.tres")
	fire_volume_db = 0.0


## The gun drone's bullet settings mean nothing here.
func _validate_property(property: Dictionary) -> void:
	super._validate_property(property)
	if property.name in [&"fire_interval", &"projectile_scene", &"projectile_speed", &"spread_degrees", &"gun_recoil", &"muzzle_flash_duration", &"firing_damage", &"bullet_range_margin"]:
		property.usage = PROPERTY_USAGE_NONE


func _find_body_sprite() -> Sprite2D:
	var body := super._find_body_sprite()
	return body if body else get_node_or_null("Sprite2D") as Sprite2D


## The two rockets on the rail (no gun).
func _find_guns() -> void:
	for slot_name in ROCKET_SLOT_NAMES:
		var slot := find_child(slot_name, true, false) as Sprite2D
		if slot == null:
			push_warning("%s: rocket %s is missing." % [name, slot_name])
			continue
		rocket_slots.append(slot)
		_slot_reload.append(0.0)


# --- Fixed launcher ---------------------------------------------------------------

## Pylons only reload; nothing is ever turned.
func _update_guns(delta: float) -> void:
	for i in rocket_slots.size():
		if _slot_reload[i] > 0.0:
			_slot_reload[i] -= delta
			if _slot_reload[i] <= 0.0:
				_reload_slot(i)


func _reload_slot(index: int) -> void:
	_slot_reload[index] = 0.0
	var slot := rocket_slots[index]
	slot.show()
	slot.modulate.a = 0.0
	create_tween().tween_property(slot, "modulate:a", 1.0, 0.3)


## Next loaded pylon in turn (1, 2, 1, ...), or -1.
func _loaded_slot() -> int:
	for step in rocket_slots.size():
		var i := (_next_slot + step) % rocket_slots.size()
		if _slot_reload[i] <= 0.0:
			return i
	return -1


## The launcher's forward direction: the rockets' nose (up, -Y, in their texture),
## i.e. wherever the drone body faces.
func get_barrel_direction() -> Vector2:
	if rocket_slots.is_empty():
		return Vector2.from_angle(heading)
	return (-rocket_slots[0].global_transform.y).normalized()


func _muzzle_position(_index: int) -> Vector2:
	var i := _loaded_slot()
	return rocket_slots[i].global_position if i >= 0 else global_position


## Angle between the launch direction and the line from the next pylon to the target.
func get_aim_error() -> float:
	if not is_instance_valid(target) or rocket_slots.is_empty():
		return INF
	return absf(angle_difference(get_barrel_direction().angle(), (_aim_point(target) - _muzzle_position(0)).angle()))


## A rocket every rocket_fire_interval while the target is in firing_range, the
## drone is aligned with it and a pylon is loaded.
func _update_firing(delta: float) -> void:
	_launch_timer = maxf(_launch_timer - delta, 0.0)
	if state != State.ATTACKING or breaking_off or rocket_scene == null or _launch_timer > 0.0:
		return
	var slot := _loaded_slot()
	if slot < 0 or not is_aligned():
		return
	_launch_rocket(slot)
	_launch_timer = rocket_fire_interval


## Launches the rocket on pylon `index` (SoldierWithRocket's rocket and settings),
## along the drone's forward direction.
func _launch_rocket(index: int) -> void:
	var slot := rocket_slots[index]
	var direction := get_barrel_direction()
	var rocket := rocket_scene.instantiate() as Node2D
	rocket.set("speed", rocket_speed)
	rocket.set("damage", rocket_damage)
	rocket.set("shooter_group", ENEMY_GROUP)
	rocket.set("target_group", DEFENDER_TARGET_GROUP)
	rocket.set("lifetime", rocket_lifetime)
	rocket.set("homing", rocket_homing)
	rocket.set("homing_turn_rate", rocket_turn_speed)
	rocket.set("thrust_acceleration", rocket_acceleration)
	rocket.set("top_speed", rocket_max_speed)
	rocket.set("blast_radius", rocket_blast_radius)
	rocket.set("blast_damage", rocket_explosion_damage)
	get_parent().add_child(rocket)
	rocket.launch(slot, direction, firing_range + rocket_range_margin, target, rocket_flight_texture)
	slot.hide()
	_slot_reload[index] = rocket_fire_interval
	_next_slot = (index + 1) % rocket_slots.size()
	if fire_sound_effect:
		BattleAudio.play(fire_sound_effect, self, slot.global_position, fire_volume_db)
	fired.emit(slot.global_position, direction)
	rocket_launched.emit(rocket, index, target)
