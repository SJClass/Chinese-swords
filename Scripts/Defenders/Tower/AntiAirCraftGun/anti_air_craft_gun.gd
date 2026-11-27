@tool
extends "res://Scripts/Defenders/Tower/MG/mg.gd"
## Anti-aircraft gun: a ground defender (placed on WarGround like MG) that engages
## AIR enemies only (HelicopterGunship in WarSky). Target choice, turning, leading
## a moving target, bullets, damage, health and destruction are MG's (mg.gd /
## turret.gd, unchanged); this script adds:
##   - air-only detection: DetectionArea looks at the air layer (physics layer 3,
##     aircraft hurtboxes) and maps each hurtbox to its aircraft; target_domains = Air,
##     so ground enemies are never valid even if they were detected
##   - an attack range: tracks from detection_range, fires only inside attack_range
##   - twin barrels: shots alternate Sprite2D_recoil / Sprite2D_recoil_2, each with
##     its own muzzle flash and slide-back recoil
## The Inspector names below set MG's own properties (detection_radius,
## rotation_speed_degrees, bullet_damage, projectile_speed), which are hidden here
## so every setting appears once.

enum AAState { IDLE, AIMING, FIRING }

signal aa_state_changed(state: AAState)

## Physics layer 3: aircraft hurtboxes.
const AIR_LAYER := 1 << 2

@export_category("Targeting")
## Aircraft are noticed and tracked from this far (DetectionArea radius).
@export_range(16.0, 2000.0, 1.0, "suffix:px") var detection_range := 380.0:
	set(value):
		detection_range = value
		detection_radius = value
## How fast the gun turns to follow an aircraft.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var aiming_speed := 220.0:
	set(value):
		aiming_speed = value
		rotation_speed_degrees = value

@export_category("Combat")
## Damage per bullet.
@export_range(0.0, 500.0, 0.5) var damage := 6.0:
	set(value):
		damage = value
		bullet_damage = value
## Bullet speed (also used to lead moving aircraft).
@export_range(50.0, 3000.0, 10.0, "suffix:px/s") var bullet_speed := 900.0:
	set(value):
		bullet_speed = value
		projectile_speed = value
		_projectile_speed = value
## The gun only fires while the aircraft is this close (bullets fly a little farther).
@export_range(16.0, 2000.0, 1.0, "suffix:px") var attack_range := 340.0:
	set(value):
		attack_range = value
		effective_range = value + 80.0

@export_category("Animation")
## How long one barrel takes to slide back and return after its shot.
@export_range(0.02, 1.0, 0.01, "suffix:s") var recoil_duration := 0.18
## Pause between the shot (flash, bullet) and the barrel starting to slide back.
@export_range(0.0, 0.5, 0.01, "suffix:s") var recoil_delay := 0.0
## How far a barrel slides back, in the barrel sprite's own pixels.
@export_range(0.0, 80.0, 0.5, "suffix:px") var barrel_recoil_distance := 26.0

var aa_state := AAState.IDLE

## Per barrel: sprite, rest position, muzzle marker, flash, running tween.
var _barrels: Array[Sprite2D] = []
var _barrel_rest: Array[Vector2] = []
var _barrel_muzzles: Array[Marker2D] = []
var _barrel_flashes: Array[Sprite2D] = []
var _barrel_tweens: Array = []
var _next_barrel := 0


func _init() -> void:
	target_domains = TARGET_AIR
	# The two low sky layers, closest first.
	target_layers = ["SkyLevel_1", "SkyLevel_2"]
	prioritize_target_layers = false
	target_priority_tiers = []  # no MG ground priority for aircraft
	# Defaults go to MG's properties too (scene values arrive through the setters).
	detection_radius = detection_range
	rotation_speed_degrees = aiming_speed
	bullet_damage = damage
	projectile_speed = bullet_speed
	effective_range = attack_range + 80.0


