extends "res://Scripts/Enemy/Tank-InfantryFightingVehicle/tank_infantry_fighting_vehicle.gd"
## Heavy tank (self-propelled howitzer). Reuses the infantry fighting vehicle for
## movement, obstacle detection, defender targeting, health, defender-only damage,
## the once-only enemy_destroyed report and the explosion/cleanup sequence.
##
## What makes it heavy:
##  - it stops to fight: a defender in range halts it, and it only drives on again
##    once no valid target remains;
##  - its turret turns slowly through a full circle and must hold its aim for a
##    moment before firing;
##  - it fires RPG-style rockets (rpg_rocket_fire.png) with a big muzzle flash and
##    smoke, the barrel (Sprite2D_Barrel only) kicking back, holding, and easing home;
##  - long cooldown between shots, more health, a bigger explosion.
##
##   MOVING --defender found--> AIMING --aim held--> FIRING --rocket out--> COOLDOWN
##   COOLDOWN --target still valid / new one--> AIMING, --none left--> MOVING
##   any state --health 0--> DYING

enum HeavyState { MOVING, AIMING, FIRING, COOLDOWN, DYING }

signal heavy_state_changed(state: HeavyState)

const RPG_ROCKET_TEXTURE := preload("res://assets/Enemy/SoldierWithRocket/rpg_rocket_fire.png")

@export_category("Heavy Tank")
## Played while the tank stands still (aiming, firing, cooling down, blocked).
@export var idle_animation: StringName = &"idle"
## Seconds between rockets.
@export_range(0.5, 30.0, 0.1, "suffix:s") var fire_cooldown := 4.5
## The gun must stay on target this long before it fires.
@export_range(0.0, 3.0, 0.05, "suffix:s") var aim_lock_time := 0.4
## Seconds the barrel stays fully recoiled before easing back.
@export_range(0.0, 1.0, 0.01, "suffix:s") var recoil_hold := 0.12
@export var rocket_texture: Texture2D = RPG_ROCKET_TEXTURE
@export var rocket_sprite_scale := Vector2(0.2, 0.20)
## How strongly the rocket curves after its target (0 = flies straight).
@export_range(0.0, 360.0, 1.0, "suffix:°/s") var rocket_homing_turn_rate := 40.0

var heavy_state := HeavyState.MOVING
## True from the moment health reaches zero.
var is_dead: bool:
	get:
		return life_state != LifeState.ALIVE

# Vehicles built on this script without a separate barrel (e.g. RailBotGun) override
# _find_barrel and the recoil.
@onready var barrel: Sprite2D = _find_barrel()

var _barrel_rest_position := Vector2.ZERO
var _aim_held := 0.0


func _find_barrel() -> Sprite2D:
	return get_node_or_null("Sprite2D_Gun/Sprite2D_Barrel") as Sprite2D


func _initialize_vehicle() -> void:
	if barrel:
		_barrel_rest_position = barrel.position
	super._initialize_vehicle()


# --- State -----------------------------------------------------------------

func _set_heavy_state(state: HeavyState) -> void:
	if heavy_state == state:
		return
	heavy_state = state
	heavy_state_changed.emit(state)


func _is_engaging() -> bool:
	return heavy_state == HeavyState.AIMING or heavy_state == HeavyState.FIRING \
		or heavy_state == HeavyState.COOLDOWN


# --- Movement: stand still while fighting ----------------------------------

func _is_holding_on_purpose() -> bool:
	return _is_engaging()


func _update_movement(delta: float) -> void:
	if _is_engaging():
		if move_state == MoveState.MOVING:
			_stop_movement()
		return
	super._update_movement(delta)


## Tracks run while moving; the idle animation plays whenever it stands still.
func _update_movement_animation() -> void:
	if life_state != LifeState.ALIVE:
		animation_player.pause()
		return
	var animation := movement_animation if move_state == MoveState.MOVING else idle_animation
	if not animation_player.has_animation(animation):
		animation_player.pause()
	elif animation_player.current_animation != animation:
		animation_player.play(animation)
	elif not animation_player.is_playing():
		animation_player.play()


# --- Combat state machine --------------------------------------------------

func _update_combat(delta: float) -> void:
	_update_target()
	match heavy_state:
		HeavyState.MOVING:
			if target:
				_start_aiming()
			elif return_to_initial_rotation:
				_turn_gun_toward(_gun_rest_rotation, delta)
		HeavyState.AIMING:
			if not target:
				_resume_moving()
				return
			_aim_at_target(delta)
			_aim_held = _aim_held + delta if _is_aim_locked() else 0.0
			if _aim_held >= aim_lock_time:
				_fire_sequence()
		HeavyState.COOLDOWN:
			# Keep following the target (slowly) while reloading.
			if target:
				_aim_at_target(delta)
			_cooldown -= delta
			if _cooldown <= 0.0:
				if target:
					_start_aiming()
				else:
					_resume_moving()


func _start_aiming() -> void:
	_aim_held = 0.0
	_set_heavy_state(HeavyState.AIMING)
	_stop_movement()
	_start_firing()


func _is_aim_locked() -> bool:
	return target != null and _is_aim_aligned()


## FIRING lasts for the shot itself; the cooldown follows straight away.
func _fire_sequence() -> void:
	if not _is_target_valid(target) or projectile_scene == null:
		_start_aiming()
		return
	_set_heavy_state(HeavyState.FIRING)
	_fire()  # rocket, muzzle flash + smoke, barrel recoil, sound
	_start_cooldown()


func _start_cooldown() -> void:
	_cooldown = fire_cooldown
	_set_heavy_state(HeavyState.COOLDOWN)


func _resume_moving() -> void:
	_aim_held = 0.0
	_stop_firing()
	_set_heavy_state(HeavyState.MOVING)
	# Movement restarts on the next physics step unless the path is blocked.


func _is_target_valid(node: Variant) -> bool:
	return _is_valid_target(node)


# --- Aiming: slow, full circle ---------------------------------------------

## With aim_angle 360 the turret takes the shortest way round to the target;
## narrower arcs keep the base vehicle's limited traverse.
func _turn_gun_toward(desired_rotation: float, delta: float) -> void:
	if aim_angle < 360.0:
		super._turn_gun_toward(desired_rotation, delta)
		return
	_aim_rotation = rotate_toward(_aim_rotation, desired_rotation, deg_to_rad(aim_speed) * delta)
	gun.rotation = _aim_rotation


# --- Firing: rocket, effects, barrel recoil --------------------------------

## An RPG rocket from the barrel tip along the barrel, curving gently after the
## target. The rocket scene handles its trail, hit, damage and removal.
func _spawn_projectile() -> Vector2:
	var direction := Vector2.from_angle(gun.global_rotation - PI * 0.5 \
		+ deg_to_rad(randf_range(-spread_degrees, spread_degrees)))
	var rocket := projectile_scene.instantiate() as Node2D
	if "speed" in rocket:
		rocket.set("speed", projectile_speed)
	if "damage" in rocket:
		rocket.set("damage", damage)
	if "shooter_group" in rocket:
		rocket.set("shooter_group", ENEMY_GROUP)
	if "target_group" in rocket:
		rocket.set("target_group", DEFENDER_GROUP)
	if "homing" in rocket:
		rocket.set("homing", rocket_homing_turn_rate > 0.0)
		rocket.set("homing_turn_rate", rocket_homing_turn_rate)
	get_parent().add_child(rocket)
	var from := firing_point.global_position
	if rocket.has_method("launch_with_texture"):
		rocket.launch_with_texture(rocket_texture, rocket_sprite_scale, from, direction, firing_range + 60.0, target)
	else:
		rocket.global_position = from
		rocket.global_rotation = direction.angle()
	_active_projectiles.append(rocket)
	rocket.tree_exiting.connect(_forget_projectile.bind(rocket))
	return direction


## Only the barrel recoils: a hard kick back along the barrel, a short hold, then a
## slow return. The hull and turret stay put.
func _apply_recoil() -> void:
	if _recoil_tween:
		_recoil_tween.kill()
	# recoil_distance is in world pixels; the barrel lives in the turret's scaled space.
	var back := Vector2.DOWN * recoil_distance / maxf(absf(gun.scale.y), 0.001)
	barrel.position = _barrel_rest_position
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(barrel, "position", _barrel_rest_position + back, recoil_duration * 0.2) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_interval(recoil_hold)
	_recoil_tween.tween_property(barrel, "position", _barrel_rest_position, recoil_duration * 0.8) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# --- Death -----------------------------------------------------------------

func _destroy_vehicle() -> void:
	if life_state != LifeState.ALIVE:
		return
	_set_heavy_state(HeavyState.DYING)
	super._destroy_vehicle()