## MG's properties driven by the Inspector names above are hidden here.
func _validate_property(property: Dictionary) -> void:
	if property.name in [&"detection_radius", &"rotation_speed_degrees", &"bullet_damage", &"projectile_speed", &"effective_range"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_Gun
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	for barrel_name in _barrel_names():
		var barrel := gun.get_node_or_null(barrel_name) as Sprite2D
		if barrel == null:
			push_warning("%s: barrel %s is missing." % [name, barrel_name])
			continue
		_barrels.append(barrel)
		_barrel_rest.append(barrel.position)
		_barrel_muzzles.append(barrel.get_node_or_null("FiringPoint") as Marker2D)
		var flash := barrel.find_child("MuzzleFlash", true, false) as Sprite2D
		if flash:
			flash.hide()
		_barrel_flashes.append(flash)
		_barrel_tweens.append(null)
	if not _barrel_muzzles.is_empty() and _barrel_muzzles[0]:
		firing_point = _barrel_muzzles[0]
		muzzle_flash = _barrel_flashes[0]
	# Air layer only: aircraft hurtboxes are Area2Ds.
	detection_area.collision_mask = AIR_LAYER
	detection_area.area_entered.connect(_on_air_area_entered)
	detection_area.area_exited.connect(_on_air_area_exited)


## The recoiling barrels (children of the gun) whose shots alternate.
func _barrel_names() -> Array:
	return ["Sprite2D_recoil", "Sprite2D_recoil_2"]


# --- Air detection -------------------------------------------------------------------

func _on_air_area_entered(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_entered(aircraft)


func _on_air_area_exited(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_exited(aircraft)


## The aircraft an air-layer area belongs to (the area itself or a parent in the
## air group), or null.
func _aircraft_of(area: Area2D) -> Node2D:
	var node: Node = area
	while node and node != get_tree().root:
		if node.is_in_group(AIR_ENEMY_GROUP) and node is Node2D:
			return node
		node = node.get_parent()
	return null


# --- Firing ----------------------------------------------------------------------------

## MG's rule (target, aimed) plus: only while the aircraft itself (not the point
## ahead of it that the gun leads to) is inside attack_range.
func _can_fire() -> bool:
	return super() and _target_aim_node.global_position.distance_to(gun.global_position) <= attack_range


func _update_firing(delta: float) -> void:
	super(delta)
	var next := AAState.IDLE
	if target != null:
		next = AAState.FIRING if _is_firing else AAState.AIMING
	if next != aa_state:
		aa_state = next
		aa_state_changed.emit(aa_state)


## Each shot comes from the next barrel: its muzzle and flash are handed to MG's
## firing (bullet, flash, sound), then that barrel recoils.
func _fire() -> void:
	if _barrels.is_empty():
		super()
		return
	var index := _next_barrel
	_next_barrel = (_next_barrel + 1) % _barrels.size()
	if _barrel_muzzles[index]:
		firing_point = _barrel_muzzles[index]
	muzzle_flash = _barrel_flashes[index]
	super()
	_recoil_barrel(index)


## Bullets from this gun only hit aircraft (the air layer).
func _track_projectile(bullet: Node) -> void:
	super(bullet)
	if "collision_mask" in bullet:
		bullet.set("collision_mask", AIR_LAYER)


## The barrel slides back along its length and returns.
func _recoil_barrel(index: int) -> void:
	var barrel := _barrels[index]
	if _barrel_tweens[index]:
		_barrel_tweens[index].kill()
	barrel.position = _barrel_rest[index]
	var back := _barrel_rest[index] + Vector2(0.0, barrel_recoil_distance)  # barrels point up (-Y)
	var tween := create_tween()
	if recoil_delay > 0.0:
		tween.tween_interval(recoil_delay)
	tween.tween_property(barrel, "position", back, recoil_duration * 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(barrel, "position", _barrel_rest[index], recoil_duration * 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_barrel_tweens[index] = tween


func _stop_firing() -> void:
	super()
	for flash in _barrel_flashes:
		if flash:
			flash.hide()
